import 'dart:async';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/analytics/analytics_service.dart';
import '../../../../core/audio/audio_capture.dart';
import '../../../../core/audio/audio_frame.dart';
import '../../../../core/audio/audio_pipeline.dart';
import '../../../../core/audio/echo_gate.dart';
import '../../../../core/audio/segmenter.dart';
import '../../../../core/audio/voice_activity_detector.dart';
import '../../../../core/background/background_capture.dart';
import '../../../../core/engines/asr/partial_transcriber.dart';
import '../../../../core/engines/engine_instances.dart';
import '../../../../core/engines/engines.dart';
import '../../../../core/engines/live/live_captioner.dart';
import '../../../../core/engines/live/live_access.dart';
import '../../../../core/engines/selection/engine_providers.dart';
import '../../../../core/engines/selection/engine_selector.dart';
import '../../../../core/engines/speaker/speaker_embedder.dart';
import '../../../../core/engines/speaker/speaker_tracker.dart';
import '../../../../core/engines/translate/cloud_hearing.dart';
import '../../../../core/engines/translate/gemini_text_translator.dart';
import '../../../../core/phrases/phrase_repository.dart';
import '../../../../core/sessions/session_repository.dart';
import '../../../../core/settings/user_settings.dart';
import '../../../../generated/l10n.dart';
import '../model/meeting_models.dart';
import '../state/meeting_state.dart';

/// Milliseconds on a monotonic clock, for line times.
final meetingClockProvider = Provider<int Function()>((ref) {
  final clock = Stopwatch()..start();
  return () => clock.elapsedMilliseconds;
});

/// The Meeting session; kept alive so captions go on while the user is elsewhere in the app or outside it.
final meetingProvider = NotifierProvider<MeetingNotifier, MeetingState>(
  MeetingNotifier.new,
);

/// Runs Meeting: raw mic in the foreground service → segments → ASR → translation, mirrored in the caption overlay and the in-app transcript (F-04).
class MeetingNotifier extends Notifier<MeetingState> {
  static const contextLines = 3;
  static const overlayLines = 8;
  static const turnGapMs = 3000;

  late final SessionRepository _sessions;
  late final AnalyticsService _analytics;
  late final int Function() _clock;
  ProviderSubscription<AsyncValue<EngineSelection>>? _selection;
  AudioPipeline? _pipeline;
  BackgroundCapture? _background;
  final _subscriptions = <StreamSubscription<Object>>[];
  Future<void> _queue = Future.value();
  int _pendingSegments = 0;
  Future<String>? _sessionId;
  Future<void> _writes = Future.value();
  int _sessionStartMs = 0;
  int? _lastSegmentEndMs;
  var _speakers = SpeakerTracker();
  final _lineOfVoice = <int, int>{};
  SpeakerEmbedder? _embedder;
  int _nextId = 0;
  List<MeetingLine> _overlaySent = const [];
  EngineSelection? _lastSelection;
  bool _liveOff = false;
  LiveCaptioner? _live;
  SpeechRecognizerEngine? _recognizer;
  final _liveLines = <int, (int id, int startMs)>{};

  @override
  MeetingState build() {
    _sessions = ref.read(sessionRepositoryProvider);
    _analytics = ref.read(analyticsProvider);
    _clock = ref.read(meetingClockProvider);
    ref.onDispose(_dispose);
    final pair = ref.read(userSettingsProvider).pair;
    final initial = MeetingState(source: pair.b, target: pair.a);
    final current = _watchSelection(initial);
    _lastSelection = current;
    return initial.copyWith(
      engine: () => current == null ? null : _engineOf(current),
      blocked: current?.blocked ?? const {},
    );
  }

  /// Follows the engine choice for [languages]; returns the current one.
  EngineSelection? _watchSelection(MeetingState languages) {
    _selection?.close();
    final subscription = ref.listen(
      engineSelectionProvider(_request(languages)),
      (_, next) => next.whenData(_onSelection),
    );
    _selection = subscription;
    return subscription.read().value;
  }

  /// The engine request for [languages].
  EngineRequest _request(MeetingState languages) => EngineRequest(
    mode: SessionMode.meeting,
    pair: LanguagePair(languages.source, languages.target),
  );

  /// Sets the meeting language; only while stopped.
  void setSource(String source) {
    if (state.running || source == state.source || source == state.target) {
      return;
    }
    state = state.copyWith(source: source);
    final current = _watchSelection(state);
    if (current != null) {
      _onSelection(current);
    }
  }

  /// Starts the foreground service, the overlay when [overlay] is allowed, and capture (AC-04.2, AC-04.3).
  Future<void> start({required bool overlay}) async {
    if (state.running || state.starting) {
      return;
    }
    state = state.copyWith(starting: true, block: () => null);
    try {
      final recognizer = await recognizerFor(ref, engine: state.engine);
      if (!ref.mounted) {
        return;
      }
      if (recognizer == null) {
        state = state.copyWith(block: () => MeetingBlock.noSpeechModel);
        return;
      }
      final vadFactory = await ref
          .read(vadFactoryProvider.future)
          .catchError((Object _) => EnergyVoiceActivityDetector.new);
      final background = ref.read(backgroundCaptureProvider);
      await ref.read(notificationPermissionProvider)();
      await background.startService();
      _background = background;
      _subscriptions.add(background.events.listen(_onBackgroundEvent));
      final pipeline = AudioPipeline(
        capture: ref.read(audioCaptureProvider),
        vad: vadFactory(),
        echoGate: EchoGate(nowMs: _clock),
        segmenter: Segmenter(const SegmenterConfig.meeting()),
      );
      if (!await pipeline.start(const AudioCaptureConfig.meeting())) {
        await pipeline.dispose();
        await _release();
        if (ref.mounted) {
          state = state.copyWith(block: () => MeetingBlock.micDenied);
        }
        return;
      }
      if (!ref.mounted) {
        await pipeline.dispose();
        await _release();
        return;
      }
      _pipeline = pipeline;
      _lastSegmentEndMs = null;
      _recognizer = recognizer;
      _speakers = SpeakerTracker.fromJson(_speakerTuning());
      _lineOfVoice.clear();
      _embedder = await ref
          .read(speakerEmbedderProvider.future)
          .catchError((Object _) => null);
      if (!ref.mounted) {
        return;
      }
      if (state.engine != EngineKind.live || !await _startLive(pipeline)) {
        _listenToSegments(pipeline, recognizer);
      }
      if (!ref.mounted) {
        return;
      }
      final shown = overlay && await background.showOverlay();
      state = state.copyWith(
        running: true,
        overlayShown: shown,
        inAppOnly: !shown,
        lines: const [],
      );
      _pushOverlay();
    } finally {
      if (ref.mounted) {
        state = state.copyWith(starting: false);
      }
    }
  }

  /// Stops capture, removes the overlay and notification and saves the session (AC-04.8).
  Future<void> stop() async {
    final session = _sessionId;
    _sessionId = null;
    await _release();
    if (session != null) {
      unawaited(
        _analytics.sessionEnd(
          mode: SessionMode.meeting.name,
          durationSec: (_clock() - _sessionStartMs) ~/ 1000,
        ),
      );
      final writes = _writes;
      await writes
          .then((_) async => _sessions.finish(await session))
          .catchError((Object _) {});
    }
    if (ref.mounted) {
      state = state.copyWith(running: false, overlayShown: false);
    }
  }

  /// Shows or hides the overlay while running.
  Future<void> setOverlay(bool on) async {
    final background = _background;
    if (!state.running || background == null) {
      return;
    }
    if (on) {
      final shown = await background.showOverlay();
      state = state.copyWith(overlayShown: shown, inAppOnly: !shown);
      _overlaySent = const [];
      _pushOverlay();
    } else {
      await background.hideOverlay();
      state = state.copyWith(overlayShown: false);
    }
  }

  /// Saves [line] to the phrasebook; returns whether it was new (AC-04.5).
  Future<bool> save(MeetingLine line) async {
    final translation = line.translation;
    if (translation == null) {
      return false;
    }
    final result = await ref
        .read(phraseRepositoryProvider)
        .save(
          sourceLang: line.from,
          sourceText: line.original,
          targetLang: line.to,
          targetText: translation,
        );
    final saved = result.outcome == SaveOutcome.saved;
    if (saved) {
      unawaited(_analytics.phraseSaved(source: 'meeting'));
    }
    if (ref.mounted) {
      state = state.copyWith(savedCount: state.savedCount + 1);
    }
    return saved;
  }

  /// The engine Meeting uses: Live while it works, else the text engines.
  EngineKind? _engineOf(EngineSelection selection) =>
      selection.engine == EngineKind.live && !_liveOff
      ? EngineKind.live
      : selection.conversationEngine;

  /// Uses the text engines from now on, e.g. after declining sign-in for Live (AC-13.6).
  void skipLive() {
    _liveOff = true;
    final selection = _lastSelection;
    if (selection != null) {
      _onSelection(selection);
    }
  }

  /// Captions the meeting through on-device speech recognition and text translation.
  void _listenToSegments(
    AudioPipeline pipeline,
    SpeechRecognizerEngine recognizer,
  ) {
    final partialAsr = PartialTranscriber(
      recognizer,
      onText: (text) => state = state.copyWith(draft: () => text),
      isIdle: () => ref.mounted && state.running && _pendingSegments == 0,
    );
    if (recognizer.supportsPartials) {
      _subscriptions.add(
        pipeline.partials.listen(
          (snapshot) => unawaited(partialAsr.add(snapshot, state.source)),
        ),
      );
    }
    _subscriptions.add(
      pipeline.segments.listen((segment) {
        partialAsr.finish();
        _pendingSegments++;
        final voice = _speakerOf(segment);
        final cloud = _CloudJob(_hearOnCloud(segment));
        _queue = _queue.then((_) async {
          try {
            await _onSegment(recognizer, segment, voice: voice, cloud: cloud);
          } finally {
            _pendingSegments--;
          }
        });
      }),
    );
  }

  /// Streams the meeting audio to Live Translate; false, with the reason in the state, when Live is refused or fails (F-05).
  Future<bool> _startLive(AudioPipeline pipeline) async {
    final captioner = LiveCaptioner(
      access: ref.read(liveAccessProvider),
      openSession: ref.read(liveSessionOpenerProvider),
      model: ref.read(engineRemoteConfigProvider).modelLiveTranslate,
      target: state.target,
      mode: SessionMode.meeting,
    );
    if (!await captioner.start()) {
      final denial = captioner.denial;
      await captioner.stop();
      if (ref.mounted) {
        state = state.copyWith(
          liveDenial: denial,
          liveStops: state.liveStops + 1,
        );
        skipLive();
      }
      return false;
    }
    _live = captioner;
    _subscriptions
      ..add(pipeline.liveChunks.listen(captioner.send))
      ..add(captioner.events.listen(_onLiveEvent));
    return true;
  }

  /// Shows a Live line as it grows; a finished turn is saved.
  void _onLiveEvent(LiveCaptionEvent event) {
    if (!ref.mounted || !state.running && _live == null) {
      return;
    }
    switch (event) {
      case LiveCaptionUpdate(
        :final turn,
        :final original,
        :final translation,
        :final done,
      ):
        final now = _clock();
        var entry = _liveLines[turn];
        if (entry == null) {
          _ensureSession();
          final line = MeetingLine(
            id: _nextId++,
            from: state.source,
            to: state.target,
            original: original,
            atMs: (now - _sessionStartMs).clamp(0, 1 << 31),
            engine: EngineKind.live,
          );
          entry = (line.id, now);
          _liveLines[turn] = entry;
          state = state.copyWith(lines: [...state.lines, line]);
        }
        final (id, startMs) = entry;
        _update(
          id,
          (l) => l.copyWith(
            original: original,
            translation: translation,
            engine: EngineKind.live,
            status: done
                ? MeetingLineStatus.translated
                : MeetingLineStatus.translating,
          ),
        );
        _pushOverlay();
        if (done) {
          _liveLines.remove(turn);
          _record(id, startMs, now);
        }
      case LiveCaptionAudio():
        break;
      case LiveCaptionStopped(:final denial):
        unawaited(_fallBackFromLive(denial));
    }
  }

  /// Leaves Live for the text engines and keeps captioning (AC-14.2).
  Future<void> _fallBackFromLive(LiveDenial? denial) async {
    final live = _live;
    _live = null;
    _liveLines.clear();
    await live?.stop();
    if (!ref.mounted) {
      return;
    }
    state = state.copyWith(liveDenial: denial, liveStops: state.liveStops + 1);
    skipLive();
    final pipeline = _pipeline;
    final recognizer = _recognizer;
    if (state.running && pipeline != null && recognizer != null) {
      _listenToSegments(pipeline, recognizer);
    }
  }

  /// Stops capture, the overlay and the service.
  Future<void> _release() async {
    final live = _live;
    _live = null;
    _liveLines.clear();
    await live?.stop();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    if (ref.mounted && state.draft != null) {
      state = state.copyWith(draft: () => null);
    }
    final pipeline = _pipeline;
    _pipeline = null;
    await pipeline?.dispose();
    final background = _background;
    _background = null;
    if (background != null) {
      await background.hideOverlay();
      await background.stopService();
    }
    _overlaySent = const [];
  }

  /// Stops on Stop from the notification or overlay; saves lines long-pressed in the overlay.
  void _onBackgroundEvent(BackgroundEvent event) {
    switch (event) {
      case BackgroundStopPressed():
        unawaited(stop());
      case OverlayLineLongPressed(:final index, :final text):
        final sent = _overlaySent;
        final line = index != null && index >= 0 && index < sent.length
            ? sent[index]
            : sent.where((l) => l.shown == text).lastOrNull;
        if (line != null) {
          unawaited(save(line));
        }
    }
  }

  /// Tracks the engine and clears a no-engine block once one is back.
  void _onSelection(EngineSelection selection) {
    _lastSelection = selection;
    final engine = _engineOf(selection);
    state = state.copyWith(
      engine: () => engine,
      blocked: selection.blocked,
      block: () => engine != null && state.block == MeetingBlock.noEngine
          ? null
          : state.block,
    );
    _pushOverlay(force: true);
  }

  /// Returns the tracker's index for the voice of [segment] and its speaker number; both null without a speaker model, the speaker also for very short speech.
  Future<_Voice> _speakerOf(AudioSegment segment) async {
    final embedder = _embedder;
    if (embedder == null) {
      return (index: null, speaker: null);
    }
    final embedding = await embedder
        .embed(segment)
        .catchError((Object _) => null);
    if (embedding == null || !ref.mounted) {
      return (index: null, speaker: null);
    }
    final index = _speakers.labels.length;
    final speaker = _speakers.assign(embedding, durationMs: segment.durationMs);
    return (index: index, speaker: speaker);
  }

  /// Sends [segment] to Gemini as soon as it is cut, so a slow answer does not hold up the sentences after it.
  Future<CloudHearing> _hearOnCloud(AudioSegment segment) => hearOnCloud(
    ref,
    engine: state.engine,
    segment: segment,
    from: [state.source],
    to: state.target,
    context: [for (final l in state.lines) l.original].reversed
        .take(contextLines)
        .toList()
        .reversed
        .toList(),
  );

  /// Returns Remote Config `speaker_tuning`, or nothing when Remote Config is not ready so the defaults apply.
  Map<String, dynamic> _speakerTuning() {
    try {
      return ref.read(engineRemoteConfigProvider).speakerTuning;
    } catch (_) {
      return const {};
    }
  }

  /// Applies the tracker's latest speaker numbers to every line, since re-clustering can correct earlier ones, and marks turns where the speaker changes.
  void _applySpeakerLabels() {
    if (_lineOfVoice.isEmpty) {
      return;
    }
    final labels = _speakers.labels;
    final speakerOfLine = <int, int?>{
      for (final e in _lineOfVoice.entries)
        if (e.key < labels.length) e.value: labels[e.key],
    };
    MeetingLine? previous;
    var changed = false;
    final lines = <MeetingLine>[];
    for (final line in state.lines) {
      final speaker = speakerOfLine.containsKey(line.id)
          ? speakerOfLine[line.id]
          : line.speaker;
      final newTurn =
          previous != null && speaker != null && previous.speaker != null
          ? speaker != previous.speaker
          : line.newTurn;
      final next = speaker == line.speaker && newTurn == line.newTurn
          ? line
          : line.copyWith(speaker: () => speaker, newTurn: newTurn);
      changed = changed || !identical(next, line);
      lines.add(next);
      previous = next;
    }
    if (changed) {
      state = state.copyWith(lines: lines);
      _pushOverlay();
    }
  }

  /// Recognises one segment and adds its line, marking a new turn when the speaker changes or after a long pause.
  Future<void> _onSegment(
    SpeechRecognizerEngine recognizer,
    AudioSegment segment, {
    required Future<_Voice> voice,
    required _CloudJob cloud,
  }) async {
    if (!ref.mounted || !state.running) {
      return;
    }
    final last = _lastSegmentEndMs;
    _lastSegmentEndMs = segment.endMs;
    try {
      final quick =
          state.engine == EngineKind.standard &&
              ref.read(speechTranslatorProvider) != null &&
              recognizer is! CloudOnlyRecognizer
          ? _quickLine(
              recognizer,
              segment,
              voice,
              last,
              isLate: () => cloud.heard,
            )
          : Future<int?>.value();
      final (:handled, :heard) = await cloud.result;
      final quickId = await quick.catchError((Object _) => null);
      if (!ref.mounted) {
        return;
      }
      if (quickId != null) {
        await _settleQuickLine(quickId, segment, cloud.heard ? heard : null);
        return;
      }
      final cloudText = handled ? (heard?.original ?? '').trim() : '';
      final String text;
      if (cloudText.isNotEmpty) {
        text = cloudText;
      } else {
        await recognizer.ensureReady(state.source);
        final result = await recognizer.transcribe(
          segment,
          hintLang: state.source,
        );
        text = result.text.trim();
      }
      if (!ref.mounted) {
        return;
      }
      if (text.isEmpty || !state.running) {
        state = state.copyWith(draft: () => null);
        return;
      }
      final (:index, :speaker) = await voice;
      if (!ref.mounted) {
        return;
      }
      final endMs = _clock();
      final usedCloud = cloudText.isNotEmpty;
      final line = _addLine(
        text: text,
        segment: segment,
        speaker: speaker,
        voice: index,
        lastEndMs: last,
        heard: usedCloud ? heard : null,
      );
      if (usedCloud) {
        _record(line.id, endMs - segment.durationMs, endMs);
        return;
      }
      unawaited(
        _translate(line)
            .then((_) {
              if (ref.mounted) {
                _pushOverlay();
                _record(line.id, endMs - segment.durationMs, endMs);
              }
            })
            .catchError((Object _) {}),
      );
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(draft: () => null);
      }
    }
  }

  /// Adds a line for [text] of [segment], with Gemini's translation when [heard] carries one, and shows it.
  MeetingLine _addLine({
    required String text,
    required AudioSegment segment,
    required int? speaker,
    required int? lastEndMs,
    int? voice,
    SpeechTranslation? heard,
  }) {
    final endMs = _clock();
    _ensureSession();
    final previous = state.lines.lastOrNull;
    final line = MeetingLine(
      id: _nextId++,
      from: state.source,
      to: state.target,
      original: text,
      atMs: (endMs - segment.durationMs - _sessionStartMs).clamp(0, 1 << 31),
      speaker: speaker,
      newTurn:
          previous != null &&
          (speaker != null && previous.speaker != null
              ? speaker != previous.speaker
              : lastEndMs != null && segment.startMs - lastEndMs >= turnGapMs),
      translation: heard?.translation,
      engine: heard == null ? null : EngineKind.standard,
      status: heard == null
          ? MeetingLineStatus.translating
          : MeetingLineStatus.translated,
    );
    state = state.copyWith(lines: [...state.lines, line], draft: () => null);
    if (voice != null) {
      _lineOfVoice[voice] = line.id;
    }
    _applySpeakerLabels();
    _pushOverlay();
    return line;
  }

  /// Recognises [segment] on the phone and, unless Gemini already answered ([isLate]), shows the line at once with an offline translation when one is installed; returns its id.
  Future<int?> _quickLine(
    SpeechRecognizerEngine recognizer,
    AudioSegment segment,
    Future<_Voice> voice,
    int? lastEndMs, {
    required bool Function() isLate,
  }) async {
    await recognizer.ensureReady(state.source);
    final text = (await recognizer.transcribe(
      segment,
      hintLang: state.source,
    )).text.trim();
    if (text.isEmpty || isLate() || !ref.mounted || !state.running) {
      return null;
    }
    final (:index, :speaker) = await voice;
    if (isLate() || !ref.mounted) {
      return null;
    }
    final line = _addLine(
      text: text,
      segment: segment,
      speaker: speaker,
      voice: index,
      lastEndMs: lastEndMs,
    );
    final offline = ref.read(textTranslatorProvider(EngineKind.offline));
    final from = state.source;
    final to = state.target;
    if (await offline.isAvailable(from, to).catchError((Object _) => false) &&
        !isLate()) {
      final quick = await offline
          .translate(TranslateRequest(from: from, to: to, text: text))
          .catchError(
            (Object _) =>
                const Translation(text: '', engine: EngineKind.offline),
          );
      if (ref.mounted && !isLate() && quick.text.isNotEmpty) {
        _update(
          line.id,
          (l) => l.status == MeetingLineStatus.translated
              ? l
              : l.copyWith(
                  translation: quick.text,
                  engine: EngineKind.offline,
                  status: MeetingLineStatus.translated,
                ),
        );
        _pushOverlay();
      }
    }
    return line.id;
  }

  /// Replaces the quick line [id] with Gemini's [heard] version, or translates it the usual way when Gemini had nothing; then saves it.
  Future<void> _settleQuickLine(
    int id,
    AudioSegment segment,
    SpeechTranslation? heard,
  ) async {
    final endMs = _clock();
    if (heard != null) {
      _update(
        id,
        (l) => l.copyWith(
          original: heard.original,
          translation: heard.translation,
          engine: EngineKind.standard,
          fallback: false,
          status: MeetingLineStatus.translated,
        ),
      );
    } else {
      final line = state.lines.where((l) => l.id == id).firstOrNull;
      if (line != null && line.status != MeetingLineStatus.translated) {
        await _translate(line);
      }
    }
    if (!ref.mounted) {
      return;
    }
    _pushOverlay();
    _record(id, endMs - segment.durationMs, endMs);
  }

  /// Translates [line] on the current engine, falling back to Offline when Standard fails.
  Future<void> _translate(MeetingLine line) async {
    final engine = state.engine;
    if (engine == null) {
      _update(line.id, (l) => l.copyWith(status: MeetingLineStatus.paused));
      state = state.copyWith(block: () => MeetingBlock.noEngine);
      return;
    }
    final request = TranslateRequest(
      from: line.from,
      to: line.to,
      text: line.original,
      context: [
        for (final l in state.lines.where((l) => l.id != line.id)) l.original,
      ].reversed.take(contextLines).toList().reversed.toList(),
    );
    Translation? translation;
    var fallback = false;
    try {
      translation = await ref
          .read(textTranslatorProvider(engine))
          .translate(request);
      if (engine == EngineKind.standard) {
        ref.read(errorBurstProvider).recordSuccess();
      }
    } catch (error) {
      if (engine == EngineKind.standard) {
        await _onStandardFailure(error);
        translation = await _offlineFallback(request);
        fallback = translation != null;
      }
    }
    if (!ref.mounted) {
      return;
    }
    if (translation == null) {
      _update(line.id, (l) => l.copyWith(status: MeetingLineStatus.failed));
      return;
    }
    _update(
      line.id,
      (l) => l.copyWith(
        translation: translation!.text,
        engine: translation.engine,
        fallback: fallback,
        status: MeetingLineStatus.translated,
      ),
    );
  }

  /// Records a Standard failure; a region refusal blocks cloud engines for 24 h (AC-05.5).
  Future<void> _onStandardFailure(Object error) async {
    final now = DateTime.now();
    if (GeminiTextTranslator.isRegionBlocked(error)) {
      await ref.read(regionBlockProvider.notifier).block(now);
    } else {
      ref.read(errorBurstProvider).recordFailure(now);
    }
    if (ref.mounted) {
      ref.invalidate(engineSelectionProvider(_request(state)));
    }
  }

  /// Translates on Offline when its models are there, for one line.
  Future<Translation?> _offlineFallback(TranslateRequest request) async {
    final offline = ref.read(textTranslatorProvider(EngineKind.offline));
    try {
      if (!await offline.isAvailable(request.from, request.to)) {
        return null;
      }
      return await offline.translate(request);
    } catch (_) {
      return null;
    }
  }

  /// Sends the latest lines and the engine to the overlay when it shows something new.
  void _pushOverlay({bool force = false}) {
    final background = _background;
    if (background == null || !state.overlayShown) {
      return;
    }
    final lines = state.lines.length <= overlayLines
        ? state.lines
        : state.lines.sublist(state.lines.length - overlayLines);
    if (!force && _sameLines(lines, _overlaySent)) {
      return;
    }
    _overlaySent = lines;
    final engine = state.engine;
    unawaited(
      background
          .updateOverlay(
            [
              for (final line in lines)
                OverlayLine(
                  original: line.original,
                  translation: line.shown,
                  speaker: line.speaker,
                  speakerLabel: line.speaker == null
                      ? ''
                      : _l10n().meetingSpeaker(line.speaker!),
                ),
            ],
            engine: engine?.name ?? '',
            engineLabel: engine == null ? '' : _engineLabel(engine),
          )
          .catchError((Object _) {}),
    );
  }

  /// Whether two line lists show the same text.
  static bool _sameLines(List<MeetingLine> a, List<MeetingLine> b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  /// Returns the engine name in the app language, for the overlay header.
  String _engineLabel(EngineKind engine) {
    final l10n = _l10n();
    return switch (engine) {
      EngineKind.offline => l10n.engineOffline,
      EngineKind.standard => l10n.engineStandard,
      EngineKind.live => l10n.engineLive,
    };
  }

  /// Returns the strings in the app language, for text drawn outside the widget tree.
  AppLocalizations _l10n() {
    final code =
        ref.read(userSettingsProvider).appLocale ??
        PlatformDispatcher.instance.locale.languageCode;
    final supported = AppLocalizations.supportedLocales.any(
      (l) => l.languageCode == code,
    );
    return lookupAppLocalizations(Locale(supported ? code : 'en'));
  }

  /// Starts the saved session on the first line (F-07).
  void _ensureSession() {
    if (_sessionId != null) {
      return;
    }
    _sessionStartMs = _clock();
    final pair = LanguagePair(state.source, state.target);
    _sessionId = _sessions.start(
      mode: SessionMode.meeting,
      engine: state.engine,
      pair: pair,
    );
    unawaited(
      _analytics.sessionStart(
        mode: SessionMode.meeting.name,
        engine: state.engine?.name ?? 'none',
        pair: '${pair.a}-${pair.b}',
      ),
    );
  }

  /// Queues the line with [id] for saving, translated or not.
  void _record(int id, int startMs, int endMs) {
    final line = state.lines.where((l) => l.id == id).firstOrNull;
    final session = _sessionId;
    if (line == null || session == null) {
      return;
    }
    final utterance = NewUtterance(
      speaker: null,
      sourceLang: line.from,
      sourceText: line.original,
      targetLang: line.to,
      targetText: line.translation ?? '',
      startMs: (startMs - _sessionStartMs).clamp(0, 1 << 31),
      endMs: (endMs - _sessionStartMs).clamp(0, 1 << 31),
      engine: UtteranceEngine.of(line.engine, fallback: line.fallback),
      latencyMs: line.status == MeetingLineStatus.translated
          ? _clock() - endMs
          : null,
    );
    _writes = _writes.then((_) async {
      try {
        await _sessions.addUtterance(await session, utterance);
      } catch (_) {
        return;
      }
    });
  }

  /// Replaces the line with [id] by [change] applied.
  void _update(int id, MeetingLine Function(MeetingLine) change) {
    state = state.copyWith(
      lines: [for (final l in state.lines) l.id == id ? change(l) : l],
    );
  }

  /// Releases capture and the service when the provider goes away.
  void _dispose() {
    _selection?.close();
    unawaited(_release());
  }
}

/// The tracker's index for one voice and the speaker number it got.
typedef _Voice = ({int? index, int? speaker});

/// A Gemini request started when a segment was cut, with whether it has already answered with words.
class _CloudJob {
  _CloudJob(Future<CloudHearing> request) {
    result = request.then((value) {
      heard =
          value.handled && (value.heard?.original.trim().isNotEmpty ?? false);
      return value;
    });
  }

  late final Future<CloudHearing> result;
  bool heard = false;
}

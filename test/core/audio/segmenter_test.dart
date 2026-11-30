import 'package:flutter_test/flutter_test.dart';
import 'package:lingo_mate/core/audio/audio_frame.dart';
import 'package:lingo_mate/core/audio/segmenter.dart';

import 'audio_test_utils.dart';

void main() {
  late Segmenter segmenter;
  late List<AudioSegment> out;
  late int clock;

  setUp(() {
    segmenter = Segmenter();
    out = [];
    clock = 0;
  });

  /// Runs a speech pattern through the segmenter, continuing the stream time.
  void run(List<(int, bool)> pattern) => clock = feedPattern(
    pattern,
    (f, p) => out.addAll(segmenter.add(f, p)),
    startMs: clock,
  );

  test('emits a segment after 500 ms of silence, with 200 ms pre-roll', () {
    run([(300, false), (1000, true), (480, false)]);
    expect(out, isEmpty);

    run([(20, false)]);

    expect(out, hasLength(1));
    expect(out.single.startMs, 100);
    expect(out.single.endMs, 1300);
    expect(out.single.samples.length, 1200 * AudioFormat.samplesPerMs);
  });

  test('keeps pauses shorter than 500 ms inside one segment', () {
    run([(500, true), (400, false), (500, true), (600, false)]);

    expect(out, hasLength(1));
    expect(out.single.startMs, 0);
    expect(out.single.endMs, 1400);
  });

  test('meeting rules keep a word fading out and add a short tail', () {
    segmenter = Segmenter(const SegmenterConfig.meeting());
    var t = 0;
    void feed(int ms, double p) {
      for (var i = 0; i < ms ~/ AudioFormat.frameMs; i++) {
        out.addAll(segmenter.add(frameAt(t), p));
        t += AudioFormat.frameMs;
      }
    }

    feed(600, 0.9);
    feed(300, 0.35);
    feed(700, 0.1);

    expect(out, hasLength(1));
    expect(out.single.startMs, 0);
    expect(out.single.endMs, 1100);
  });

  test('meeting rules keep speech from 250 ms', () {
    segmenter = Segmenter(const SegmenterConfig.meeting());

    run([(300, true), (600, false)]);

    expect(out, hasLength(1));
  });

  test('drops speech shorter than 400 ms', () {
    run([(300, true), (600, false)]);

    expect(out, isEmpty);
  });

  test('cuts a long monologue at the latest pause of at least 250 ms', () {
    run([(4000, true), (300, false), (3000, true), (260, false)]);
    run([(1000, true)]);

    expect(out, hasLength(1));
    expect(out.single.startMs, 0);
    expect(out.single.endMs, 7300);

    run([(600, false)]);

    expect(out, hasLength(2));
    expect(out[1].startMs, 7420);
    expect(out[1].endMs, 8560);
  });

  test('hard-cuts at 8 s when no pause is long enough', () {
    run([(4000, true), (200, false), (5000, true)]);

    expect(out, hasLength(1));
    expect(out.single.durationMs, 8000);
  });

  test('flush emits the segment in progress', () {
    run([(800, true)]);

    final flushed = segmenter.flush();

    expect(flushed, hasLength(1));
    expect(flushed.single.durationMs, 800);
  });

  test('snapshot returns the speech so far without ending the utterance', () {
    run([(300, false), (900, true)]);

    final snapshot = segmenter.snapshot();

    expect(segmenter.isActive, isTrue);
    expect(snapshot?.startMs, 100);
    expect(snapshot?.endMs, 1200);
    run([(600, false)]);
    expect(out.single.endMs, 1200);
  });

  test('snapshot is null without enough speech', () {
    run([(200, true)]);

    expect(segmenter.snapshot(), isNull);
  });

  test('reports the share of speech frames', () {
    run([(500, true), (400, false), (500, true), (600, false)]);

    expect(out.single.speechRatio, closeTo(1000 / 1400, 0.001));
  });
}

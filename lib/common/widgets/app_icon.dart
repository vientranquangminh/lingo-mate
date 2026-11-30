import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../resources/app_params.dart';

/// The in-app icon set in `assets/icons`: a line layer and, for closed shapes, a soft fill layer, both tinted in code.
enum AppIcons {
  add('add'),
  autoTurn('auto_turn'),
  back('back'),
  bookmark('bookmark'),
  bookmarkFilled('bookmark_filled'),
  check('check'),
  chevronDown('chevron_down'),
  chevronRight('chevron_right'),
  close('close'),
  copy('copy'),
  delete('delete'),
  deleteAccount('delete_account'),
  download('download'),
  edit('edit'),
  email('email'),
  engineLive('engine_live'),
  engineOffline('engine_offline'),
  engineStandard('engine_standard'),
  engineUnavailable('engine_unavailable'),
  error('error'),
  expand('expand'),
  external('external'),
  filter('filter'),
  glossary('glossary'),
  help('help'),
  info('info'),
  language('language'),
  lock('lock'),
  logout('logout'),
  mic('mic'),
  micOff('mic_off'),
  modeConversation('mode_conversation'),
  modeListen('mode_listen'),
  modeMedia('mode_media'),
  modeMeeting('mode_meeting'),
  modeShow('mode_show'),
  more('more'),
  navHistory('nav_history'),
  navMe('nav_me'),
  navPhrases('nav_phrases'),
  navTranslate('nav_translate'),
  pause('pause'),
  payment('payment'),
  play('play'),
  privacy('privacy'),
  pro('pro'),
  receipt('receipt'),
  regionBlocked('region_blocked'),
  replay('replay'),
  reviewCards('review_cards'),
  rotate('rotate'),
  search('search'),
  settings('settings'),
  share('share'),
  sitAirport('sit_airport'),
  sitHealth('sit_health'),
  sitHotel('sit_hotel'),
  sitMeeting('sit_meeting'),
  sitRestaurant('sit_restaurant'),
  sitShopping('sit_shopping'),
  sitSmalltalk('sit_smalltalk'),
  sitTaxi('sit_taxi'),
  speaker('speaker'),
  speakerOff('speaker_off'),
  star('star'),
  starFilled('star_filled'),
  stop('stop'),
  streak('streak'),
  suggestReply('suggest_reply'),
  summarize('summarize'),
  swap('swap'),
  sync('sync'),
  tag('tag'),
  textSize('text_size'),
  timer('timer'),
  usage('usage'),
  warning('warning'),
  waveform('waveform'),
  wifiOff('wifi_off');

  const AppIcons(this.fileName);

  final String fileName;

  /// Asset path of the line layer.
  String get asset => 'assets/icons/ic_$fileName.svg';

  /// Asset path of the soft fill layer, or null when the icon has none.
  String? get fillAsset => _filled.contains(fileName)
      ? 'assets/icons/ic_${fileName}_fill.svg'
      : null;
}

const _filled = {
  'bookmark',
  'copy',
  'delete',
  'delete_account',
  'edit',
  'email',
  'engine_live',
  'engine_offline',
  'engine_standard',
  'engine_unavailable',
  'error',
  'external',
  'filter',
  'glossary',
  'help',
  'info',
  'language',
  'lock',
  'logout',
  'mic',
  'mic_off',
  'mode_conversation',
  'mode_listen',
  'mode_media',
  'mode_meeting',
  'mode_show',
  'nav_history',
  'nav_me',
  'nav_phrases',
  'nav_translate',
  'pause',
  'payment',
  'play',
  'privacy',
  'pro',
  'receipt',
  'region_blocked',
  'review_cards',
  'search',
  'settings',
  'sit_airport',
  'sit_health',
  'sit_hotel',
  'sit_meeting',
  'sit_restaurant',
  'sit_shopping',
  'sit_smalltalk',
  'sit_taxi',
  'speaker',
  'speaker_off',
  'star',
  'stop',
  'streak',
  'suggest_reply',
  'summarize',
  'tag',
  'timer',
  'usage',
  'warning',
};

/// One icon from [AppIcons], tinted with [color] or the ambient icon colour; never mix in Material icons.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size = 24,
    this.color,
    this.fillColor,
    this.semanticLabel,
  });

  final AppIcons icon;
  final double size;
  final Color? color;
  final Color? fillColor;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final tint =
        color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    final line = SvgPicture.asset(
      icon.asset,
      width: size.r,
      height: size.r,
      colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
    );
    final fillAsset = icon.fillAsset;
    final picture = fillAsset == null
        ? line
        : Stack(
            children: [
              SvgPicture.asset(
                fillAsset,
                width: size.r,
                height: size.r,
                colorFilter: ColorFilter.mode(
                  fillColor ??
                      tint.withValues(alpha: AppParams.iconFillOpacity),
                  BlendMode.srcIn,
                ),
              ),
              line,
            ],
          );
    if (semanticLabel == null) {
      return ExcludeSemantics(child: picture);
    }
    return Semantics(label: semanticLabel, image: true, child: picture);
  }
}

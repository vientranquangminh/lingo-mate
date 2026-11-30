# assets/icons — Lingo Mate in-app icon set

Style B "cute duotone" (2026-11-30): grid 24×24 dp · stroke 2.2 dp · round caps & joins · `currentColor` (tint in code). Closed shapes have a second layer `ic_<name>_fill.svg` drawn under the lines at 24 % of the tint (`AppParams.iconFillOpacity`, or `AppIcon.fillColor`). Feature icons (modes, situations, mic, streak, Me) carry small eyes and a smile; utility icons do not. Mode cards and situation tiles put the icon on a badge tinted with `AppColors.accent(i)`.
Render with `flutter_svg`: `SvgPicture.asset('assets/icons/ic_mic.svg', width: 24, colorFilter: ColorFilter.mode(color, BlendMode.srcIn))`.
Wrap in one `AppIcon(AppIcons.mic)` widget; never mix in Material icons for things this set covers.

| File | Label | Group | Use |
|------|-------|-------|-----|
| `ic_nav_translate.svg` | Translate | nav | Bottom nav — Translate tab |
| `ic_nav_phrases.svg` | Phrases | nav | Bottom nav — Phrases tab |
| `ic_nav_history.svg` | History | nav | Bottom nav — History tab |
| `ic_nav_me.svg` | Me | nav | Bottom nav — Me tab, avatar fallback |
| `ic_mode_conversation.svg` | Conversation | mode | Conversation mode card/entry |
| `ic_mode_listen.svg` | Listen | mode | Listen mode |
| `ic_mode_meeting.svg` | Meeting | mode | Meeting mode |
| `ic_mode_media.svg` | Media | mode | Media capture mode (P3) |
| `ic_mode_show.svg` | Show mode | mode | Show mode |
| `ic_engine_offline.svg` | Offline | engine | Engine chip — on-device |
| `ic_engine_standard.svg` | Standard | engine | Engine chip — Standard (cloud text) |
| `ic_engine_live.svg` | Live | engine | Engine chip — Live (pulse the dot) |
| `ic_engine_unavailable.svg` | Unavailable | engine | Engine chip — unavailable |
| `ic_mic.svg` | Mic | audio | Mic button |
| `ic_mic_off.svg` | Mic off | audio | Mic muted / permission denied |
| `ic_waveform.svg` | Listening | audio | Listening indicator |
| `ic_stop.svg` | Stop | audio | Stop session |
| `ic_pause.svg` | Pause | audio | Pause |
| `ic_play.svg` | Play | audio | Resume / play |
| `ic_speaker.svg` | Speak | audio | Speak (TTS), TTS on |
| `ic_speaker_off.svg` | Voice off | audio | TTS off |
| `ic_replay.svg` | Replay | audio | Replay last translation |
| `ic_auto_turn.svg` | Auto-detect | audio | Conversation auto mode |
| `ic_swap.svg` | Swap languages | audio | Swap language pair |
| `ic_bookmark.svg` | Save | action | Save to phrasebook |
| `ic_bookmark_filled.svg` | Saved | action | Saved state |
| `ic_star.svg` | Favorite | action | Favorite |
| `ic_star_filled.svg` | Favorited | action | Favorite on |
| `ic_copy.svg` | Copy | action | Copy text |
| `ic_share.svg` | Share | action | Share transcript |
| `ic_delete.svg` | Delete | action | Delete |
| `ic_edit.svg` | Edit | action | Edit / rename |
| `ic_add.svg` | Add | action | Add phrase / term |
| `ic_search.svg` | Search | action | Search |
| `ic_filter.svg` | Filter | action | Filter lists |
| `ic_close.svg` | Close | action | Close / cancel |
| `ic_back.svg` | Back | action | Back |
| `ic_chevron_right.svg` | Open | action | Row chevron |
| `ic_chevron_down.svg` | Dropdown | action | Dropdown |
| `ic_more.svg` | More | action | Overflow menu |
| `ic_external.svg` | External link | action | Opens Google Play / browser |
| `ic_download.svg` | Download | action | Download pack |
| `ic_expand.svg` | Expand | action | Expand overlay / show large |
| `ic_rotate.svg` | Rotate | action | Rotate for partner |
| `ic_text_size.svg` | Text size | action | Caption size |
| `ic_language.svg` | Language | action | Language picker |
| `ic_suggest_reply.svg` | Suggest reply | action | Suggested replies (P2) |
| `ic_summarize.svg` | Summarize | action | Session summary (P2) |
| `ic_review_cards.svg` | Review | action | SRS review (P2) |
| `ic_glossary.svg` | Glossary | action | Glossary (P2) |
| `ic_tag.svg` | Tag | action | Tags |
| `ic_check.svg` | Ready | status | Ready / success |
| `ic_info.svg` | Info | status | Info banner |
| `ic_warning.svg` | Warning | status | Warning banner, payment issue |
| `ic_error.svg` | Error | status | Error banner |
| `ic_wifi_off.svg` | No internet | status | No internet |
| `ic_region_blocked.svg` | Region blocked | status | Cloud unavailable in region |
| `ic_lock.svg` | Lock | status | Privacy promise |
| `ic_privacy.svg` | Privacy | status | Privacy & data settings |
| `ic_sync.svg` | Sync | status | Sync status |
| `ic_timer.svg` | Timer | status | Live minutes, reset time |
| `ic_sit_airport.svg` | Airport | situation | Quick phrases — Airport |
| `ic_sit_hotel.svg` | Hotel | situation | Quick phrases — Hotel |
| `ic_sit_restaurant.svg` | Restaurant | situation | Quick phrases — Restaurant |
| `ic_sit_taxi.svg` | Taxi & directions | situation | Quick phrases — Taxi & directions |
| `ic_sit_shopping.svg` | Shopping | situation | Quick phrases — Shopping |
| `ic_sit_health.svg` | Health & emergency | situation | Quick phrases — Health & emergency |
| `ic_sit_smalltalk.svg` | Small talk | situation | Quick phrases — Small talk |
| `ic_sit_meeting.svg` | Meeting basics | situation | Quick phrases — Meeting basics |
| `ic_email.svg` | Email | account | Continue with email |
| `ic_pro.svg` | Pro | account | Plan badge |
| `ic_payment.svg` | Payment | account | Update payment |
| `ic_receipt.svg` | Receipt | account | Purchase history |
| `ic_usage.svg` | Usage | account | Usage sheet |
| `ic_streak.svg` | Streak | account | Review streak |
| `ic_settings.svg` | Settings | account | Translation & voice settings |
| `ic_help.svg` | Help | account | Help & feedback |
| `ic_logout.svg` | Sign out | account | Sign out |
| `ic_delete_account.svg` | Delete account | account | Delete account |

# assets/brand — Talkuni app icon

Concept **"Two buddies"** (owner choice 2026-12-02): two speech bubbles with small smiling faces talking to each other, a coral one (you) and a cream one (the other person), on an indigo → sky gradient. No letters, so the mark works in every language and survives any future rename. It matches the cute in-app icon set.

Colours: indigo `#6366F1` → sky `#0EA5E9` (background gradient) · coral `#FF8A8E` · paper `#FAF8F4` · ink `#14161F` · gap `#4C7BEF`. The dev and staging flavors use a slate gradient (`#64748B` → `#334155`) so test builds are easy to tell apart.

The PNGs in `png/` are rendered from the SVGs (Chromium, transparent background); after changing an SVG, render them again and run `fvm dart run flutter_launcher_icons -f flutter_launcher_icons-<flavor>.yaml` for `dev`, `staging` and `production`, then check that `MeetingTileService` in `AndroidManifest.xml` still uses `@drawable/ic_stat_lingomate` (the tool rewrites it).

## Files

| File | What | Use |
|------|------|-----|
| `ic_launcher_background.svg` / `png/icon_background_1024.png` | Indigo → sky gradient, 108×108 canvas | Adaptive icon background |
| `ic_launcher_foreground.svg` / `png/icon_foreground_1024.png` | Bubbles on transparent, art inside the 66 dp safe zone | Adaptive icon foreground |
| `ic_launcher_monochrome.svg` / `png/icon_monochrome_1024.png` | Single-colour (white) silhouette with cut-outs | Themed icons (Android 13+) |
| `ic_launcher_foreground_dev.svg` / `png/icon_foreground_dev_1024.png`, `ic_launcher_background_dev.svg` | Dev variant (gap colour + background graphite) | `dev` flavor |
| `app_icon_full.svg` | Background + foreground composited (108 canvas) | Previews |
| `play_store_icon.svg` / `png/play_store_icon_512.png` | Full-bleed square, art enlarged | Play Console store icon (512×512, 32-bit PNG, ≤ 1 MB; no rounded corners or shadow — Play adds them) |
| `png/app_icon_1024.png`, `png/app_icon_dev_1024.png` | Full-bleed composite | `image_path` for flutter_launcher_icons |
| `ic_stat_lingomate.svg` / `png/ic_stat_lingomate_<density>_<px>.png` | White silhouette on transparent, 24 dp | Notification small icon (foreground service, reminders) |

Adaptive icon rules followed: all layers 108×108 dp; important art inside the centred 66 dp circle; background fully opaque; monochrome layer provided.

## Flutter setup (T-1.1)

`pubspec.yaml` (dev dependency `flutter_launcher_icons`) — one config per flavor, e.g. `flutter_launcher_icons-prod.yaml`:

```yaml
flutter_launcher_icons:
  android: true
  ios: false
  min_sdk_android: 26
  image_path: "assets/brand/png/app_icon_1024.png"
  adaptive_icon_background: "#0F766E"
  adaptive_icon_foreground: "assets/brand/png/icon_foreground_1024.png"
  adaptive_icon_monochrome: "assets/brand/png/icon_monochrome_1024.png"
```

`flutter_launcher_icons-dev.yaml`: same keys with `app_icon_dev_1024.png`, background `#475569`, foreground `icon_foreground_dev_1024.png`. Run `dart run flutter_launcher_icons -f flutter_launcher_icons-<flavor>.yaml` (check key names against the plugin version you install).

Notification icon: copy `png/ic_stat_lingomate_<density>_<px>.png` to `android/app/src/main/res/drawable-<density>/ic_stat_lingomate.png` (or import `ic_stat_lingomate.svg` with Android Studio → Vector Asset), then reference `@drawable/ic_stat_lingomate` from the foreground-service notification. Never use the colour launcher icon as a notification icon.

Splash (Android 12+ system splash): background `#0F766E`, icon = adaptive foreground.

FishTactix Brand + Android Icon Pack

Contents:
- logo/: full logo, wordmark, symbol mark, 1024 app icons
- favicon/: favicon PNG sizes + favicon.ico + apple touch icon
- android/mipmap-*/: Android launcher icons (ic_launcher, ic_launcher_round)
- android/adaptive/: source layers for adaptive icons (foreground, background, monochrome)
- play_store/: Play Store icons

Notes:
- Small-size icons use a simplified emblem without the long FishTactix wordmark for better readability.
- Files were generated from the current FishTactix logo concept.
- Adaptive icon XML was not generated; only image assets are included. These images can be referenced from Android Studio or flutter_launcher_icons.
- 'faicon' was interpreted as favicon/app icon set.

Changes 28.11.2026 (technical fixes, artwork unchanged):
- android/adaptive/ic_launcher_foreground.png, ic_launcher_monochrome.png:
  emblem centred and scaled into the 66/108 dp safe zone (it was off-centre
  and taller than the zone, so round launcher masks cropped it).
- play_store/icon_512.png, icon_1024.png: transparent rounded corners filled with
  the adaptive background, making them full-bleed opaque squares as Google Play
  requires (Play applies its own rounded mask). The artwork itself is unchanged.
- android/flutter_launcher_icons_example.yaml: real paths, inset 0.

Open issues for the designer:
- logo/*.png (horizontal, wordmark, symbol mark) contain leftovers of the white
  background (semi-transparent haze, grey fill inside the hook loop). Invisible
  on white, visible on dark backgrounds. Needs a clean export, ideally SVG.
- The wordmark is dark navy: a light version for dark backgrounds is needed
  (the app's main theme is dark).
- The hook is clipped at the right edge in the emblem artwork itself.

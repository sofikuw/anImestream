# divergent icon

The branch's icon PNGs, named after the assets they replace in
`lib/assets/icons/`. `branches/apply-identity.sh divergent` copies each one over
its same-named counterpart before the build:

```
branches/divergent/icon/logo.png             -> lib/assets/icons/logo.png             (legacy/iOS app icon)
branches/divergent/icon/logo_foreground.png  -> lib/assets/icons/logo_foreground.png  (adaptive foreground)
branches/divergent/icon/logo_background.png  -> lib/assets/icons/logo_background.png  (adaptive background)
branches/divergent/icon/logo_monochrome.png  -> lib/assets/icons/logo_monochrome.png  (Themed/Monochrome)
branches/divergent/icon/logo_foreground_splash.png -> …splash image
```

A file with no counterpart in `lib/assets/icons/` is reported and skipped, not
guessed at.

The PNGs are committed. They are rendered from the two source artworks (mint
and white). `scripts/gen_brand_assets.py` owns the splash canvas and the Fastlane
store graphics; `flutter_launcher_icons` owns the launcher mipmaps:

- `logo.png` — full-bleed mint square for iOS and legacy Android.
- `logo_foreground.png` / `logo_monochrome.png` — black mark on transparency for
  the adaptive icon.
- `logo_background.png` — solid mint.
- `logo_foreground_splash.png` — the mint disc on the padded 1152px canvas the
  splash uses; a 512px full-bleed disc is accepted and padded by the generator.

The in-app picker swaps between two icons. Android toggles the
`MainActivityMint` / `MainActivityLight` launcher aliases; iOS uses
`setAlternateIconName` with the `AppIconLight` asset set. The artwork for both
lives in `lib/assets/icons/app_icon_mint.png` and `app_icon_light.png`; those two
files are not in the copy list above because the picker needs them in the app
bundle on both branches.

After replacing an icon, regenerate the sizes Xcode needs:

```bash
python3 scripts/gen_brand_assets.py    # splash + store graphics
dart run flutter_launcher_icons        # iOS AppIcon + Android mipmaps
dart run flutter_native_splash:create  # optional; the build does this too
```

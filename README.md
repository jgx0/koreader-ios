# KOReader iOS 15+ TrollStore / Dopamine Build Kit (with SimpleUI)

Builds an arm64 iOS 15.0+ `.ipa` of [hezi/koreader-ios](https://github.com/hezi/koreader-ios) tailored for **iPad mini 4 (A8, iOS 15.6.1)** with **TrollStore / Dopamine** and [SimpleUI v3.1.1](https://github.com/doctorhetfield-cmd/simpleui.koplugin) pre-installed.

## What this kit fixes & configures

- **iPad mini 4 / iOS 15.6.1 compatibility**: Targets `arm64` with `MinimumOSVersion` / `IPHONEOS_DEPLOYMENT_TARGET = 15.0` (compatible with both iOS 15.6.1 and modern Xcode 16/26/27 SDKs).
- **Clean-clone & Release build fixes**: Generates `platform/ios/Info.plist` with a valid dotted-numeric `CFBundleShortVersionString`, disables `DEAD_CODE_STRIPPING` (and passes `-Wl,-export_dynamic`) so `ko_ios_get_safe_area_pixels` and LuaJIT FFI symbols are not stripped in Release builds, and generalizes host LuaJIT discovery in `precompile-lua.sh` for faster cold launch on the A8 chip.
- **iOS touch-freeze & device fixes**: Optionally merges `hezi/koreader-ios` PR #12 (edge-swipe touch freeze fix and dedicated iOS device profile).
- **TrollStore / Dopamine signing & packaging**: Ad-hoc signs every embedded `.dylib` and `.so` recursively under `app/` (including `app/common/*.so` and plugin modules), applies `entitlements/KOReader-trollstore.entitlements` (`get-task-allow` enabled while preserving the standard app container so Files app / iCloud Drive document picker works), and zips `Payload/KOReader.app` into a TrollStore-installable `.ipa`.
- **SimpleUI pre-installed**: Bundles `simpleui.koplugin` (v3.1.1) directly at `KOReader.app/app/plugins/simpleui.koplugin/` so it auto-enables on first launch.

## Option 1: Build in the cloud with GitHub Actions (No Mac required)

1. Create a new GitHub repository (public or private) and push the contents of this folder to it.
2. Open the **Actions** tab → select **Build KOReader iOS 15 TrollStore IPA (with SimpleUI)** → click **Run workflow**.
3. Wait for the `macos-15` job to finish (~35–45 minutes for a full native build of MuPDF, CREngine, SDL3, LuaJIT, etc.).
4. Download the `KOReader-iOS15-TrollStore-SimpleUI-IPA` artifact and unzip it to get `KOReader-iOS15-TrollStore-SimpleUI-3.1.1.ipa`.

## Option 2: Build locally on macOS

Requires macOS with full **Xcode** installed and [Homebrew](https://brew.sh):

```bash
brew install autoconf automake bash binutils cmake coreutils findutils \
  gettext gnu-getopt libtool make meson nasm ninja pkgconf sdl3 \
  util-linux xcodegen ldid

chmod +x scripts/build-trollstore-ipa.sh
./scripts/build-trollstore-ipa.sh
```

The resulting `.ipa` will be written to `dist/KOReader-iOS15-TrollStore-SimpleUI-3.1.1.ipa`.

## Installing on iPad mini 4 (iOS 15.6.1)

1. AirDrop or transfer `KOReader-iOS15-TrollStore-SimpleUI-3.1.1.ipa` to your iPad mini 4.
2. Open the `.ipa` in **TrollStore** and tap **Install** (permanently signed via CoreTrust; no 7-day expiry, works in both jailed TrollStore mode and Dopamine jailbroken mode).
3. Launch **KOReader**. SimpleUI will auto-enable and open its first-launch **Welcome Screen** so you can pick a starter layout and Home Folder (you can also link iCloud Drive or local Files folders via the built-in iOS folder picker).

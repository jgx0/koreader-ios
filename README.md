# KOReader iOS 15+ TrollStore / Dopamine Build Kit (with SimpleUI)

Builds an arm64 iOS 15.0+ `.ipa` of [hezi/koreader-ios](https://github.com/hezi/koreader-ios) tailored for **iPad mini 4 (A8, iOS 15.6.1)** with **TrollStore / Dopamine** and [SimpleUI v3.1.1](https://github.com/doctorhetfield-cmd/simpleui.koplugin) pre-installed.

## Included Improvements

- **Writable SimpleUI seeding**: Bundles `simpleui.koplugin` (v3.1.1) and seeds it into writable `Documents/plugins/simpleui.koplugin` on first launch (alongside `Documents/fonts/` and `Documents/patches/`), so SimpleUI's in-app updater works and you can drop fonts/plugins directly from the iOS Files app (**On My iPad → KOReader**).
- **Native iOS brightness & battery**: Wires `UIScreen.mainScreen.brightness` and `UIDevice.currentDevice.batteryLevel` into KOReader's `PowerD` so brightness gestures, SimpleUI Quick Settings, and the top-bar battery percentage work natively.
- **iPad mini 4 Retina DPI & keyboard fix**: Reports the real 326 PPI display DPI on iPad mini 4 (`iPad5,1`/`iPad5,2`) via `KO_DPI` and merges [PR #4](https://github.com/hezi/koreader-ios/pull/4) (floating **Hide keyboard** button) plus [PR #12](https://github.com/hezi/koreader-ios/pull/12) (edge-swipe touch-freeze fix & dedicated iOS device profile).
- **TrollStore / Dopamine JIT entitlements**: Signs with `get-task-allow` + `dynamic-codesigning` and enables LuaJIT JIT mode while preserving the standard app container for Files app / iCloud Drive document picking.
- **Clean-clone, Release & CI caching**: Fixes `Info.plist` versioning, disables `DEAD_CODE_STRIPPING` (and passes `-Wl,-export_dynamic`) so `ko_ios_*` FFI symbols aren't stripped, precompiles LuaJIT bytecode, and caches `base/build/arm64-apple-ios14.0` in GitHub Actions so rebuilds take ~2–3 minutes instead of ~40 minutes.

## Build via GitHub Actions (No Mac required)

1. Open the **Actions** tab → **Build KOReader iOS 15 TrollStore IPA (with SimpleUI)** → **Run workflow**.
2. Download the `KOReader-iOS15-TrollStore-SimpleUI-IPA` artifact when complete and unzip `KOReader-iOS15-TrollStore-SimpleUI-3.1.1.ipa`.

## Build locally on macOS

```bash
brew install autoconf automake bash binutils cmake coreutils findutils \
  gettext gnu-getopt libtool make meson nasm ninja pkgconf sdl3 \
  util-linux xcodegen ldid

chmod +x scripts/build-trollstore-ipa.sh
./scripts/build-trollstore-ipa.sh
```

## Installing on iPad mini 4 (iOS 15.6.1)

1. Transfer `KOReader-iOS15-TrollStore-SimpleUI-3.1.1.ipa` to your iPad mini 4.
2. Open it in **TrollStore** and tap **Install**.
3. Launch **KOReader** — SimpleUI auto-enables and opens its first-launch Welcome Screen.

# KOReader iOS 15+ TrollStore / Dopamine Build Kit (with SimpleUI)

Builds an arm64 iOS 15.0+ `.ipa` of [hezi/koreader-ios](https://github.com/hezi/koreader-ios) tailored for **iPad mini 4 (A8, 2 GB RAM, iOS 15.6.1)** with **TrollStore / Dopamine** and [SimpleUI v3.1.1](https://github.com/doctorhetfield-cmd/simpleui.koplugin) pre-installed.

## Included Improvements

- **Writable SimpleUI seeding & `Documents/Books/` Home Folder**: Seeds `simpleui.koplugin` (v3.1.1) into writable `Documents/plugins/` on first launch (so SimpleUI's built-in updater works in-place), pre-creates `Documents/{Books,plugins,fonts,patches}` in **Files → On My iPad → KOReader**, and defaults KOReader's Home Folder to `Documents/Books/`.
- **Native iOS brightness & battery**: Wires `UIScreen.mainScreen.brightness` and `UIDevice.currentDevice.batteryLevel` into KOReader's `PowerD` so brightness gestures, SimpleUI Quick Settings, and the top-bar battery indicator work natively.
- **Hardware volume-button page turns**: Observes `AVAudioSession.outputVolume` with a hidden `MPVolumeView` (mixing cleanly with background music) to map physical volume up/down buttons to Page Up / Page Down.
- **Auto-Lock prevention while reading**: Keeps `UIApplication.idleTimerDisabled` active while reading in the foreground and automatically restores normal sleep when suspended or backgrounded.
- **"Share → Open in KOReader" auto-import**: Automatically moves books shared from Safari, Files, or AirDrop (`Documents/Inbox/`) into `Documents/Books/` and opens them on cold launch or warm resume.
- **Local Network permissions (`NSLocalNetworkUsageDescription`)**: Declares iOS 14+ Local Network & Bonjour keys in `Info.plist` so Calibre Wireless Device, LAN OPDS servers, and self-hosted KOReader sync servers work on iOS 15.6.1.
- **2 GB RAM Jetsam memory-warning protection**: Subscribes to `UIApplicationDidReceiveMemoryWarningNotification` and runs Lua garbage collection to prevent sudden crashes on large PDFs/CBZs.
- **iPad mini 4 Retina DPI, orientation lock & keyboard fix**: Reports 326 PPI (`KO_DPI`) on iPad mini 4 (`iPad5,1`/`iPad5,2`), exposes an iOS 15-compatible orientation lock helper (`ko_ios_set_orientation_lock`), and merges [PR #4](https://github.com/hezi/koreader-ios/pull/4) (floating **Hide keyboard** button) plus [PR #12](https://github.com/hezi/koreader-ios/pull/12) (edge-swipe touch-freeze fix & dedicated iOS device profile).
- **TrollStore / Dopamine JIT & CI caching**: Signs with `get-task-allow` + `dynamic-codesigning`, enables LuaJIT JIT + bytecode precompilation, fixes Release symbol stripping (`DEAD_CODE_STRIPPING=NO`), and caches `base/build/arm64-apple-ios14.0` in GitHub Actions so rebuilds take ~2–3 minutes.

## Build via GitHub Actions (No Mac required)

1. Push the contents of this archive to `github.com/jgx0/koreader-ios`.
2. Open the **Actions** tab → **Build KOReader iOS 15 TrollStore IPA (with SimpleUI)** → **Run workflow**.
3. Download the `KOReader-iOS15-TrollStore-SimpleUI-IPA` artifact and unzip `KOReader-iOS15-TrollStore-SimpleUI-3.1.1.ipa`.

## Installing on iPad mini 4 (iOS 15.6.1)

1. Transfer `KOReader-iOS15-TrollStore-SimpleUI-3.1.1.ipa` to your iPad mini 4.
2. Open it in **TrollStore** and tap **Install**.
3. Launch **KOReader** — SimpleUI auto-enables and opens its Welcome Screen with `Documents/Books/` ready as your Home Folder.

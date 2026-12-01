<div align="center">

<img src="[https://raw.githubusercontent.com/koreader/koreader.github.io/master/koreader-logo.png](https://raw.githubusercontent.com/koreader/koreader.github.io/master/koreader-logo.png)" width="96" alt="KOReader Logo" />

# KOReader for iOS 15+

**TrollStore & Dopamine `.ipa` Build Kit with SimpleUI Pre-Installed**

*Tuned for iPad mini 4 (A8 · 2 GB RAM · iOS 15.6.1) and all arm64 iOS 15+ devices*

<p>
  <a href="[https://github.com/jgx0/koreader-ios/actions/workflows/build-trollstore-ipa.yml](https://github.com/jgx0/koreader-ios/actions/workflows/build-trollstore-ipa.yml)">
    <img src="[https://img.shields.io/github/actions/workflow/status/jgx0/koreader-ios/build-trollstore-ipa.yml?style=for-the-badge&label=IPA%20Build&logo=apple](https://img.shields.io/github/actions/workflow/status/jgx0/koreader-ios/build-trollstore-ipa.yml?style=for-the-badge&label=IPA%20Build&logo=apple)" alt="Build Status" />
  </a>
  <img src="[https://img.shields.io/badge/iOS-15.0%2B-007AFF?style=for-the-badge&logo=apple&logoColor=white](https://img.shields.io/badge/iOS-15.0%2B-007AFF?style=for-the-badge&logo=apple&logoColor=white)" alt="iOS 15+" />
  <img src="[https://img.shields.io/badge/Arch-arm64-24292F?style=for-the-badge](https://img.shields.io/badge/Arch-arm64-24292F?style=for-the-badge)" alt="arm64" />
  <img src="[https://img.shields.io/badge/TrollStore-Dopamine-6E40C9?style=for-the-badge](https://img.shields.io/badge/TrollStore-Dopamine-6E40C9?style=for-the-badge)" alt="TrollStore / Dopamine" />
  <a href="[https://github.com/doctorhetfield-cmd/simpleui.koplugin](https://github.com/doctorhetfield-cmd/simpleui.koplugin)">
    <img src="[https://img.shields.io/badge/SimpleUI-v3.1.1-2EA043?style=for-the-badge](https://img.shields.io/badge/SimpleUI-v3.1.1-2EA043?style=for-the-badge)" alt="SimpleUI v3.1.1" />
  </a>
  <img src="[https://img.shields.io/badge/License-AGPL--3.0-blue?style=for-the-badge](https://img.shields.io/badge/License-AGPL--3.0-blue?style=for-the-badge)" alt="AGPL-3.0" />
</p>

</div>

An automated macOS & GitHub Actions build pipeline that packages [hezi/koreader-ios](https://github.com/hezi/koreader-ios) into a permanently installable **TrollStore / Dopamine `.ipa`** with [SimpleUI](https://github.com/doctorhetfield-cmd/simpleui.koplugin) pre-installed and native iPadOS hardware integrations wired in.

> [!TIP]
> **No Mac required.** Trigger the included `macos-15` GitHub Actions workflow from the **Actions** tab, download the compiled `.ipa` artifact, and install it permanently via **TrollStore**—no 7-day signing expiry.

## Highlights

| Area | What's Built In |
| :--- | :--- |
| **SimpleUI Ready Out of the Box** | Bundles `simpleui.koplugin` (v3.1.1) and seeds it into writable `Documents/plugins/` on first launch so SimpleUI's in-app **About → Check for Updates** works without rebuilding. |
| **Native Brightness & Battery** | Syncs KOReader gestures and SimpleUI Quick Settings with `UIScreen.mainScreen.brightness`, and feeds real `UIDevice` battery & charging state into the top status bar. |
| **Volume-Button Page Turns** | Uses `AVAudioSession` + a hidden `MPVolumeView` (mixing cleanly with background music) to map physical volume up/down buttons to Page Up / Page Down. |
| **Auto-Lock Prevention** | Keeps `idleTimerDisabled` active while reading in the foreground and restores normal sleep automatically when backgrounded. |
| **Share Sheet & Files App** | Pre-creates `Books/`, `plugins/`, `fonts/`, and `patches/` in **Files → On My iPad → KOReader**, defaults your Home Folder to `Books/`, and auto-imports **Share → Open in KOReader** books from `Inbox/`. |
| **iPad mini 4 Tuning** | Reports real **326 PPI** Retina DPI (`KO_DPI`), adds 2 GB RAM Jetsam memory-warning garbage collection, and includes an iOS 15 orientation lock helper. |
| **Local Network Support** | Declares `NSLocalNetworkUsageDescription` + Bonjour services in `Info.plist` so Calibre Wireless Device, LAN OPDS (Calibre-Web, Kavita, Komga), and self-hosted sync servers work on iOS 15.6.1. |
| **TrollStore JIT & Upstream Fixes** | Applies `get-task-allow` + `dynamic-codesigning` for LuaJIT JIT, precompiles Lua bytecode, merges [PR #12](https://github.com/hezi/koreader-ios/pull/12) (touch-freeze fix) & [PR #4](https://github.com/hezi/koreader-ios/pull/4) (**Hide keyboard** button), and caches `base/build/` for ~2–3 min rebuilds. |

## Quick Start (GitHub Actions)

1. Open the **[Actions](https://github.com/jgx0/koreader-ios/actions)** tab in this repository.
2. Select **Build KOReader iOS 15 TrollStore IPA (with SimpleUI)** → click **Run workflow**.
3. Wait for the `macos-15` runner to finish *(~35–45 min on the first uncached run; ~2–3 min on rebuilds)*.
4. Download the **`KOReader-iOS15-TrollStore-SimpleUI-IPA`** artifact and extract `KOReader-iOS15-TrollStore-SimpleUI-3.1.1.ipa`.

### Install on Your iPad

1. Transfer `KOReader-iOS15-TrollStore-SimpleUI-3.1.1.ipa` to your iPad (AirDrop, Files, or LocalSend).
2. Open it in **TrollStore** and tap **Install** *(permanent CoreTrust signature; works in both jailed TrollStore mode and Dopamine jailbroken mode)*.
3. Launch **KOReader** — SimpleUI auto-enables and opens its first-launch Welcome Screen with `Documents/Books/` ready as your Home Folder.

## Managing Books, Plugins & Fonts

Open the iOS **Files** app and navigate to **On My iPad → KOReader**:

| Folder | Purpose |
| :--- | :--- |
| `Books/` | Default library folder (also receives books shared via **Share → Open in KOReader**) |
| `plugins/` | Drop any pure-Lua `*.koplugin/` folder here and restart KOReader *(SimpleUI lives here)* |
| `fonts/` | Drop custom `.ttf` or `.otf` font files here |
| `patches/` | Drop KOReader Lua user patches here |

> [!NOTE]
> Pure-Lua community plugins (SimpleUI extensions, Readwise, BookFusion, LocalSend, sync plugins) work directly from `plugins/`. Plugins that bundle compiled Linux binaries/libraries (such as `SSH.koplugin`) or call `fork()` are not supported on iOS.

## Advanced & Local Builds

<details>
<summary><strong>GitHub Actions Workflow Inputs</strong></summary>

| Input | Default | Description |
| :--- | :--- | :--- |
| `simpleui_version` | `3.1.1` | Release tag from `doctorhetfield-cmd/simpleui.koplugin` |
| `apply_pr12_fixes` | `true` | Merge `hezi/koreader-ios` PR #12 (touch-freeze & iOS device fixes) |
| `apply_pr4_keyboard` | `true` | Merge `hezi/koreader-ios` PR #4 (floating Hide keyboard button) |
| `enable_jit` | `true` | Enable LuaJIT JIT under TrollStore / Dopamine (`dynamic-codesigning`) |
| `enable_precompile` | `true` | Precompile `.lua` files to LuaJIT bytecode for faster A8 cold launch |
| `build_configuration` | `Release` | Xcode build configuration (`Release` or `Debug`) |
| `bundle_id` | `rocks.koreader.ios` | `CFBundleIdentifier` for the packaged `.app` |

</details>

<details>
<summary><strong>Build Locally on macOS (Xcode + Homebrew)</strong></summary>

Requires macOS with full **Xcode** (including the iPhoneOS SDK) and [Homebrew](https://brew.sh):

```bash
brew install autoconf automake bash binutils cmake coreutils findutils \
  gettext gnu-getopt libtool make meson nasm ninja pkgconf sdl3 \
  util-linux xcodegen ldid

chmod +x scripts/build-trollstore-ipa.sh
./scripts/build-trollstore-ipa.sh
```

The output `.ipa` is saved to `dist/KOReader-iOS15-TrollStore-SimpleUI-3.1.1.ipa`.

</details>

<details>
<summary><strong>Repository Structure</strong></summary>

| Path | Role |
| :--- | :--- |
| `.github/workflows/build-trollstore-ipa.yml` | GitHub Actions `macos-15` IPA build & `base/build` cache workflow |
| `scripts/build-trollstore-ipa.sh` | End-to-end clone, patch, Xcode build, recursive Mach-O signing, and `.ipa` packager |
| `patches/ios_device_helpers.m` | Objective-C FFI helpers (brightness, battery, DPI, volume keys, idle timer, Inbox import, Jetsam GC, orientation lock) |
| `entitlements/KOReader-trollstore.entitlements` | TrollStore / Dopamine entitlements (`get-task-allow`, `dynamic-codesigning`) |

</details>

## Credits & License

- **[koreader/koreader](https://github.com/koreader/koreader)** — upstream e-book reader (`AGPL-3.0`)
- **[hezi/koreader-ios](https://github.com/hezi/koreader-ios)** & **[hezi/koreader-base-ios](https://github.com/hezi/koreader-base-ios)** — iOS / iPadOS port
- **[doctorhetfield-cmd/simpleui.koplugin](https://github.com/doctorhetfield-cmd/simpleui.koplugin)** — SimpleUI plugin for KOReader
- **[opa334/TrollStore](https://github.com/opa334/TrollStore)** — permanent CoreTrust IPA installer

Distributed under the **GNU AGPL v3** license, matching upstream KOReader.

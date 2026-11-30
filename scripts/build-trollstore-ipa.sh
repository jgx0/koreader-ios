#!/usr/bin/env bash
# Build KOReader for iOS 15+ (arm64, iPad mini 4 / iOS 15.6.1) as a
# TrollStore / Dopamine-ready .ipa with SimpleUI pre-installed.
#
# Must be run on macOS with full Xcode installed (or via GitHub Actions macos-15).
#
# Environment overrides:
#   KOREADER_IOS_REPO     (default: https://github.com/hezi/koreader-ios.git)
#   KOREADER_IOS_REF      (default: master)
#   SIMPLEUI_VERSION      (default: 3.1.1)
#   APPLY_PR12_FIXES      (default: 1 — edge-swipe freeze & iOS device profile)
#   APPLY_PR4_KEYBOARD    (default: 1 — floating 'Hide keyboard' button)
#   ENABLE_JIT            (default: 1 — allow LuaJIT JIT under TrollStore/Dopamine)
#   ENABLE_PRECOMPILE     (default: 1 — host LuaJIT bytecode precompilation)
#   BUILD_CONFIGURATION   (default: Release)
#   BUNDLE_ID             (default: rocks.koreader.ios)
#   IOS_MIN_VERSION       (default: 15.0)
#   OUT_DIR               (default: ./dist)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

KOREADER_IOS_REPO="${KOREADER_IOS_REPO:-https://github.com/hezi/koreader-ios.git}"
KOREADER_IOS_REF="${KOREADER_IOS_REF:-master}"
SIMPLEUI_VERSION="${SIMPLEUI_VERSION:-3.1.1}"
APPLY_PR12_FIXES="${APPLY_PR12_FIXES:-1}"
APPLY_PR4_KEYBOARD="${APPLY_PR4_KEYBOARD:-1}"
ENABLE_JIT="${ENABLE_JIT:-1}"
ENABLE_PRECOMPILE="${ENABLE_PRECOMPILE:-1}"
BUILD_CONFIGURATION="${BUILD_CONFIGURATION:-Release}"
BUNDLE_ID="${BUNDLE_ID:-rocks.koreader.ios}"
IOS_MIN_VERSION="${IOS_MIN_VERSION:-15.0}"
OUT_DIR="${OUT_DIR:-${KIT_ROOT}/dist}"
WORK_DIR="${WORK_DIR:-${KIT_ROOT}/work}"
ENTITLEMENTS_PLIST="${KIT_ROOT}/entitlements/KOReader-trollstore.entitlements"
HELPERS_SRC="${KIT_ROOT}/patches/ios_device_helpers.m"

export IOS_MIN_VERSION BUNDLE_ID ENABLE_JIT

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "error: This script must run on macOS with Xcode installed (or via .github/workflows/build-trollstore-ipa.yml)." >&2
    exit 1
fi

if ! xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
    echo "error: Full Xcode with iPhoneOS SDK is required. Run: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer" >&2
    exit 1
fi

# Ensure Homebrew GNU tools are ahead of macOS BSD tools on PATH
if command -v brew >/dev/null 2>&1; then
    BREW_PREFIX="$(brew --prefix)"
    export PATH="${BREW_PREFIX}/opt/findutils/libexec/gnubin:${BREW_PREFIX}/opt/gnu-getopt/bin:${BREW_PREFIX}/opt/make/libexec/gnubin:${BREW_PREFIX}/opt/util-linux/bin:${PATH}"
fi

mkdir -p "${WORK_DIR}" "${OUT_DIR}"
SRC_DIR="${WORK_DIR}/koreader-ios"

echo "==> [1/8] Cloning hezi/koreader-ios (${KOREADER_IOS_REF})"
if [[ ! -d "${SRC_DIR}/.git" ]]; then
    git clone --recurse-submodules --branch "${KOREADER_IOS_REF}" "${KOREADER_IOS_REPO}" "${SRC_DIR}"
else
    git -C "${SRC_DIR}" fetch origin "${KOREADER_IOS_REF}"
    git -C "${SRC_DIR}" checkout "${KOREADER_IOS_REF}"
    git -C "${SRC_DIR}" submodule update --init --recursive
fi

cd "${SRC_DIR}"
git config user.name "KOReader iOS Builder"
git config user.email "builder@local"

# Merge upstream PR #12 (edge-swipe touch freeze fix, iOS device profile, crash fixes)
if [[ "${APPLY_PR12_FIXES}" == "1" ]]; then
    echo "==> [2/8] Applying upstream PR #12 (iOS touch-freeze & device fixes)"
    if git fetch origin pull/12/head:pr-12 2>/dev/null; then
        if ! git merge --no-edit pr-12; then
            echo "warn: PR #12 had merge conflicts; aborting merge and continuing" >&2
            git merge --abort || true
        fi
    fi
fi

# Merge upstream PR #4 (floating 'Hide keyboard' button for iOS/iPadOS modals)
if [[ "${APPLY_PR4_KEYBOARD}" == "1" ]]; then
    echo "==> [3/8] Applying upstream PR #4 ('Hide keyboard' button)"
    if git fetch origin pull/4/head:pr-4 2>/dev/null; then
        if ! git merge --no-edit pr-4; then
            echo "warn: PR #4 had merge conflicts; aborting merge and continuing" >&2
            git merge --abort || true
        fi
    fi
fi

echo "==> [4/8] Installing native iOS device helpers (brightness, battery, Retina DPI, writable SimpleUI seeding)"

cp "${HELPERS_SRC}" platform/ios/ios_device_helpers.m
cp "${ENTITLEMENTS_PLIST}" platform/ios/KOReader.entitlements

# 4a) Patch platform/ios/project.yml:
#     - Add platform/ios/ios_device_helpers.m to sources
#     - Bump IPHONEOS_DEPLOYMENT_TARGET & deploymentTarget to IOS_MIN_VERSION (15.0)
#     - Set DEAD_CODE_STRIPPING: NO (keeps ko_ios_* FFI symbols in Release builds)
#     - Set PRODUCT_BUNDLE_IDENTIFIER to BUNDLE_ID
python3 - <<'PYEOF'
import os
import re
from pathlib import Path

ios_min = os.environ["IOS_MIN_VERSION"]
bundle_id = os.environ["BUNDLE_ID"]

p = Path("platform/ios/project.yml")
text = p.read_text()

text = re.sub(r'(iOS:\s*")[^"]+(")', lambda m: f"{m.group(1)}{ios_min}{m.group(2)}", text)
text = re.sub(r'(IPHONEOS_DEPLOYMENT_TARGET:\s*")[^"]+(")', lambda m: f"{m.group(1)}{ios_min}{m.group(2)}", text)
text = re.sub(r'(PRODUCT_BUNDLE_IDENTIFIER:\s*)\S+', lambda m: f"{m.group(1)}{bundle_id}", text)

if "DEAD_CODE_STRIPPING:" not in text:
    text = text.replace(
        "ENABLE_BITCODE: NO",
        "ENABLE_BITCODE: NO\n    DEAD_CODE_STRIPPING: NO",
        1,
    )

if "ios_device_helpers.m" not in text:
    text = text.replace(
        "      - path: platform/ios/ios_filepicker.m\n        type: file",
        "      - path: platform/ios/ios_filepicker.m\n        type: file\n      - path: platform/ios/ios_device_helpers.m\n        type: file",
        1,
    )

p.write_text(text)
PYEOF

# 4b) Patch platform/ios/ios_loader.m to call ko_ios_seed_user_dirs() & set KO_DPI
python3 - <<'PYEOF'
from pathlib import Path

p = Path("platform/ios/ios_loader.m")
text = p.read_text()

if "ko_ios_seed_user_dirs" not in text:
    decl = (
        "extern void ko_ios_seed_user_dirs(const char *app_dir, const char *home_dir);\n"
        "extern double ko_ios_get_screen_dpi(void);\n\n"
    )
    text = text.replace("int main(int argc, char *argv[])", decl + "int main(int argc, char *argv[])", 1)

    seed_hook = """            setenv("KO_HOME", [docs[0] fileSystemRepresentation], 1);
            ko_ios_seed_user_dirs([koreaderDir fileSystemRepresentation],
                                  [docs[0] fileSystemRepresentation]);
            char dpi_buf[32];
            snprintf(dpi_buf, sizeof(dpi_buf), "%.0f", ko_ios_get_screen_dpi());
            setenv("KO_DPI", dpi_buf, 1);"""
    text = text.replace(
        '            setenv("KO_HOME", [docs[0] fileSystemRepresentation], 1);',
        seed_hook,
        1,
    )
    p.write_text(text)
PYEOF

# 4c) Wire native iOS brightness & battery into frontend/device/sdl/powerd.lua
python3 - <<'PYEOF'
from pathlib import Path

p = Path("frontend/device/sdl/powerd.lua")
text = p.read_text()

if "ko_ios_get_brightness" not in text:
    ios_block = """
local ffi = require("ffi")
local IS_IOS = os.getenv("KO_IOS") == "1"
if IS_IOS then
    pcall(ffi.cdef, [[
        double ko_ios_get_brightness(void);
        void ko_ios_set_brightness(double level);
        int ko_ios_get_battery_capacity(void);
        int ko_ios_is_charging(void);
    ]])
end
"""
    text = text.replace('local SDL = require("ffi/SDL3")', 'local SDL = require("ffi/SDL3")' + ios_block, 1)

    text = text.replace(
        "function SDLPowerD:frontlightIntensityHW()\n    return self.hw_intensity\nend",
        """function SDLPowerD:frontlightIntensityHW()
    if IS_IOS then
        local ok, val = pcall(ffi.C.ko_ios_get_brightness)
        if ok and val then
            self.hw_intensity = math.floor(val * 100 + 0.5)
        end
    end
    return self.hw_intensity
end""",
        1,
    )

    text = text.replace(
        "function SDLPowerD:setIntensityHW(intensity)\n    require(\"logger\").info(\"set brightness to\", intensity)\n    self.hw_intensity = intensity or self.hw_intensity\n    self:_decideFrontlightState()\nend",
        """function SDLPowerD:setIntensityHW(intensity)
    require("logger").info("set brightness to", intensity)
    self.hw_intensity = intensity or self.hw_intensity
    if IS_IOS then
        pcall(ffi.C.ko_ios_set_brightness, self.hw_intensity / 100.0)
    end
    self:_decideFrontlightState()
end""",
        1,
    )

    text = text.replace(
        "function SDLPowerD:getCapacityHW()\n    local _, _, _, percent = SDL.getPowerInfo()",
        """function SDLPowerD:getCapacityHW()
    if IS_IOS then
        local ok, pct = pcall(ffi.C.ko_ios_get_battery_capacity)
        if ok and pct then return pct end
    end
    local _, _, _, percent = SDL.getPowerInfo()""",
        1,
    )

    text = text.replace(
        "function SDLPowerD:isChargingHW()\n    local ok, charging = SDL.getPowerInfo()",
        """function SDLPowerD:isChargingHW()
    if IS_IOS then
        local ok, chg = pcall(ffi.C.ko_ios_is_charging)
        if ok then return chg == 1 end
    end
    local ok, charging = SDL.getPowerInfo()""",
        1,
    )
    p.write_text(text)
PYEOF

# 4d) Enable native frontlight & battery on iOS device class (if PR #12 added local iOS)
python3 - <<'PYEOF'
from pathlib import Path

p = Path("frontend/device/sdl/device.lua")
text = p.read_text()

if 'model = "iOS"' in text:
    text = text.replace("    hasFrontlight = no,", "    hasFrontlight = yes,\n    hasBattery = yes,", 1)
    p.write_text(text)
PYEOF

# 4e) Optional: allow LuaJIT JIT compiler under TrollStore / Dopamine (dynamic-codesigning)
if [[ "${ENABLE_JIT}" == "1" ]]; then
    echo "    Checking base/ for LUAJIT_DISABLE_JIT to enable JIT under TrollStore/Dopamine..."
    python3 - <<'PYEOF'
from pathlib import Path

for path in Path("base").rglob("Makefile*"):
    if not path.is_file():
        continue
    try:
        content = path.read_text()
    except Exception:
        continue
    if "LUAJIT_DISABLE_JIT" in content:
        print(f"    Removing LUAJIT_DISABLE_JIT from {path}")
        content = content.replace("-DLUAJIT_DISABLE_JIT", "")
        path.write_text(content)
PYEOF
fi

# 4f) Patch platform/ios/precompile-lua.sh so host luajit discovery works on any darwin version
python3 - <<'PYEOF'
from pathlib import Path

p = Path("platform/ios/precompile-lua.sh")
text = p.read_text()
old = """for machine in arm64-apple-darwin25.0.0 arm64-apple-darwin24.0.0 \\
               x86_64-apple-darwin25.0.0 x86_64-apple-darwin24.0.0; do"""
new = """for cand_dir in "${REPO_ROOT}"/base/build/*-apple-darwin*; do
    [ -d "$cand_dir" ] || continue
    machine="$(basename "$cand_dir")" """
if old in text:
    p.write_text(text.replace(old, new, 1))
PYEOF

# 4g) Generate platform/ios/Info.plist with valid dotted-numeric version
SHORT_VER="2026.03.1"
BUILD_NUM="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
sed \
    -e "s|@VERSION@|${SHORT_VER}|g" \
    -e "s|@SHORT_VERSION@|${SHORT_VER}|g" \
    -e "s|@BUNDLE_VERSION@|${BUILD_NUM}|g" \
    -e "s|@BUNDLE_ID@|${BUNDLE_ID}|g" \
    platform/ios/Info.plist.in > platform/ios/Info.plist

/usr/libexec/PlistBuddy -c "Set :MinimumOSVersion ${IOS_MIN_VERSION}" platform/ios/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${BUNDLE_ID}" platform/ios/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${SHORT_VER}" platform/ios/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUM}" platform/ios/Info.plist

echo "==> [5/8] Building KOReader native libraries & Xcode project"
./platform/ios/check-prereqs.sh

if [[ "${ENABLE_PRECOMPILE}" == "1" ]]; then
    echo "    Building host macOS LuaJIT for bytecode precompilation (faster A8 cold launch)..."
    make TARGET=macos base
fi

make TARGET=ios xcodeproj

echo "==> [6/8] Compiling KOReader.app (${BUILD_CONFIGURATION}, arm64, iOS ${IOS_MIN_VERSION}+)"
DERIVED_DATA="${WORK_DIR}/DerivedData"
rm -rf "${DERIVED_DATA}"

xcodebuild \
    -project KOReader.xcodeproj \
    -scheme KOReader \
    -configuration "${BUILD_CONFIGURATION}" \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "${DERIVED_DATA}" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    DEAD_CODE_STRIPPING=NO \
    OTHER_LDFLAGS='$(inherited) -Wl,-export_dynamic' \
    build

APP_PATH="${DERIVED_DATA}/Build/Products/${BUILD_CONFIGURATION}-iphoneos/KOReader.app"
if [[ ! -d "${APP_PATH}" ]]; then
    echo "error: Built KOReader.app not found at ${APP_PATH}" >&2
    exit 1
fi

echo "==> [7/8] Staging SimpleUI v${SIMPLEUI_VERSION} into KOReader.app/app/bundled_plugins/simpleui.koplugin"
SIMPLEUI_ZIP="${WORK_DIR}/simpleui.koplugin.zip"
SIMPLEUI_STAGE="${WORK_DIR}/simpleui_stage"
rm -rf "${SIMPLEUI_STAGE}"
mkdir -p "${SIMPLEUI_STAGE}"

curl -fsSL \
    -o "${SIMPLEUI_ZIP}" \
    "https://github.com/doctorhetfield-cmd/simpleui.koplugin/releases/download/${SIMPLEUI_VERSION}/simpleui.koplugin.zip"

unzip -q "${SIMPLEUI_ZIP}" -d "${SIMPLEUI_STAGE}"

SIMPLEUI_SRC="$(find "${SIMPLEUI_STAGE}" -type f -name 'main.lua' -maxdepth 3 -print -quit | xargs -I{} dirname "{}")"
if [[ -z "${SIMPLEUI_SRC}" || ! -f "${SIMPLEUI_SRC}/_meta.lua" ]]; then
    echo "error: Could not locate simpleui.koplugin main.lua/_meta.lua in downloaded zip" >&2
    exit 1
fi

# Placed in app/bundled_plugins/ so ios_loader.m seeds it into writable Documents/plugins/
# on first launch (enabling SimpleUI's built-in updater without duplicate plugin loading).
DEST_PLUGIN="${APP_PATH}/app/bundled_plugins/simpleui.koplugin"
mkdir -p "${APP_PATH}/app/bundled_plugins"
rm -rf "${DEST_PLUGIN}"
cp -R "${SIMPLEUI_SRC}" "${DEST_PLUGIN}"

echo "==> [8/8] Ad-hoc signing all Mach-O binaries with TrollStore entitlements & packaging IPA"
while IFS= read -r -d '' lib; do
    if command -v ldid >/dev/null 2>&1; then
        ldid -S "${lib}"
    else
        /usr/bin/codesign --force --sign - --timestamp=none "${lib}" >/dev/null
    fi
done < <(find "${APP_PATH}/app" -type f \( -name '*.dylib' -o -name '*.so' \) -print0)

if command -v ldid >/dev/null 2>&1; then
    ldid -S"${ENTITLEMENTS_PLIST}" "${APP_PATH}/KOReader"
else
    /usr/bin/codesign --force --sign - --timestamp=none \
        --entitlements "${ENTITLEMENTS_PLIST}" \
        "${APP_PATH}"
fi

STAGE_IPA="${WORK_DIR}/ipa_stage"
rm -rf "${STAGE_IPA}"
mkdir -p "${STAGE_IPA}/Payload"
cp -R "${APP_PATH}" "${STAGE_IPA}/Payload/KOReader.app"

IPA_NAME="KOReader-iOS15-TrollStore-SimpleUI-${SIMPLEUI_VERSION}.ipa"
IPA_PATH="${OUT_DIR}/${IPA_NAME}"
rm -f "${IPA_PATH}"

(cd "${STAGE_IPA}" && zip -qr "${IPA_PATH}" Payload)

echo "==> Verification:"
file "${STAGE_IPA}/Payload/KOReader.app/KOReader"
ls -lh "${IPA_PATH}"
test -f "${STAGE_IPA}/Payload/KOReader.app/app/bundled_plugins/simpleui.koplugin/main.lua"
test -f "${STAGE_IPA}/Payload/KOReader.app/app/bundled_plugins/simpleui.koplugin/_meta.lua"
echo "==> Done! Install ${IPA_PATH} via TrollStore on your iPad mini 4 (iOS 15.6.1)."

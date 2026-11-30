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
#   APPLY_PR12_FIXES      (default: 1 — applies edge-swipe freeze & iOS device fixes)
#   ENABLE_PRECOMPILE     (default: 1 — builds host LuaJIT to precompile .lua bytecode)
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
ENABLE_PRECOMPILE="${ENABLE_PRECOMPILE:-1}"
BUILD_CONFIGURATION="${BUILD_CONFIGURATION:-Release}"
BUNDLE_ID="${BUNDLE_ID:-rocks.koreader.ios}"
IOS_MIN_VERSION="${IOS_MIN_VERSION:-15.0}"
OUT_DIR="${OUT_DIR:-${KIT_ROOT}/dist}"
WORK_DIR="${WORK_DIR:-${KIT_ROOT}/work}"
ENTITLEMENTS_PLIST="${KIT_ROOT}/entitlements/KOReader-trollstore.entitlements"

export IOS_MIN_VERSION BUNDLE_ID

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

echo "==> [1/7] Cloning hezi/koreader-ios (${KOREADER_IOS_REF})"
if [[ ! -d "${SRC_DIR}/.git" ]]; then
    git clone --recurse-submodules --branch "${KOREADER_IOS_REF}" "${KOREADER_IOS_REPO}" "${SRC_DIR}"
else
    git -C "${SRC_DIR}" fetch origin "${KOREADER_IOS_REF}"
    git -C "${SRC_DIR}" checkout "${KOREADER_IOS_REF}"
    git -C "${SRC_DIR}" submodule update --init --recursive
fi

cd "${SRC_DIR}"

# Optional: apply PR #12 (edge-swipe touch freeze fix, iOS device profile, crash fixes)
if [[ "${APPLY_PR12_FIXES}" == "1" ]]; then
    echo "==> [2/7] Applying upstream PR #12 (iOS touch-freeze & device fixes)"
    if git fetch origin pull/12/head:pr-12 2>/dev/null; then
        git config user.name "KOReader iOS Builder"
        git config user.email "builder@local"
        if ! git merge --no-edit pr-12; then
            echo "warn: PR #12 had merge conflicts; aborting merge and continuing on ${KOREADER_IOS_REF}" >&2
            git merge --abort || true
        fi
    else
        echo "warn: Could not fetch PR #12; continuing on ${KOREADER_IOS_REF}" >&2
    fi
else
    echo "==> [2/7] Skipping PR #12 (APPLY_PR12_FIXES=0)"
fi

echo "==> [3/7] Patching iOS project for iOS ${IOS_MIN_VERSION}, Release FFI exports, and clean-clone builds"

# 3a) Patch platform/ios/project.yml:
#     - Bump IPHONEOS_DEPLOYMENT_TARGET & deploymentTarget to IOS_MIN_VERSION (15.0)
#       so Xcode 16/26/27 accepts the target while base/ stays arm64-apple-ios14.0
#     - Set DEAD_CODE_STRIPPING: NO so Release builds don't strip ko_ios_* FFI symbols (Issue #6)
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

p.write_text(text)
PYEOF

# 3b) Patch platform/ios/precompile-lua.sh so host luajit discovery works on any macOS darwin version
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

# 3c) Generate platform/ios/Info.plist from Info.plist.in with valid dotted-numeric version
#     (fixes PR #11 bugs #1-#3 where empty/non-numeric CFBundleShortVersionString fails install)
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

# Copy TrollStore entitlements into repo
cp "${ENTITLEMENTS_PLIST}" platform/ios/KOReader.entitlements

echo "==> [4/7] Building KOReader native libraries & Xcode project"
./platform/ios/check-prereqs.sh

if [[ "${ENABLE_PRECOMPILE}" == "1" ]]; then
    echo "    Building host macOS LuaJIT for bytecode precompilation (faster A8 cold launch)..."
    make TARGET=macos base
fi

make TARGET=ios xcodeproj

echo "==> [5/7] Compiling KOReader.app (${BUILD_CONFIGURATION}, arm64, iOS ${IOS_MIN_VERSION}+)"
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

echo "==> [6/7] Installing SimpleUI v${SIMPLEUI_VERSION} into KOReader.app/app/plugins/simpleui.koplugin"
SIMPLEUI_ZIP="${WORK_DIR}/simpleui.koplugin.zip"
SIMPLEUI_STAGE="${WORK_DIR}/simpleui_stage"
rm -rf "${SIMPLEUI_STAGE}"
mkdir -p "${SIMPLEUI_STAGE}"

curl -fsSL \
    -o "${SIMPLEUI_ZIP}" \
    "https://github.com/doctorhetfield-cmd/simpleui.koplugin/releases/download/${SIMPLEUI_VERSION}/simpleui.koplugin.zip"

unzip -q "${SIMPLEUI_ZIP}" -d "${SIMPLEUI_STAGE}"

# Handle either flat or nested simpleui.koplugin directory inside the release zip
SIMPLEUI_SRC="$(find "${SIMPLEUI_STAGE}" -type f -name 'main.lua' -maxdepth 3 -print -quit | xargs -I{} dirname "{}")"
if [[ -z "${SIMPLEUI_SRC}" || ! -f "${SIMPLEUI_SRC}/_meta.lua" ]]; then
    echo "error: Could not locate simpleui.koplugin main.lua/_meta.lua in downloaded zip" >&2
    exit 1
fi

DEST_PLUGIN="${APP_PATH}/app/plugins/simpleui.koplugin"
rm -rf "${DEST_PLUGIN}"
cp -R "${SIMPLEUI_SRC}" "${DEST_PLUGIN}"

echo "==> [7/7] Ad-hoc signing all Mach-O binaries with TrollStore entitlements & packaging IPA"
# Sign every embedded .dylib and .so (including app/common/*.so and plugin .so's)
while IFS= read -r -d '' lib; do
    if command -v ldid >/dev/null 2>&1; then
        ldid -S "${lib}"
    else
        /usr/bin/codesign --force --sign - --timestamp=none "${lib}" >/dev/null
    fi
done < <(find "${APP_PATH}/app" -type f \( -name '*.dylib' -o -name '*.so' \) -print0)

# Sign the main KOReader app bundle with TrollStore entitlements
if command -v ldid >/dev/null 2>&1; then
    ldid -S"${ENTITLEMENTS_PLIST}" "${APP_PATH}/KOReader"
else
    /usr/bin/codesign --force --sign - --timestamp=none \
        --entitlements "${ENTITLEMENTS_PLIST}" \
        "${APP_PATH}"
fi

# Package as Payload/KOReader.app -> .ipa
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
test -f "${STAGE_IPA}/Payload/KOReader.app/app/plugins/simpleui.koplugin/main.lua"
test -f "${STAGE_IPA}/Payload/KOReader.app/app/plugins/simpleui.koplugin/_meta.lua"
echo "==> Done! Install ${IPA_PATH} via TrollStore on your iPad mini 4 (iOS 15.6.1)."

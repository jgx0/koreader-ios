#!/usr/bin/env bash
# Build KOReader for iOS 15+ (arm64, iPad mini 4 / iOS 15.6.1) as a
# TrollStore / Dopamine-ready .ipa with SimpleUI pre-installed.
#
# Must be run on macOS with full Xcode installed (or via GitHub Actions macos-15).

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

if command -v brew >/dev/null 2>&1; then
    BREW_PREFIX="$(brew --prefix)"
    export PATH="${BREW_PREFIX}/opt/findutils/libexec/gnubin:${BREW_PREFIX}/opt/gnu-getopt/bin:${BREW_PREFIX}/opt/make/libexec/gnubin:${BREW_PREFIX}/opt/util-linux/bin:${PATH}"
fi

mkdir -p "${WORK_DIR}" "${OUT_DIR}"
SRC_DIR="${WORK_DIR}/koreader-ios"

echo "==> [1/8] Cloning hezi/koreader-ios (${KOREADER_IOS_REF})"
if [[ ! -d "${SRC_DIR}/.git" ]]; then
    CACHED_BASE="${WORK_DIR}/_cached_base"
    rm -rf "${CACHED_BASE}"
    if [[ -d "${SRC_DIR}/base" ]]; then
        mkdir -p "${CACHED_BASE}"
        [[ -d "${SRC_DIR}/base/build" ]] && mv "${SRC_DIR}/base/build" "${CACHED_BASE}/build"
        [[ -d "${SRC_DIR}/base/thirdparty" ]] && mv "${SRC_DIR}/base/thirdparty" "${CACHED_BASE}/thirdparty"
    fi
    rm -rf "${SRC_DIR}"
    git clone --recurse-submodules --branch "${KOREADER_IOS_REF}" "${KOREADER_IOS_REPO}" "${SRC_DIR}"
    [[ -d "${CACHED_BASE}/build" ]] && mkdir -p "${SRC_DIR}/base/build" && rsync -a "${CACHED_BASE}/build/" "${SRC_DIR}/base/build/"
    [[ -d "${CACHED_BASE}/thirdparty" ]] && mkdir -p "${SRC_DIR}/base/thirdparty" && rsync -a "${CACHED_BASE}/thirdparty/" "${SRC_DIR}/base/thirdparty/"
    rm -rf "${CACHED_BASE}"
else
    git -C "${SRC_DIR}" fetch origin "${KOREADER_IOS_REF}"
    git -C "${SRC_DIR}" checkout "${KOREADER_IOS_REF}"
    git -C "${SRC_DIR}" submodule update --init --recursive
fi

cd "${SRC_DIR}"
git config user.name "KOReader iOS Builder"
git config user.email "builder@local"

if [[ "${APPLY_PR12_FIXES}" == "1" ]]; then
    echo "==> [2/8] Applying upstream PR #12 (iOS touch-freeze & device fixes)"
    if git fetch origin pull/12/head:pr-12 2>/dev/null; then
        if ! git merge --no-edit pr-12; then
            echo "warn: PR #12 had merge conflicts; aborting merge and continuing" >&2
            git merge --abort || true
        fi
    fi
fi

if [[ "${APPLY_PR4_KEYBOARD}" == "1" ]]; then
    echo "==> [3/8] Applying upstream PR #4 ('Hide keyboard' button)"
    if git fetch origin pull/4/head:pr-4 2>/dev/null; then
        if ! git merge --no-edit pr-4; then
            echo "warn: PR #4 had merge conflicts; aborting merge and continuing" >&2
            git merge --abort || true
        fi
    fi
fi

echo "==> [4/8] Installing native iOS helpers (brightness, battery, DPI, volume keys, idle timer, Inbox->Books, Jetsam GC, orientation lock)"

cp "${HELPERS_SRC}" platform/ios/ios_device_helpers.m
cp "${ENTITLEMENTS_PLIST}" platform/ios/KOReader.entitlements

# 4a) Patch platform/ios/project.yml:
#     - Add ios_device_helpers.m + AVFoundation.framework + MediaPlayer.framework
#     - Set IPHONEOS_DEPLOYMENT_TARGET to 15.0 + DEAD_CODE_STRIPPING: NO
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

if "-Wl,-export_dynamic" not in text:
    text = text.replace("          - -lSDL3", "          - -lSDL3\n          - -Wl,-export_dynamic", 1)

if "-Wl,-export_dynamic" not in text:
    text = text.replace("          - -lSDL3", "          - -lSDL3\n          - -Wl,-export_dynamic", 1)

if "-Wl,-export_dynamic" not in text:
    text = text.replace("          - -lSDL3", "          - -lSDL3\n          - -Wl,-export_dynamic", 1)

if "DEAD_CODE_STRIPPING:" not in text:
    text = text.replace(
        "ENABLE_BITCODE: NO",
        "ENABLE_BITCODE: NO\n    DEAD_CODE_STRIPPING: NO\n    GCC_SYMBOLS_PRIVATE_EXTERN: NO\n    STRIP_INSTALLED_PRODUCT: NO\n    DEPLOYMENT_POSTPROCESSING: NO",
        1,
    )

if "ios_device_helpers.m" not in text:
    text = text.replace(
        "      - path: platform/ios/ios_filepicker.m\n        type: file",
        "      - path: platform/ios/ios_filepicker.m\n        type: file\n      - path: platform/ios/ios_device_helpers.m\n        type: file",
        1,
    )

for fw in ("AVFoundation.framework", "MediaPlayer.framework"):
    if fw not in text:
        text = text.replace(
            "      - sdk: UniformTypeIdentifiers.framework",
            f"      - sdk: UniformTypeIdentifiers.framework\n      - sdk: {fw}",
            1,
        )

p.write_text(text)
PYEOF

# 4b) Patch platform/ios/ios_loader.m to seed Books/plugins/fonts/patches, set KO_DPI,
#     and pass any cold-launch Share Sheet book from Documents/Inbox -> Documents/Books into arg[1]
python3 - <<'PYEOF'
from pathlib import Path

p = Path("platform/ios/ios_loader.m")
text = p.read_text()

if "ko_ios_seed_user_dirs" not in text:
    decl = (
        "extern void ko_ios_seed_user_dirs(const char *app_dir, const char *home_dir);\n"
        "extern double ko_ios_get_screen_dpi(void);\n"
        "extern const char *ko_ios_pop_pending_open_file(void);\n\n"
    )
    text = text.replace("int main(int argc, char *argv[])", decl + "int main(int argc, char *argv[])", 1)

    seed_hook = """            setenv("KO_HOME", [docs[0] fileSystemRepresentation], 1);
            NSString *logPath = [docs[0] stringByAppendingPathComponent:@"boot.log"];
            freopen([logPath fileSystemRepresentation], "w", stdout);
            freopen([logPath fileSystemRepresentation], "a", stderr);
            setvbuf(stdout, NULL, _IONBF, 0);
            setvbuf(stderr, NULL, _IONBF, 0);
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

    open_hook = """        const char *pending_book = ko_ios_pop_pending_open_file();
        if (pending_book && argc <= 1) {
            lua_getglobal(L, "arg");
            lua_pushstring(L, pending_book);
            lua_rawseti(L, -2, 1);
            lua_pop(L, 1);
        }

        luaL_dostring(L, "if jit then jit.off(); jit.on = function() end end");
        luaL_dostring(L, "if jit then jit.off(); jit.on = function() end end");
        luaL_dostring(L, "local _r = require; function require(m) io.write('[req] ' .. tostring(m) .. '\\n'); return _r(m) end");
        retval = luaL_dofile(L, "reader.lua");"""
    text = text.replace('        retval = luaL_dofile(L, "reader.lua");', open_hook, 1)
    p.write_text(text)
PYEOF

# 4c) Wire native iOS brightness, battery, idle timer, and Jetsam memory-warning GC into powerd.lua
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
        void ko_ios_set_idle_timer_disabled(int disabled);
        int ko_ios_consume_memory_warning(void);
        const char *ko_ios_pop_pending_open_file(void);
        void ko_ios_set_orientation_lock(int mode);
        void ko_ios_set_volume_keys_enabled(int enabled);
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
        'function SDLPowerD:setIntensityHW(intensity)\n    require("logger").info("set brightness to", intensity)\n    self.hw_intensity = intensity or self.hw_intensity\n    self:_decideFrontlightState()\nend',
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
        local ok_mem, warnings = pcall(ffi.C.ko_ios_consume_memory_warning)
        if ok_mem and warnings and warnings > 0 then
            collectgarbage("collect")
            collectgarbage("collect")
        end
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

    text = text.replace(
        "function SDLPowerD:beforeSuspend()\n    -- Inhibit user input and emit the Suspend event.\n    self.device:_beforeSuspend()\nend",
        """function SDLPowerD:beforeSuspend()
    if IS_IOS then pcall(ffi.C.ko_ios_set_idle_timer_disabled, 0) end
    -- Inhibit user input and emit the Suspend event.
    self.device:_beforeSuspend()
end""",
        1,
    )

    text = text.replace(
        "function SDLPowerD:afterResume()\n    self:invalidateCapacityCache()",
        """function SDLPowerD:afterResume()
    if IS_IOS then
        pcall(ffi.C.ko_ios_set_idle_timer_disabled, 1)
        local ok_mem, warnings = pcall(ffi.C.ko_ios_consume_memory_warning)
        if ok_mem and warnings and warnings > 0 then
            collectgarbage("collect")
        end
        local ok_open, path_ptr = pcall(ffi.C.ko_ios_pop_pending_open_file)
        if ok_open and path_ptr ~= nil then
            local book_path = ffi.string(path_ptr)
            if book_path and book_path ~= "" then
                local ReaderUI = require("apps/reader/readerui")
                ReaderUI:showReader(book_path)
            end
        end
    end
    self:invalidateCapacityCache()""",
        1,
    )
    p.write_text(text)
PYEOF

# 4d) Enable native frontlight, battery, default Documents/Books Home Folder,
#     and orientation lock sync on iOS device class (from PR #12)
python3 - <<'PYEOF'
from pathlib import Path

p = Path("frontend/device/sdl/device.lua")
text = p.read_text()

if 'model = "iOS"' in text:
    text = text.replace(
        "    hasFrontlight = no,",
        "    hasFrontlight = yes,\n    hasBattery = yes,",
        1,
    )
    text = text.replace(
        '    if home and home ~= "" then\n        self.home_dir = home\n    end',
        '    if home and home ~= "" then\n        local books = home .. "/Books"\n        local lfs = require("libs/libkoreader-lfs")\n        if lfs.attributes(books, "mode") == "directory" then\n            self.home_dir = books\n        else\n            self.home_dir = home\n        end\n    end',
        1,
    )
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

# 4g) Generate platform/ios/Info.plist with valid dotted-numeric version + Local Network permissions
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

# Add iOS 14+ Local Network & Bonjour keys so Calibre Wireless, LAN OPDS, and LAN sync servers work
/usr/libexec/PlistBuddy -c "Delete :NSLocalNetworkUsageDescription" platform/ios/Info.plist 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSLocalNetworkUsageDescription string 'KOReader uses the local network to connect to Calibre Wireless Device, local OPDS libraries, and self-hosted sync servers.'" platform/ios/Info.plist
/usr/libexec/PlistBuddy -c "Delete :NSBonjourServices" platform/ios/Info.plist 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSBonjourServices array" platform/ios/Info.plist
/usr/libexec/PlistBuddy -c "Add :NSBonjourServices:0 string '_http._tcp'" platform/ios/Info.plist
/usr/libexec/PlistBuddy -c "Add :NSBonjourServices:1 string '_https._tcp'" platform/ios/Info.plist
/usr/libexec/PlistBuddy -c "Add :NSBonjourServices:2 string '_calibre._tcp'" platform/ios/Info.plist

# 4h) Fix iOS 18.4+ weak external _strchrnul in libkoreader-monolibtic.dylib for iOS 15.6.1
SHIM_C="${SRC_DIR}/platform/ios/strchrnul_shim.c"
SHIM_O="${SRC_DIR}/base/build/arm64-apple-ios14.0/strchrnul_shim.o"
mkdir -p "$(dirname "${SHIM_O}")"
cat > "${SHIM_C}" <<'CEOF'
#include <stddef.h>
__attribute__((visibility("hidden")))
char *strchrnul(const char *s, int c) {
    unsigned char ch = (unsigned char)c;
    while (*s && (unsigned char)*s != ch) s++;
    return (char *)s;
}
CEOF
IOS_SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun --sdk iphoneos clang -target arm64-apple-ios14.0 -isysroot "${IOS_SDK_PATH}" -O2 -c "${SHIM_C}" -o "${SHIM_O}"
if ! grep -q "strchrnul_shim.o" base/Makefile.defs; then
    printf '\nifdef IOS\nLDFLAGS += %s\nendif\n' "${SHIM_O}" >> base/Makefile.defs
fi
# Force relink of ONLY libkoreader-monolibtic.dylib if cached copy still has weak _strchrnul
MONO_DYLIB="${SRC_DIR}/base/build/arm64-apple-ios14.0/libs/libkoreader-monolibtic.dylib"
if [[ -f "${MONO_DYLIB}" ]] && nm -m "${MONO_DYLIB}" 2>/dev/null | grep -q "weak external _strchrnul"; then
    echo "    Relinking cached libkoreader-monolibtic.dylib with local strchrnul shim..."
    rm -f "${MONO_DYLIB}"
fi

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
    GCC_SYMBOLS_PRIVATE_EXTERN=NO \
    STRIP_INSTALLED_PRODUCT=NO \
    DEPLOYMENT_POSTPROCESSING=NO \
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

DEST_PLUGIN="${APP_PATH}/app/bundled_plugins/simpleui.koplugin"
mkdir -p "${APP_PATH}/app/bundled_plugins"
rm -rf "${DEST_PLUGIN}"
cp -R "${SIMPLEUI_SRC}" "${DEST_PLUGIN}"

# Remove any stray relocatable object/archive files that make TrollStore's `ldid -s` fail with error 175
find "${APP_PATH}" -type f \( -name '*.o' -o -name '*.a' \) -print -delete
# Also check every Mach-O inside KOReader.app and remove any MH_OBJECT ("object") files
while IFS= read -r -d '' f; do
    ft="$(file -b "$f" 2>/dev/null || true)"
    if [[ "$ft" == *"Mach-O"* ]]; then
        echo "  [Mach-O] ${f#${APP_PATH}/}: ${ft}"
        if [[ "$ft" == *"object"* ]]; then
            echo "  [REMOVE unsupported MH_OBJECT] ${f#${APP_PATH}/}"
            rm -f "$f"
        fi
    fi
done < <(find "${APP_PATH}" -type f -print0)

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

if command -v ldid >/dev/null 2>&1; then
    echo "==> Pre-flight TrollStore ldid -s check:"
    ldid -s "${STAGE_IPA}/Payload/KOReader.app"
fi
(cd "${STAGE_IPA}" && zip -qr "${IPA_PATH}" Payload)

echo "==> Verification:"
file "${STAGE_IPA}/Payload/KOReader.app/KOReader"
echo "==> Checking for iOS 16-18 weak-imported symbols:"
for bin in "${STAGE_IPA}/Payload/KOReader.app/KOReader" "${STAGE_IPA}/Payload/KOReader.app/app/libs/"*.dylib; do
    echo "--- $(basename "$bin") ---"
    nm -m "$bin" 2>/dev/null | grep "weak external" | head -n 40 || true
    if [[ "$(basename "$bin")" == "libkoreader-monolibtic.dylib" ]] && nm -m "$bin" 2>/dev/null | grep -q "weak external _strchrnul"; then
        echo "ERROR: libkoreader-monolibtic.dylib still has weak external _strchrnul!" >&2
        exit 1
    fi
done
echo "==> Symbolicating libluajit crash offsets:"
atos -o "${STAGE_IPA}/Payload/KOReader.app/app/libs/libluajit.dylib" -l 0x0 0x427c8 0x3d818 0x31b20 0x6a74 || true
nm -gU "${STAGE_IPA}/Payload/KOReader.app/KOReader" | grep -E "ko_ios_(get_safe_area_pixels|get_brightness|get_battery_capacity)"
ls -lh "${IPA_PATH}"
test -f "${STAGE_IPA}/Payload/KOReader.app/app/bundled_plugins/simpleui.koplugin/main.lua"
test -f "${STAGE_IPA}/Payload/KOReader.app/app/bundled_plugins/simpleui.koplugin/_meta.lua"
echo "==> Done! Install ${IPA_PATH} via TrollStore on your iPad mini 4 (iOS 15.6.1)."

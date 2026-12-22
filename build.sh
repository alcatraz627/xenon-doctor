#!/bin/bash
# Build XenonDoctor.app from the SwiftPM workspace.
#
# SPM emits a bare executable. A menu bar app needs a real .app bundle so
# LSUIElement is honoured and the Bluetooth usage string is read. This wraps the
# binary into Contents/MacOS plus Contents/Info.plist and ad-hoc signs it so a
# quarantined copy on another Mac still launches after one right-click Open.
#
# Usage:
#   ./build.sh            release build, assembles ./XenonDoctor.app
#   ./build.sh debug      debug build
#   ./build.sh --run      build then open the app
set -euo pipefail
cd "$(dirname "$0")"
source tools/sdk.sh   # an SDK the command line tools can build SwiftUI with

# Vendor/ClaudeMacKit is a copy of the kit. When the kit is on this Mac, say so
# if the copy has drifted. A warning only: a fresh clone has no kit.
KIT_SYNC="${HOME}/Code/Claude/claude-mac-kit/scripts/kit-sync.sh"
if [[ -x "${KIT_SYNC}" ]]; then
    "${KIT_SYNC}" --check "$(pwd)" >/dev/null ||
        echo "[build] WARN: Vendor/ClaudeMacKit differs from the kit; run ${KIT_SYNC}"
fi

APP_NAME="XenonDoctor"
APP_DIR="${APP_NAME}.app"
CONFIG="release"
RUN_AFTER=0
for arg in "$@"; do
    case "$arg" in
        debug)   CONFIG="debug" ;;
        release) CONFIG="release" ;;
        --run)   RUN_AFTER=1 ;;
        *) echo "Unknown arg: $arg"; exit 2 ;;
    esac
done

echo "[build] Compiling ${APP_NAME} (${CONFIG})"
swift build -c "${CONFIG}" --product "${APP_NAME}"

BIN_PATH=".build/${CONFIG}/${APP_NAME}"
test -x "${BIN_PATH}" || { echo "[build] FAIL: expected binary missing: ${BIN_PATH}"; exit 1; }

echo "[build] Assembling ${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS"
mkdir -p "${APP_DIR}/Contents/Resources"
cp -f "${BIN_PATH}" "${APP_DIR}/Contents/MacOS/${APP_NAME}"
cp -f Resources/Info.plist "${APP_DIR}/Contents/Info.plist"
# VERSION is the one place the version lives; the bundle and the release tag read it.
VER="$(tr -d '[:space:]' < VERSION)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VER}" "${APP_DIR}/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${VER}" "${APP_DIR}/Contents/Info.plist" 2>/dev/null || true
cp -f Resources/pads.json "${APP_DIR}/Contents/Resources/pads.json"
cp -f CHANGELOG.md "${APP_DIR}/Contents/Resources/CHANGELOG.md"   # what the About page shows
cp -f Resources/beanu-boss.png "${APP_DIR}/Contents/Resources/beanu-boss.png"
if [[ -f Resources/AppIcon.icns ]]; then
    cp -f Resources/AppIcon.icns "${APP_DIR}/Contents/Resources/AppIcon.icns"
fi

# Sign with the household's own certificate when the keychain has it (tools/signing-cert.sh
# makes one), else ad hoc. The certificate is what lets macOS recognise the app as the
# same app after an update, so the Accessibility switch the Undertale row needs stays
# on; an ad-hoc signature changes with every build and the switch silently stops working.
IDENTITY="${XENON_SIGN_IDENTITY:-Xenon Doctor}"
HAVE_CERT=0
security find-identity -v -p codesigning 2>/dev/null | grep -q "\"${IDENTITY}\"" && HAVE_CERT=1
# The widget is signed first and the app around it after. The app runs without it if it fails.
if [[ "${CONFIG}" == "release" ]]; then
    if [[ "${HAVE_CERT}" -eq 1 ]]; then export W_SIGN="${IDENTITY}"; fi
    Widget/build-widget.sh "${APP_DIR}" || { rm -rf "${APP_DIR}/Contents/PlugIns"; echo "[build] WARN: widget not built"; }
fi
if [[ "${HAVE_CERT}" -eq 1 ]]; then
    codesign --force --sign "${IDENTITY}" "${APP_DIR}" >/dev/null 2>&1 || codesign --force --sign - "${APP_DIR}" >/dev/null 2>&1 || true
    echo "[build] signed as ${IDENTITY}"
else
    codesign --force --sign - "${APP_DIR}" >/dev/null 2>&1 || true
    echo "[build] signed ad hoc (no '${IDENTITY}' certificate in the keychain)"
fi

echo "[build] OK -> ${APP_DIR}"

if [[ "${RUN_AFTER}" -eq 1 ]]; then
    pkill -f "${APP_DIR}/Contents/MacOS/${APP_NAME}" 2>/dev/null || true
    sleep 0.3
    open "${APP_DIR}"
fi

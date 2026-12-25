#!/bin/bash
# Build the desktop widget into an app bundle, or draw it to pictures.
#
#   Widget/build-widget.sh <path to .app>      W_SIGN names the certificate, "-" is ad hoc
#   Widget/build-widget.sh --preview <folder>
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "${ROOT}/tools/sdk.sh"
source "${ROOT}/Vendor/ClaudeMacWidget/build.sh"

W_MODULE=XenonDoctorWidget
W_ID=dev.xenondoctor.menubar.widget
W_NAME="Xenon Doctor"
W_VERSION="$(tr -d '[:space:]' < "${ROOT}/VERSION")"
W_WORK="${ROOT}/.build"
W_ICON="${ROOT}/Resources/AppIcon.icns"
W_READS=("/Library/Application Support/XenonDoctor/widget/" "/Library/Application Support/sys-monitor/shared/")
W_INTENTS=("CheckAgain|Check again")
W_SOURCES=(
    "${ROOT}/Widget/PadsWidget.swift"
    "${ROOT}/Sources/XenonDoctor/Model/PadState.swift"
    "${ROOT}/Vendor/ClaudeMacWidget/WidgetParts.swift"
    "${ROOT}/Vendor/ClaudeMacKit/AppCost.swift"
)

if [[ "${1:-}" == "--preview" ]]; then
    widget_preview "${2:?a folder}" "${ROOT}/Widget/Preview.swift"
else
    widget_build "${1:?the path to an .app}"
fi

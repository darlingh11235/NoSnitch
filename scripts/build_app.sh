#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="No Snitch"
BUNDLE_ID="com.nosnitch.app"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
SDK_BUILD="$(xcrun --sdk macosx --show-sdk-build-version 2>/dev/null || sw_vers -buildVersion)"
OS_BUILD="$(sw_vers -buildVersion)"

echo "==> Building NoSnitch and NoSnitchHelper (Release, native arm64 macOS ${SDK_VERSION} SDK)..."
cd "${ROOT_DIR}"
SWIFT_BUILD_FLAGS="${SWIFT_BUILD_FLAGS:-}"
# shellcheck disable=SC2086
swift build -c release --arch arm64 ${SWIFT_BUILD_FLAGS}

# shellcheck disable=SC2086
BIN_DIR="$(swift build -c release --arch arm64 ${SWIFT_BUILD_FLAGS} --show-bin-path)"
MAIN_BIN="${BIN_DIR}/NoSnitch"
HELPER_BIN="${BIN_DIR}/NoSnitchHelper"

if [[ ! -x "${MAIN_BIN}" || ! -x "${HELPER_BIN}" ]]; then
    echo "Error: compiled binaries not found in ${BIN_DIR}" >&2
    exit 1
fi

echo "==> Assembling ${APP_BUNDLE} (SDK: macosx${SDK_VERSION}, Build: ${SDK_BUILD})..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${CONTENTS}/MacOS" "${CONTENTS}/Helpers" "${CONTENTS}/Resources"

cp "${MAIN_BIN}" "${CONTENTS}/MacOS/NoSnitch"
cp "${HELPER_BIN}" "${CONTENTS}/Helpers/NoSnitchHelper"
chmod 755 "${CONTENTS}/MacOS/NoSnitch" "${CONTENTS}/Helpers/NoSnitchHelper"

if [[ ! -f "${ROOT_DIR}/Resources/AppIcon.icns" ]]; then
    echo "==> Generating AppIcon.icns..."
    swift "${ROOT_DIR}/scripts/generate_icon.swift" "${ROOT_DIR}/Resources"
fi
cp "${ROOT_DIR}/Resources/AppIcon.icns" "${CONTENTS}/Resources/AppIcon.icns"

cat > "${CONTENTS}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>BuildMachineOSBuild</key>
    <string>${OS_BUILD}</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>NoSnitch</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>DTCompiler</key>
    <string>com.apple.compilers.llvm.clang.1_0</string>
    <key>DTPlatformBuild</key>
    <string>${SDK_BUILD}</string>
    <key>DTPlatformName</key>
    <string>macosx</string>
    <key>DTPlatformVersion</key>
    <string>${SDK_VERSION}</string>
    <key>DTSDKBuild</key>
    <string>${SDK_BUILD}</string>
    <key>DTSDKName</key>
    <string>macosx${SDK_VERSION}</string>
    <key>DTXcode</key>
    <string>2630</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>UIDesignRequiresCompatibility</key>
    <false/>
</dict>
</plist>
EOF

echo "==> Ad-hoc code signing for local Apple Silicon execution..."
codesign --force --identifier "com.nosnitch.helper" --sign - "${CONTENTS}/Helpers/NoSnitchHelper"
codesign --force --identifier "${BUNDLE_ID}" --sign - "${APP_BUNDLE}"

echo "==> Done! App bundle created at (${SDK_PATH}):"
echo "    ${APP_BUNDLE}"

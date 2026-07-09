#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="${HOME}/Applications"
APP_NAME="WeChatPriorityNotifier.app"
APP_PATH="${INSTALL_DIR}/${APP_NAME}"
BUNDLE_ID="com.user.WechatPriorityNotifier"
EXEC_NAME="WeChatPriorityNotifier"
ENTITLEMENTS="${ROOT_DIR}/packaging/WeChatPriorityNotifier.entitlements"
SIGN_IDENTITY="${WECHAT_PRIORITY_NOTIFIER_CODESIGN_IDENTITY:--}"
USE_TIME_SENSITIVE_ENTITLEMENT="${WECHAT_PRIORITY_NOTIFIER_USE_TIME_SENSITIVE_ENTITLEMENT:-0}"

cd "${ROOT_DIR}"

echo "Building WeChatPriorityNotifierApp (release)..."
swift build -c release --product WeChatPriorityNotifierApp

BINARY="${ROOT_DIR}/.build/release/WeChatPriorityNotifierApp"
if [[ ! -f "${BINARY}" ]]; then
    echo "error: built binary not found at ${BINARY}" >&2
    exit 1
fi

echo "Packaging ${APP_NAME}..."
# Keep the existing bundle directory in place where possible. TCC grants such
# as Full Disk Access are sensitive to app identity/path changes, and deleting
# the bundle can force the user to re-grant permissions during local iteration.
mkdir -p "${APP_PATH}/Contents/MacOS"
mkdir -p "${APP_PATH}/Contents/Resources"

cp "${BINARY}" "${APP_PATH}/Contents/MacOS/${EXEC_NAME}"
chmod 755 "${APP_PATH}/Contents/MacOS/${EXEC_NAME}"

# App icon: generate from source if missing, then copy into the bundle.
ICON_SRC="${ROOT_DIR}/assets/icon-src/AppIcon.icns"
if [[ ! -f "${ICON_SRC}" ]]; then
    echo "App icon not found, generating from assets/icon-src/icon_1024.png..."
    bash "${ROOT_DIR}/scripts/generate-icon.sh" || {
        echo "warning: icon generation failed, app will use default icon" >&2
    }
fi
if [[ -f "${ICON_SRC}" ]]; then
    cp "${ICON_SRC}" "${APP_PATH}/Contents/Resources/AppIcon.icns"
    echo "Icon installed."
fi

cat > "${APP_PATH}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>WeChat Priority Notifier</string>
    <key>CFBundleDisplayName</key><string>WeChat Priority Notifier</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleExecutable</key><string>${EXEC_NAME}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIconName</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <!-- LSUIElement: show as menu bar / background agent, no Dock icon. -->
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Personal use</string>
</dict>
</plist>
PLIST

# Sign the app with a fixed identifier so TCC (Full Disk Access) grants stay
# stable across rebuilds. Adhoc signing with --identifier gives macOS a stable
# code identity even without a developer certificate.
echo "Signing app (identifier=${BUNDLE_ID})..."
codesign_args=(--force --deep --sign "${SIGN_IDENTITY}" --identifier "${BUNDLE_ID}")
if [[ "${USE_TIME_SENSITIVE_ENTITLEMENT}" == "1" ]]; then
    codesign_args+=(--entitlements "${ENTITLEMENTS}")
fi

codesign "${codesign_args[@]}" "${APP_PATH}" 2>/dev/null || {
    echo "warning: codesign failed, the app will still run but TCC grants may not persist across rebuilds" >&2
}

# Refresh LaunchServices so the freshly built app is recognized.
/usr/bin/touch "${APP_PATH}"

cat <<EOF

Built and installed:
  ${APP_PATH}

Next:
  1. Grant Full Disk Access to this app:
     System Settings -> Privacy & Security -> Full Disk Access -> add ${APP_PATH}
     (The app is signed with a fixed identifier ${BUNDLE_ID}; grants persist
     across rebuilds as long as the identifier stays the same.)
  2. Launch it:
     open "${APP_PATH}"
  3. The app auto-starts monitoring on launch. Click the bell icon in the
     menu bar -> Settings to add important contacts.
  4. For Do Not Disturb / Focus mode delivery, open:
     System Settings -> Notifications -> WeChat Priority Notifier
     then allow notifications. Then open System Settings -> Focus -> Do Not
     Disturb (or your active Focus) and add WeChat Priority Notifier to the
     allowed apps.
  5. On first launch it primes the dedupe store with existing records, so it
     only notifies on messages arriving AFTER the app starts.

Note:
  Local ad-hoc signatures cannot carry Apple's restricted time-sensitive
  notification entitlement. If you have a proper signing identity/provisioning
  profile that grants it, rebuild with:
    WECHAT_PRIORITY_NOTIFIER_CODESIGN_IDENTITY="Developer ID Application: ..."
    WECHAT_PRIORITY_NOTIFIER_USE_TIME_SENSITIVE_ENTITLEMENT=1

Re-run this script to rebuild after code changes. The fixed code-signing
identifier keeps your Full Disk Access grant valid across rebuilds.
EOF

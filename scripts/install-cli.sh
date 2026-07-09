#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="${HOME}/Applications/WeChatPriorityNotifier"
INSTALL_BIN="${INSTALL_DIR}/wechat-priority-notifier"

cd "${ROOT_DIR}"
swift build -c release --product wechat-priority-notifier

mkdir -p "${INSTALL_DIR}"
cp ".build/release/wechat-priority-notifier" "${INSTALL_BIN}"
chmod 755 "${INSTALL_BIN}"

cat <<EOF
Installed:
  ${INSTALL_BIN}

Next:
  1. Grant Full Disk Access to this stable executable, or to the terminal/Codex app that launches it.
  2. Restart the terminal/Codex session after changing the permission.
  3. Verify with:
     ${INSTALL_BIN} probe latest-wechat --redacted
EOF

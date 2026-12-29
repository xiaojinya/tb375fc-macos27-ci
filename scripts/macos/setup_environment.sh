#!/usr/bin/env bash
# ==============================================================================
# scripts/macos/setup_environment.sh
# Install user-level Homebrew build dependencies, Rust arm64e/ios targets, and
# Python venv on an Apple Silicon Mac (M1 MacBook Air) without altering system SIP.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
mkdir -p "${ROOT_DIR}/logs"
LOG_FILE="${ROOT_DIR}/logs/macos_setup_$(date +%Y%m%d_%H%M%S).log"
exec > >(tee -a "${LOG_FILE}") 2>&1

echo "[*] Setting up macOS user-space build dependencies..."

if ! command -v xcodebuild >/dev/null 2>&1; then
    echo "[!] ERROR: Full Xcode.app is required (Xcode 16.4+ / Xcode 26 recommended)."
    echo "    Install Xcode from the App Store / Apple Developer, then run:"
    echo "    sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
    exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
    echo "[!] ERROR: Homebrew is not installed. Install Homebrew first from https://brew.sh"
    exit 1
fi

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1
brew install llvm lld mtools dtc cmake ninja pkgconf bison rustup zstd openssl@3 unifdef meson

RUSTUP_BIN="$(brew --prefix rustup)/bin/rustup"
if [[ -x "${RUSTUP_BIN}" ]]; then
    "${RUSTUP_BIN}" default stable
    "${RUSTUP_BIN}" target add aarch64-apple-darwin aarch64-apple-ios
fi

if [[ ! -d "${ROOT_DIR}/.venv-macos" ]]; then
    python3 -m venv "${ROOT_DIR}/.venv-macos"
fi
"${ROOT_DIR}/.venv-macos/bin/pip" install --upgrade pip pyserial==3.5 pytest mako pyyaml

"${SCRIPT_DIR}/check_environment.sh"
echo "[+] macOS setup complete. Log: ${LOG_FILE}"

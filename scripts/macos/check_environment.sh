#!/usr/bin/env bash
# ==============================================================================
# scripts/macos/check_environment.sh
# Verify Apple Silicon / Intel Mac build readiness for UniXNU & NativeMali.
# Does NOT modify macOS system settings.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
mkdir -p "${ROOT_DIR}/logs"
REPORT="${ROOT_DIR}/logs/macos_env_report.md"

echo "[*] Checking macOS host environment..."

MACOS_VER="$(sw_vers -productVersion 2>/dev/null || echo "unknown")"
MACOS_BUILD="$(sw_vers -buildVersion 2>/dev/null || echo "unknown")"
ARCH="$(uname -m)"
XCODE_VER="$(xcodebuild -version 2>/dev/null | tr '\n' ' ' || echo "MISSING")"
IOS_SDK="$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null || echo "MISSING")"
MAC_SDK="$(xcrun --sdk macosx --show-sdk-version 2>/dev/null || echo "MISSING")"
DISK_FREE="$(df -h "${ROOT_DIR}" | awk 'NR==2 {print $4 " available of " $2}')"

BREW_PREFIX=""
if command -v brew >/dev/null 2>&1; then
    BREW_PREFIX="$(brew --prefix)"
fi

{
    echo "# macOS Build Node Environment Report"
    echo ""
    echo "- **Timestamp (UTC)**: \`$(date -u +"%Y-%m-%dT%H:%M:%SZ")\`"
    echo "- **macOS**: ${MACOS_VER} (${MACOS_BUILD}) on \`${ARCH}\`"
    echo "- **Xcode**: ${XCODE_VER}"
    echo "- **SDKs**: macOS SDK \`${MAC_SDK}\` | iPhoneOS SDK \`${IOS_SDK}\`"
    echo "- **Workspace Free Space**: ${DISK_FREE} (Recommended: >= 60 GiB)"
    echo ""
    echo "## Required Tools"
    echo ""
    echo "| Tool | Status | Location |"
    echo "| :--- | :--- | :--- |"
} > "${REPORT}"

MISSING=0
REQUIRED_TOOLS=(git make clang xcodebuild xcrun python3 cmake ninja pkg-config bison mformat mcopy dtc zstd rustc cargo hdiutil diskutil codesign)
for t in "${REQUIRED_TOOLS[@]}"; do
    if command -v "$t" >/dev/null 2>&1; then
        echo "| \`$t\` | FOUND | \`$(command -v "$t")\` |" >> "${REPORT}"
    else
        echo "| \`$t\` | MISSING | - |" >> "${REPORT}"
        MISSING=$((MISSING + 1))
    fi
done

if [[ -n "${BREW_PREFIX}" && -x "${BREW_PREFIX}/opt/llvm/bin/clang" ]]; then
    echo "| \`brew-llvm\` | FOUND | \`${BREW_PREFIX}/opt/llvm/bin/clang\` |" >> "${REPORT}"
else
    echo "| \`brew-llvm\` | MISSING | Install via \`brew install llvm lld\` |" >> "${REPORT}"
    MISSING=$((MISSING + 1))
fi

echo "[+] macOS check written to ${REPORT}"
if [[ "${MISSING}" -gt 0 ]]; then
    echo "[!] ${MISSING} requirement(s) missing on macOS. Run scripts/macos/setup_environment.sh."
    exit 1
fi
echo "[+] macOS node is ready for UniXNU kernel, NativeMali arm64e bundle, and APFS Data seed builds."

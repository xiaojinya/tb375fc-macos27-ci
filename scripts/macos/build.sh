#!/usr/bin/env bash
# ==============================================================================
# scripts/macos/build.sh
# Build XNU kernel, arm64e NativeMali Metal bundle, or APFS Data seed on macOS.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
OUT_DIR="${ROOT_DIR}/out"
LOG_DIR="${ROOT_DIR}/logs"
mkdir -p "${OUT_DIR}" "${LOG_DIR}"

ACTION="kernel"
VARIANT="tianma-macos27"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --action)  ACTION="$2"; shift 2 ;;
        --variant) VARIANT="$2"; shift 2 ;;
        *) echo "Usage: $0 [--action kernel|nativemali-bundle|all] [--variant tianma-macos27|tianma-ipados27|boe-ipados27]"; exit 1 ;;
    esac
done

LOG_FILE="${LOG_DIR}/macos_build_${ACTION}_${VARIANT}_$(date +%Y%m%d_%H%M%S).log"
exec > >(tee -a "${LOG_FILE}") 2>&1

echo "[*] Starting macOS build: action=${ACTION}, variant=${VARIANT}"
"${SCRIPT_DIR}/check_environment.sh"

UNIXNU_DIR="${ROOT_DIR}/upstream/UniXNU"
TIANMA_DIR="${ROOT_DIR}/forks/UniXNU-tb375fc"
BOE_DIR="${ROOT_DIR}/forks/xiaoxin-pad-pro-12.7-2025-ipados27"

if [[ ! -d "${UNIXNU_DIR}" ]]; then
    echo "[*] Cloning upstream UniXNU (missing on remote Mac workspace)..."
    mkdir -p "${ROOT_DIR}/upstream" "${ROOT_DIR}/forks"
    git clone --recurse-submodules https://github.com/UniXNU/UniXNU.git "${UNIXNU_DIR}"
fi
if [[ ! -d "${TIANMA_DIR}" ]]; then
    git clone -b feat/ipados27-nativemali-120hz https://github.com/liimagination/UniXNU-tb375fc.git "${TIANMA_DIR}"
fi
if [[ ! -d "${BOE_DIR}" ]]; then
    git clone https://github.com/yuannengliang/xiaoxin-pad-pro-12.7-2025-ipados27.git "${BOE_DIR}"
fi

build_kernel() {
    cd "${UNIXNU_DIR}"
    case "${VARIANT}" in
        tianma-macos27)
            cat > "${TIANMA_DIR}/board-macos27/local.toml" <<EOF
[[source]]
kind = "soc"
name = "mt6897"
local = "${BOE_DIR}/soc/mt6897"
EOF
            ./unixnu defconfig tb375fc_defconfig -D "${TIANMA_DIR}/board-macos27" --os macos-27
            ./unixnu fetch --os macos-27
            ./unixnu build kernel --os macos-27
            ;;
        boe-ipados27|tianma-ipados27)
            ./unixnu defconfig tb375fc_defconfig -D "${BOE_DIR}"
            ./unixnu fetch
            ./unixnu build kernel
            ;;
    esac
}

build_bundle() {
    echo "[*] Building NativeMali Rust staticlib for arm64-apple-ios..."
    cd "${TIANMA_DIR}/drivers/ipados27-nativemali"
    cargo test --workspace
    cargo build --release --package native-metal-mali-ffi --target aarch64-apple-ios
    cp target/aarch64-apple-ios/release/libnative_metal_mali_ffi.a "${OUT_DIR}/"
    shasum -a 256 "${OUT_DIR}/libnative_metal_mali_ffi.a" | tee "${OUT_DIR}/SHA256SUMS-macos.txt"
}

case "${ACTION}" in
    kernel)            build_kernel ;;
    nativemali-bundle) build_bundle ;;
    all)               build_bundle; build_kernel ;;
    *) echo "[!] Unknown action: ${ACTION}"; exit 1 ;;
esac

echo "[+] macOS build completed. Artifacts in ${OUT_DIR}, log: ${LOG_FILE}"

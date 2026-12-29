#!/usr/bin/env bash
# ==============================================================================
# scripts/linux/build.sh
# Reproducible Linux / WSL2 build driver for Lenovo TB375FC UniXNU components:
#   - tests   : Run UniXNU resolver, XnuPrelink, DarwinBoot, and v20at Python tests
#   - dtb     : Compile TB375FC Tianma & BOE Device Trees (.dtb) + Apple ADT (.adt)
#   - rust    : Test & cross-compile NativeMali Rust GPU stack (aarch64-apple-ios)
#   - kernel  : Run official `./unixnu build kernel` on native ext4 worktree
#   - package : Run official `./unixnu build package` (UniXNU.efi / EDK2)
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
NATIVE_WORKTREE="${UNIXNU_WSL_WORKTREE:-$HOME/lenovo-appleos-work}"
ARTIFACT_DIR="${PROJECT_ROOT}/artifacts/linux"
LOG_DIR="${PROJECT_ROOT}/logs"
mkdir -p "${ARTIFACT_DIR}" "${LOG_DIR}"

TARGET="${1:-tests}"
LOG_FILE="${LOG_DIR}/linux_build_${TARGET}_$(date +%Y%m%d_%H%M%S).log"
exec > >(tee -a "${LOG_FILE}") 2>&1

UNIXNU_DIR="${NATIVE_WORKTREE}/repos/UniXNU"
BOE_DIR="${NATIVE_WORKTREE}/repos/tb375fc-boe"
TIANMA_DIR="${NATIVE_WORKTREE}/repos/UniXNU-tb375fc"

if [[ ! -d "${UNIXNU_DIR}" ]]; then
    echo "[!] Native worktree not initialized at ${UNIXNU_DIR}. Falling back to project root paths..."
    UNIXNU_DIR="${PROJECT_ROOT}/upstream/UniXNU"
    BOE_DIR="${PROJECT_ROOT}/forks/xiaoxin-pad-pro-12.7-2025-ipados27"
    TIANMA_DIR="${PROJECT_ROOT}/forks/UniXNU-tb375fc"
fi

case "${TARGET}" in
    tests)
        echo "[*] Running UniXNU & TB375FC unit test suites..."
        (cd "${UNIXNU_DIR}" && python3 -m unittest discover -s scripts/unixnu -p 'test_*.py' -v)
        (cd "${UNIXNU_DIR}" && python3 -m unittest discover -s kits/XnuPrelink -p 'test_*.py' -v)
        (cd "${BOE_DIR}/scripts/v20at" && python3 -m unittest discover -s . -p 'test_*.py' -v)
        ;;
    dtb)
        echo "[*] Compiling TB375FC Device Trees (Tianma & BOE)..."
        dtc -I dts -O dtb -i "${BOE_DIR}/soc/mt6897/dts" \
            -o "${ARTIFACT_DIR}/tb375fc-tianma-macos27.dtb" \
            "${TIANMA_DIR}/board-macos27/dts/tb375fc.dts"
        dtc -I dts -O dtb -i "${BOE_DIR}/soc/mt6897/dts" \
            -o "${ARTIFACT_DIR}/tb375fc-boe-ipados27.dtb" \
            "${BOE_DIR}/dts/tb375fc.dts"
        dtc -I dts -O dtb -i "${BOE_DIR}/soc/mt6897/dts" \
            -o "${ARTIFACT_DIR}/tb375fc-boe-8g-ipados27.dtb" \
            "${BOE_DIR}/dts/tb375fc-8g.dts"
        sha256sum "${ARTIFACT_DIR}"/*.dtb | tee "${ARTIFACT_DIR}/SHA256SUMS-dtb.txt"
        ;;
    rust)
        echo "[*] Running cargo test & cross-build on NativeMali GPU workspace..."
        (
            cd "${TIANMA_DIR}/drivers/ipados27-nativemali"
            cargo test --workspace
            cargo build --release --package native-metal-mali-ffi --target aarch64-apple-ios
            cp target/aarch64-apple-ios/release/libnative_metal_mali_ffi.a "${ARTIFACT_DIR}/"
            sha256sum "${ARTIFACT_DIR}/libnative_metal_mali_ffi.a"
        )
        ;;
    kernel)
        echo "[*] Configuring & building XNU kernel via official UniXNU Linux flow..."
        (
            cd "${UNIXNU_DIR}"
            ./unixnu defconfig tb375fc_defconfig -D "${BOE_DIR}"
            ./unixnu status
            ./unixnu fetch
            ./unixnu build kernel
        )
        ;;
    package)
        echo "[*] Building UniXNU EDK2 UEFI package (UniXNU.efi)..."
        (
            cd "${UNIXNU_DIR}"
            ./unixnu defconfig tb375fc_defconfig -D "${BOE_DIR}"
            ./unixnu fetch edk2
            ./unixnu build package
        )
        ;;
    *)
        echo "Usage: $0 {tests|dtb|rust|kernel|package}"
        exit 1
        ;;
esac

echo "[+] Target '${TARGET}' finished successfully. Log: ${LOG_FILE}"

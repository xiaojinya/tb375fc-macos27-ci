#!/usr/bin/env bash
# ==============================================================================
# scripts/linux/setup_environment.sh
# Configure WSL2 / Ubuntu 24.04 native ext4 worktree, Python venv, Rust, and
# UniXNU Linux XNU cross-compilation toolchain.
#
# Why native ext4 worktree ($HOME/lenovo-appleos-work)?
# High-frequency compilation (LLVM, XNU, EDK2, Cargo) over DrvFS (/mnt/m or /mnt/c)
# incurs 10x-30x metadata latency. Keeping source/build trees on native WSL2 ext4
# while syncing artifacts/logs back to /mnt/m/... gives near-bare-metal speed.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
LOG_DIR="${PROJECT_ROOT}/logs"
mkdir -p "${LOG_DIR}"

LOG_FILE="${LOG_DIR}/linux_setup_$(date +%Y%m%d_%H%M%S).log"
NATIVE_WORKTREE="${UNIXNU_WSL_WORKTREE:-$HOME/lenovo-appleos-work}"
UNIXNU_TOOLCHAIN="${UNIXNU_TOOLCHAIN:-/opt/unixnu-linux}"
BUILD_XNU_TOOLCHAIN=0

for arg in "$@"; do
    case "$arg" in
        --with-xnu-toolchain) BUILD_XNU_TOOLCHAIN=1 ;;
        *) echo "Usage: $0 [--with-xnu-toolchain]"; exit 1 ;;
    esac
done

exec > >(tee -a "${LOG_FILE}") 2>&1

echo "[*] Setting up WSL2 Ubuntu build environment ($(date -u +"%Y-%m-%dT%H:%M:%SZ"))..."
echo "[*] Windows project root : ${PROJECT_ROOT}"
echo "[*] Native ext4 worktree : ${NATIVE_WORKTREE}"

APT_PACKAGES=(
    git git-lfs patch flex bison bzip2 cpio rsync curl wget ca-certificates
    tcsh unifdef cmake clang lld llvm-dev libclang-dev mtools dosfstools
    build-essential pkg-config ninja-build python3 python3-dev python3-venv
    xz-utils zstd libssl-dev zlib1g-dev libbsd-dev uuid-dev
    device-tree-compiler gcc-aarch64-linux-gnu jq
)

echo "[*] Step 1/4: Installing APT build dependencies..."
sudo apt-get update
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${APT_PACKAGES[@]}"

echo "[*] Step 2/4: Creating native ext4 worktree and Python venv at ${NATIVE_WORKTREE}..."
mkdir -p "${NATIVE_WORKTREE}/"{repos,build,out,cache}
if [[ ! -d "${NATIVE_WORKTREE}/.venv" ]]; then
    python3 -m venv "${NATIVE_WORKTREE}/.venv"
fi
"${NATIVE_WORKTREE}/.venv/bin/pip" install --upgrade pip pyserial==3.5 pytest

echo "[*] Step 3/4: Syncing cloned upstream & TB375FC repositories to native ext4..."
if [[ -d "${PROJECT_ROOT}/upstream/UniXNU/.git" ]]; then
    rsync -a --delete "${PROJECT_ROOT}/upstream/UniXNU/" "${NATIVE_WORKTREE}/repos/UniXNU/"
fi
if [[ -d "${PROJECT_ROOT}/forks/UniXNU-tb375fc/.git" ]]; then
    rsync -a --delete "${PROJECT_ROOT}/forks/UniXNU-tb375fc/" "${NATIVE_WORKTREE}/repos/UniXNU-tb375fc/"
fi
if [[ -d "${PROJECT_ROOT}/forks/xiaoxin-pad-pro-12.7-2025-ipados27/.git" ]]; then
    rsync -a --delete "${PROJECT_ROOT}/forks/xiaoxin-pad-pro-12.7-2025-ipados27/" "${NATIVE_WORKTREE}/repos/tb375fc-boe/"
fi

echo "[*] Step 4/4: Checking UniXNU Linux XNU cross-toolchain (${UNIXNU_TOOLCHAIN})..."
python3 "${NATIVE_WORKTREE}/repos/UniXNU/scripts/linux/setup-toolchain.py" --check

if [[ "${BUILD_XNU_TOOLCHAIN}" -eq 1 ]]; then
    echo "[*] Building patched LLVM/Clang (__builtin_xnu_type_*), cctools-port ld64, mig, iig, and lzfse..."
    sudo python3 "${NATIVE_WORKTREE}/repos/UniXNU/scripts/linux/setup-toolchain.py" "${UNIXNU_TOOLCHAIN}" -j "$(nproc)"
else
    echo "[i] Host dependencies verified! Pass --with-xnu-toolchain to compile /opt/unixnu-linux (~15-30 min)."
fi

"${SCRIPT_DIR}/check_environment.sh"
echo "[+] WSL2 setup complete. Log saved to: ${LOG_FILE}"

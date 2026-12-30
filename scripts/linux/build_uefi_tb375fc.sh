#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="/mnt/m/jinxuemeng-fndrive/codex/pad2macos"
LOG="${REPO_ROOT}/logs/wsl_build_uefi_tb375fc.log"
ART="${REPO_ROOT}/artifacts"
WORK="${HOME}/lenovo-appleos-work/uefi-build"

mkdir -p "$(dirname "$LOG")" "$ART"
exec > >(tee "$LOG") 2>&1

echo "=== [1/4] Stage device & UniXNU framework on native ext4 ($WORK) ==="
rm -rf "$WORK"
mkdir -p "$WORK/tmp"
git -c core.autocrlf=false clone --quiet "${REPO_ROOT}/forks/sdljwk-tb375fc-unixnu-ci" "$WORK/device"
if [ -f "${REPO_ROOT}/patches/tb375fc-12gb-MemoryMapLib.c" ]; then
  echo "Applying 12 GiB Tianma live-verified MemoryMapLib.c override..."
  cp "${REPO_ROOT}/patches/tb375fc-12gb-MemoryMapLib.c" \
     "$WORK/device/uefi-tb375fc/Platforms/Lenovo/tb375fcPkg/Library/MemoryMapLib/MemoryMapLib.c"
fi
git -c core.autocrlf=false clone --quiet "${REPO_ROOT}/upstream/UniXNU" "$WORK/framework"

cd "$WORK/framework"
git remote set-url origin https://github.com/UniXNU/UniXNU.git
FRAMEWORK_REV="$(tr -d '\r\n' < "$WORK/device/ci/framework-revision")"
echo "Pinned FRAMEWORK_REV=${FRAMEWORK_REV}"
if ! git cat-file -e "${FRAMEWORK_REV}^{commit}" 2>/dev/null; then
  git fetch --depth 1 origin "$FRAMEWORK_REV"
fi
git checkout --quiet "$FRAMEWORK_REV"

echo "=== [2/4] Apply prepare-xnu-source.patch & init DarwinBoot submodule ==="
git apply "$WORK/device/patches/framework/prepare-xnu-source.patch"
git submodule update --init --depth 1 drivers/DarwinBoot

export UNIXNU_DEVICE="$WORK/device"
export RUNNER_TEMP="$WORK/tmp"
export DEVICE_DIR="$WORK/device"
export CLANG_BIN="/usr/bin/"

./unixnu defconfig bootstrap_defconfig
./unixnu tree

echo "=== [3/4] Build Mu-Silicium UEFI + Plan A boot.img ==="
bash "$DEVICE_DIR/ci/build-firmware.sh"

echo "=== [4/4] Build Plan B 100MiB BootShim & export artifacts ==="
clang --target=aarch64-none-elf -c -O2 \
  -DFD_BASE=0x40000000 -DFD_SIZE=0x00800000 \
  -DREQUIRES_KERNEL_HEADER=1 -DARM64_IMAGE_SIZE=0x06C00150 \
  -o "$RUNNER_TEMP/BootShim-planB-100m.o" \
  "$DEVICE_DIR/uefi-tb375fc/BootShim/BootShim.S"
llvm-objcopy -O binary "$RUNNER_TEMP/BootShim-planB-100m.o" "$RUNNER_TEMP/BootShim-planB-100m.bin"

FD="$RUNNER_TEMP/Mu-Silicium/Build/tb375fcPkg/DEBUG_CLANGPDB/FV/SILICIUM_UEFI.fd"
cp "$FD" "$ART/SILICIUM_UEFI-12gb.fd"
cp "$FD" "$ART/SILICIUM_UEFI.fd"
cp "$RUNNER_TEMP/BootShim-planB-100m.bin" "$ART/BootShim-planB-100m.bin"
cp "$RUNNER_TEMP/tb375fc-board.dtb" "$ART/tb375fc-board.dtb"

BOOT="$(find "$WORK/framework/out" -type f -name 'boot*.img' -print -quit 2>/dev/null || true)"
if [ -n "$BOOT" ]; then
  cp "$BOOT" "$ART/uefi-boot-12gb.img"
  cp "$BOOT" "$ART/uefi-boot.img"
fi

echo "=== Artifact SHA-256 ==="
sha256sum "$ART/SILICIUM_UEFI-12gb.fd" "$ART/uefi-boot-12gb.img" "$ART/BootShim-planB-100m.bin" "$ART/tb375fc-board.dtb" 2>/dev/null || true
ls -lh "$ART/SILICIUM_UEFI-12gb.fd" "$ART/uefi-boot-12gb.img" "$ART/BootShim-planB-100m.bin" "$ART/tb375fc-board.dtb" 2>/dev/null || true
echo "=== UEFI BUILD COMPLETE ==="

#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="/mnt/m/jinxuemeng-fndrive/codex/pad2macos"
LOG="${REPO_ROOT}/logs/wsl_build_mtkloader.log"
ART="${REPO_ROOT}/artifacts"
WORK="${HOME}/lenovo-appleos-work/loader-build"

mkdir -p "$(dirname "$LOG")" "$ART"
exec > >(tee "$LOG") 2>&1

echo "=== [1/4] Fetch otti83 mt6897-uefi patches (0012-0017) ==="
export GIT_TERMINAL_PROMPT=0
rm -rf "$WORK"
mkdir -p "$WORK"
git -c core.autocrlf=false clone --quiet "${REPO_ROOT}/forks/sdljwk-tb375fc-unixnu-ci" "$WORK/device"
cp -a "$WORK/device/loader-src" "$WORK/loader-src"
cd "$WORK"

git clone --filter=blob:none --sparse --depth 1 https://github.com/otti83/hackiOS-TB375FC-pub.git "$WORK/otti"
git -C "$WORK/otti" sparse-checkout set src/loader-xnu-kernel-mtk-helio/patches/mt6897-uefi
mkdir -p loader-src/uefi/patches
cp "$WORK/otti/src/loader-xnu-kernel-mtk-helio/patches/mt6897-uefi"/001[2-7]-*.patch loader-src/uefi/patches/

echo "=== [2/4] Clone and patch xnu-kernel-mtk-helio ==="
git clone --filter=blob:none --depth 1 https://github.com/oosexgang/xnu-kernel-mtk-helio.git base
cd base
git fetch --depth 1 origin fa0e15fe6a991a0ec28157a934103c65b8f86038 || true
git checkout fa0e15fe6a991a0ec28157a934103c65b8f86038

for p in ../loader-src/patches/*.patch; do
  echo "apply $(basename "$p")"
  git apply --whitespace=nowarn "$p"
done
for p in ../loader-src/uefi/patches/*.patch; do
  echo "apply $(basename "$p")"
  patch -p1 --fuzz=3 --batch < "$p"
done

mkdir -p devices/tb375fc
cp ../loader-src/uefi/devices/tb375fc/board.toml devices/tb375fc/board.toml

echo "=== [3/4] Patch mtkloader for 128MiB UEPL LZMA window ==="
python3 - <<'PY'
p = "loader/mtkloader.c"
s = open(p).read()
old_sz = "#define HAKIOS_LOADER_UEFI_RAMDISK_SIZE  0x4000000ULL"
new_sz = "#define HAKIOS_LOADER_UEFI_RAMDISK_SIZE  0x8000000ULL"
assert old_sz in s, "RAMDISK_SIZE define not found"
s = s.replace(old_sz, new_sz, 1)

needle = "\tstruct pmsg_requests req;\n"
ins = ('\tout("TB375FC Slot-B: direct UEFI boot (128MiB LZMA UEPL)\\n");\n'
       '\tboot_uefi(0x123456789abcdef0ULL);\n')
assert needle in s, "pmsg_requests declaration not found"
s = s.replace(needle, needle + ins, 1)
open(p, "w").write(s)

cp = "loader/chainboot.py"
cs = open(cp).read()
assert "UEPL_MAX = 0x4000000" in cs, "UEPL_MAX not found in chainboot.py"
cs = cs.replace("UEPL_MAX = 0x4000000", "UEPL_MAX = 0x8000000", 1)
open(cp, "w").write(cs)
print("Patched mtkloader.c and chainboot.py successfully")
PY

echo "=== [4/4] Build mtkloader.bin & mtkloader.elf ==="
HAKIOS_BOARD=tb375fc ./loader/build.sh
cp build/loader/mtkloader.bin "$ART/mtkloader-128m.bin"
cp build/loader/mtkloader.elf "$ART/mtkloader-128m.elf"

echo "=== Artifact SHA-256 ==="
sha256sum "$ART/mtkloader-128m.bin" "$ART/mtkloader-128m.elf"
ls -lh "$ART/mtkloader-128m.bin" "$ART/mtkloader-128m.elf"
echo "=== MTKLOADER BUILD COMPLETE ==="

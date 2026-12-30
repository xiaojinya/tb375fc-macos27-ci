#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="/mnt/m/jinxuemeng-fndrive/codex/pad2macos"
LOG="${REPO_ROOT}/logs/wsl_build_macos27_uepl_12gb.log"
ART="${REPO_ROOT}/artifacts"
UEFI_WORK="${HOME}/lenovo-appleos-work/uefi-build"
MU="${UEFI_WORK}/tmp/Mu-Silicium"
EDK2="${UEFI_WORK}/tmp/edk2-202511"
STAGE="${HOME}/lenovo-appleos-work/macos27-uepl-stage"
KERNEL="${ART}/macos27-kernel/payload/kernel.macho"

mkdir -p "$(dirname "$LOG")" "$ART" "$STAGE"
exec > >(tee "$LOG") 2>&1

[ -f "$KERNEL" ] || { echo "ERROR: Missing kernel at $KERNEL"; exit 1; }
[ -d "$MU" ] || { echo "ERROR: Missing Mu-Silicium at $MU"; exit 1; }

echo "=== [1/3] Patch Tb375fcRamDisk with visual beacon + TB37LZMA -> 0x66F00000 & incremental EDK2 build ==="
cp "${REPO_ROOT}/patches/tb375fc-12gb-MemoryMapLib.c" \
   "${MU}/Platforms/Lenovo/tb375fcPkg/Library/MemoryMapLib/MemoryMapLib.c"
cp "${UEFI_WORK}/device/uefi-tb375fc/Platforms/Lenovo/tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.c" \
   "${MU}/Platforms/Lenovo/tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.c"

MU_DIR="${MU}" python3 - <<'PY'
import os, re
from pathlib import Path

mu = Path(os.environ["MU_DIR"])
dsc_path = mu / "Platforms/Lenovo/tb375fcPkg/tb375fc.dsc"
dsc = dsc_path.read_text()
new_dsc = (
    "  tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.inf {\n"
    "    <LibraryClasses>\n"
    "      HobLib|MdePkg/Library/DxeHobLib/DxeHobLib.inf\n"
    "      ExtractGuidedSectionLib|MdePkg/Library/DxeExtractGuidedSectionLib/DxeExtractGuidedSectionLib.inf\n"
    "      NULL|MdeModulePkg/Library/LzmaCustomDecompressLib/LzmaCustomDecompressLib.inf\n"
    "  }\n"
)
dsc_new = re.sub(
    r"  tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk\.inf(\s*\{.*?\})?\n",
    new_dsc,
    dsc,
    count=1,
    flags=re.S,
)
if dsc_new != dsc:
    dsc_path.write_text(dsc_new)

c_path = mu / "Platforms/Lenovo/tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.c"
src = c_path.read_text()
proto = r'''
RETURN_STATUS
EFIAPI
LzmaUefiDecompressGetInfo (
  IN  CONST VOID  *Source,
  IN  UINT32      SourceSize,
  OUT UINT32      *DestinationSize,
  OUT UINT32      *ScratchSize
  );

RETURN_STATUS
EFIAPI
LzmaUefiDecompress (
  IN CONST VOID  *Source,
  IN UINTN       SourceSize,
  IN OUT VOID    *Destination,
  IN OUT VOID    *Scratch
  );

#define TB375FC_LZMA_MAGIC      0x414D5A4C37334254ULL  /* "TB37LZMA" */
#define TB375FC_RAMDISK_MAX_SZ  0x09000000ULL          /* 144 MiB at 0x66F00000 */
#define TB375FC_PLANB_MAX_COMP  0x03DFFF00ULL

STATIC
VOID
PaintTopBand (
  IN UINT32  Color
  )
{
  volatile UINT32 *Fb = (volatile UINT32 *)(UINTN)0xFC16F000ULL;
  for (UINTN i = 0; i < (2944U * 32U); i++) {
    Fb[i] = Color;
  }
}

STATIC
BOOLEAN
TryDecompressPlanBLzma (
  VOID
  )
{
  CONST UINT64  *Hdr = (CONST UINT64 *)(UINTN)TB375FC_PLANB_BASE;
  UINT64        CompSize;
  CONST VOID    *Src;
  UINT32        DestSize;
  UINT32        ScratchSize;
  VOID          *Scratch;
  RETURN_STATUS Status;

  if (Hdr[0] != TB375FC_LZMA_MAGIC) {
    return FALSE;
  }

  PaintTopBand (0xFFFFFF00U); /* Yellow: found TB37LZMA, starting decompress */

  CompSize = Hdr[1];
  if ((CompSize < 16ULL) || (CompSize > TB375FC_PLANB_MAX_COMP)) {
    PaintTopBand (0xFFFF0000U); /* Red: bad size */
    return FALSE;
  }

  Src = (CONST VOID *)(UINTN)(TB375FC_PLANB_BASE + 16ULL);
  Status = LzmaUefiDecompressGetInfo (Src, (UINT32)CompSize, &DestSize, &ScratchSize);
  if (RETURN_ERROR (Status) || (DestSize == 0) || ((UINT64)DestSize > TB375FC_RAMDISK_MAX_SZ)) {
    PaintTopBand (0xFFFF0000U);
    return FALSE;
  }

  Scratch = AllocatePool (ScratchSize);
  if (Scratch == NULL) {
    PaintTopBand (0xFFFF0000U);
    return FALSE;
  }

  Status = LzmaUefiDecompress (Src, (UINTN)CompSize, (VOID *)(UINTN)TB375FC_RAMDISK_BASE, Scratch);
  FreePool (Scratch);
  if (RETURN_ERROR (Status)) {
    PaintTopBand (0xFFFF0000U);
    return FALSE;
  }

  PaintTopBand (0xFF00FF00U); /* Green: 144 MiB FAT32 decompressed OK */
  return TRUE;
}
'''
def_anchor = '#define TB375FC_LABEL          "TB375FC"'
call_anchor = "  if (IsPayloadFat ((UINTN)TB375FC_PLANB_BASE, &Size)) {"
assert def_anchor in src and call_anchor in src
src = src.replace(def_anchor, def_anchor + "\n" + proto, 1)
src = src.replace(call_anchor, "  TryDecompressPlanBLzma ();\n\n" + call_anchor, 1)
c_path.write_text(src)
print("Patched Tb375fcRamDisk.c with visual beacon + TB37LZMA")
PY

TREE="${UEFI_WORK}/framework/out/tb375fc/ipados-27.0.1-24A446/bootstrap/tree"
export WORKSPACE="${MU}"
export CONF_PATH="${UEFI_WORK}/framework/out/tb375fc/ipados-27.0.1-24A446/bootstrap/edk2-conf"
export EDK_TOOLS_PATH="${EDK2}/BaseTools"
export PACKAGES_PATH="${MU}:${MU}/Platforms/Lenovo:${MU}/Silicon/MediaTek:${MU}/Silicon/Silicium:${TREE}/package:${TREE}/drivers/DarwinBoot:${EDK2}:${MU}/Common/Mu:${MU}/Common/Mu_OEM_Sample"
export CLANGPDB_BIN="/usr/bin/"
export PYTHON_COMMAND="python3"
export PATH="${EDK2}/BaseTools/BinWrappers/PosixLike:${PATH}"

cd "$MU"
build -p Platforms/Lenovo/tb375fcPkg/tb375fc.dsc \
  -a AARCH64 -b DEBUG -t CLANGPDB -n 6 \
  -D FD_BASE=0x40000000 -D FD_SIZE=0x800000 -D FD_BLOCKS=2048 -D DEVICE_MODEL=TB375FC

FD="${MU}/Build/tb375fcPkg/DEBUG_CLANGPDB/FV/SILICIUM_UEFI.fd"
DTB="${ART}/tb375fc-board-12gb.dtb"
cp "$FD" "${ART}/SILICIUM_UEFI-12gb-lzma.fd"

echo "=== [2/3] Extract compact TB37LZMA payload (NO 38 MiB zero padding!) ==="
COMP_BIN="${STAGE}/payload-lzma-compact.bin"
python3 - <<PY
import struct
from pathlib import Path

slot = Path("${STAGE}/payload-lzma-62m.bin").read_bytes()
assert slot[:8] == b"TB37LZMA"
comp_sz = struct.unpack_from("<Q", slot, 8)[0]
# Pad only to 4 KiB alignment (NOT 62 MiB!)
raw_len = 16 + comp_sz
aligned_len = (raw_len + 4095) & ~4095
compact = slot[:raw_len] + b"\x00" * (aligned_len - raw_len)
Path("${COMP_BIN}").write_bytes(compact)
print(f"Compact TB37LZMA payload: {len(compact)} bytes ({len(compact)/1048576:.2f} MiB)")
PY

echo "=== [3/3] Pack compact 31.4 MiB stream -> macos27-xnu-boot-12gb.img ==="
SHIM_SIZE=$((0x150))
FD_SIZE=$((0x800000))
PAY_SIZE=$(wc -c < "$COMP_BIN")
STREAM_SIZE=$((SHIM_SIZE + FD_SIZE + PAY_SIZE))
echo "Total decompressed stream: $STREAM_SIZE bytes ($((STREAM_SIZE / 1048576)) MiB)"

clang --target=aarch64-none-elf -c \
  -DFD_BASE=0x40000000 -DFD_SIZE="$FD_SIZE" \
  -DREQUIRES_KERNEL_HEADER=1 -DARM64_IMAGE_SIZE="$STREAM_SIZE" \
  "${UEFI_WORK}/device/uefi-tb375fc/BootShim/BootShim.S" -o "${STAGE}/shim.o"
llvm-objcopy -O binary "${STAGE}/shim.o" "${STAGE}/shim.bin"

python3 - <<PY
import gzip
from pathlib import Path

shim = Path("${STAGE}/shim.bin").read_bytes()
fd = Path("${FD}").read_bytes()
pay = Path("${COMP_BIN}").read_bytes()
dtb = Path("${DTB}").read_bytes()
gz = gzip.compress(shim + fd + pay, compresslevel=1, mtime=0)
Path("${STAGE}/Image.gz-dtb").write_bytes(gz + dtb)
print(f"Packed compact Image.gz-dtb: gzip={len(gz)} bytes ({len(gz)/1048576:.2f} MiB) + dtb={len(dtb)} bytes")
PY

: > "${STAGE}/empty"
OUT_BOOT="${ART}/macos27-xnu-boot-12gb.img"
python3 "${MU}/Resources/Scripts/mkbootimg.py" \
  --kernel "${STAGE}/Image.gz-dtb" \
  --ramdisk "${STAGE}/empty" \
  --header_version 4 \
  --pagesize 4096 \
  --base 0x40000000 \
  --kernel_offset 0 \
  --ramdisk_offset 0x26f00000 \
  --tags_offset 0x07c80000 \
  --cmdline "" \
  -o "$OUT_BOOT"

sz=$(wc -c < "$OUT_BOOT")
echo "macos27-xnu-boot-12gb.img size: $sz bytes ($((sz / 1048576)) MiB)"
sha256sum "$OUT_BOOT"
echo "=== COMPACT BUILD COMPLETE ==="

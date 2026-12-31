#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="/mnt/m/jinxuemeng-fndrive/codex/pad2macos"
LOG="${REPO_ROOT}/logs/wsl_build_vendor_boot_macos27_12gb.log"
ART="${REPO_ROOT}/artifacts"
UEFI_WORK="${HOME}/lenovo-appleos-work/uefi-build"
MU="${UEFI_WORK}/tmp/Mu-Silicium"
EDK2="${UEFI_WORK}/tmp/edk2-202511"
FW_SCRIPTS="${UEFI_WORK}/framework/scripts"
DARWINBOOT_SRC="${HOME}/lenovo-appleos-work/macos27-build/framework/drivers/DarwinBoot/DarwinBootPkg/Driver"
TREE_DARWINBOOT="${UEFI_WORK}/framework/out/tb375fc/ipados-27.0.1-24A446/bootstrap/tree/drivers/DarwinBoot/DarwinBootPkg/Driver"
STAGE="${HOME}/lenovo-appleos-work/vendor-boot-macos27-12gb"

FORK_IPADOS="${REPO_ROOT}/forks/xiaoxin-pad-pro-12.7-2025-ipados27"
STOCK_VBOOT="${REPO_ROOT}/backups/tb375fc-stock-backup/partitions/vendor_boot_a_091_stock.img"
KERNEL_MACHO="${ART}/macos27-kernel/payload/kernel.macho"
DTS_12GB="${REPO_ROOT}/patches/tb375fc-12gb.dts"
MEMMAP_12GB="${REPO_ROOT}/patches/tb375fc-12gb-MemoryMapLib.c"
SPFLASH_DIR="/mnt/c/SPFlashToolV6_TB375FC"

OUT_BOOT="${ART}/uefi-boot-12gb-vboot.img"
OUT_VBOOT="${ART}/vendor_boot-macos27-12gb.img"

mkdir -p "$(dirname "$LOG")" "$ART" "$STAGE" "$SPFLASH_DIR"
exec > >(tee "$LOG") 2>&1

for req in "$STOCK_VBOOT" "$KERNEL_MACHO" "$DTS_12GB" "$MEMMAP_12GB" "$MU" "$EDK2"; do
  [ -e "$req" ] || { echo "ERROR: Missing required input: $req"; exit 1; }
done

echo "=== [1/4] Task 2: Configure Mu-Silicium for 12 GiB + clean Tb375fcRamDisk + 256 MiB DarwinBoot ==="
cp "$MEMMAP_12GB" \
   "${MU}/Platforms/Lenovo/tb375fcPkg/Library/MemoryMapLib/MemoryMapLib.c"

mkdir -p "${MU}/Platforms/Lenovo/tb375fcPkg/Drivers/Tb375fcRamDisk"
cp "${UEFI_WORK}/device/uefi-tb375fc/Platforms/Lenovo/tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.c" \
   "${MU}/Platforms/Lenovo/tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.c"
cp "${UEFI_WORK}/device/uefi-tb375fc/Platforms/Lenovo/tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.inf" \
   "${MU}/Platforms/Lenovo/tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.inf"

if [ -d "$DARWINBOOT_SRC" ] && [ -d "$TREE_DARWINBOOT" ]; then
  echo "Updating bootstrap tree DarwinBoot from macos27-build (KERNEL_LIMIT = SIZE_256MB + PoC Entry.S)..."
  cp -a "${DARWINBOOT_SRC}/." "${TREE_DARWINBOOT}/"
fi

MU_DIR="$MU" python3 - <<'PY'
import os, re
from pathlib import Path

mu = Path(os.environ["MU_DIR"])

# 1. Restore clean Tb375fcRamDisk.inf in tb375fc.dsc (without UniXNURamDiskDxe or LZMA overrides).
dsc_path = mu / "Platforms/Lenovo/tb375fcPkg/tb375fc.dsc"
dsc = dsc_path.read_text()
clean_dsc = "  tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.inf\n"
if "tb375fcPkg/Drivers/UniXNURamDiskDxe/UniXNURamDiskDxe.inf" in dsc:
    dsc = re.sub(
        r"  tb375fcPkg/Drivers/UniXNURamDiskDxe/UniXNURamDiskDxe\.inf(\s*\{.*?\})?\n",
        clean_dsc,
        dsc,
        count=1,
        flags=re.S,
    )
elif "tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.inf" in dsc:
    dsc = re.sub(
        r"  tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk\.inf(\s*\{.*?\})?\n",
        clean_dsc,
        dsc,
        count=1,
        flags=re.S,
    )
else:
    raise RuntimeError("Could not find RamDisk INF in tb375fc.dsc")
dsc_path.write_text(dsc)

# 2. Restore Tb375fcRamDisk.inf in tb375fc.fdf and included APRIORI.inc / DXE.inc.
for rel in (
    "Platforms/Lenovo/tb375fcPkg/tb375fc.fdf",
    "Platforms/Lenovo/tb375fcPkg/Include/APRIORI.inc",
    "Platforms/Lenovo/tb375fcPkg/Include/DXE.inc",
):
    p = mu / rel
    if p.is_file():
        txt = p.read_text()
        txt_new = txt.replace(
            "tb375fcPkg/Drivers/UniXNURamDiskDxe/UniXNURamDiskDxe.inf",
            "tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.inf",
        )
        if txt_new != txt:
            p.write_text(txt_new)
            print(f"Restored {rel}")
PY

echo "=== [2/4] Task 2: Build SILICIUM_UEFI.fd (8 MiB), DarwinBoot.efi, and Plan A uefi-boot-12gb-vboot.img ==="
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
FD_SZ=$(wc -c < "$FD")
[ "$FD_SZ" -eq 8388608 ] || { echo "ERROR: Unexpected SILICIUM_UEFI.fd size: $FD_SZ"; exit 1; }

DARWINBOOT_EFI="${MU}/Build/tb375fcPkg/DEBUG_CLANGPDB/AARCH64/DarwinBootPkg/Driver/DarwinBoot/OUTPUT/DarwinBoot.efi"
[ -f "$DARWINBOOT_EFI" ] || DARWINBOOT_EFI="${MU}/Build/tb375fcPkg/DEBUG_CLANGPDB/AARCH64/DarwinBoot.efi"
[ -f "$DARWINBOOT_EFI" ] || { echo "ERROR: DarwinBoot.efi not found in Build/"; exit 1; }
cp "$DARWINBOOT_EFI" "${STAGE}/DarwinBoot.efi"

# Build BootShim with ARM64_IMAGE_SIZE=0x800150 (0x150 shim + 0x800000 FD)
clang --target=aarch64-none-elf -c -O2 \
  -DFD_BASE=0x40000000 -DFD_SIZE=0x00800000 \
  -DREQUIRES_KERNEL_HEADER=1 -DARM64_IMAGE_SIZE=0x800150 \
  -o "${STAGE}/shim-vboot.o" "${MU}/BootShim/BootShim.S"
llvm-objcopy -O binary "${STAGE}/shim-vboot.o" "${STAGE}/shim-vboot.bin"
SHIM_SZ=$(wc -c < "${STAGE}/shim-vboot.bin")
[ "$SHIM_SZ" -eq 336 ] || { echo "ERROR: Unexpected BootShim size: $SHIM_SZ"; exit 1; }

BOARD_DTB="${STAGE}/tb375fc-board-12gb.dtb"
dtc -I dts -O dtb -i "${UEFI_WORK}/device/soc/mt6897/dts" -o "$BOARD_DTB" "$DTS_12GB"
cp "$BOARD_DTB" "${ART}/tb375fc-board-12gb.dtb"

STAGE_DIR="$STAGE" FD_PATH="$FD" DTB_PATH="$BOARD_DTB" python3 - <<'PY'
import gzip, os, struct
from pathlib import Path

stage = Path(os.environ["STAGE_DIR"])
shim = (stage / "shim-vboot.bin").read_bytes()
fd = Path(os.environ["FD_PATH"]).read_bytes()
dtb = Path(os.environ["DTB_PATH"]).read_bytes()

assert len(shim) == 0x150
assert len(fd) == 0x800000
assert shim[56:60] == b"ARM\x64"
assert struct.unpack_from("<QQ", shim, 8) == (0x40000000, 0x800150)

gz = gzip.compress(shim + fd, compresslevel=9, mtime=0)
(stage / "Image-vboot.gz-dtb").write_bytes(gz + dtb)
print(f"Packed Image-vboot.gz-dtb: gzip={len(gz)} B + dtb={len(dtb)} B")
PY

: > "${STAGE}/empty"
python3 "${MU}/Resources/Scripts/mkbootimg.py" \
  --kernel "${STAGE}/Image-vboot.gz-dtb" \
  --ramdisk "${STAGE}/empty" \
  --header_version 4 \
  --pagesize 4096 \
  --base 0x40000000 \
  --kernel_offset 0 \
  --ramdisk_offset 0x26f00000 \
  --tags_offset 0x07c80000 \
  --cmdline "" \
  -o "$OUT_BOOT"

cp "$OUT_BOOT" "${SPFLASH_DIR}/uefi-boot-12gb-vboot.img"

OUT_BOOT_PATH="$OUT_BOOT" STAGE_DIR="$STAGE" FD_PATH="$FD" DTB_PATH="$BOARD_DTB" python3 - <<'PY'
import os, struct, zlib
from pathlib import Path

data = Path(os.environ["OUT_BOOT_PATH"]).read_bytes()
stage = Path(os.environ["STAGE_DIR"])
expected_combined = (stage / "shim-vboot.bin").read_bytes() + Path(os.environ["FD_PATH"]).read_bytes()
expected_dtb = Path(os.environ["DTB_PATH"]).read_bytes()

assert data[:8] == b"ANDROID!"
version = struct.unpack_from("<I", data, 40)[0]
assert version == 4
ksize, rsize, _osv, hsize = struct.unpack_from("<4I", data, 8)
assert rsize == 0
start = 4096 * max(1, -(-hsize // 4096))
kernel = data[start : start + ksize]
unpacker = zlib.decompressobj(16 + zlib.MAX_WBITS)
assert unpacker.decompress(kernel) == expected_combined and unpacker.eof
assert unpacker.unused_data == expected_dtb
print(f"Verified uefi-boot-12gb-vboot.img: {len(data)} bytes (header v{version}, kernel={ksize} B)")
PY

echo "=== [3/4] Task 3: Compile EDK2 LzmaDec.c host verifier ==="
LZMA_SDK="${EDK2}/MdeModulePkg/Library/LzmaCustomDecompressLib/Sdk/C"
VERIFY_LZMADEC="${STAGE}/verify_lzmadec"
cat > "${STAGE}/verify_lzmadec.c" <<'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include "LzmaDec.h"

static void *SzAlloc(ISzAllocPtr p, size_t size) { (void)p; return malloc(size); }
static void SzFree(ISzAllocPtr p, void *address) { (void)p; free(address); }
static ISzAlloc gAlloc = { SzAlloc, SzFree };

int main(int argc, char **argv) {
  if (argc != 3) {
    fprintf(stderr, "usage: %s <in.lzma> <out.raw>\n", argv[0]);
    return 2;
  }
  FILE *fi = fopen(argv[1], "rb");
  if (!fi) { perror("fopen in"); return 1; }
  fseek(fi, 0, SEEK_END);
  long in_total = ftell(fi);
  fseek(fi, 0, SEEK_SET);
  if (in_total < 13) { fprintf(stderr, "too small\n"); return 1; }
  Byte *src = malloc((size_t)in_total);
  if (!src || fread(src, 1, (size_t)in_total, fi) != (size_t)in_total) {
    fprintf(stderr, "read failed\n"); return 1;
  }
  fclose(fi);

  uint64_t out_size = 0;
  for (int i = 0; i < 8; i++) out_size |= ((uint64_t)src[5 + i]) << (8 * i);
  if (out_size == 0 || out_size > (512ULL << 20)) {
    fprintf(stderr, "bad out_size=%llu\n", (unsigned long long)out_size);
    return 1;
  }

  Byte *dst = malloc((size_t)out_size);
  if (!dst) { fprintf(stderr, "oom dst\n"); return 1; }

  SizeT dst_len = (SizeT)out_size;
  SizeT src_len = (SizeT)(in_total - 13);
  ELzmaStatus status = LZMA_STATUS_NOT_SPECIFIED;
  SRes res = LzmaDecode(dst, &dst_len, src + 13, &src_len, src, 5, LZMA_FINISH_END, &status, &gAlloc);
  if (res != SZ_OK || dst_len != (SizeT)out_size) {
    fprintf(stderr, "LzmaDecode failed res=%d status=%d dst_len=%zu want=%llu\n",
            res, (int)status, (size_t)dst_len, (unsigned long long)out_size);
    return 1;
  }

  FILE *fo = fopen(argv[2], "wb");
  if (!fo || fwrite(dst, 1, dst_len, fo) != dst_len) {
    fprintf(stderr, "write failed\n"); return 1;
  }
  fclose(fo);
  free(dst);
  free(src);
  return 0;
}
EOF
clang -O2 -I "$LZMA_SDK" "${STAGE}/verify_lzmadec.c" "${LZMA_SDK}/LzmaDec.c" -o "$VERIFY_LZMADEC"

echo "=== [4/4] Task 3: Build ADT + Inner FAT32 + XnuLz.efi + Outer FAT16 + 64 MiB vendor_boot ==="
export STAGE_DIR="$STAGE"
export BOARD_DTB_PATH="$BOARD_DTB"
export KERNEL_PATH="$KERNEL_MACHO"
export DARWINBOOT_PATH="${STAGE}/DarwinBoot.efi"
export STOCK_VBOOT_PATH="$STOCK_VBOOT"
export OUT_VBOOT_PATH="$OUT_VBOOT"
export SPFLASH_VBOOT_PATH="${SPFLASH_DIR}/vendor_boot-macos27-12gb.img"
export FW_SCRIPTS_DIR="$FW_SCRIPTS"
export FORK_V20AT="${FORK_IPADOS}/scripts/v20at"
export XNULZ_PKG_DIR="${FORK_IPADOS}/uefi/XnuLzPkg"
export VERIFY_LZMADEC_BIN="$VERIFY_LZMADEC"
export MACOS_PROFILE_TOML="${HOME}/lenovo-appleos-work/macos27-build/framework/profiles/os/macos-27.3-26C5035r/profile.toml"
export DARWINBOOT_C_DIR="$TREE_DARWINBOOT"

python3 - <<'PY'
import ctypes
import hashlib
import json
import lzma
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

sys.path.insert(0, os.environ["FW_SCRIPTS_DIR"])
sys.path.insert(0, os.environ["FORK_V20AT"])

from unixnu import devicetree
import adt_helpers
import fat_tool
import pack_vendor_fat

# Ensure AAPL,phandle is emitted alongside phandle/linux,phandle
_orig_hw_props = devicetree.hardware_properties
def _hw_props_with_aapl(entry, handles, base=0):
    props = _orig_hw_props(entry, handles, base)
    for key in ("phandle", "linux,phandle"):
        if key in entry.properties:
            handle = entry.scalar(key)
            if handle and not any(k == "AAPL,phandle" for k, _ in props):
                props.append(("AAPL,phandle", struct.pack("<I", handle)))
            break
    return props
devicetree.hardware_properties = _hw_props_with_aapl

def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()

def lzma_compress_explicit(raw: bytes, dict_size: int = 1 << 20) -> bytes:
    stream = lzma.compress(
        raw,
        format=lzma.FORMAT_ALONE,
        filters=[{"id": lzma.FILTER_LZMA1, "dict_size": dict_size, "lc": 3, "lp": 0, "pb": 2}],
    )
    out = stream[:5] + struct.pack("<Q", len(raw)) + stream[13:]
    assert struct.unpack("<BIQ", out[:13]) == (0x5D, dict_size, len(raw))
    assert lzma.decompress(out, format=lzma.FORMAT_ALONE) == raw
    return out

def fsck_fat_check(img_path: Path, label: str) -> None:
    fsck = shutil.which("fsck.fat") or "/usr/sbin/fsck.fat"
    res = subprocess.run([fsck, "-n", str(img_path)], capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"fsck.fat -n FAILED on {label} ({img_path}):\n{res.stdout}\n{res.stderr}")

stage = Path(os.environ["STAGE_DIR"])
board_dtb = Path(os.environ["BOARD_DTB_PATH"])
kernel_path = Path(os.environ["KERNEL_PATH"])
darwinboot_path = Path(os.environ["DARWINBOOT_PATH"])
stock_vboot = Path(os.environ["STOCK_VBOOT_PATH"])
out_vboot = Path(os.environ["OUT_VBOOT_PATH"])
spflash_vboot = Path(os.environ["SPFLASH_VBOOT_PATH"])
xnulz_pkg_src = Path(os.environ["XNULZ_PKG_DIR"])
verify_lzmadec = Path(os.environ["VERIFY_LZMADEC_BIN"])
profile_toml = Path(os.environ["MACOS_PROFILE_TOML"])
darwinboot_c_dir = Path(os.environ["DARWINBOOT_C_DIR"])

# 1. Generate 12 GiB kernel.macho.adt
adt_cfg = {}
asmb_cfg = None
if profile_toml.is_file():
    prof = tomllib.loads(profile_toml.read_text())
    adt_cfg = json.loads(json.dumps(prof.get("adt", {})))
    asmb_cfg = adt_cfg.get("chosen", {}).pop("asmb", None)

adt_cfg.setdefault("defaults", {}).setdefault("u32", {})["vmm-present"] = 1
adt_cfg.setdefault("defaults", {}).setdefault("u32", {})["sleep-disabled"] = 1
adt_cfg.setdefault("chosen", {}).setdefault("u32", {})["kernel-ctrr-to-be-enabled"] = 0
adt_cfg.setdefault("chosen", {}).setdefault("u32", {})["display-scale"] = 2
adt_cfg.setdefault("chosen", {}).setdefault("u32", {})["display-rotation"] = 270
adt_cfg.setdefault("product", {}).setdefault("string", {}).setdefault("model", "lenovo,tb375fc")
adt_cfg.setdefault("buttons", {}).setdefault("string", {}).update({"compatible": "buttons", "device_type": "buttons"})
adt_cfg.setdefault("buttons", {}).setdefault("strings", {})["button-names"] = ["hold", "voldown", "volup"]
adt_cfg.setdefault("buttons", {}).setdefault("u32", {})["home-button-type"] = 2

board_config = {
    "adt": adt_cfg,
    "payload": {
        "adt": {
            "chip_id": "0x375FC",
            "owned_memory_size": "0x100000000",
            "psci_method": "smc",
            "packed_data_ramdisk": False,
            "persistent_data": False,
        }
    },
}

base_adt = devicetree.generate(
    board_dtb,
    board_config,
    unique_chip_id="0x375FC00000120001",
    data=False,
    trust=False,
    addon=False,
    root_policies=False,
)
tree, end = adt_helpers.parse(base_adt)
assert end == len(base_adt)

if asmb_cfg:
    ch_idx = next(i for i, c in enumerate(tree[1]) if dict(c[0]).get("name", b"").rstrip(b"\0") == b"chosen")
    ch_children = [c for c in tree[1][ch_idx][1] if dict(c[0]).get("name", b"").rstrip(b"\0") != b"asmb"]
    asmb_props = [("name", b"asmb\x00")]
    for k, v in asmb_cfg.get("u64", {}).items():
        asmb_props.append((k, struct.pack("<Q", int(v, 0) if isinstance(v, str) else v)))
    for k, v in asmb_cfg.get("u32", {}).items():
        asmb_props.append((k, struct.pack("<I", int(v, 0) if isinstance(v, str) else v)))
    ch_children.append((asmb_props, []))
    tree[1][ch_idx] = (tree[1][ch_idx][0], ch_children)

# Ensure E/P cluster tags + arm-io nodes (disp0, wlan, bluetooth)
c_idx = next(i for i, c in enumerate(tree[1]) if dict(c[0]).get("name", b"").rstrip(b"\0") == b"cpus")
new_cpus = []
for child in tree[1][c_idx][1]:
    cname = dict(child[0]).get("name", b"").rstrip(b"\0").decode()
    cprops = [(k, v) for k, v in child[0] if k != "cluster-type"]
    if cname in ("cpu0", "cpu1", "cpu2", "cpu3"):
        cprops.append(("cluster-type", struct.pack("<I", ord("E"))))
    elif cname in ("cpu4", "cpu5", "cpu6", "cpu7"):
        cprops.append(("cluster-type", struct.pack("<I", ord("P"))))
    new_cpus.append((cprops, child[1]))
tree[1][c_idx] = (tree[1][c_idx][0], new_cpus)

armio_idx = next(i for i, c in enumerate(tree[1]) if dict(c[0]).get("name", b"").rstrip(b"\0") == b"arm-io")
armio_children = list(tree[1][armio_idx][1])
if not any(dict(ch[0]).get("name", b"").rstrip(b"\0") == b"disp0" for ch in armio_children):
    armio_children.append(([
        ("name", b"disp0\x00"),
        ("device_type", b"display-subsystem\x00"),
        ("compatible", b"tb375fc,display\x00"),
    ], []))
if not any(dict(ch[0]).get("name", b"").rstrip(b"\0") == b"wlan" for ch in armio_children):
    armio_children.append(([
        ("name", b"wlan\x00"),
        ("device_type", b"wlan\x00"),
        ("compatible", b"tb375fc,wlan\x00"),
        ("local-mac-address", bytes([0x02, 0x37, 0x5F, 0xC0, 0x00, 0x01])),
    ], []))
if not any(dict(ch[0]).get("name", b"").rstrip(b"\0") == b"bluetooth" for ch in armio_children):
    armio_children.append(([
        ("name", b"bluetooth\x00"),
        ("device_type", b"bluetooth\x00"),
        ("compatible", b"mediatek,mt6897-bt\x00"),
        ("transport-encoding", struct.pack("<I", 1)),
        ("transport-speed", struct.pack("<I", 3200000)),
        ("local-mac-address", bytes([0x02, 0x37, 0x5F, 0xC0, 0x00, 0x02])),
        ("status", b"okay\x00"),
    ], []))
tree[1][armio_idx] = (tree[1][armio_idx][0], armio_children)

adt = adt_helpers.encode(tree)
assert b"ephemeral-storage" not in adt
adt_path = stage / "kernel.macho.adt"
adt_path.write_bytes(adt)
print(f"Generated 12 GiB macOS 27.3 ADT: {len(adt)} bytes, sha256={sha256_bytes(adt)}")

# 2. Inner FAT32 (TB375FCXNU, 160 MiB)
kernel = kernel_path.read_bytes()
vol_size = 160 << 20
inner_path = stage / "inner.img"
fat_tool.build_fat_image(
    inner_path,
    vol_size,
    "TB375FCXNU",
    [
        ("EFI/UniXNU/kernel.macho", kernel),
        ("EFI/UniXNU/kernel.macho.adt", adt),
    ],
    fat_type=32,
)
fsck_fat_check(inner_path, "inner FAT32")
assert fat_tool.read_fat_file(inner_path, "EFI/UniXNU/kernel.macho") == kernel
assert fat_tool.read_fat_file(inner_path, "EFI/UniXNU/kernel.macho.adt") == adt

inner = bytearray(inner_path.read_bytes())
kernel_off = inner.find(kernel)
assert kernel_off > 0 and inner.find(kernel, kernel_off + 1) == -1
adt_off = inner.find(adt)
assert adt_off > 0 and inner.find(adt, adt_off + 1) == -1
print(f"Inner FAT32 160 MiB verified: kernel_off=0x{kernel_off:x}, adt_off=0x{adt_off:x}")

# 3. Compile XnuLz.efi natively on WSL2
xnulz_build = stage / "xnulz-build"
if xnulz_build.exists():
    shutil.rmtree(xnulz_build)
shutil.copytree(xnulz_pkg_src, xnulz_build / "XnuLzPkg")

(xnulz_build / "XnuLzPkg/Application/XnuLz/Layout.h").write_text(
    "// FAT layout for Lenovo TB375FC 12 GiB macOS 27.3\n"
    "#ifndef XNULZ_LAYOUT_H_\n"
    "#define XNULZ_LAYOUT_H_\n"
    f"#define KNULZ_VOLUME_SIZE {vol_size}ULL\n"
    f"#define KNULZ_KERNEL_OFF  {kernel_off}ULL\n"
    f"#define KNULZ_KERNEL_SIZE {len(kernel)}ULL\n"
    f"#define KNULZ_ADT_OFF     {adt_off}ULL\n"
    f"#define KNULZ_ADT_SIZE    {len(adt)}ULL\n"
    "#endif\n"
)

boot_args = "-v -uketextconsole debug=0x14e timebase-hz=24000000 keepsyms=1 wdt=-1 use_contiguous_hint=0"
xnulz_c = xnulz_build / "XnuLzPkg/Application/XnuLz/XnuLz.c"
c_src = xnulz_c.read_text()
old_args = '#define XNULZ_KERNEL_ARGS    L"-v serial=3 timebase-hz=24000000 keepsyms=1 use_contiguous_hint=0"'
assert old_args in c_src
c_src = c_src.replace(old_args, f'#define XNULZ_KERNEL_ARGS    L"{boot_args}"', 1)
c_src = c_src.replace(
    'Print (L"\\nXNULZ: TB375FC iPadOS27 XNU preloader start\\n");',
    'Print (L"\\nXNULZ: TB375FC 12GiB macOS 27.3 XNU preloader start\\n");',
    1,
)
xnulz_c.write_text(c_src)

edk2_dir = Path(os.environ["EDK2"]) if "EDK2" in os.environ else Path("/root/lenovo-appleos-work/uefi-build/tmp/edk2-202511")
tree_dir = Path(os.environ["FW_SCRIPTS_DIR"]).parent / "out/tb375fc/ipados-27.0.1-24A446/bootstrap/tree"
conf_dir = Path(os.environ["FW_SCRIPTS_DIR"]).parent / "out/tb375fc/ipados-27.0.1-24A446/bootstrap/edk2-conf"

env = dict(os.environ)
env["WORKSPACE"] = str(xnulz_build)
env["PACKAGES_PATH"] = f"{xnulz_build}:{tree_dir / 'package'}:{edk2_dir}"
env["EDK_TOOLS_PATH"] = str(edk2_dir / "BaseTools")
env["CONF_PATH"] = str(conf_dir)
env["CLANGPDB_BIN"] = "/usr/bin/"
env["PYTHON_COMMAND"] = "python3"
env["PATH"] = f"{edk2_dir / 'BaseTools/BinWrappers/PosixLike'}:{env.get('PATH', '')}"

res = subprocess.run(
    ["build", "-a", "AARCH64", "-t", "CLANGPDB", "-b", "RELEASE", "-n", "6", "-p", "XnuLzPkg/XnuLzPkg.dsc"],
    cwd=xnulz_build,
    env=env,
    capture_output=True,
    text=True,
)
if res.returncode != 0:
    raise RuntimeError(f"XnuLz.efi build failed:\n{res.stdout[-3000:]}\n{res.stderr[-2000:]}")

xnulz_efi = xnulz_build / "Build/XnuLzPkg/RELEASE_CLANGPDB/AARCH64/XnuLz.efi"
xnulz = xnulz_efi.read_bytes()
assert (boot_args + "\0").encode("utf-16le") in xnulz
(stage / "XnuLz.efi").write_bytes(xnulz)
print(f"Built XnuLz.efi: {len(xnulz)} bytes (UTF-16LE boot-args verified)")

# 4. Zero kernel bytes in inner.img, compress fatpart.lzma + kernel.lzma, verify via EDK2 LzmaDec.c
inner[kernel_off : kernel_off + len(kernel)] = bytes(len(kernel))
inner_zero = bytes(inner)

fatpart_lzma = lzma_compress_explicit(inner_zero, 1 << 20)
kernel_lzma = lzma_compress_explicit(kernel, 1 << 20)
(stage / "fatpart.lzma").write_bytes(fatpart_lzma)
(stage / "kernel.lzma").write_bytes(kernel_lzma)

for lz_p, expected_bytes, label in (
    (stage / "fatpart.lzma", inner_zero, "fatpart.lzma"),
    (stage / "kernel.lzma", kernel, "kernel.lzma"),
):
    raw_out = stage / f"verify-{label}.raw"
    subprocess.run([str(verify_lzmadec), str(lz_p), str(raw_out)], check=True)
    got_sha = sha256_bytes(raw_out.read_bytes())
    exp_sha = sha256_bytes(expected_bytes)
    assert got_sha == exp_sha, f"LzmaDec.c SHA-256 mismatch on {label}: {got_sha} != {exp_sha}"
    raw_out.unlink()
    print(f"EDK2 LzmaDec.c PASS: {label} ({lz_p.stat().st_size} B -> sha256={exp_sha})")

# 5. Outer FAT16 (TB375FCESP, <= 35 MiB)
darwinboot = darwinboot_path.read_bytes()
cfg_text = """version = 1

[boot]
default = "xnu"
timeout = 3

[ui]
title = "TB375FC 12GiB Tianma macOS 27.3"

[[entry]]
id = "xnu"
title = "macOS 27.3 (TB375FC 12GiB)"
type = "efi"
path = "Payloads/XnuLz.efi"

[[entry]]
id = "reset"
title = "Restart"
type = "action"
action = "reset"

[[entry]]
id = "shutdown"
title = "Power off"
type = "action"
action = "shutdown"
"""
cfg_bytes = cfg_text.encode()
needed_bytes = len(xnulz) + len(darwinboot) + len(fatpart_lzma) + len(kernel_lzma) + len(cfg_bytes)
outer_mib = max(24, (needed_bytes + (3 << 20)) >> 20)
assert outer_mib <= 35, f"outer_mib={outer_mib} MiB exceeds 35 MiB!"

outer_path = stage / "payload.img"
fat_tool.build_fat_image(
    outer_path,
    outer_mib << 20,
    "TB375FCESP",
    [
        ("EFI/UniXNU/unixnu.toml", cfg_bytes),
        ("EFI/UniXNU/Payloads/XnuLz.efi", xnulz),
        ("EFI/UniXNU/Payloads/DarwinBoot.efi", darwinboot),
        ("EFI/UniXNU/Payloads/fatpart.lzma", fatpart_lzma),
        ("EFI/UniXNU/Payloads/kernel.lzma", kernel_lzma),
    ],
    fat_type=16,
)
fsck_fat_check(outer_path, "outer FAT16")
print(f"Built outer FAT16 TB375FCESP: {outer_mib} MiB ({outer_path.stat().st_size} bytes, payload={needed_bytes} bytes)")

# 6. Pack 64 MiB vendor_boot-macos27-12gb.img by replacing PLATFORM fragment (kind == 1)
#    directly with TB375FCESP FAT16 so total vendor_boot ramdisk stays <= 35 MiB.
def pack_replace_platform(stock: bytes, fat: bytes):
    parts = pack_vendor_fat.vendor_boot.parse(stock)
    original_rows = pack_vendor_fat.fragments(parts)
    if pack_vendor_fat.vendor_boot.pack(dict(parts, table_count=0), parts["ramdisk"])[0] != stock:
        raise ValueError("stock vendor_boot did not round-trip byte for byte")
    platform = [i for i, (_, _, kind) in enumerate(original_rows) if kind == 1]
    if len(platform) != 1:
        raise ValueError("expected exactly one PLATFORM fragment")
    if len(fat) < 512 or len(fat) % 512 or fat[510:512] != b"\x55\xaa":
        raise ValueError("expected a whole FAT volume in 512-byte sectors")

    index = platform[0]
    orig_size, orig_start, _ = original_rows[index]
    orig_end = orig_start + orig_size
    ramdisk = parts["ramdisk"]
    padding = bytes(-orig_start % 4)
    replacement = padding + fat
    delta = len(replacement) - orig_size

    table = bytearray(parts["table"])
    for i, (_, offset, _) in enumerate(original_rows):
        if i == index:
            struct.pack_into("<I", table, i * 108, len(replacement))
        elif i > index:
            struct.pack_into("<I", table, i * 108 + 4, offset + delta)

    new_ramdisk = ramdisk[:orig_start] + replacement + ramdisk[orig_end:]
    assert len(new_ramdisk) <= 35 * 1024 * 1024, (
        f"total vendor_boot ramdisk {len(new_ramdisk)} B exceeds 35 MiB MT6897 LK limit!"
    )
    image, layout = pack_vendor_fat.vendor_boot.pack(dict(parts, table=table, table_count=0), new_ramdisk)
    if layout["vbmeta_offset"] + len(parts["vbmeta"]) > len(stock) - 64:
        raise ValueError("new layout overlaps the partition footer")

    result = pack_vendor_fat.vendor_boot.parse(image)
    for key in ("dtb", "bootconfig", "vbmeta", "ramdisk_address"):
        if result[key] != parts[key]:
            raise ValueError(f"{key} changed unexpectedly")
    rows = pack_vendor_fat.fragments(result)
    for i, ((orig_len, orig_off, _), (_, new_off, _)) in enumerate(zip(original_rows, rows)):
        if i == index:
            continue
        if ramdisk[orig_off : orig_off + orig_len] != result["ramdisk"][new_off : new_off + orig_len]:
            raise ValueError(f"non-PLATFORM stock fragment {i} changed")
    fat_offset = orig_start + len(padding)
    assert fat_offset == 0, f"expected fat_offset_in_ramdisk == 0, got {fat_offset}"
    if result["ramdisk"][fat_offset : fat_offset + len(fat)] != fat:
        raise ValueError("FAT readback mismatch")
    return image, dict(
        layout,
        original_fragments=original_rows,
        fragments=rows,
        fat_offset_in_ramdisk=fat_offset,
        fat_bytes=len(fat),
        total_ramdisk_bytes=len(result["ramdisk"]),
        original_vbmeta_preserved=True,
        avb_resigned=False,
    )

stock_bytes = stock_vboot.read_bytes()
fat_bytes = outer_path.read_bytes()
img, report = pack_replace_platform(stock_bytes, fat_bytes)
assert len(img) == len(stock_bytes) == 67108864

out_vboot.write_bytes(img)
shutil.copy2(out_vboot, spflash_vboot)

# 7. Full end-to-end readback + C DarwinBoot check
rb_dir = stage / "readback"
if rb_dir.exists():
    shutil.rmtree(rb_dir)
rb_dir.mkdir()

rb_parts = pack_vendor_fat.vendor_boot.parse(img)
assert len(rb_parts["ramdisk"]) <= 35 * 1024 * 1024
at = report["fat_offset_in_ramdisk"]
assert at == 0
rb_fat = rb_parts["ramdisk"][at : at + len(fat_bytes)]
assert rb_fat == fat_bytes
rb_outer = rb_dir / "payload.img"
rb_outer.write_bytes(rb_fat)
fsck_fat_check(rb_outer, "readback outer FAT16")

for fname in ("XnuLz.efi", "DarwinBoot.efi", "fatpart.lzma", "kernel.lzma"):
    (rb_dir / fname).write_bytes(fat_tool.read_fat_file(rb_outer, f"EFI/UniXNU/Payloads/{fname}"))
assert fat_tool.read_fat_file(rb_outer, "EFI/UniXNU/unixnu.toml") == cfg_bytes

rb_iz_p = rb_dir / "inner-zero.img"
rb_k_p = rb_dir / "kernel.macho"
subprocess.run([str(verify_lzmadec), str(rb_dir / "fatpart.lzma"), str(rb_iz_p)], check=True)
subprocess.run([str(verify_lzmadec), str(rb_dir / "kernel.lzma"), str(rb_k_p)], check=True)
rb_iz = rb_iz_p.read_bytes()
rb_k = rb_k_p.read_bytes()
assert sha256_bytes(rb_k) == sha256_bytes(kernel)

rb_inner = rb_dir / "inner.img"
rb_inner.write_bytes(rb_iz[:kernel_off] + rb_k + rb_iz[kernel_off + len(kernel) :])
fsck_fat_check(rb_inner, "readback inner FAT32")
assert fat_tool.read_fat_file(rb_inner, "EFI/UniXNU/kernel.macho") == kernel
assert fat_tool.read_fat_file(rb_inner, "EFI/UniXNU/kernel.macho.adt") == adt

# DarwinBoot.c offline C verification (ParseKernel + AdtNode)
db_src = (darwinboot_c_dir / "DarwinBoot.c").read_text()
parse_hdr = db_src[db_src.index("STATIC\nEFI_STATUS\nParseKernelHeader (") : db_src.index("STATIC\nBOOLEAN\nAdtNode (")]
adt_node_fn = db_src[db_src.index("STATIC\nBOOLEAN\nAdtNode (") : db_src.index("STATIC\nEFI_STATUS\nGetMap (")]
c_harness = (
    """
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include "WindowSize.h"
typedef uint8_t UINT8; typedef uint32_t UINT32; typedef uint64_t UINT64;
typedef size_t UINTN; typedef int BOOLEAN; typedef char CHAR8; typedef uint64_t EFI_STATUS;
#define STATIC static
#define CONST const
#define VOID void
#define TRUE 1
#define FALSE 0
#define MAX_UINTN SIZE_MAX
#define MAX_UINT64 UINT64_MAX
#define EFI_SUCCESS 0ULL
#define EFI_LOAD_ERROR 1ULL
#define EFI_UNSUPPORTED 3ULL
#define EFI_ERROR(x) ((x) != 0)
#define EFI_PAGE_SIZE 4096ULL
#define EFI_PAGE_MASK 4095ULL
#define SIZE_16KB (16ULL << 10)
#define SIZE_2MB (2ULL << 20)
#define SIZE_32MB (32ULL << 20)
#define SIZE_256MB (256ULL << 20)
#define WINDOW_SIZE SIZE_256MB
#define BLOCK_SIZE SIZE_32MB
#define MAX_SEGMENTS 64
#define DARWIN_INPUT_COUNT 2
#define DARWIN_INPUT_RECORD_SIZE 32
#define ALIGN_VALUE(a,b) (((a)+(b)-1)&~((b)-1))
#define MIN(a,b) (((a)<(b))?(a):(b))
#define MAX(a,b) (((a)>(b))?(a):(b))
#define AsciiStrCmp strcmp
#define CompareMem memcmp
#define CopyMem memcpy
#define ZeroMem(p,n) memset((p),0,(n))
static const void *ScanMem8(const void *p, size_t n, int v) { return memchr(p, v, n); }
static BOOLEAN IsZeroBuffer(const void *p, size_t n) { const UINT8 *b = p; while (n--) { if (*b++) return FALSE; } return TRUE; }
static UINT32 ReadUnaligned32(const UINT32 *p) { UINT32 v; memcpy(&v, p, 4); return v; }
static UINT64 ReadUnaligned64(const UINT64 *p) { UINT64 v; memcpy(&v, p, 8); return v; }
static UINT32 U32(const void *p) { UINT32 v; memcpy(&v, p, 4); return v; }
static UINT64 U64(const void *p) { UINT64 v; memcpy(&v, p, 8); return v; }
#include "PackedRamdisk.h"
typedef struct { UINT64 Address, Size, FileOffset, FileSize; UINT32 Protection; } SEGMENT;
typedef struct { SEGMENT Segments[MAX_SEGMENTS]; UINTN Count; UINT64 Base, End, Entry; } KERNEL;
"""
    + parse_hdr + "\n" + adt_node_fn + """
int check_macos27(const UINT8 *k, UINTN k_sz, const UINT8 *adt, UINTN adt_sz, UINT64 *out_vals) {
    KERNEL kern;
    if (ParseKernel(k, k_sz, &kern) != EFI_SUCCESS) return -1;
    UINTN at = 0, rd_off = MAX_UINTN, tc_off = MAX_UINTN, ad_off = MAX_UINTN, pol_off = MAX_UINTN;
    UINTN ex_off = MAX_UINTN, ex_cap = 0, in_off = MAX_UINTN;
    UINT64 win = 0, floor_addr = 0;
    BOOLEAN keep_packed = FALSE;
    if (!AdtNode(adt, adt_sz, &at, 0, 3, &rd_off, &tc_off, &ad_off, &pol_off, &win, &floor_addr, &keep_packed, &ex_off, &ex_cap, &in_off) || at != adt_sz) return -2;
    if (win != 0x100000000ULL) return -3;
    if (rd_off != MAX_UINTN || tc_off != MAX_UINTN || ad_off != MAX_UINTN || pol_off != MAX_UINTN || keep_packed) return -4;
    out_vals[0] = kern.Base;
    out_vals[1] = kern.End;
    out_vals[2] = kern.Entry;
    out_vals[3] = win;
    return 1;
}
"""
)
with tempfile.TemporaryDirectory(prefix="db-check-", dir=str(stage)) as td:
    tdp = Path(td)
    (tdp / "chk.c").write_text(c_harness)
    subprocess.run(
        ["clang", "-Wall", "-Wextra", "-Werror", "-Wno-unused-function", "-shared", "-fPIC", "-I", str(darwinboot_c_dir), str(tdp / "chk.c"), "-o", str(tdp / "chk.so")],
        check=True,
    )
    lib = ctypes.CDLL(str(tdp / "chk.so"))
    lib.check_macos27.argtypes = [ctypes.c_char_p, ctypes.c_size_t, ctypes.c_char_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_uint64)]
    lib.check_macos27.restype = ctypes.c_int
    vals = (ctypes.c_uint64 * 4)()
    rc = lib.check_macos27(rb_k, len(rb_k), adt, len(adt), vals)
    assert rc == 1, f"DarwinBoot C harness check failed with rc={rc}"
    print(f"DarwinBoot.c C harness PASS: Base=0x{vals[0]:x} End=0x{vals[1]:x} Entry=0x{vals[2]:x} Win=0x{vals[3]:x}")

# Cleanup large intermediate readback files
for p in (rb_iz_p, rb_k_p, rb_inner, inner_path):
    p.unlink(missing_ok=True)

summary = {
    "status": "PASS",
    "outer_mib": outer_mib,
    "needed_outer_bytes": needed_bytes,
    "fatpart_lzma_bytes": len(fatpart_lzma),
    "kernel_lzma_bytes": len(kernel_lzma),
    "xnulz_bytes": len(xnulz),
    "darwinboot_bytes": len(darwinboot),
    "vendor_boot_bytes": len(img),
    "vendor_boot_sha256": sha256_bytes(img),
    "stock_vendor_boot_sha256": sha256_bytes(stock_bytes),
    "fat_offset_in_ramdisk": report["fat_offset_in_ramdisk"],
    "total_ramdisk_bytes": report["total_ramdisk_bytes"],
    "total_ramdisk_mib": round(report["total_ramdisk_bytes"] / (1024 * 1024), 4),
    "fragments": report["fragments"],
}
(stage / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
print(json.dumps(summary, indent=2))
PY

SPFLASH_VBOOT="${SPFLASH_DIR}/vendor_boot-macos27-12gb.img"
echo "=== Final Artifact Verification ==="
ls -l "$STOCK_VBOOT" "$OUT_BOOT" "${SPFLASH_DIR}/uefi-boot-12gb-vboot.img" "$OUT_VBOOT" "$SPFLASH_VBOOT"
sha256sum "$STOCK_VBOOT" "$OUT_BOOT" "${SPFLASH_DIR}/uefi-boot-12gb-vboot.img" "$OUT_VBOOT" "$SPFLASH_VBOOT"
echo "=== ALL DONE ==="

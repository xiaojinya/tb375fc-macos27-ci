#!/usr/bin/env python3
import hashlib
import lzma
import shutil
import struct
import subprocess
import sys
from pathlib import Path

repo = Path("/mnt/m/jinxuemeng-fndrive/codex/pad2macos")
fork = repo / "forks/xiaoxin-pad-pro-12.7-2025-ipados27"
uefi_work = Path.home() / "lenovo-appleos-work/uefi-build"
stage = Path.home() / "lenovo-appleos-work/vendor-boot-macos27-12gb"
kernel_src = repo / "artifacts/macos27-kernel/payload/kernel.macho"
stock_path = repo / "backups/tb375fc-stock-backup/partitions/vendor_boot_a_091_stock.img"
out_path = repo / "artifacts/vendor_boot-macos27-12gb.img"
verify_lzmadec = stage / "verify_lzmadec"

sys.path.insert(0, str(uefi_work / "framework/scripts"))
sys.path.insert(0, str(fork / "scripts/v20at"))
import fat_tool
import pack_vendor_fat

# 1. Binary-patch vc_colors 32bpp entries (column index 2) from 0x00RRGGBB -> 0xFFRRGGBB
#    so MT6897 OVL per-pixel alpha blending renders opaque white/colored XNU console text.
orig_table = [
    (0xFFFFFFFF, 0x00000000, 0x00000000, 0x00000000),  # black
    (0x23232323, 0x7C007C00, 0x00FF0000, 0x3FF00000),  # red
    (0xb9b9b9b9, 0x03e003e0, 0x0000FF00, 0x000FFC00),  # green
    (0x05050505, 0x7FE07FE0, 0x00FFFF00, 0x3FFFFC00),  # yellow
    (0xd2d2d2d2, 0x001f001f, 0x000000FF, 0x000003FF),  # blue
    (0x18181818, 0x7C1F7C1F, 0x00FF00FF, 0x3FF003FF),  # magenta
    (0xb4b4b4b4, 0x03FF03FF, 0x0000FFFF, 0x000FFFFF),  # cyan
    (0x00000000, 0x7FFF7FFF, 0x00FFFFFF, 0x3FFFFFFF),  # white
]
patched_table = [
    (r[0], r[1], r[2] | 0xFF000000, r[3]) for r in orig_table
]
needle = b"".join(struct.pack("<4I", *r) for r in orig_table)
replacement_tbl = b"".join(struct.pack("<4I", *r) for r in patched_table)
assert len(needle) == len(replacement_tbl) == 128

raw_kernel = bytearray(kernel_src.read_bytes())
hits = []
pos = 0
while True:
    idx = raw_kernel.find(needle, pos)
    if idx < 0:
        break
    hits.append(idx)
    raw_kernel[idx : idx + 128] = replacement_tbl
    pos = idx + 128

assert len(hits) >= 1, "vc_colors table not found in kernel.macho!"
kernel_patched = bytes(raw_kernel)
assert len(kernel_patched) == kernel_src.stat().st_size == 142786560
print(f"Patched vc_colors (0x00RRGGBB -> 0xFFRRGGBB) at {len(hits)} offset(s): {[hex(x) for x in hits]}")

# 2. Compress kernel-alpha.lzma with explicit 8-byte uncompressed size for EDK2 LzmaDec.c
stream = lzma.compress(
    kernel_patched,
    format=lzma.FORMAT_ALONE,
    filters=[{"id": lzma.FILTER_LZMA1, "dict_size": 1 << 20, "lc": 3, "lp": 0, "pb": 2}],
)
kernel_lzma = stream[:5] + struct.pack("<Q", len(kernel_patched)) + stream[13:]
assert struct.unpack("<BIQ", kernel_lzma[:13]) == (0x5D, 1 << 20, len(kernel_patched))

kernel_lzma_path = stage / "kernel-alpha.lzma"
kernel_lzma_path.write_bytes(kernel_lzma)

# Verify via EDK2 LzmaDec.c
raw_out = stage / "verify-kernel-alpha.raw"
subprocess.run([str(verify_lzmadec), str(kernel_lzma_path), str(raw_out)], check=True)
got_sha = hashlib.sha256(raw_out.read_bytes()).hexdigest()
exp_sha = hashlib.sha256(kernel_patched).hexdigest()
raw_out.unlink()
assert got_sha == exp_sha, f"LzmaDec mismatch: {got_sha} != {exp_sha}"
print(f"EDK2 LzmaDec.c PASS: kernel-alpha.lzma ({len(kernel_lzma)} B -> sha256={exp_sha[:16]}...)")

# 3. Repack outer FAT16 TB375FCESP reusing verified vc-text=1 XnuLz.efi, DarwinBoot.efi, fatpart.lzma
xnulz = (stage / "XnuLz.efi").read_bytes()
assert "vc-text=1".encode("utf-16le") in xnulz, "XnuLz.efi missing vc-text=1!"
darwinboot = (stage / "DarwinBoot.efi").read_bytes()
fatpart_lzma = (stage / "fatpart.lzma").read_bytes()

cfg_text = """version = 1

[boot]
default = "xnu"
timeout = 3

[ui]
title = "TB375FC 12GiB Tianma macOS 27.3"

[[entry]]
id = "xnu"
title = "macOS 27.3 (TB375FC 12GiB vc-text alpha)"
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
needed = len(xnulz) + len(darwinboot) + len(fatpart_lzma) + len(kernel_lzma) + len(cfg_bytes)
outer_mib = max(24, (needed + (3 << 20)) >> 20)
assert outer_mib <= 35

outer_path = stage / "payload-alpha.img"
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
fsck = shutil.which("fsck.fat") or "/usr/sbin/fsck.fat"
subprocess.run([fsck, "-n", str(outer_path)], check=True)

# 4. Pack 64 MiB vendor_boot-macos27-12gb.img
stock = stock_path.read_bytes()
fat = outer_path.read_bytes()
parts = pack_vendor_fat.vendor_boot.parse(stock)
original_rows = pack_vendor_fat.fragments(parts)
platform = [i for i, (_, _, kind) in enumerate(original_rows) if kind == 1]
assert len(platform) == 1
idx = platform[0]
orig_size, orig_start, _ = original_rows[idx]
orig_end = orig_start + orig_size
ramdisk = parts["ramdisk"]
padding = bytes(-orig_start % 4)
replacement = padding + fat
delta = len(replacement) - orig_size
table = bytearray(parts["table"])
for i, (_, offset, _) in enumerate(original_rows):
    if i == idx:
        struct.pack_into("<I", table, i * 108, len(replacement))
    elif i > idx:
        struct.pack_into("<I", table, i * 108 + 4, offset + delta)

new_ramdisk = ramdisk[:orig_start] + replacement + ramdisk[orig_end:]
assert len(new_ramdisk) <= 35 * 1024 * 1024
image, _ = pack_vendor_fat.vendor_boot.pack(dict(parts, table=table, table_count=0), new_ramdisk)
assert len(image) == len(stock) == 67108864
res = pack_vendor_fat.vendor_boot.parse(image)
assert res["ramdisk"][: len(fat)] == fat

out_path.write_bytes(image)
sha = hashlib.sha256(image).hexdigest()
print(f"OUT={out_path}")
print(f"SIZE={len(image)} total_ramdisk={len(new_ramdisk)} ({len(new_ramdisk) / 1048576:.2f} MiB)")
print(f"SHA256={sha}")

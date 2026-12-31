#!/usr/bin/env python3
import hashlib
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

repo = Path("/mnt/m/jinxuemeng-fndrive/codex/pad2macos")
uefi_work = Path.home() / "lenovo-appleos-work/uefi-build"
stage = Path.home() / "lenovo-appleos-work/vendor-boot-macos27-12gb"
fork = repo / "forks/xiaoxin-pad-pro-12.7-2025-ipados27"
sys.path.insert(0, str(uefi_work / "framework/scripts"))
sys.path.insert(0, str(fork / "scripts/v20at"))
import pack_vendor_fat

boot_p = repo / "artifacts/uefi-boot-12gb-vboot-endofdxe.img"
vboot_p = repo / "artifacts/vendor_boot-macos27-12gb.img"

print("=== 1. File Sizes & SHA-256 ===")
for p in (boot_p, vboot_p):
    b = p.read_bytes()
    print(f"  {p.name}: {len(b)} B  sha256={hashlib.sha256(b).hexdigest()}")

print("=== 2. vendor_boot v4 Parse & Outer FAT16 Readback ===")
vb = vboot_p.read_bytes()
parts = pack_vendor_fat.vendor_boot.parse(vb)
rows = pack_vendor_fat.fragments(parts)
ramdisk = parts["ramdisk"]
print(f"  fragments: {rows}")
print(f"  total_ramdisk: {len(ramdisk)} B ({len(ramdisk)/1048576:.2f} MiB)")
plat_size, plat_off, _ = rows[0]
assert plat_off == 0
outer_fat = ramdisk[:plat_size]
assert outer_fat[510:512] == b"\x55\xaa"

rb = stage / "verify_rb"
if rb.exists():
    shutil.rmtree(rb)
rb.mkdir(parents=True)
outer_img = rb / "outer.img"
outer_img.write_bytes(outer_fat)
fsck = shutil.which("fsck.fat") or "/usr/sbin/fsck.fat"
subprocess.run([fsck, "-n", str(outer_img)], check=True)

for rel in (
    "EFI/UniXNU/unixnu.toml",
    "EFI/UniXNU/Payloads/XnuLz.efi",
    "EFI/UniXNU/Payloads/DarwinBoot.efi",
    "EFI/UniXNU/Payloads/fatpart.lzma",
    "EFI/UniXNU/Payloads/kernel.lzma",
):
    dst = rb / Path(rel).name
    subprocess.run(["mcopy", "-i", str(outer_img), f"::{rel}", str(dst)], check=True)
    print(f"  extracted {rel}: {dst.stat().st_size} B")

print("=== 3. Verify XnuLz.efi boot-args ===")
xnulz = (rb / "XnuLz.efi").read_bytes()
assert "-v serial=0 vc-text=1".encode("utf-16le") in xnulz, "vc-text=1 missing!"
assert "kt_fixed_zones=120".encode("utf-16le") in xnulz, "kt_fixed_zones missing!"
print("  XnuLz.efi UTF-16LE boot-args PASS (-v serial=0 vc-text=1 ...)")

print("=== 4. EDK2 LzmaDec.c Decompress & Verify vc_colors Alpha Patch ===")
vdec = stage / "verify_lzmadec"
subprocess.run([str(vdec), str(rb / "fatpart.lzma"), str(rb / "inner.raw")], check=True)
subprocess.run([str(vdec), str(rb / "kernel.lzma"), str(rb / "kernel.raw")], check=True)
kraw = (rb / "kernel.raw").read_bytes()
assert len(kraw) == 142786560
for off in (0xF2F8, 0x19B9A0):
    black32 = struct.unpack_from("<I", kraw, off + 0 * 16 + 8)[0]
    white32 = struct.unpack_from("<I", kraw, off + 7 * 16 + 8)[0]
    print(f"  vc_colors @ 0x{off:x}: black32=0x{black32:08X} white32=0x{white32:08X}")
    assert black32 == 0xFF000000 and white32 == 0xFFFFFFFF

print("=== 5. Splice Inner FAT32 & fsck.fat -n ===")
layout_h = (stage / "xnulz-build/XnuLzPkg/Application/XnuLz/Layout.h").read_text()
k_off = int(re.search(r"KNULZ_KERNEL_OFF\s+(\d+)", layout_h).group(1))
k_sz = int(re.search(r"KNULZ_KERNEL_SIZE\s+(\d+)", layout_h).group(1))
assert k_sz == len(kraw)
inner = bytearray((rb / "inner.raw").read_bytes())
inner[k_off : k_off + k_sz] = kraw
inner_full = rb / "inner_full.img"
inner_full.write_bytes(inner)
subprocess.run([fsck, "-n", str(inner_full)], check=True)
shutil.rmtree(rb)
print("=== ALL OFFLINE CHECKS PASSED 100% ===")

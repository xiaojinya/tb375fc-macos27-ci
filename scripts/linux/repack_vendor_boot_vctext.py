#!/usr/bin/env python3
import hashlib
import os
import shutil
import struct
import subprocess
import sys
from pathlib import Path

repo = Path("/mnt/m/jinxuemeng-fndrive/codex/pad2macos")
fork = repo / "forks/xiaoxin-pad-pro-12.7-2025-ipados27"
uefi_work = Path.home() / "lenovo-appleos-work/uefi-build"
edk2 = uefi_work / "tmp/edk2-202511"
stage = Path.home() / "lenovo-appleos-work/vendor-boot-macos27-12gb"
stock_path = repo / "backups/tb375fc-stock-backup/partitions/vendor_boot_a_091_stock.img"
out_path = repo / "artifacts/vendor_boot-macos27-12gb.img"

sys.path.insert(0, str(uefi_work / "framework/scripts"))
sys.path.insert(0, str(fork / "scripts/v20at"))
import fat_tool
import pack_vendor_fat

boot_args = (
    "-v serial=0 vc-text=1 debug=0x14e timebase-hz=24000000 keepsyms=1 wdt=-1 "
    "use_contiguous_hint=0 kt_fixed_zones=120 -no_slto_panic "
    "sched_preemption_disable_debug_mode=0 interrupt-masked-debug-mode=0 "
    "validation_disables=0x11040 timeouts_are_fatal=0"
)
print(f"New boot_args ({len(boot_args)} chars): {boot_args}")

# 1. Update XNULZ_KERNEL_ARGS in existing xnulz-build (preserving Layout.h offsets) and rebuild XnuLz.efi
xnulz_build = stage / "xnulz-build"
xnulz_c = xnulz_build / "XnuLzPkg/Application/XnuLz/XnuLz.c"
assert xnulz_c.is_file(), f"Missing {xnulz_c}"

lines = xnulz_c.read_text().splitlines()
replaced = False
for i, line in enumerate(lines):
    if line.startswith("#define XNULZ_KERNEL_ARGS"):
        lines[i] = f'#define XNULZ_KERNEL_ARGS    L"{boot_args}"'
        replaced = True
        break
assert replaced, "Could not find #define XNULZ_KERNEL_ARGS"
xnulz_c.write_text("\n".join(lines) + "\n")

env = os.environ.copy()
env["WORKSPACE"] = str(xnulz_build)
env["CONF_PATH"] = str(uefi_work / "framework/out/tb375fc/ipados-27.0.1-24A446/bootstrap/edk2-conf")
env["EDK_TOOLS_PATH"] = str(edk2 / "BaseTools")
env["PACKAGES_PATH"] = f"{xnulz_build}:{uefi_work / 'framework/out/tb375fc/ipados-27.0.1-24A446/bootstrap/tree/package'}:{edk2}"
env["CLANGPDB_BIN"] = "/usr/bin/"
env["PYTHON_COMMAND"] = "python3"
env["PATH"] = f"{edk2 / 'BaseTools/BinWrappers/PosixLike'}:{env.get('PATH', '')}"

res = subprocess.run(
    ["build", "-a", "AARCH64", "-t", "CLANGPDB", "-b", "RELEASE", "-n", "6", "-p", "XnuLzPkg/XnuLzPkg.dsc"],
    cwd=xnulz_build,
    env=env,
    capture_output=True,
    text=True,
)
if res.returncode != 0:
    raise RuntimeError(f"XnuLz.efi build failed:\n{res.stdout[-2000:]}\n{res.stderr[-2000:]}")

xnulz = (xnulz_build / "Build/XnuLzPkg/RELEASE_CLANGPDB/AARCH64/XnuLz.efi").read_bytes()
assert (boot_args + "\0").encode("utf-16le") in xnulz, "boot_args UTF-16LE not found in XnuLz.efi!"
(stage / "XnuLz.efi").write_bytes(xnulz)
print(f"Built XnuLz.efi: {len(xnulz)} B (vc-text=1 verified)")

# 2. Repack outer FAT16 TB375FCESP reusing verified DarwinBoot.efi, fatpart.lzma, kernel.lzma
darwinboot = (stage / "DarwinBoot.efi").read_bytes()
fatpart_lzma = (stage / "fatpart.lzma").read_bytes()
kernel_lzma = (stage / "kernel.lzma").read_bytes()

cfg_text = """version = 1

[boot]
default = "xnu"
timeout = 3

[ui]
title = "TB375FC 12GiB Tianma macOS 27.3"

[[entry]]
id = "xnu"
title = "macOS 27.3 (TB375FC 12GiB vc-text)"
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

outer_path = stage / "payload-vctext.img"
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

# 3. Replace PLATFORM fragment in stock vendor_boot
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

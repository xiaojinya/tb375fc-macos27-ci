#!/usr/bin/env python3
import hashlib
import shutil
import struct
import subprocess
import sys
from pathlib import Path

repo = Path("/mnt/m/jinxuemeng-fndrive/codex/pad2macos")
fork = repo / "forks/xiaoxin-pad-pro-12.7-2025-ipados27"
stock_path = repo / "backups/tb375fc-stock-backup/partitions/vendor_boot_a_091_stock.img"
out_path = repo / "artifacts/vendor_boot-probe-fat16.img"
stage = Path.home() / "lenovo-appleos-work/vendor-boot-probe"
stage.mkdir(parents=True, exist_ok=True)


sys.path.insert(0, str(Path.home() / "lenovo-appleos-work/uefi-build/framework/scripts"))
sys.path.insert(0, str(fork / "scripts/v20at"))
import fat_tool
import pack_vendor_fat

cfg_text = """version = 1

[boot]
default = "probe"
timeout = 10

[ui]
title = "TB375FC FAT16 PROBE OK (M3 PASS)"

[[entry]]
id = "probe"
title = "PROBE OK - Return to firmware"
type = "action"
action = "exit"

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

probe_fat = stage / "probe-fat16.img"
fat_tool.build_fat_image(
    probe_fat,
    4 << 20,  # 4 MiB FAT16
    "TB375FCESP",
    [
        ("EFI/UniXNU/unixnu.toml", cfg_text.encode()),
        ("EFI/UniXNU/PROBE_OK.txt", b"TB375FC_VENDOR_BOOT_FAT16_PROBE_OK\n"),
    ],
    fat_type=16,
)
subprocess.run(["fsck.fat", "-n", str(probe_fat)], check=True)

stock = stock_path.read_bytes()
fat = probe_fat.read_bytes()
parts = pack_vendor_fat.vendor_boot.parse(stock)
original_rows = pack_vendor_fat.fragments(parts)
platform = [i for i, (_, _, kind) in enumerate(original_rows) if kind == 1]
assert len(platform) == 1, f"expected 1 PLATFORM fragment, got {platform}"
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
image, layout = pack_vendor_fat.vendor_boot.pack(
    dict(parts, table=table, table_count=0), new_ramdisk
)
assert len(image) == len(stock) == 67108864
res = pack_vendor_fat.vendor_boot.parse(image)
assert res["ramdisk"][: len(fat)] == fat

out_path.write_bytes(image)
sha = hashlib.sha256(image).hexdigest()
print(f"OUT={out_path}")
print(f"SIZE={len(image)} total_ramdisk={len(new_ramdisk)} ({len(new_ramdisk) / 1048576:.2f} MiB)")
print(f"SHA256={sha}")

#!/usr/bin/env python3
"""Pack Wave 2 TB375FC macOS 27.3 Graphical Desktop + Mali-G615 PanVK Metal vendor_boot image:
  - Wave 2 XNU kernel (8G RAM expansion + kmem_io=512M + NativeLegacyDisplay 120Hz
    + Tb375fcMaliDriver + Tb375fcDummyEth en0 + Tb375fcPower + kern_exec desktop hook)
  - Combined NGPUADD2 kernel.macho.gpuaddon:
      * bootshim/apfs_boot_util (Run #14 4K-signed)
      * mali_csffw.bin (real tablet Mali-G615 CSF v2.5 MCU firmware, 290,816 B)
      * GPUBundles/NativeAdrenoMetal.bundle/... (arm64e m2v + Mesa PanVK v11, 4K-signed)
  - 5-blob merged TrustCache (3 IPSW + bootshim + panvk-metal)
  - Run #10 2 GiB R/W RAM Data seed (auto-login admin:admin)
  - ADT with darwinboot-memory-size = 0x1E9600000 (~7.65 GiB verified TB375FC window)
  - Full Wave 2 desktop boot-args (mali=4, vm_compressor=2, vm_compression_limit=524288,
    aicr=2500, disp-hz=120, vsync=120, offline-legacy-register=1, offline-legacy-transfer=1, etc.)
"""
import argparse
import hashlib
import lzma
import os
import shutil
import struct
import subprocess
import sys
import zlib
from pathlib import Path

repo = Path("/mnt/m/jinxuemeng-fndrive/codex/pad2macos")
fork = repo / "forks/xiaoxin-pad-pro-12.7-2025-ipados27"
uefi_work = Path.home() / "lenovo-appleos-work/uefi-build"
edk2 = uefi_work / "tmp/edk2-202511"
stage = Path.home() / "lenovo-appleos-work/vendor-boot-macos27-12gb"
run13 = Path.home() / "lenovo-appleos-work/run13-stage"
wave2 = Path.home() / "lenovo-appleos-work/wave2-stage"
stock_path = repo / "backups/tb375fc-stock-backup/partitions/vendor_boot_a_091_stock.img"
out_path = repo / "artifacts/vendor_boot-macos27-12gb.img"
mali_fw_path = repo / "firmware/extracted/tb375fc-unit/vendor_firmware/mali_csffw.bin"
verify_lzmadec = stage / "verify_lzmadec"

sys.path.insert(0, str(uefi_work / "framework/scripts"))
sys.path.insert(0, str(fork / "scripts/v20at"))
import fat_tool
import pack_vendor_fat


def lzma_compress_explicit(raw: bytes, dict_size: int = 1 << 20) -> bytes:
    stream = lzma.compress(
        raw,
        format=lzma.FORMAT_ALONE,
        filters=[{"id": lzma.FILTER_LZMA1, "dict_size": dict_size, "lc": 3, "lp": 0, "pb": 2}],
    )
    out = stream[:5] + struct.pack("<Q", len(raw)) + stream[13:]
    assert struct.unpack("<BIQ", out[:13]) == (0x5D, dict_size, len(raw))
    return out


def pad8(data: bytes) -> bytes:
    rem = len(data) % 8
    return data if rem == 0 else data + bytes(8 - rem)


def unpack_ngpuadd2(blob: bytes) -> list[tuple[str, int, bytes]]:
    assert blob[:8] == b"NGPUADD2"
    count, _, _ = struct.unpack_from("<IIQ", blob, 8)
    off = 24
    items = []
    for _ in range(count):
        plen, mode, raw_len, packed_len = struct.unpack_from("<IIQQ", blob, off)
        off += 24
        rel = blob[off : off + plen].rstrip(b"\0").decode("utf-8")
        off += (plen + 7) & ~7
        packed = blob[off : off + packed_len]
        off += (packed_len + 7) & ~7
        raw = zlib.decompress(packed) if packed_len != raw_len else packed
        assert len(raw) == raw_len
        items.append((rel, mode, raw))
    return items


def pack_ngpuadd2(entries: list[tuple[str, int, bytes]]) -> bytes:
    body = bytearray()
    for rel, mode, data in entries:
        enc = rel.encode("utf-8") + b"\0"
        assert len(enc) <= 160, f"NGPUADD2 path too long: {rel}"
        packed = zlib.compress(data, 6)
        if len(packed) >= len(data):
            packed = data
        body += struct.pack("<IIQQ", len(enc), mode, len(data), len(packed))
        body += pad8(enc)
        body += pad8(packed)
    return b"NGPUADD2" + struct.pack("<IIQ", len(entries), 0, 24 + len(body)) + bytes(body)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--kernel-zip", required=True, type=Path)
    ap.add_argument("--panvk-zip", required=True, type=Path)
    args = ap.parse_args()

    if wave2.exists():
        shutil.rmtree(wave2)
    kz, kout, pz = wave2 / "kz", wave2 / "k-out", wave2 / "pz"
    kz.mkdir(parents=True)
    kout.mkdir(parents=True)
    pz.mkdir(parents=True)

    # 0. Decrypt Wave 2 kernel & unzip PanVK Metal bundle
    print("=== [0/5] Decrypting Wave 2 Kernel & Extracting PanVK Metal Bundle ===")
    subprocess.run(["unzip", "-oq", str(args.kernel_zip), "-d", str(kz)], check=True)
    subprocess.run(["python3", str(repo / "ci/decrypt-artifact.py"), str(kz), str(kout)], check=True)
    kernel_src = kout / "payload/kernel.macho"
    assert kernel_src.is_file()

    subprocess.run(["unzip", "-oq", str(args.panvk_zip), "-d", str(pz)], check=True)
    panvk_bundle = pz / "NativeAdrenoMetal.bundle"
    panvk_tc = (pz / "panvk-metal.trustcache.v2").read_bytes()
    assert panvk_bundle.is_dir() and len(panvk_tc) >= 48

    # 1. Build combined NGPUADD2 addon (apfs_boot_util + mali_csffw.bin + NativeAdrenoMetal.bundle)
    print("=== [1/5] Building Combined NGPUADD2 Addon & 5-Blob TrustCache ===")
    bootshim_dir = run13 / "bootshim"
    addon_entries = unpack_ngpuadd2((bootshim_dir / "kernel.macho.gpuaddon").read_bytes())
    mali_fw = mali_fw_path.read_bytes()
    assert hashlib.sha256(mali_fw).hexdigest() == "4e41030636f730feef28e0dc00c98b9846beb5f98f0dc5836b616509f3d7d46c"
    addon_entries.append(("mali_csffw.bin", 0o644, mali_fw))
    for p in sorted(panvk_bundle.rglob("*")):
        if p.is_file():
            rel = p.relative_to(panvk_bundle).as_posix()
            mode = 0o755 if (p.name == "NativeAdrenoMetal" or p.suffix == ".dylib") else 0o644
            addon_entries.append((f"GPUBundles/NativeAdrenoMetal.bundle/{rel}", mode, p.read_bytes()))
    addon_bytes = pack_ngpuadd2(addon_entries)
    print(f"Combined NGPUADD2 addon: {len(addon_entries)} files, {len(addon_bytes)/1048576:.2f} MiB")

    # 5-blob merged TrustCache (3 IPSW + bootshim + panvk-metal)
    tc3 = (stage / "kernel.macho.trustcache").read_bytes()
    cnt3 = struct.unpack_from("<I", tc3, 0)[0]
    assert cnt3 == 3
    offs3 = [struct.unpack_from("<I", tc3, 4 + i * 4)[0] for i in range(cnt3)]
    blobs = [tc3[offs3[i] : (offs3[i + 1] if i + 1 < cnt3 else len(tc3))] for i in range(cnt3)]
    blobs.append((bootshim_dir / "bootshim.trustcache.v2").read_bytes())
    blobs.append(panvk_tc)
    count = len(blobs)
    cur = 4 + count * 4
    offsets = []
    for b in blobs:
        assert cur % 4 == 0 and len(b) % 4 == 0
        offsets.append(cur)
        cur += len(b)
    tc_bytes = struct.pack(f"<I{count}I", count, *offsets) + b"".join(blobs)
    print(f"5-blob TrustCache ready: {len(tc_bytes)} B")

    # 2. Verify Wave 2 kernel symbols & patch vc_colors Alpha
    print("=== [2/5] Verifying Wave 2 Kernel Symbols & Patching vc_colors Alpha ===")
    nm_out = subprocess.check_output(["llvm-nm", str(kernel_src)], text=True, stderr=subprocess.DEVNULL)
    for sym in (
        "doLockUnlockMedia", "pmap_apply_user_tcr", "lockdown_mode_state_public",
        "_native_source_storage_start", "unixnu_kernel_stack_shift",
        "__ZTV19NativeLegacyDisplay", "_tb375fc_mali_probe",
        "__ZTV14AGXAccelerator", "_tb375fc_agx_accelerator_probe",
        "__ZTV15Tb375fcDummyEth", "tb375fc_power_init",
    ):
        assert sym in nm_out, f"Missing expected Wave 2 symbol: {sym}"
    print("VERIFIED ALL Wave 2 kernel symbols!")

    kbuf = bytearray(kernel_src.read_bytes())
    orig_table = [
        (0xFFFFFFFF, 0x00000000, 0x00000000, 0x00000000),
        (0x23232323, 0x7C007C00, 0x00FF0000, 0x3FF00000),
        (0xB9B9B9B9, 0x03E003E0, 0x0000FF00, 0x000FFC00),
        (0x05050505, 0x7FE07FE0, 0x00FFFF00, 0x3FFFFC00),
        (0xD2D2D2D2, 0x001F001F, 0x000000FF, 0x000003FF),
        (0x18181818, 0x7C1F7C1F, 0x00FF00FF, 0x3FF003FF),
        (0xB4B4B4B4, 0x03FF03FF, 0x0000FFFF, 0x000FFFFF),
        (0x00000000, 0x7FFF7FFF, 0x00FFFFFF, 0x3FFFFFFF),
    ]
    patched_table = [(r[0], r[1], r[2] | 0xFF000000, r[3]) for r in orig_table]
    needle = b"".join(struct.pack("<4I", *r) for r in orig_table)
    replacement_tbl = b"".join(struct.pack("<4I", *r) for r in patched_table)
    pos = 0
    hits = 0
    while True:
        idx = kbuf.find(needle, pos)
        if idx < 0:
            break
        kbuf[idx : idx + 128] = replacement_tbl
        pos = idx + 128
        hits += 1
    assert hits >= 1
    kernel = bytes(kbuf)

    kernel_lzma = lzma_compress_explicit(kernel, 1 << 20)
    kernel_lzma_path = wave2 / "kernel-wave2.lzma"
    kernel_lzma_path.write_bytes(kernel_lzma)
    verify_k = wave2 / "verify-k.raw"
    subprocess.run([str(verify_lzmadec), str(kernel_lzma_path), str(verify_k)], check=True)
    assert hashlib.sha256(verify_k.read_bytes()).hexdigest() == hashlib.sha256(kernel).hexdigest()
    verify_k.unlink()
    print(f"EDK2 LzmaDec.c PASS: kernel-wave2.lzma ({len(kernel_lzma)/1048576:.2f} MiB)")

    # 3. Expand ADT darwinboot-memory-size -> 0x1E9600000 (~7.65 GiB verified TB375FC window)
    print("=== [3/5] Patching ADT darwinboot-memory-size -> 0x1E9600000 ===")
    adt_buf = bytearray((stage / "kernel-run14.macho.adt").read_bytes())
    mi = adt_buf.index(b"darwinboot-memory-size\x00")
    plen, = struct.unpack_from("<I", adt_buf, mi + 32)
    assert plen == 8
    struct.pack_into("<Q", adt_buf, mi + 36, 0x1E9600000)
    adt = bytes(adt_buf)
    print("Patched ADT darwinboot-memory-size = 0x1E9600000")

    # 4. Build inner 224 MiB FAT32 & rebuild XnuLz.efi with Wave 2 desktop boot-args
    print("=== [4/5] Building Inner 224 MiB FAT32 & Rebuilding XnuLz.efi ===")
    seed_bytes = (run13 / "d-out/payload/macos27-data-seed.dbr").read_bytes()
    vol_size = 224 << 20
    inner_path = wave2 / "inner-wave2.img"
    fat_tool.build_fat_image(
        inner_path,
        vol_size,
        "MACOS27ROOT",
        [
            ("EFI/UniXNU/kernel.macho", kernel),
            ("EFI/UniXNU/kernel.macho.adt", adt),
            ("EFI/UniXNU/kernel.macho.trustcache", tc_bytes),
            ("EFI/UniXNU/kernel.macho.gpuaddon", addon_bytes),
            ("EFI/UniXNU/md0-test.dbr", seed_bytes),
        ],
        fat_type=32,
    )
    fsck = shutil.which("fsck.fat") or "/usr/sbin/fsck.fat"
    subprocess.run([fsck, "-n", str(inner_path)], check=True)

    inner = bytearray(inner_path.read_bytes())
    kernel_off = inner.find(kernel[:4096])
    assert kernel_off > 0 and inner[kernel_off : kernel_off + len(kernel)] == kernel
    adt_off = inner.find(adt)
    assert adt_off > 0

    inner[kernel_off : kernel_off + len(kernel)] = bytes(len(kernel))
    inner_zero = bytes(inner)
    fatpart_lzma = lzma_compress_explicit(inner_zero, 1 << 20)
    fatpart_lzma_path = wave2 / "fatpart-wave2.lzma"
    fatpart_lzma_path.write_bytes(fatpart_lzma)
    raw_fp = wave2 / "verify-fp.raw"
    subprocess.run([str(verify_lzmadec), str(fatpart_lzma_path), str(raw_fp)], check=True)
    assert hashlib.sha256(raw_fp.read_bytes()).hexdigest() == hashlib.sha256(inner_zero).hexdigest()
    raw_fp.unlink()
    print(f"EDK2 LzmaDec.c PASS: fatpart-wave2.lzma ({len(fatpart_lzma)/1048576:.2f} MiB)")

    xnulz_build = stage / "xnulz-build"
    (xnulz_build / "XnuLzPkg/Application/XnuLz/Layout.h").write_text(
        "#ifndef XNULZ_LAYOUT_H_\n"
        "#define XNULZ_LAYOUT_H_\n"
        f"#define KNULZ_VOLUME_SIZE {vol_size}ULL\n"
        f"#define KNULZ_KERNEL_OFF  {kernel_off}ULL\n"
        f"#define KNULZ_KERNEL_SIZE {len(kernel)}ULL\n"
        f"#define KNULZ_ADT_OFF     {adt_off}ULL\n"
        f"#define KNULZ_ADT_SIZE    {len(adt)}ULL\n"
        "#endif\n"
    )

    boot_args = (
        "-v serial=0 vc-text=1 debug=0x14e timebase-hz=24000000 keepsyms=1 wdt=-1 "
        "use_contiguous_hint=0 kt_fixed_zones=120 -no_slto_panic "
        "sched_preemption_disable_debug_mode=0 interrupt-masked-debug-mode=0 "
        "validation_disables=0x11040 timeouts_are_fatal=0 "
        "vm_compressor=2 vm_compression_limit=524288 aicr=2500 "
        "mali=4 gpu-addon=1 gpu-bundle-system=1 disp-hz=120 vsync=120 fb-half=2 "
        "offline-legacy-register=1 offline-legacy-gop=1 offline-legacy-pm=1 offline-legacy-phase=4 "
        "offline-legacy-validate=1 offline-legacy-transfer=1 offline-legacy-retire=1 offline-legacy-cpu-present=1 "
        "acm_fastsim=1 apfs-boot-shim=1 tbroot=1 tb_unverified=1 tb_skip_ignition=1 dyld-align16k=1 "
        "tbroot_lba=14400000 tbroot_blocks=3538432 tbroot_uuid=84581E99-85BE-4957-AC53-2947E887B3E4 "
        "tbsys_lba=18000000 tbsys_blocks=712192 tbsys_uuid=6678E466-2F88-4C56-9408-DC7361BAA0BA "
        "offline-apfs-load=1"
    )
    assert len(boot_args) < 960, f"boot_args too long: {len(boot_args)}"
    xnulz_c = xnulz_build / "XnuLzPkg/Application/XnuLz/XnuLz.c"
    lines = xnulz_c.read_text().splitlines()
    for i, line in enumerate(lines):
        if line.startswith("#define XNULZ_KERNEL_ARGS"):
            lines[i] = f'#define XNULZ_KERNEL_ARGS    L"{boot_args}"'
            break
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
        cwd=xnulz_build, env=env, capture_output=True, text=True,
    )
    if res.returncode != 0:
        raise RuntimeError(f"XnuLz.efi build failed:\n{res.stdout[-2000:]}\n{res.stderr[-2000:]}")
    xnulz = (xnulz_build / "Build/XnuLzPkg/RELEASE_CLANGPDB/AARCH64/XnuLz.efi").read_bytes()
    assert (boot_args + "\0").encode("utf-16le") in xnulz

    # 5. Pack outer FAT16 + 64 MiB vendor_boot-macos27-12gb.img
    print("=== [5/5] Packing Outer FAT16 & 64 MiB vendor_boot-macos27-12gb.img ===")
    outer_path = wave2 / "outer-wave2.img"
    darwinboot = (stage / "DarwinBoot.efi").read_bytes()
    fat_tool.build_fat_image(
        outer_path,
        62 << 20,
        "UNIXNULZ",
        [
            ("EFI/BOOT/BOOTAA64.EFI", xnulz),
            ("EFI/UniXNU/DarwinBoot.efi", darwinboot),
            ("EFI/UniXNU/fatpart.lzma", fatpart_lzma),
            ("EFI/UniXNU/kernel.lzma", kernel_lzma),
        ],
        fat_type=16,
    )
    subprocess.run([fsck, "-n", str(outer_path)], check=True)
    outer_bytes = outer_path.read_bytes()
    outer_lzma = lzma_compress_explicit(outer_bytes, 1 << 20)
    print(f"Outer FAT16 LZMA: {len(outer_lzma)/1048576:.2f} MiB (budget 63.5 MiB)")
    assert len(outer_lzma) < int(63.5 * 1024 * 1024), f"Outer LZMA exceeds 63.5 MiB budget: {len(outer_lzma)}"

    pack_vendor_fat.pack_vendor_boot(stock_path, outer_lzma, out_path)
    sha = hashlib.sha256(out_path.read_bytes()).hexdigest()
    print(f"SUCCESS: {out_path} ({out_path.stat().st_size:,} B) SHA-256={sha}")


if __name__ == "__main__":
    main()

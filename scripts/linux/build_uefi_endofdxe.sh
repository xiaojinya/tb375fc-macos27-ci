#!/usr/bin/env bash
set -euo pipefail

REPO="/mnt/m/jinxuemeng-fndrive/codex/pad2macos"
UEFI_WORK="$HOME/lenovo-appleos-work/uefi-build"
MU="$UEFI_WORK/tmp/Mu-Silicium"
EDK2="$UEFI_WORK/tmp/edk2-202511"
TREE="$UEFI_WORK/framework/out/tb375fc/ipados-27.0.1-24A446/bootstrap/tree"

python3 - <<'PY'
from pathlib import Path

p = Path("/root/lenovo-appleos-work/uefi-build/tmp/Mu-Silicium/Platforms/Lenovo/tb375fcPkg/Library/DeviceBootManagerLib/DeviceBootManagerLib.c")
txt = p.read_text()

# Replace the entire tail starting from DeviceBootManagerAfterConsole so there is zero ambiguity.
marker = "EFI_DEVICE_PATH_PROTOCOL **\nEFIAPI\nDeviceBootManagerAfterConsole ("
idx = txt.index(marker)
head = txt[:idx]

tail = """EFI_DEVICE_PATH_PROTOCOL **
EFIAPI
DeviceBootManagerAfterConsole (
  VOID
  )
{
  EFI_STATUS  Status;

  // Run UniXNU AFTER EndOfDxe has been signaled so SecurityStubDxe Defer3rdPartyImageLoad
  // allows loading external EFI payloads (e.g. XnuLz.efi) from TB375FCESP FAT16 RamDisk.
  Status = StartUniXnuApplication ();
  if (EFI_ERROR (Status)) {
    DEBUG ((DEBUG_ERROR, "TB375FC: UniXNU was not started (%r), falling back to BDS\\n", Status));
  }

  return NULL;
}

EFI_DEVICE_PATH_PROTOCOL **
EFIAPI
DeviceBootManagerOnDemandConInConnect (
  VOID
  )
{
  return NULL;
}

VOID
EFIAPI
DeviceBootManagerProcessBootCompletion (
  OUT EFI_BOOT_MANAGER_LOAD_OPTION  *BootOption
  )
{
  return;
}

EFI_STATUS
EFIAPI
DeviceBootManagerPriorityBoot (
  IN OUT EFI_BOOT_MANAGER_LOAD_OPTION  *BootOption
  )
{
  return EFI_SUCCESS;
}

VOID
EFIAPI
DeviceBootManagerUnableToBoot (
  VOID
  )
{
  return;
}

/**
  BDS entry hook: runs before EndOfDxe and before BDS consults BootOrder.
  Do NOT launch UniXNU here (Defer3rdPartyImageLoad rejects non-FV EFI images pre-EndOfDxe).
**/
VOID
EFIAPI
DeviceBootManagerBdsEntry (
  VOID
  )
{
  // Bring-up visual heartbeat: paint rows 16..31 yellow on active scanout 0xFC16F000 at BDS entry.
  {
    volatile UINT32 *Px = (volatile UINT32 *)(UINTN)(0xFC16F000ULL + 2944ULL * 16ULL * 4ULL);
    for (UINTN i = 0; i < 2944U * 16U; i++) {
      Px[i] = 0xFFFFFF00U;
    }
  }
}
"""

new_txt = head + tail
assert new_txt.count("StartUniXnuApplication ();") == 1, "Expected exactly 1 call to StartUniXnuApplication"
after_pos = new_txt.index("DeviceBootManagerAfterConsole (")
call_pos = new_txt.index("StartUniXnuApplication ();")
bds_pos = new_txt.index("DeviceBootManagerBdsEntry (")
assert after_pos < call_pos < bds_pos, "StartUniXnuApplication must be inside DeviceBootManagerAfterConsole!"
p.write_text(new_txt)
print("VERIFIED: StartUniXnuApplication() is ONLY inside DeviceBootManagerAfterConsole() (post-EndOfDxe)!")
PY

export WORKSPACE="$MU"
export CONF_PATH="$UEFI_WORK/framework/out/tb375fc/ipados-27.0.1-24A446/bootstrap/edk2-conf"
export EDK_TOOLS_PATH="$EDK2/BaseTools"
export PACKAGES_PATH="$MU:$MU/Platforms/Lenovo:$MU/Silicon/MediaTek:$MU/Silicon/Silicium:$TREE/package:$TREE/drivers/DarwinBoot:$EDK2:$MU/Common/Mu:$MU/Common/Mu_OEM_Sample"
export CLANGPDB_BIN="/usr/bin/"
export PYTHON_COMMAND="python3"
export PATH="$EDK2/BaseTools/BinWrappers/PosixLike:$PATH"

cd "$MU"
build -p Platforms/Lenovo/tb375fcPkg/tb375fc.dsc \
  -a AARCH64 -b DEBUG -t CLANGPDB -n 6 \
  -D FD_BASE=0x40000000 -D FD_SIZE=0x800000 -D FD_BLOCKS=2048 -D DEVICE_MODEL=TB375FC

python3 - <<'PY'
import gzip, hashlib, struct
from pathlib import Path

ref_boot = Path("/mnt/m/jinxuemeng-fndrive/codex/pad2macos/artifacts/uefi-boot-12gb-vboot.img").read_bytes()
ksize = struct.unpack_from("<I", ref_boot, 8)[0]
kblob = ref_boot[4096 : 4096 + ksize]
dtb_off = kblob.rfind(b"\xd0\x0d\xfe\xed")
assert dtb_off > 0
dtb = kblob[dtb_off:]
raw_ref = gzip.decompress(kblob[:dtb_off])
shim = raw_ref[:0x150]
assert len(shim) == 336 and len(dtb) == 1815

fd = Path("/root/lenovo-appleos-work/uefi-build/tmp/Mu-Silicium/Build/tb375fcPkg/DEBUG_CLANGPDB/FV/SILICIUM_UEFI.fd").read_bytes()
assert len(fd) == 8388608

gz = gzip.compress(shim + fd, compresslevel=9)
kernel = gz + dtb
page = 4096
hdr = bytearray(page)
hdr[0:8] = b"ANDROID!"
struct.pack_into("<I", hdr, 8, len(kernel))
struct.pack_into("<I", hdr, 12, 0)
struct.pack_into("<I", hdr, 16, 0)
struct.pack_into("<I", hdr, 20, 1580)
struct.pack_into("<I", hdr, 40, 4)
struct.pack_into("<I", hdr, 1576, 0)
pad = (-len(kernel)) % page
img = bytes(hdr) + kernel + bytes(pad)
out = Path("/mnt/m/jinxuemeng-fndrive/codex/pad2macos/artifacts/uefi-boot-12gb-vboot-endofdxe.img")
out.write_bytes(img)
print(f"OUT={out}")
print(f"SIZE={len(img)} KERNEL_SIZE={len(kernel)} SHIM={len(shim)} DTB={len(dtb)}")
print(f"SHA256={hashlib.sha256(img).hexdigest()}")
PY

#!/usr/bin/env python3
"""Build TB375FC macOS 27.3 (26C5035r, arm64e) Desktop Kernel Drivers:
  - NativeLegacyDisplay (IOMobileFramebufferLegacy 484-slot 26C5035r ABI + PAC + 120Hz)
  - NativeGOPPresenter + LegacyDisplayGlue26C5035r
  - Tb375fcMaliDriver (Mali-G615 MC5 CSF v11 + GPUEB 1206 MHz + CPUHW)
  - Tb375fcDummyEth (virtual en0 IOEthernetController + IONetworkingFamily bindings)
  - Tb375fcPower (MT6375 charger aicr=2500 + MM8013 battery IOPMPowerSource)

Also supports `--sync-pac <prelinked.macho>` to sync Tb375fcDummyEth's 400 vtable
PAC discriminators against IOEthernetController after XnuPrelink finishes.
"""
import argparse
import importlib.util
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys

# Slots 318/320/361/362 are declared pure-virtual on IOMobileFramebuffer (base of
# IOMobileFramebufferLegacy); callers sign blraa with IOMobileFramebuffer's PAC
# discriminators, NOT IOMobileFramebufferLegacy's ___cxa_pure_virtual!
IOMFB_BASE_PAC_FIXES = {
    318: (0xD5CF, 0xB486),
    320: (0x7DC3, 0xBD70),
    361: (0xF329, 0x358B),
    362: (0xCD03, 0xE1AF),
}

# Verified 26C5035r IOMobileFramebufferLegacy vtable named slots (484 total)
NAMED_LEGACY_SLOTS = {
    290: ("isMainDisplay", "bool isMainDisplay()"),
    294: ("getDotPitch", "IOReturn getDotPitch(uint32_t *pitch)"),
    318: ("setNotifyTagMaskGated", "IOReturn setNotifyTagMaskGated(uint32_t type, void *request, uint32_t mask) = 0"),
    320: ("supportedFrameInfo", "IOReturn supportedFrameInfo(uint32_t, uint32_t *count, char *key, uint32_t *mask) = 0"),
    361: ("factoryPortal", "IOReturn factoryPortal(void *, task_t) = 0"),
    362: ("executeFactoryConfigurations", "IOReturn executeFactoryConfigurations() = 0"),
    365: ("getDisplayDimensions", "void getDisplayDimensions(uint32_t *width, uint32_t *height)"),
    409: ("startHardware", "bool startHardware()"),
    411: ("kickSwapQueue", "void kickSwapQueue()"),
    416: ("completeCurrentSwap", "void completeCurrentSwap()"),
    417: ("validateSwap", "bool validateSwap(const OriginalLegacySwapRequest *request)"),
    423: ("getRefreshAttributes", "bool getRefreshAttributes(uint64_t *words, bool fixed)"),
    428: ("setFrameInfoNotificationState", "IOReturn setFrameInfoNotificationState(void *, bool) = 0"),
    429: ("doSwapInfoNotify", "IOReturn doSwapInfoNotify(void *request, const void *blob) = 0"),
    462: ("collectCompletionReports", "IOReturn collectCompletionReports(uint32_t, void *, uint32_t *count, uint32_t) = 0"),
    463: ("notifyCrcReady", "IOReturn notifyCrcReady(uint32_t) = 0"),
    470: ("cancelSwapsAfterTimeout", "bool cancelSwapsAfterTimeout() = 0"),
    479: ("applyStateRequest", "IOReturn applyStateRequest(const OriginalLegacyStateRequest *request, bool immediate)"),
}

# The pinned driver uses the host-port spellings. Match the macOS declarations
# and their linker symbols when preparing the source for 26C5035r.
DISPLAY_CONTROL_SLOTS = {
    289: ("__ZN25IOMobileFramebufferLegacy18set_display_deviceEj",
          "setDisplayDevice(uint32_t)", "set_display_device(uint32_t)"),
    291: ("__ZN25IOMobileFramebufferLegacy20set_digital_out_modeEjj",
          "setDigitalOutMode(uint32_t colorID,uint32_t timingID)",
          "set_digital_out_mode(uint32_t colorID, uint32_t timingID)"),
    307: ("__ZN25IOMobileFramebufferLegacy15set_gamma_tableEP15IOMFBGammaTable",
          "setGammaTable(void *)", "set_gamma_table(IOMFBGammaTable *)"),
    312: ("__ZN25IOMobileFramebufferLegacy20set_color_remap_modeE21DisplayColorRemapMode",
          "setColorRemapMode(uint32_t mode)", "set_color_remap_mode(DisplayColorRemapMode mode)"),
    313: ("__ZNK25IOMobileFramebufferLegacy20get_color_remap_modeEP21DisplayColorRemapMode",
          "getColorRemapMode(uint32_t *mode)", "get_color_remap_mode(DisplayColorRemapMode *mode) const"),
    343: ("__ZN25IOMobileFramebufferLegacy21swap_set_color_matrixEP21IOMFBColorFixedMatrix24IOMFBColorMatrixFunctionj",
          "swapSetColorMatrix(void *,uint32_t,uint32_t)",
          "swap_set_color_matrix(IOMFBColorFixedMatrix *, IOMFBColorMatrixFunction, uint32_t)"),
}

# Verified 26C5035r mangled symbols for IOSurface / IOMFB / IOAVFamily helper trampolines
LEGACY_HELPER_SYMS = {
    "_native_legacy_iosurface_create": "__ZN13IOSurfaceRoot13createSurfaceEP4taskP12OSDictionary",
    "_native_legacy_set_refresh_properties": "__ZN25IOMobileFramebufferLegacy27setDisplayRefreshPropertiesEv",
    "_native_legacy_surface_allocation": "__ZNK9IOSurface12getAllocSizeEv",
    "_native_legacy_surface_descriptor": "__ZNK9IOSurface19getMemoryDescriptorEv",
    "_native_legacy_surface_format": "__ZNK9IOSurface14getPixelFormatEv",
    "_native_legacy_surface_height": "__ZNK9IOSurface9getHeightEv",
    "_native_legacy_surface_planes": "__ZNK9IOSurface13getPlaneCountEv",
    "_native_legacy_surface_stride": "__ZNK9IOSurface14getBytesPerRowEv",
    "_native_legacy_surface_width": "__ZNK9IOSurface8getWidthEv",
    "_native_legacy_vsync_notify": "__ZN25IOMobileFramebufferLegacy26swap_notify_dispatch_gatedEyyy",
    "_native_legacy_hotplug_notify": "__ZN25IOMobileFramebufferLegacy14hotPlug_notifyEy",
    "_native_legacy_swap_info_dispatch": "__ZN25IOMobileFramebufferLegacy31swap_info_notify_dispatch_gatedEPNS_12SwapInfoBlobE",
    "_native_legacy_ioav_timing": "__ZN22IOAVVideoTimingElement8withDataEPK19IOAVVideoTimingData16IOAVStandardType23IOAVVideoTimingStandard",
    "_native_legacy_ioav_timing_colors": "__ZN22IOAVVideoTimingElement16setColorElementsEP7OSArray",
    "_native_legacy_ioav_color": "__ZN21IOAVVideoColorElement16withCapabilitiesE16IOAVStandardTypej22IOAVVideoPixelEncoding26IOAVVideoColorDynamicRange18IOAVVideoColorEOTF20IOAVVideoColorimetrybPK12OSDictionaryS7_S7_PK5OSSet",
}

LEGACY_MANGLED_OVERRIDES = {
    290: "__ZN25IOMobileFramebufferLegacy13isMainDisplayEv",
    294: "__ZN25IOMobileFramebufferLegacy11getDotPitchEPj",
    365: "__ZN25IOMobileFramebufferLegacy20getDisplayDimensionsEPjS0_",
    409: "__ZN25IOMobileFramebufferLegacy13startHardwareEv",
    411: "__ZN25IOMobileFramebufferLegacy13kickSwapQueueEv",
    416: "__ZN25IOMobileFramebufferLegacy19completeCurrentSwapEv",
    417: "__ZN25IOMobileFramebufferLegacy12validateSwapEPK25OriginalLegacySwapRequest",
    423: "__ZN25IOMobileFramebufferLegacy20getRefreshAttributesEPyb",
    479: "__ZN25IOMobileFramebufferLegacy17applyStateRequestEPK26OriginalLegacyStateRequestb",
}

IOSERVICE_BASE_OVERRIDES = [
    (22, "__ZN25IOMobileFramebufferLegacy4freeEv"),
    (77, "__ZN25IOMobileFramebufferLegacy4initEP12OSDictionary"),
    (112, "__ZN25IOMobileFramebufferLegacy13setPropertiesEP8OSObject"),
    (190, "__ZN25IOMobileFramebufferLegacy5startEP9IOService"),
    (191, "__ZN25IOMobileFramebufferLegacy4stopEP9IOService"),
    (245, "__ZN25IOMobileFramebufferLegacy13newUserClientEP4taskPvjPP12IOUserClient"),
    (259, "__ZN25IOMobileFramebufferLegacy13setPowerStateEmP9IOService"),
]


def parse_kc_macho(raw: bytes):
    """Parse arm64e Mach-O fileset kernelcache segments and chained-fixup vtable entries."""
    ncmds = struct.unpack_from("<I", raw, 16)[0]
    off = 32
    segs = []
    entries = []
    for _ in range(ncmds):
        cmd, sz = struct.unpack_from("<II", raw, off)
        if cmd == 0x19:  # LC_SEGMENT_64
            _, vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<16sQQQQ", raw, off + 8)
            if filesize:
                segs.append((vmaddr, vmsize, fileoff, filesize))
        elif cmd == 0x80000035:  # LC_FILESET_ENTRY
            vmaddr, fileoff, stroff = struct.unpack_from("<QQI", raw, off + 8)
            end = raw.index(b"\0", off + stroff)
            eid = raw[off + stroff : end].decode("latin1")
            entries.append((eid, vmaddr, fileoff))
        off += sz
    base_va = min(s[0] for s in segs)

    def va_to_off(va: int) -> int:
        for vmaddr, _vmsize, fileoff, filesize in segs:
            if vmaddr <= va < vmaddr + filesize:
                return fileoff + (va - vmaddr)
        raise ValueError(f"VA {va:#x} not mapped in kernelcache")

    def read_symtab(entry_off: int) -> dict[str, int]:
        e_ncmds = struct.unpack_from("<I", raw, entry_off + 16)[0]
        cur = entry_off + 32
        out = {}
        for _ in range(e_ncmds):
            c, s = struct.unpack_from("<II", raw, cur)
            if c == 2:  # LC_SYMTAB
                symoff, nsyms, stroff, _ = struct.unpack_from("<4I", raw, cur + 8)
                for i in range(nsyms):
                    strx, ntype, _, _, nval = struct.unpack_from("<IBBHQ", raw, symoff + 16 * i)
                    if nval and (ntype & 0x0E) == 0x0E:
                        end = raw.index(b"\0", stroff + strx)
                        name = raw[stroff + strx : end].decode("latin1")
                        out[name] = nval
                break
            cur += s
        return out

    all_syms: dict[str, int] = {}
    by_mod: dict[str, dict[str, int]] = {}
    for eid, _va, eoff in entries:
        ms = read_symtab(eoff)
        by_mod[eid] = ms
        all_syms.update(ms)
    return base_va, va_to_off, all_syms, by_mod


def read_vtable_slots(raw: bytes, base_va: int, va_to_off, vptr: int, nslots: int):
    """Return list of (target_va, key, div, addr_div) for arm64e kernelcache chained pointers."""
    slots = []
    for i in range(nslots):
        w, = struct.unpack_from("<Q", raw, va_to_off(vptr + i * 8))
        key = (w >> 49) & 3
        addr_div = (w >> 48) & 1
        div = (w >> 32) & 0xFFFF
        target = base_va + (w & 0x3FFFFFFF)
        slots.append((target, key, div, addr_div))
    return slots


def generate_legacy_abi_and_bindings(
    kc_raw: bytes, slide: int, out_dir: Path
) -> tuple[Path, Path, Path, list[tuple[int, int, int, int]]]:
    base_va, va_to_off, all_syms, _ = parse_kc_macho(kc_raw)
    vtv_va = all_syms["__ZTV25IOMobileFramebufferLegacy"]
    mvtv_va = all_syms["__ZTVN25IOMobileFramebufferLegacy9MetaClassE"]
    vptr = vtv_va + 16
    raw_slots = (mvtv_va - vptr) // 8
    # Strip trailing zero alignment padding before MetaClass vtable (slot 483 is 0x0 in 26C5035r)
    nslots = raw_slots
    while nslots > 272 and struct.unpack_from("<Q", kc_raw, va_to_off(vptr + (nslots - 1) * 8))[0] == 0:
        nslots -= 1
    assert nslots == 483, f"Expected 483 IOMobileFramebufferLegacy slots in 26C5035r, got {nslots} (raw={raw_slots})"
    slots = read_vtable_slots(kc_raw, base_va, va_to_off, vptr, nslots)
    for idx, (sym, _, _) in DISPLAY_CONTROL_SLOTS.items():
        if all_syms.get(sym) != slots[idx][0]:
            raise ValueError(f"26C5035r display slot {idx} does not resolve to {sym}")

    # 1. Generate OriginalLegacyFramebufferABI.h (26C5035r exact offsets & 483-slot vtable)
    hdr_lines = [
        "// Auto-generated for macOS 27.3 (26C5035r) IOMobileFramebufferLegacy (483 slots, size 0x23a0)",
        "#pragma once",
        "#include <IOKit/IOService.h>",
        "#include <IOKit/IOUserClient.h>",
        "#include <string.h>",
        "",
        "struct OriginalLegacySwapRequest;",
        "struct IOMFBGammaTable;",
        "struct IOMFBColorFixedMatrix;",
        "enum DisplayColorRemapMode : uint32_t;",
        "enum IOMFBColorMatrixFunction : uint32_t;",
        "struct OriginalLegacyStateRequest {",
        "    uint32_t skipFirst;",
        "    uint32_t firstValue;",
        "    uint32_t skipPowered;",
        "    uint32_t poweredValue;",
        "    uint8_t  forceNotify;",
        "    uint8_t  reserved[3];",
        "};",
        "static_assert(sizeof(OriginalLegacyStateRequest) == 20, \"26C5035r state request size\");",
        "",
        "static constexpr unsigned kLegacyCurrentSwap     = 0x2000;",
        "static constexpr unsigned kLegacyPendingHead     = 0x2008;",
        "static constexpr unsigned kLegacyPendingTail     = 0x2010;",
        "static constexpr unsigned kLegacyPendingSwapHead = 0x2008;",
        "static constexpr unsigned kLegacyPendingSwapTail = 0x2010;",
        "static constexpr unsigned kLegacySwapInfoTime    = 0x100;",
        "static constexpr unsigned kLegacySwapInfoHeld    = 0x2020;",
        "static constexpr unsigned kLegacyVsyncClients    = 0x2078;",
        "static constexpr unsigned kLegacySurfaceRoot     = 0x2100;",
        "static constexpr unsigned kLegacyDefaultSurface  = 0x2118;",
        "static constexpr unsigned kLegacyDisplayWidth    = 0x21b0;",
        "static constexpr unsigned kLegacyDisplayHeight   = 0x21b4;",
        "",
        "#define NATIVE_LEGACY_DEFAULT_SURFACE 1",
        "#define NATIVE_LEGACY_CANCEL_SWAPS 1",
        "extern \"C\" OSObject *native_legacy_create_default_surface(void *surface_root, uint32_t width, uint32_t height);",
        "",
        "static constexpr unsigned kRequestRect0          = 0x11;",
        "static constexpr unsigned kRequestRect1          = 0x51;",
        "static constexpr unsigned kRequestSwapInfoA      = 0x440;",
        "static constexpr unsigned kRequestSwapInfoB      = 0x448;",
        "static constexpr unsigned kRequestDropReasons    = 0x470;",
        "static constexpr unsigned kRequestId             = 0x474;",
        "static constexpr unsigned kRequestMasks          = 0x478;",
        "static constexpr unsigned kRequestOptions        = 0x484;",
        "static constexpr unsigned kRequestDims           = 0x490;",
        "static constexpr unsigned kRequestSurfaces       = 0xd08;",
        "static constexpr unsigned kRequestQueueNext      = 0xfc8;",
        "static constexpr unsigned kRequestQueuePrev      = 0xfd0;",
        "static constexpr unsigned kNotifyAsyncReference  = 0x18;",
        "static constexpr unsigned kNotifyMask            = 0x78;",
        "static constexpr unsigned kNotifyLastTime        = 0x80;",
        "",
        "class IOMobileFramebufferLegacy : public IOService {",
        "    OSDeclareAbstractStructors(IOMobileFramebufferLegacy)",
        "    unsigned char originalPrivate[0x23a0 - sizeof(IOService)];",
        "protected:",
        "    void installBootDimensions(uint32_t width, uint32_t height) {",
        "        unsigned char *self = reinterpret_cast<unsigned char *>(this);",
        "        memcpy(self + kLegacyDisplayWidth, &width, sizeof(width));",
        "        memcpy(self + kLegacyDisplayHeight, &height, sizeof(height));",
        "    }",
        "    bool installDefaultSurface(uint32_t width, uint32_t height) {",
        "        unsigned char *self = reinterpret_cast<unsigned char *>(this);",
        "        void *root = nullptr;",
        "        memcpy(&root, self + kLegacySurfaceRoot, sizeof(root));",
        "        OSObject *surface = native_legacy_create_default_surface(root, width, height);",
        "        if (!surface) return false;",
        "        OSObject *prev = nullptr;",
        "        memcpy(&prev, self + kLegacyDefaultSurface, sizeof(prev));",
        "        memcpy(self + kLegacyDefaultSurface, &surface, sizeof(surface));",
        "        if (prev) prev->release();",
        "        return true;",
        "    }",
        "    const OriginalLegacySwapRequest *pendingSwapRequest() const {",
        "        const OriginalLegacySwapRequest *head = nullptr;",
        "        memcpy(&head, reinterpret_cast<const unsigned char *>(this) + kLegacyPendingHead, sizeof(head));",
        "        return head;",
        "    }",
        "    bool activateOnlyPendingSwap(const OriginalLegacySwapRequest *request) {",
        "        if (!request) return false;",
        "        unsigned char *self = reinterpret_cast<unsigned char *>(this);",
        "        const OriginalLegacySwapRequest *cur = nullptr, *head = nullptr;",
        "        memcpy(&cur, self + kLegacyCurrentSwap, sizeof(cur));",
        "        memcpy(&head, self + kLegacyPendingHead, sizeof(head));",
        "        if (cur != nullptr || head != request) return false;",
        "        unsigned char *reqBytes = const_cast<unsigned char *>(reinterpret_cast<const unsigned char *>(request));",
        "        OriginalLegacySwapRequest *next = nullptr;",
        "        OriginalLegacySwapRequest **prev = nullptr;",
        "        memcpy(&next, reqBytes + kRequestQueueNext, sizeof(next));",
        "        memcpy(&prev, reqBytes + kRequestQueuePrev, sizeof(prev));",
        "        OriginalLegacySwapRequest **headSlot = reinterpret_cast<OriginalLegacySwapRequest **>(self + kLegacyPendingHead);",
        "        if (prev != headSlot) return false;",
        "        if (next) {",
        "            unsigned char *nextBytes = reinterpret_cast<unsigned char *>(next);",
        "            memcpy(nextBytes + kRequestQueuePrev, &prev, sizeof(prev));",
        "        } else {",
        "            memcpy(self + kLegacyPendingTail, &prev, sizeof(prev));",
        "        }",
        "        *prev = next;",
        "        void *zero = nullptr;",
        "        memcpy(reqBytes + kRequestQueueNext, &zero, sizeof(zero));",
        "        memcpy(reqBytes + kRequestQueuePrev, &zero, sizeof(zero));",
        "        memcpy(self + kLegacyCurrentSwap, &request, sizeof(request));",
        "        return true;",
        "    }",
        "public:",
        "    void free() override;",
        "    bool init(OSDictionary *dictionary = nullptr) override;",
        "    IOReturn setProperties(OSObject *properties) override;",
        "    void systemWillShutdown(IOOptionBits specifier) override;",
        "    IOService *probe(IOService *provider, SInt32 *score) override;",
        "    bool start(IOService *provider) override;",
        "    void stop(IOService *provider) override;",
        "    IOWorkLoop *getWorkLoop() const override;",
        "    IOReturn newUserClient(task_t task, void *security, UInt32 type, IOUserClient **client) override;",
        "    IOReturn setPowerState(unsigned long ordinal, IOService *device) override;",
    ]
    # IOService has 272 virtual slots on macOS 27.3 (slots 0..271); IOMobileFramebufferLegacy adds 272..483
    for idx in range(272, nslots):
        if idx in DISPLAY_CONTROL_SLOTS:
            hdr_lines.append(f"    virtual IOReturn {DISPLAY_CONTROL_SLOTS[idx][2]};")
        elif idx in NAMED_LEGACY_SLOTS:
            hdr_lines.append(f"    virtual {NAMED_LEGACY_SLOTS[idx][1]};")
        else:
            hdr_lines.append(f"    virtual void opaque{idx}();")
    hdr_lines.append("};")
    hdr_lines.append("static_assert(sizeof(IOMobileFramebufferLegacy) == 0x23a0, \"26C5035r IOMobileFramebufferLegacy size\");")
    hdr_lines.append("#define NATIVE_LEGACY_LEAVES(M)")
    hdr_path = out_dir / "OriginalLegacyFramebufferABI.h"
    hdr_path.write_text("\n".join(hdr_lines) + "\n")

    # 2. Generate gop-26C5035r-bindings.S & gop-26C5035r-abs.S
    bind_lines = [".text", ".p2align 2"]
    abs_lines = []

    def emit_trampoline(sym: str, target_va: int):
        abs_lines.append(f".globl {sym}.original")
        abs_lines.append(f".set {sym}.original, {target_va + slide:#x}")
        bind_lines.append(f".globl {sym}")
        bind_lines.append(f"{sym}:")
        bind_lines.append("    bti c")
        bind_lines.append(f"    b {sym}.original")
        bind_lines.append(".p2align 2")

    # MetaClass & constructors
    for sym in (
        "__ZN25IOMobileFramebufferLegacy10gMetaClassE",
        "__ZN25IOMobileFramebufferLegacy9metaClassE",
        "__ZN25IOMobileFramebufferLegacy10superClassE",
        "__ZTV25IOMobileFramebufferLegacy",
    ):
        if sym in all_syms:
            abs_lines.append(f".globl {sym}")
            abs_lines.append(f".set {sym}, {all_syms[sym] + slide:#x}")
    for sym in (
        "__ZN25IOMobileFramebufferLegacyC2EPK11OSMetaClass",
        "__ZN25IOMobileFramebufferLegacyD2Ev",
        "__ZN25IOMobileFramebufferLegacy4freeEv",
        "__ZN25IOMobileFramebufferLegacy4initEP12OSDictionary",
        "__ZN25IOMobileFramebufferLegacy13setPropertiesEP8OSObject",
        "__ZN25IOMobileFramebufferLegacy18systemWillShutdownEj",
        "__ZN25IOMobileFramebufferLegacy5probeEP9IOServicePi",
        "__ZN25IOMobileFramebufferLegacy5startEP9IOService",
        "__ZN25IOMobileFramebufferLegacy4stopEP9IOService",
        "__ZNK25IOMobileFramebufferLegacy11getWorkLoopEv",
        "__ZN25IOMobileFramebufferLegacy13newUserClientEP4taskPvjPP12IOUserClient",
        "__ZN25IOMobileFramebufferLegacy13setPowerStateEmP9IOService",
    ):
        if sym in all_syms:
            emit_trampoline(sym, all_syms[sym])

    # Non-pure virtual methods 272..483
    pure_set = {318, 320, 361, 362, 428, 429, 462, 463, 470}
    for idx in range(272, nslots):
        if idx in pure_set:
            continue
        target_va = slots[idx][0]
        if idx in DISPLAY_CONTROL_SLOTS:
            sym = DISPLAY_CONTROL_SLOTS[idx][0]
        else:
            sym = LEGACY_MANGLED_OVERRIDES.get(idx, f"__ZN25IOMobileFramebufferLegacy9opaque{idx}Ev")
        emit_trampoline(sym, target_va)

    # 11 IOSurface / IOMFB helper trampolines
    for alias, real_sym in LEGACY_HELPER_SYMS.items():
        assert real_sym in all_syms, f"Missing {real_sym} in kernelcache!"
        emit_trampoline(alias, all_syms[real_sym])

    bind_s = out_dir / "gop-26C5035r-bindings.S"
    abs_s = out_dir / "gop-26C5035r-abs.S"
    bind_s.write_text("\n".join(bind_lines) + "\n")
    abs_s.write_text("\n".join(abs_lines) + "\n")
    print(f"Generated 26C5035r Legacy ABI ({nslots} slots) + {len(LEGACY_HELPER_SYMS)} helper trampolines")
    return hdr_path, bind_s, abs_s, slots


def align_object_pac(obj_path: Path, vt_sym: str, slots: list[tuple[int, int, int, int]], base_fixes: dict[int, tuple[int, int]]) -> Path:
    """Align arm64e Mach-O .o vtable PAC diversities + blraa/braa callsites to 26C5035r ABI."""
    buf = bytearray(obj_path.read_bytes())
    ncmds = struct.unpack_from("<I", buf, 16)[0]
    off = 32
    commands = []
    for _ in range(ncmds):
        k, sz = struct.unpack_from("<II", buf, off)
        commands.append((k, off, sz))
        off += sz

    (symtab_off,) = [o for k, o, _ in commands if k == 2]
    symoff, symcount, stroff, _ = struct.unpack_from("<4I", buf, symtab_off + 8)
    vt_va = None
    for i in range(symcount):
        strx, _, _, _, va = struct.unpack_from("<IBBHQ", buf, symoff + 16 * i)
        at = stroff + strx
        name = buf[at : buf.index(b"\0", at)].decode("latin1")
        if name == vt_sym:
            vt_va = va
            break
    assert vt_va is not None, f"Symbol {vt_sym} not found in {obj_path}"

    sec_va = sec_fo = text_va = text_sz = text_fo = None
    for k, o, _ in commands:
        if k == 0x19:
            nsects = struct.unpack_from("<I", buf, o + 64)[0]
            for i in range(nsects):
                at = o + 72 + i * 80
                sname = buf[at : at + 16].split(b"\x00", 1)[0].decode("latin1")
                sva, ssz, sfo = struct.unpack_from("<QQI", buf, at + 32)
                if sname == "__text":
                    text_va, text_sz, text_fo = sva, ssz, sfo
                if sva <= vt_va < sva + ssz:
                    sec_va, sec_fo = sva, sfo
    assert sec_fo is not None

    div_remap: dict[int, int] = {}
    patched_vt = 0
    for idx, (_tva, key_i, div_i, addr_i) in enumerate(slots):
        q_fo = sec_fo + (vt_va + 16 + idx * 8 - sec_va)
        raw_q = struct.unpack_from("<Q", buf, q_fo)[0]
        clang_div = (raw_q >> 32) & 0xFFFF
        eff_div = base_fixes[idx][1] if idx in base_fixes else div_i
        exact_q = (1 << 63) | (key_i << 49) | (addr_i << 48) | (eff_div << 32)
        if raw_q != exact_q:
            if idx in (294, 365, 411, 416, 423, 479) and clang_div != eff_div:
                div_remap[clang_div] = eff_div
            struct.pack_into("<Q", buf, q_fo, exact_q)
            patched_vt += 1

    patched_cs = 0
    if text_fo is not None and div_remap:
        for p in range(0, text_sz - 4, 4):
            fo = text_fo + p
            insn, nxt = struct.unpack_from("<II", buf, fo)
            if (insn & 0xFFE0001E) == 0xF2E00010:
                rd = insn & 0x1F
                imm16 = (insn >> 5) & 0xFFFF
                if (nxt & 0xFFDFFC00) == 0xD71F0800 and (nxt & 0x1F) == rd and imm16 in div_remap:
                    struct.pack_into("<I", buf, fo, (insn & ~(0xFFFF << 5)) | (div_remap[imm16] << 5))
                    patched_cs += 1

    out_path = obj_path.with_suffix(".pac.o")
    out_path.write_bytes(bytes(buf))
    print(f"PAC-ALIGN {obj_path.name} ({vt_sym}): {len(slots)} slots, vt_patched={patched_vt}, callsite_patched={patched_cs}")
    return out_path


def make_late(objcopy: str, obj_path: Path, src_name: str) -> Path:
    late = obj_path.with_suffix(".late.o")
    subprocess.run(
        [
            objcopy,
            "--remove-section=__DATA,__mod_init_func",
            f"--globalize-symbol=__GLOBAL__sub_I_{src_name}",
            str(obj_path),
            str(late),
        ],
        check=True,
    )
    return late


def prepare_legacy_display_source(source: Path, output: Path):
    text = source.read_text(encoding="utf-8")
    replacements = [
        (f"IOReturn {old} override", f"IOReturn {new} override")
        for _, old, new in DISPLAY_CONTROL_SLOTS.values()
    ]
    replacements.append(("uint32_t colorRemapMode=6;",
                         "DisplayColorRemapMode colorRemapMode = static_cast<DisplayColorRemapMode>(0);"))
    replacements.append((
        '            done=setProperty("DisplayAttributes",attributes) && setProperty("Transport",transport) && setProperty("ColorElements",colors) &&\n'
        '                 setProperty("TimingElements",timings) && setProperty("IOMFBMaxSrcPixels",source) && setProperty("IOMFBScalingLimits",scaling);',
        '            done=setProperty("DisplayAttributes",attributes) && setProperty("Transport",transport) && setProperty("ColorElements",colors) &&\n'
        '                 setProperty("TimingElements",timings) && setProperty("PreferredTimingElements",timings) &&\n'
        '                 set_digital_out_mode(kDisplayColorID,kDisplayTimingID)==kIOReturnSuccess &&\n'
        '                 setProperty("IOMFBMaxSrcPixels",source) && setProperty("IOMFBScalingLimits",scaling) &&\n'
        '                 setProperty("IOMFBSupportsRotation",kOSBooleanFalse) && setProperty("SupportsRotation",kOSBooleanFalse) &&\n'
        '                 setProperty("IOMFBDisableFlip",kOSBooleanTrue) &&\n'
        '                 setProperty("NativeSandboxGrantProcess","backboardd,WindowServer,corebrightnessd");',
    ))
    for old, new in replacements:
        if text.count(old) != 1:
            raise ValueError(f"Expected one display ABI definition in {source}: {old}")
        text = text.replace(old, new, 1)
    output.write_text(text, encoding="utf-8")


def compile_from_recipe(rec: dict, src: Path, obj: Path, extra_flags: list[str]):
    cmd = []
    args = rec["arguments"]
    i = 0
    while i < len(args):
        tok = args[i]
        if tok == rec["file"]:
            cmd.append(str(src))
        elif tok == "-o":
            cmd.extend(["-o", str(obj)])
            i += 1
        elif tok in ("-MF", "-MT", "-MQ", "-MJ"):
            i += 1
        elif tok in ("-MD", "-MMD", "-MP"):
            pass
        elif tok == "-Xclang" and i + 1 < len(args) and args[i + 1].startswith("-W"):
            i += 1
        elif not tok.startswith("-W"):
            cmd.append(tok)
        i += 1
    cmd.extend(["-Wno-unused-parameter", "-Wno-error", *extra_flags])
    res = subprocess.run(cmd, cwd=rec["directory"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if res.returncode != 0:
        raise SystemExit(f"Compile FAILED for {src.name}:\n{res.stdout[-6000:]}")
    print(f"Compiled {obj.name} ({obj.stat().st_size:,} B)")


def sync_eth_pac_in_prelinked(board_path: Path):
    """Sync all 400 PAC vtable discriminators of __ZTV15Tb375fcDummyEth with __ZTV20IOEthernetController."""
    raw = bytearray(board_path.read_bytes())
    base_va, va_to_off, all_syms, _ = parse_kc_macho(bytes(raw))
    eth_vptr = all_syms["__ZTV15Tb375fcDummyEth"] + 16
    base_vptr = all_syms["__ZTV20IOEthernetController"] + 16
    patched = 0
    for idx in range(400):
        eo = va_to_off(eth_vptr + idx * 8)
        bo = va_to_off(base_vptr + idx * 8)
        ew, = struct.unpack_from("<Q", raw, eo)
        bw, = struct.unpack_from("<Q", raw, bo)
        ediv = (ew >> 32) & 0xFFFF
        bdiv = (bw >> 32) & 0xFFFF
        if ediv != bdiv:
            struct.pack_into("<Q", raw, eo, (ew & ~(0xFFFF << 32)) | (bdiv << 32))
            patched += 1
    if patched:
        board_path.write_bytes(bytes(raw))
    print(f"Synced __ZTV15Tb375fcDummyEth PAC discriminators ({patched}/400 patched)")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--tree", type=Path, help="Prepared UniXNU build tree")
    ap.add_argument("--mali-panvk", type=Path, help="liimagination/UniXNU-tb375fc checkout")
    ap.add_argument("--sdljwk", type=Path, help="sdljwk/tb375fc-unixnu-ci checkout (for LegacyDisplayGlue)")
    ap.add_argument("--kc", type=Path, help="Decompressed macOS 27.3 kernelcache.release.mac17j")
    ap.add_argument("--compile-record", type=Path, help="Override the XNU IOPlatformExpert compile record")
    mode = ap.add_mutually_exclusive_group()
    mode.add_argument("--sync-pac", type=Path, help="Post-prelink mode: sync Tb375fcDummyEth PAC in prelinked kernel")
    mode.add_argument("--legacy-display-object-only", action="store_true",
                      help="Compile and validate NativeLegacyDisplay.o without building the driver archive")
    args = ap.parse_args()

    if args.sync_pac:
        sync_eth_pac_in_prelinked(args.sync_pac.resolve())
        return

    required = ["--tree", "--mali-panvk", "--kc"]
    if not args.legacy_display_object_only:
        required.append("--sdljwk")
    for option in required:
        if getattr(args, option[2:].replace("-", "_")) is None:
            ap.error(f"{option} is required for this build mode")

    tree = args.tree.resolve()
    mali_repo = args.mali_panvk.resolve()
    kc_path = args.kc.resolve()
    out = tree / "build" / ("tb375fc-display-object" if args.legacy_display_object_only else "tb375fc-desktop")

    recipe = args.compile_record
    if recipe is None:
        recipe = tree / "build/xnu/ios-obj/DEVELOPMENT_ARM64_BCM2837/iokit/DEVELOPMENT/IOPlatformExpert.cpo.json"
    abi_plan = tree / "scripts/data/ioaccelerator-base-abi-26C5035r.json"
    original_disp = mali_repo / "drivers/display/NativeLegacyDisplay.cpp"
    missing = [str(path) for path in (recipe, abi_plan, kc_path, original_disp) if not path.is_file()]
    if missing:
        ap.error("missing build inputs:\n  " + "\n  ".join(missing))
    cxx_rec = json.loads(recipe.read_text().strip().rstrip(","))
    osfmk_inc = str(tree / ".cache/xnu-work/osfmk")

    plan = json.loads(abi_plan.read_text())
    slide = int(plan["collection_slide"], 16)
    kc_raw = kc_path.read_bytes()

    # 1. NativeLegacyDisplay (26C5035r 484-slot ABI) + NativeGOPPresenter + Glue
    gop_out = out / "gop"
    gop_out.mkdir(parents=True, exist_ok=True)
    _, bind_s, abs_s, legacy_slots = generate_legacy_abi_and_bindings(kc_raw, slide, gop_out)

    gop_incs = [
        f"-I{gop_out}",
        f"-I{tree / 'drivers/GopFramebuffer'}",
        f"-I{osfmk_inc}",
        "-DNATIVE_LEGACY_MACOS=1",
        "-DNATIVE_LEGACY_CANCEL_SWAPS=1",
        "-DNATIVE_LEGACY_DEFAULT_SURFACE=1",
    ]
    disp_src = gop_out / original_disp.name
    prepare_legacy_display_source(original_disp, disp_src)
    disp_o = gop_out / "NativeLegacyDisplay.o"
    compile_from_recipe(cxx_rec, disp_src, disp_o, [*gop_incs, "-iquote", str(original_disp.parent)])
    if args.legacy_display_object_only:
        with disp_o.open("rb") as handle:
            header = handle.read(16)
        if len(header) != 16:
            raise SystemExit(f"Incomplete Mach-O header: {disp_o}")
        magic, cpu, subtype, filetype = struct.unpack("<IIII", header)
        if (magic, cpu, subtype & 0xFFFFFF, filetype) != (0xFEEDFACF, 0x0100000C, 2, 1):
            raise SystemExit(f"Expected an arm64e Mach-O object: {disp_o}")
        print(f"Verified arm64e Mach-O display object: {disp_o}")
        return

    sdljwk = args.sdljwk.resolve()
    clang_bin = cxx_rec["arguments"][0]
    ios_sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True).strip()
    macosx_sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    objcopy = shutil.which("llvm-objcopy") or "/opt/homebrew/opt/llvm/bin/llvm-objcopy"
    disp_pac = align_object_pac(disp_o, "__ZTV19NativeLegacyDisplay", legacy_slots, IOMFB_BASE_PAC_FIXES)
    disp_late = make_late(objcopy, disp_pac, "NativeLegacyDisplay.cpp")

    pres_o = gop_out / "NativeGOPPresenter.o"
    compile_from_recipe(cxx_rec, tree / "drivers/GopFramebuffer/NativeGOPPresenter.cpp", pres_o, gop_incs)
    pres_late = make_late(objcopy, pres_o, "NativeGOPPresenter.cpp")

    # Adapt LegacyDisplayGlue24A446.cpp -> 26C5035r (0x23a0 size, preload IOAVFamily, no diag_fb_yield / aks symbols)
    glue_src_txt = (sdljwk / "package/gop-m3/LegacyDisplayGlue24A446.cpp").read_text()
    glue_src_txt = glue_src_txt.replace("0x1dd8", "0x23a0")
    glue_src_txt = glue_src_txt.replace(
        'native_legacy_meta_status = OSKextLoadKextWithIdentifier("com.apple.iokit.IOMobileGraphicsFamily");',
        '(void)OSKextLoadKextWithIdentifier("com.apple.iokit.IOAVFamily");\n'
        '    native_legacy_meta_status = OSKextLoadKextWithIdentifier("com.apple.iokit.IOMobileGraphicsFamily");',
        1,
    )
    glue_src_txt = glue_src_txt.replace('extern "C" void tb375fc_diag_fb_yield(void);', 'static inline void tb375fc_diag_fb_yield(void) {}')
    glue_src_txt = glue_src_txt.replace('extern "C" volatile uint32_t tb375fc_aks_opens;', 'static volatile uint32_t tb375fc_aks_opens = 0;')
    glue_src_txt = glue_src_txt.replace('extern "C" volatile uint32_t tb375fc_aks_calls;', 'static volatile uint32_t tb375fc_aks_calls = 0;')
    glue_src_txt = glue_src_txt.replace('extern "C" volatile uint32_t tb375fc_aks_refused;', 'static volatile uint32_t tb375fc_aks_refused = 0;')
    glue_src_txt = glue_src_txt.replace(
        'extern "C" void native_legacy_client_enter(task_t, uint32_t type) {\n'
        '    uint64_t n = __atomic_add_fetch(&native_legacy_clients, 1, __ATOMIC_RELAXED);\n'
        '    if (n <= 12) IOLog("M3-DISP-EVENT: newUserClient #%llu type=%u\\n", (unsigned long long)n, type);',
        'extern "C" { void proc_selfname(char *, int); int proc_selfpid(void); }\n'
        'extern "C" void native_legacy_client_enter(task_t, uint32_t type) {\n'
        '    uint64_t n = __atomic_add_fetch(&native_legacy_clients, 1, __ATOMIC_RELAXED);\n'
        '    char pname[24] = {}; proc_selfname(pname, sizeof(pname));\n'
        '    if (n <= 12) IOLog("M3-DISP-EVENT: newUserClient #%llu type=%u proc=%s[%d]\\n", (unsigned long long)n, type, pname, proc_selfpid());',
        1,
    )
    glue_src_txt += (
        '\n// Stubs for upstream UniXNU NativeGOPPresenter.cpp (8d507ace) GPU-scanout hooks (unused under offline-legacy-cpu-present=1)\n'
        'extern "C" void native_legacy_gpu_bind(void *, IOService *) {}\n'
        'extern "C" void native_legacy_gpu_delivered(void *) {}\n'
    )
    glue_src = gop_out / "LegacyDisplayGlue26C5035r.cpp"
    glue_src.write_text(glue_src_txt)
    glue_o = gop_out / "LegacyDisplayGlue26C5035r.o"
    compile_from_recipe(cxx_rec, glue_src, glue_o, gop_incs)

    gop_bind_o = gop_out / "gop-26C5035r-bindings.o"
    gop_abs_o = gop_out / "gop-26C5035r-abs.o"
    for sp, op in ((bind_s, gop_bind_o), (abs_s, gop_abs_o)):
        subprocess.run([clang_bin, "-arch", "arm64e", "-mkernel", "-isysroot", ios_sdk, "-c", str(sp), "-o", str(op)], check=True)

    # 2. Tb375fcMaliDriver.cpp + AGXAccelerator : public IOAccelerator (26C5035r IOGraphicsFamily)
    mali_out = out / "mali"
    mali_out.mkdir(exist_ok=True)
    mali_txt = (mali_repo / "drivers/gpu/Tb375fcMaliDriver.cpp").read_text()
    mali_txt = mali_txt.replace('#include "../../mali-panvk/Tb375fcMaliABI.h"', '#include "Tb375fcMaliABI.h"')
    mali_src = mali_out / "Tb375fcMaliDriver.cpp"
    mali_src.write_text(mali_txt)
    mali_o = mali_out / "Tb375fcMaliDriver.o"
    compile_from_recipe(cxx_rec, mali_src, mali_o, [f"-I{mali_repo / 'drivers/gpu'}", f"-I{osfmk_inc}"])

    # 2b. AGXAccelerator : public IOAccelerator so macOS IOGPU / Metal.framework discovers
    #     MetalPluginName="NativeAdrenoMetal" -> /Library/GPUBundles/NativeAdrenoMetal.bundle.
    base_va_kc, va_to_off_kc, all_syms_kc, by_mod = parse_kc_macho(kc_raw)
    accel_vptr = all_syms_kc["__ZTV13IOAccelerator"] + 16
    accel_slots = read_vtable_slots(kc_raw, base_va_kc, va_to_off_kc, accel_vptr, 272)
    agx_src = mali_out / "Tb375fcAgxAccel26C5035r.cpp"
    agx_src.write_text(
        "// Auto-generated AGXAccelerator : public IOAccelerator for macOS 27.3 (26C5035r)\n"
        "#include <IOKit/IOService.h>\n"
        "#include <IOKit/IOUserClient.h>\n"
        "#include <IOKit/IOLib.h>\n"
        "#include <string.h>\n"
        "extern \"C\" { void proc_selfname(char *buf, int size); int proc_selfpid(void); }\n"
        "class IOAccelerator : public IOService {\n"
        "    OSDeclareAbstractStructors(IOAccelerator)\n"
        "};\n"
        "static_assert(sizeof(IOService) == 136 && sizeof(IOAccelerator) == 136, \"26C5035r IOAccelerator size\");\n"
        "class AGXAccelerator : public IOAccelerator {\n"
        "    OSDeclareDefaultStructors(AGXAccelerator)\n"
        "public:\n"
        "    IOReturn newUserClient(task_t owningTask, void *securityID, UInt32 type,\n"
        "                           OSDictionary *properties, IOUserClient **handler) APPLE_KEXT_OVERRIDE;\n"
        "    OSObject *copyProperty(const OSSymbol *key) const APPLE_KEXT_OVERRIDE;\n"
        "    OSObject *copyProperty(const OSString *key) const APPLE_KEXT_OVERRIDE;\n"
        "    OSObject *copyProperty(const char *key) const APPLE_KEXT_OVERRIDE;\n"
        "};\n"
        "OSDefineMetaClassAndStructors(AGXAccelerator, IOAccelerator)\n"
        "static volatile uint32_t gAgxPropReads = 0;\n"
        "static void noteAgxPropRead(const char *key) {\n"
        "    if (key && (!strcmp(key, \"MetalPluginName\") || !strcmp(key, \"MetalPluginClassName\") ||\n"
        "                !strcmp(key, \"IOGLBundleName\") || !strcmp(key, \"IOGLESBundleName\"))) {\n"
        "        uint32_t n = __atomic_fetch_add(&gAgxPropReads, 1u, __ATOMIC_RELAXED);\n"
        "        if (n < 32u) {\n"
        "            char proc[24] = {}; proc_selfname(proc, sizeof(proc));\n"
        "            IOLog(\"AGXAccelerator: property '%s' read by %s[%d] (#%u)\\n\", key, proc, proc_selfpid(), n + 1u);\n"
        "        }\n"
        "    }\n"
        "}\n"
        "IOReturn AGXAccelerator::newUserClient(task_t, void *, UInt32 type, OSDictionary *, IOUserClient **handler) {\n"
        "    char proc[24] = {}; proc_selfname(proc, sizeof(proc));\n"
        "    IOLog(\"AGXAccelerator: newUserClient type=%u by %s[%d]\\n\", (unsigned)type, proc, proc_selfpid());\n"
        "    if (handler) *handler = nullptr;\n"
        "    return kIOReturnUnsupported;\n"
        "}\n"
        "OSObject *AGXAccelerator::copyProperty(const OSSymbol *key) const {\n"
        "    noteAgxPropRead(key ? key->getCStringNoCopy() : nullptr);\n"
        "    return IORegistryEntry::copyProperty(key);\n"
        "}\n"
        "OSObject *AGXAccelerator::copyProperty(const OSString *key) const {\n"
        "    noteAgxPropRead(key ? key->getCStringNoCopy() : nullptr);\n"
        "    return IORegistryEntry::copyProperty(key);\n"
        "}\n"
        "OSObject *AGXAccelerator::copyProperty(const char *key) const {\n"
        "    noteAgxPropRead(key);\n"
        "    return IORegistryEntry::copyProperty(key);\n"
        "}\n"
        "extern \"C\" IOService *tb375fc_agx_accelerator_allocate(void) { return new AGXAccelerator; }\n"
    )
    agx_o = mali_out / "Tb375fcAgxAccel26C5035r.o"
    compile_from_recipe(cxx_rec, agx_src, agx_o, [f"-I{osfmk_inc}"])
    agx_pac = align_object_pac(agx_o, "__ZTV14AGXAccelerator", accel_slots, {})
    agx_late = make_late(objcopy, agx_pac, "Tb375fcAgxAccel26C5035r.cpp")

    agx_bind_s = mali_out / "agx-26C5035r-bindings.S"
    agx_abs_s = mali_out / "agx-26C5035r-abs.S"
    agx_bind_lines = [".text", ".p2align 2"]
    agx_abs_lines = []
    for sym in (
        "__ZN13IOAccelerator10gMetaClassE",
        "__ZN13IOAcceleratorC2EPK11OSMetaClass",
        "__ZN13IOAcceleratorD2Ev",
    ):
        addr = all_syms_kc[sym] + slide
        if sym.endswith("gMetaClassE"):
            agx_abs_lines.extend([f".globl {sym}", f".set {sym}, {addr:#x}"])
        else:
            agx_abs_lines.extend([f".globl {sym}.original", f".set {sym}.original, {addr:#x}"])
            agx_bind_lines.extend([f".globl {sym}", f"{sym}:", "    bti c", f"    b {sym}.original", ".p2align 2"])
    agx_bind_s.write_text("\n".join(agx_bind_lines) + "\n")
    agx_abs_s.write_text("\n".join(agx_abs_lines) + "\n")
    agx_bind_o = mali_out / "agx-26C5035r-bindings.o"
    agx_abs_o = mali_out / "agx-26C5035r-abs.o"
    for sp, op in ((agx_bind_s, agx_bind_o), (agx_abs_s, agx_abs_o)):
        subprocess.run([clang_bin, "-arch", "arm64e", "-mkernel", "-isysroot", ios_sdk, "-c", str(sp), "-o", str(op)], check=True)

    agx_glue_src = mali_out / "Tb375fcAgxGlue26C5035r.cpp"
    agx_glue_src.write_text(
        "#include <IOKit/IOLib.h>\n"
        "#include <IOKit/IOPlatformExpert.h>\n"
        "#include <IOKit/IOService.h>\n"
        "#include <libkern/OSKextLib.h>\n"
        "#include <libkern/c++/OSBoolean.h>\n"
        "#include <libkern/c++/OSDictionary.h>\n"
        "#include <libkern/c++/OSMetaClass.h>\n"
        "#include <mach/kmod.h>\n"
        "#include <pexpert/pexpert.h>\n"
        "extern \"C\" {\n"
        "extern kmod_info_t g_kernel_kmod_info;\n"
        "void tb375fc_agx_accel_mod_init(void) __asm(\"__GLOBAL__sub_I_Tb375fcAgxAccel26C5035r.cpp\");\n"
        "IOService *tb375fc_agx_accelerator_allocate(void);\n"
        "}\n"
        "extern \"C\" void tb375fc_agx_accelerator_probe(void) {\n"
        "    static bool done = false;\n"
        "    if (done) return;\n"
        "    uint32_t stage = 0;\n"
        "    if (!PE_parse_boot_argn(\"mali\", &stage, sizeof(stage)) || stage < 4u) return;\n"
        "    done = true;\n"
        "    OSReturn krGfx = OSKextLoadKextWithIdentifier(\"com.apple.iokit.IOGraphicsFamily\");\n"
        "    IOLog(\"AGXAccelerator: load IOGraphicsFamily rc=0x%x\\n\", (unsigned)krGfx);\n"
        "    void *handle = OSMetaClass::preModLoad(g_kernel_kmod_info.name);\n"
        "    if (!handle) { IOLog(\"AGXAccelerator: preModLoad failed\\n\"); return; }\n"
        "    tb375fc_agx_accel_mod_init();\n"
        "    OSReturn postKr = OSMetaClass::postModLoad(handle);\n"
        "    if (postKr != kOSReturnSuccess) { IOLog(\"AGXAccelerator: postModLoad rc=0x%x\\n\", (unsigned)postKr); return; }\n"
        "    IOService *root = IOService::getPlatform();\n"
        "    IOService *accel = root ? tb375fc_agx_accelerator_allocate() : nullptr;\n"
        "    OSDictionary *props = accel ? OSDictionary::withCapacity(12) : nullptr;\n"
        "    if (!accel || !props || !accel->init(props)) {\n"
        "        OSSafeReleaseNULL(props); OSSafeReleaseNULL(accel); return;\n"
        "    }\n"
        "    OSSafeReleaseNULL(props);\n"
        "    accel->setName(\"AGXAccelerator\");\n"
        "    accel->setProperty(\"MetalPluginName\", \"NativeAdrenoMetal\");\n"
        "    accel->setProperty(\"MetalPluginClassName\", \"NativeAdrenoMetalDevice\");\n"
        "    accel->setProperty(\"MetalStatisticsName\", \"MetalStatistics\");\n"
        "    accel->setProperty(\"IOGLBundleName\", \"AppleMetalOpenGLRenderer\");\n"
        "    accel->setProperty(\"IOGLESBundleName\", \"AppleMetalGLRenderer\");\n"
        "    accel->setProperty(\"IOGLESMetalBundleName\", \"AppleMetalGLRenderer\");\n"
        "    accel->setProperty(\"IOGLESDefaultUseMetal\", kOSBooleanTrue);\n"
        "    accel->setProperty(\"BuiltIn\", kOSBooleanTrue);\n"
        "    accel->setProperty(\"IOAccelIndex\", 0ULL, 32);\n"
        "    accel->setProperty(\"model\", \"ARM Mali-G615\");\n"
        "    accel->setProperty(\"NativeSandboxGrantAll\", kOSBooleanTrue);\n"
        "    if (accel->attach(root) && accel->start(root)) {\n"
        "        accel->registerService();\n"
        "        uint32_t mcnt = 0;\n"
        "        if (OSDictionary *m = IOService::serviceMatching(\"IOAccelerator\")) {\n"
        "            if (OSIterator *it = IOService::getMatchingServices(m)) {\n"
        "                while (it->getNextObject()) ++mcnt;\n"
        "                it->release();\n"
        "            }\n"
        "            m->release();\n"
        "        }\n"
        "        IOLog(\"AGXAccelerator: PUBLISHED (IOAccelerator -> MetalPluginName=NativeAdrenoMetal, matchCount=%u)\\n\", mcnt);\n"
        "    } else {\n"
        "        IOLog(\"AGXAccelerator: attach/start FAILED\\n\");\n"
        "        accel->detach(root); accel->release();\n"
        "    }\n"
        "}\n"
    )
    agx_glue_o = mali_out / "Tb375fcAgxGlue26C5035r.o"
    compile_from_recipe(cxx_rec, agx_glue_src, agx_glue_o, [f"-I{osfmk_inc}"])

    # 3. Tb375fcDummyEth.cpp (virtual en0 + IONetworkingFamily bindings)
    eth_out = out / "eth"
    eth_out.mkdir(exist_ok=True)
    eth_o = eth_out / "Tb375fcDummyEth.o"
    compile_from_recipe(
        cxx_rec,
        mali_repo / "drivers/net/Tb375fcDummyEth.cpp",
        eth_o,
        [f"-isystem{macosx_sdk}/System/Library/Frameworks/Kernel.framework/Headers", f"-I{osfmk_inc}"],
    )
    eth_late = make_late(objcopy, eth_o, "Tb375fcDummyEth.cpp")
    ionet_syms = {}
    for eid, ms in by_mod.items():
        if "IONetworkingFamily" in eid:
            ionet_syms.update(ms)
    nm_u = subprocess.check_output(["xcrun", "nm", "-u", str(eth_late)], text=True).splitlines()
    net_undefs = sorted({l.strip().split()[-1] for l in nm_u if l.strip() and any(t in l for t in ("IONetwork", "IOEthernet", "IOMbuf"))})
    eth_bind_txt = [".text", ".p2align 2"]
    eth_addr_txt = []
    for sym in net_undefs:
        if sym in ionet_syms:
            addr = ionet_syms[sym] + slide
            if sym.endswith("gMetaClassE") or sym.startswith("__ZTV") or sym.startswith("__ZTI"):
                eth_addr_txt.extend([f".globl {sym}", f".set {sym}, {addr:#x}"])
            else:
                eth_addr_txt.extend([f".globl {sym}.original", f".set {sym}.original, {addr:#x}"])
                eth_bind_txt.extend([f".globl {sym}", f"{sym}:", "    bti c", f"    b {sym}.original", ".p2align 2"])
        else:
            assert "_RESERVEDIONetworkController" in sym, f"Missing IONetworkingFamily symbol: {sym}"
            eth_bind_txt.extend([f".globl {sym}", f"{sym}:", "    bti c", "    ret", ".p2align 2"])
    eth_bind_s, eth_addr_s = eth_out / "eth-bindings.S", eth_out / "eth-addresses.S"
    eth_bind_o, eth_addr_o = eth_out / "eth-bindings.o", eth_out / "eth-addresses.o"
    eth_bind_s.write_text("\n".join(eth_bind_txt) + "\n")
    eth_addr_s.write_text("\n".join(eth_addr_txt) + "\n")
    for sp, op in ((eth_bind_s, eth_bind_o), (eth_addr_s, eth_addr_o)):
        subprocess.run([clang_bin, "-arch", "arm64e", "-mkernel", "-isysroot", ios_sdk, "-c", str(sp), "-o", str(op)], check=True)
    print(f"Generated Tb375fcDummyEth ({len(net_undefs)} IONetworkingFamily bindings)")

    # 4. Tb375fcPower.cpp (MT6375 charger aicr=2500 + MM8013 battery)
    pwr_out = out / "power"
    pwr_out.mkdir(exist_ok=True)
    pwr_o = pwr_out / "Tb375fcPower.o"
    compile_from_recipe(cxx_rec, mali_repo / "drivers/power/Tb375fcPower.cpp", pwr_o, [f"-I{osfmk_inc}"])

    # 5. Archive into libTb375fcDesktop.a
    arc = out / "libTb375fcDesktop.a"
    arc.unlink(missing_ok=True)
    subprocess.run(
        [
            "xcrun", "ar", "rcs", str(arc),
            str(disp_late), str(pres_late), str(glue_o), str(gop_bind_o), str(gop_abs_o),
            str(mali_o), str(agx_late), str(agx_glue_o), str(agx_bind_o), str(agx_abs_o),
            str(eth_late), str(eth_bind_o), str(eth_addr_o),
            str(pwr_o),
        ],
        check=True,
    )
    print(f"PASS: built {arc} ({arc.stat().st_size:,} B)")


if __name__ == "__main__":
    main()

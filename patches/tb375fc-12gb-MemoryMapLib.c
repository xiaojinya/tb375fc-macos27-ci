/**
  Lenovo TB375FC (MediaTek MT6897 / Dimensity 8300, 12 GiB RAM, Tianma 144Hz)
  static memory map for Mu-Silicium UEFI (Plan B payload-aware layout).

  Every address below is derived strictly from the live 12 GiB unit dump:
    E1  firmware/extracted/tb375fc-unit/system_dump/iomem.txt
    E2  firmware/extracted/tb375fc-unit/system_dump/live-fdt.dts
    E3  ZUI_16.0.20.091_PRC stock vendor_boot / boot headers

  DRAM is 12 GiB from 0x40000000 to 0x33FFFFFFF (0x300000000 bytes, dual 6 GiB
  ranks with mblock-8-dramc-rk0 at 0x1BFFFE000 and mblock-9-dramc-rk1 at
  0x33FFFE000). Panel confirmed as nt36532_dsi_vdo_144hz_tianma_lcm_drv with
  active framebuffer at 0xFC16F000 (size 0x03E90000).

  SPDX-License-Identifier: BSD-2-Clause-Patent
**/

#include <Library/BaseLib.h>
#include <Library/DebugLib.h>
#include <Library/MemoryMapLib.h>

#define TB375FC_FD_BASE            0x40000000ULL
#define TB375FC_FD_AREA_END        0x47C00000ULL
#define TB375FC_STACK_SIZE         0x00040000ULL

#define TB375FC_PAYLOAD_BASE       0x40800150ULL
#define TB375FC_PAYLOAD_RESERVED   0x40800000ULL
#define TB375FC_PAYLOAD_SIZE       0x03E00000ULL
#define TB375FC_PAYLOAD_END        0x44601000ULL

STATIC
EFI_MEMORY_REGION_DESCRIPTOR
gMemoryDescriptor[] = {
  // Name, Address, Length, HobOption, ResourceType, ResourceAttribute, MemoryType, ArmAttribute

  // --- Low DRAM: 0x40000000 - 0x4817FFFF (UEFI FD + Plan B Payload + Stack + Heap + LK DTB + PStore) ---
  {"UEFI FD",            0x40000000, 0x00800000, AddMem, SYS_MEM, SYS_MEM_CAP, BsCode, WRITE_BACK},
  {"Payload",            0x40800000, 0x03E01000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},
  {"UEFI Stack",         0x44601000, 0x00040000, AddMem, SYS_MEM, SYS_MEM_CAP, BsData, WRITE_BACK},
  {"DXE Heap",           0x44641000, 0x035BF000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK},
  {"DDR Kernel Tail",    0x47C00000, 0x00080000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN},
  {"LK DTB",             0x47C80000, 0x00400000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},
  {"AEE Debug KInfo",    0x48080000, 0x00010000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},       // mblock-1
  {"PStore",             0x48090000, 0x000E0000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_THROUGH_XN}, // mblock-2
  {"MiniRdDump",         0x48170000, 0x00010000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},       // mblock-3

  // --- 0x48180000 - 0xFC16EFFF: Strictly matched to live 12 GiB ZUI 16.0.20.091 FDT + /proc/iomem ---
  {"DDR Free 0",         0x48180000, 0x00281000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x48180000-0x48400fff
  {"Crypto HW",          0x48401000, 0x00001000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-6-crypto_hw
  {"DDR Free 1",         0x48402000, 0x003FE000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x48402000-0x487fffff
  {"BL31",               0x48800000, 0x00200000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-4-BL31-reserved
  {"DDR Free 2",         0x48A00000, 0x1E500000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x48a00000-0x66efffff
  // LK boot ramdisk / mtkloader UEPL LZMA payload window: 144 MiB at 0x66f00000..0x6fefffff.
  {"Boot Ramdisk",       0x66F00000, 0x09000000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // 0x66f00000-0x6fefffff
  {"DDR Free 3",         0x6FF00000, 0x000FE000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x6ff00000-0x6fffdfff
  {"Security Dice",      0x6FFFE000, 0x00001000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-13-security_dice_common
  {"DDR Free 4",         0x6FFFF000, 0x00001000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x6ffff000-0x6fffffff
  {"TEE Reserved",       0x70000000, 0x05000000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-25-tee-reserved
  {"DDR Free 5",         0x75000000, 0x05000000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x75000000-0x79ffffff
  {"ADSP Reserved",      0x7A000000, 0x01230000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-36-adsp_image_reserved
  {"DDR Free 6",         0x7B230000, 0x00BD0000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x7b230000-0x7bdfffff
  {"SMMU ProtPGD",       0x7BE00000, 0x02200000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-21-platform_mtksmmu_protpgd
  {"AEE LK",             0x7E000000, 0x00800000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-5-aee_lk
  {"DDR Free 7",         0x7E800000, 0x00400000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x7e800000-0x7ebfffff
  {"GPU TEE MCUPM",      0x7EC00000, 0x01200000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-38/14/24/23
  {"DDR Free 8",         0x7FE00000, 0x00070000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x7fe00000-0x7fe6ffff
  {"GPUEB Shared",       0x7FE70000, 0x00180000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-44-me_GPUEB_SHARED
  {"DDR Free 9",         0x7FFF0000, 0x0000B000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x7fff0000-0x7fffafff
  {"CSFFW EMI CCU",      0x7FFFB000, 0x00105000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-43/10/32
  {"DDR Free 10",        0x80100000, 0x0CB00000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x80100000-0x8cbfffff
  {"CONNSYS WiFi SCP",   0x8CC00000, 0x02120000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-39/40/41
  {"DDR Free 11",        0x8ED20000, 0x00030000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x8ed20000-0x8ed4ffff
  {"APU SCP Share",      0x8ED50000, 0x00B48000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-34/31
  {"DDR Free 12",        0x8F898000, 0x00068000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x8f898000-0x8f8fffff
  {"APU Secure",         0x8F900000, 0x00700000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-35/33
  {"DDR Free 13",        0x90000000, 0x0F06F000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x90000000-0x9f06efff
  {"SSPM MET Res",       0x9F06F000, 0x00F90000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-46/29/22
  {"DDR Free 14",        0x9FFFF000, 0x1EB01000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x9ffff000-0xbeafffff
  {"VCP SCP ATF",        0xBEB00000, 0x01500000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-37/30/12
  {"DDR Free 15",        0xC0000000, 0x38000000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0xc0000000-0xf7ffffff
  {"ADSP Shared",        0xF8000000, 0x00530000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-42-adsp_shared_reserved
  {"DDR Free 16",        0xF8530000, 0x032D0000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0xf8530000-0xfb7fffff
  {"DFD SoC Dump",       0xFB800000, 0x00300000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-28-platform-debug_dfdsoc_dump
  {"DDR Free 17",        0xFBB00000, 0x00100000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0xfbb00000-0xfbbfffff
  {"DFD MCU Dump",       0xFBC00000, 0x00280000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-7-platform-debug_dfdmcu_dump
  {"DDR Free 18",        0xFBE80000, 0x002AF000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0xfbe80000-0xfc12efff
  {"SLBC Shared",        0xFC12F000, 0x00040000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-45-platform-debug_slbc_shared

  // --- Framebuffer (live FDT mblock-15-framebuffer: 0xFC16F000 + 0x03E90000 = 0xFFFFF000) ---
  {"Display Reserved",   0xFC16F000, 0x03E90000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_THROUGH_XN}, // 0xfc16f000-0xffffefff

  // --- High DRAM above 4 GiB (12 GiB unit: 0x100000000 - 0x33FFFFFFF) ---
  // Preserves 0x12FFB0000-0x12FFFFFFF (iomem reserved), 0x1BFFFE000-0x1BFFFFFFF (mblock-8-dramc-rk0),
  // and 0x32C510000-0x33FFFFFFF (all top TEE/GZ/MKP/log_store/dramc-rk1 reservations).
  // DarwinBoot places the XNU window cleanly inside DDR Bank 1b (0x130000000..0x1BFFFDFFF, 2.25 GiB)
  // or DDR Bank 2 (0x1C0000000..0x32C50FFFF, 5.69 GiB).
  {"DDR Top Page",       0xFFFFF000, 0x00001000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN},
  {"DDR Bank 1a",       0x100000000, 0x2FFB0000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x100000000-0x12ffaffff
  {"DDR Bank 1 Res",    0x12FFB0000, 0x00050000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // 0x12ffb0000-0x12fffffff
  {"DDR Bank 1b",       0x130000000, 0x8FFFE000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x130000000-0x1bfffdfff
  {"DRAMC Rank 0",      0x1BFFFE000, 0x00002000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // mblock-8-dramc-rk0
  {"DDR Bank 2",        0x1C0000000,0x16C510000, AddMem, SYS_MEM, SYS_MEM_CAP, Conv,   WRITE_BACK_XN}, // 0x1c0000000-0x32c50ffff
  {"Secure Top 12G",    0x32C510000, 0x13AF0000, AddMem, MEM_RES, SYS_MEM_CAP, Reserv, WRITE_BACK},    // 0x32c510000-0x33fffffff

  // --- Register windows (MT6897 /soc nodes from live-fdt.dts) ---
  {"GIC Distributor",    0x0C400000, 0x00040000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"GIC Redistributor",  0x0C440000, 0x00200000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"Top Ck Gen",         0x10000000, 0x00001000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"Infra Cfg AO",       0x10001000, 0x00001000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"Pinctrl",            0x10005000, 0x00001000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"EMI",                0x10219000, 0x00001000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"UART0",              0x11001000, 0x00001000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"UART1",              0x11002000, 0x00001000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"UFS Host",           0x112B0000, 0x00003000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"UFS AO Cfg",         0x112B8000, 0x00001000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"UFS PDN Cfg",        0x112BB000, 0x00001000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"Display MMSYS",      0x14000000, 0x00020000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"SPMI Master",        0x1CC04000, 0x00001000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"WatchDog Timer",     0x1C00A000, 0x00001000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE},
  {"Keypad",             0x1C00E000, 0x00001000, AddDev, MMAP_IO, UNCACHEABLE, MmIO,   NS_DEVICE}
};

VOID
GetMemoryMap (
  OUT EFI_MEMORY_REGION_DESCRIPTOR **MemoryDescriptor,
  OUT UINT8                         *MemoryDescriptorCount)
{
  EFI_PHYSICAL_ADDRESS FdBase    = FixedPcdGet64 (PcdFdBaseAddress);
  UINT64               FdEnd     = FdBase + FixedPcdGet32 (PcdFdSize);
  UINT64               StackBase = FixedPcdGet64 (PcdCPUCoresStackBase);
  UINT64               HeapBase  = StackBase + TB375FC_STACK_SIZE;

  ASSERT (FdBase == TB375FC_FD_BASE);
  ASSERT (FdEnd > FdBase);
  ASSERT (FdEnd <= TB375FC_PAYLOAD_RESERVED);
  ASSERT (StackBase == TB375FC_PAYLOAD_END);
  ASSERT (HeapBase < TB375FC_FD_AREA_END);

  for (UINTN Index = 0; Index < ARRAY_SIZE (gMemoryDescriptor); Index++) {
    EFI_MEMORY_REGION_DESCRIPTOR *Region = &gMemoryDescriptor[Index];

    if (AsciiStrCmp (Region->Name, "UEFI FD") == 0) {
      Region->Address = FdBase;
      Region->Length  = FixedPcdGet32 (PcdFdSize);
    } else if (AsciiStrCmp (Region->Name, "UEFI Stack") == 0) {
      Region->Address = StackBase;
    } else if (AsciiStrCmp (Region->Name, "DXE Heap") == 0) {
      Region->Address = HeapBase;
      Region->Length  = TB375FC_FD_AREA_END - HeapBase;
    }
  }

  *MemoryDescriptor      = gMemoryDescriptor;
  *MemoryDescriptorCount = ARRAY_SIZE (gMemoryDescriptor);
}

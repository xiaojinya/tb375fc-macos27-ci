# TB375FC 从 UEFI 菜单到 macOS 内核加载的排障手册

2026-12-30 · Lenovo TB375FC / P98300DA2 · MT6897 · 12 GiB · 天马 NT36532 · ZUI 16.0.20.091_PRC · 原厂 LK · 已解锁

目标为裸机加载 macOS 27.3（26C5035r，arm64e，xnu-12377）的 142,786,560 B 内核。本手册覆盖到 DarwinBoot 读取内核，尚未验证 XNU 实机启动。

**首要任务是复现测试 1 的菜单。** 测试 5 在恢复原厂 vendor_boot、没有 macOS 载荷时仍重启。现有证据无法确定复位发生在 LK、BootShim 还是 UEFI。暂时保留原厂 vbmeta 和 vendor_boot，先隔离 boot 镜像与写入路径。

## 一、实机记录与证据边界

以下现象来自机主测试 1–5。没有对应的逐次分区回读、选槽记录或 LK 复位日志。

| 测试 | 组合 | 观察结果 | 能得出的结论 |
|---|---|---|---|
| 1 | Fastboot，原版 12 GiB UEFI，原厂 vendor_boot | Silicium 和 UniXNU 菜单，无系统提示 | 此组合曾进入菜单 |
| 2、3 | 大载荷并入 boot，分别用 Fastboot 和 SPFlashTool | Orange State 后循环重启，未见黄条 | 未观察到标记，不能据此定位 DXE 前复位 |
| 4 | 定制 vendor_boot，先追加 FAT，后替换 PLATFORM | Logo 后约 10 秒闪屏重启 | 未证明 LK 交付 FAT，也未证明 XnuLz 已运行 |
| 5 | SPFlashTool，候选 UEFI，原厂 vendor_boot，短镜像及补零版 | 均重启，恢复原厂 boot 后可进 Android | 仍需区分镜像内容、写入结果和启动状态 |

## 二、离线核验

[原始比较日志](../logs/uefi_boot_1_5_review.log)记录的是工作区文件。测试 5 候选文件与当时实际刷入字节是否一致，仍需回读确认。

| 项目 | A · 测试 1 基线 | B · 测试 5 候选 |
|---|---|---|
| 文件 | `uefi-boot-12gb.img` | `uefi-boot-12gb-vboot.img` |
| 文件大小 / boot 版本 | 618,496 B / v4 | 618,496 B / v4 |
| kernel_size（含追加 DTB） | 607,198 B | 606,875 B |
| BootShim / DTB | 336 B / 1,815 B | 两项均与 A 逐字节相同 |
| FD / FVMAIN 尾部余量 | 8 MiB / 1,376 B | 8 MiB / 1,376 B |
| Boot Ramdisk（右端不含） | [0x66F00000, 0x6EF00000) | [0x66F00000, 0x6FF00000) |
| DDR Free 3 大小 | 0x010FE000 | 0x000FE000 |

### SHA-256 校验清单

```text
670e62b573715a7c1e7f75be6c8fd7020647dc6accfff5422c816e4e08c6b0f4  uefi-boot-12gb.img
893b3163efafe62f61e8e5ed84d9179d77ffc8c0b6cc5a66c5762784147187b8  uefi-boot-12gb-vboot.img
```

- **内存表**。早期表和内层 13 份副本均同步调整。两版 DDR Free 3 均止于 Security Dice 起点 0x6FFFE000，未见该处重叠。B 仅剩 1,016 KiB 相邻空闲空间，运行时分配影响未知。见 [MemoryMapLib.c 第 52–57 行](../patches/tb375fc-12gb-MemoryMapLib.c#L52)。
- **构建差异**。两版解压后的内层卷有 944 字节不同，包含内存表、调试标识以及 DarwinBoot、SmBiosTableDxe 的变化。外层还有构建时间等差异。相同的 FVMAIN 余量不能解释为何只有 B 失败。无内核时通常不会触发内核读取上限。使用独立新目录重建以排除缓存，保留旧工作树。
- **写入与选槽**。按 [AOSP A/B 规范](https://source.android.com/docs/core/architecture/bootloader/updating)，Bootloader 修改槽位分区时应更新成功标志与重试计数。不能假定 Download Agent 执行相同操作，也没有证据证明它改写了 misc 或 boot_para。不要清除两者。补零版仍失败降低了旧尾部残留的嫌疑，须以回读为准。
- **AVB**。按 [AVB 解锁状态说明](https://android.googlesource.com/platform/external/avb/+/master/README.md)，解锁后部分校验错误可按非致命处理。测试 1 支持保留 flags=0 复测，无法证明 091 LK 对修改后的 vendor_boot 一定放行。无需预先关闭验证。

## 三、四步排障流程

本手册只提供只读命令。涉及写入的实验须另行获得明确授权，核实原厂恢复材料。每次只观察一次启动，出现循环重启就停止重复尝试，先记录实际槽位与剩余次数。

### 1. 复现 A 的原始组合

在项目根目录和 Bootloader Fastboot 环境分别核对文件与设备状态。设备不支持的变量记为“未知”。

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath 'artifacts/uefi-boot-12gb.img','artifacts/uefi-boot-12gb-vboot.img'
fastboot getvar current-slot
fastboot getvar partition-size:boot_a
fastboot getvar slot-successful:a
fastboot getvar slot-unbootable:a
fastboot getvar slot-retry-count:a
fastboot getvar slot-successful:b
fastboot getvar slot-unbootable:b
fastboot getvar slot-retry-count:b
```

确认目标槽位、原厂 091 LK、vendor_boot、vbmeta 和 init_boot 状态，记录后者是否仍为 Magisk 版本。按测试 1 的 Fastboot 路径复现 A。回读时对短镜像只比较分区前 618,496 B，另记尾部。不能直接比较短文件与整分区哈希。

**通过** → 进入 Silicium 和 UniXNU 菜单，继续第 2 步。  
**失败** → 暂停更换固件，核对实际选槽、回读、LK 日志和复位原因。此时不能归因于 136 MiB 内核。

### 2. 同一写入路径改用 B

保持其他分区和启动条件不变，沿用第 1 步的 Fastboot 路径，只换成 B。记录写入前后和尝试启动后的 A/B 状态。

**B 成功** → B 也能启动，优先核查历史 SPFlashTool 写入结果与启动状态，尚不能判定工具故障。  
**B 失败** → 若回读正确且实际选槽一致，支持镜像相关回归，继续第 3 步。若选槽改变，先停止对比。

### 3. 构建 C，仅调整实际使用的 DarwinBoot

以 A 的源码和工具链为基线，保留 128 MiB、原版 BootShim、DTB 和 RamDisk 驱动。独立构建，只把内核路径的 ReadFile 限制从 SIZE_128MB 调为 SIZE_256MB。复核最终 FD 内的加载器和内存表，仍使用原厂 vendor_boot。

**C 成功** → 可作为下一步基线。若 B 失败，重点核查 144 MiB 布局和其余构建差异，尚不能单独归因于内存表。  
**C 失败** → 停止加入载荷，先比较同环境重建的未修改 A 与已知成功 A，收集早期启动证据。

### 4. 先验证载荷传递，再加载完整内核

先在原厂 vendor_boot 上验证诊断标记本身可见，再使用仅含已知标识文件的小型 FAT 测试载荷。保持 boot 不变，验证到 M3 后才换为完整 27 MiB FAT。优先使用已可用的串口或持久化日志，屏幕仅作辅助。

| 检查点 | 需要记录的证据 |
|---|---|
| M0 | UEFI 早期入口标记和复位原因 |
| M1 | Tb375fcRamDisk 入口 |
| M2 | 0x66F00000 的首扇区、卷标和 55 AA 签名 |
| M3 | Block I/O、Simple File System 状态及标识文件读取结果 |
| M4 | XnuLz 入口、160 MiB 分配状态及实际物理地址 |
| M5 | 解压后内核长度 142,786,560 B 及与原文件一致的哈希 |
| M6 | 实际加载器来源、ReadFile 返回值与实际读取字节数 |

M0 缺失时先确认日志通道，再查 LK。M2 不匹配时先查分片选择与落址。M3 成功而 M4 失败时核查启动配置和连续页分配。M5 成功而 M6 失败时检查实际加载器版本。M6 成功也仅证明读取完成。

## 四、载荷方案与限制

**建议保留 128 MiB Boot Ramdisk，单独分配 160 MiB 内层 FAT32，并将实际 DarwinBoot 读取上限设为 256 MiB。** 外层 FAT16 约 27 MiB，存放 XnuLz、DarwinBoot、fatpart.lzma 与 kernel.lzma。

- [XnuLz.c 第 327–343 行](../forks/xiaoxin-pad-pro-12.7-2025-ipados27/uefi/XnuLzPkg/Application/XnuLz/XnuLz.c#L327)先尝试在 4 GiB 以下分配连续页，失败后尝试任意地址。因此无需将完整内核塞进 LK 保留窗口。实际分配和后续地址可用性待实机验证。
- [XnuLz.c 第 397–422 行](../forks/xiaoxin-pad-pro-12.7-2025-ipados27/uefi/XnuLzPkg/Application/XnuLz/XnuLz.c#L397)优先查找已注册的加载协议，仅在未找到时加载外层 DarwinBoot.efi。只换外层文件可能仍使用旧上限。
- [参考 RamDisk 驱动第 380–391 行](../forks/sdljwk-tb375fc-unixnu-ci/uefi-tb375fc/Platforms/Lenovo/tb375fcPkg/Drivers/Tb375fcRamDisk/Tb375fcRamDisk.c#L380)检查 0x40800150 与 0x66F00000。追加在原厂分片后面的 FAT 可能不在探测位置。还需核对实际构建所用源码和 LK 落址。

| vendor_boot v4 | 091 原厂 | 本地替换版 |
|---|---:|---:|
| PLATFORM | 25,820,221 B | 28,311,552 B |
| RECOVERY | 1,033,159 B | 1,033,159 B |
| ramdisk 合计 | 26,853,380 B | 29,344,711 B |
| 首四字节 | 02 21 4C 18 | EB 58 90 55 |

25.61 MiB 是原厂两片总量。按 [AOSP vendor_boot 规范](https://source.android.com/docs/core/architecture/partitions/vendor-boot-partitions)，GKI 的两类 ramdisk 压缩格式应匹配。裸 FAT 偏离原厂格式，091 LK 是否检查 LZ4 魔数仍未知。[打包脚本第 618 行](../scripts/linux/build_vendor_boot_macos27_12gb.sh#L618)的 35 MiB 是本地断言，尚未证实为 LK 硬限制。离线 FAT 和解压测试不能代替 M2–M6。

若 LK 传递路径受阻，优先单独验证 USB-C 主机、存储枚举与 FAT32 文件读取，再评估 UFS。当前 FD 调试标识未确认有可用的相关存储驱动。XNU 的 UFS 驱动不能证明 UEFI 阶段具备读盘能力。

## 五、实机记录表

每次试验单独填写一行，原始日志保存在项目 logs 目录，分享前移除序列号等敏感信息。

| 试验 | 镜像哈希前缀 / 写入方式 | 回读结果 | 实际槽位 / 成功标志 / 剩余次数 | 最后可确认检查点 | 复位原因 / 日志路径 |
|---|---|---|---|---|---|
| A 基线 | 670e62b5 / Fastboot | 未回读（Fastboot OKAY） | 刷前：`a / yes / 1`（`b / no / 0`） | 点亮 Project Silicium + UniXNU 菜单 | 通过（机主确认“点亮了”） |
| B 对照 | 893b3163 / Fastboot | 未回读（Fastboot OKAY，2.795s） | 刷前/后：`a / yes / 1`（`b / no / 0`） | 点亮 Project Silicium + UniXNU 菜单 | 通过（与 SPFlashTool 失败形成明确对照，可跳过步骤 3） |
| C 仅改读取上限 | 待构建 | 待测 | 待测 | 待测 | 待测 |
| 小 FAT | a996e71c / Fastboot（206.19s） | 未回读（Fastboot OKAY） | 刷前/后：`a / yes / 1`（`b / no / 0`） | **M3 实机通过**：`shown 3 entries, default 0 'probe' (PROBE OK - Return to firmware)` | 通过（证明 091 LK 直接放行裸 FAT16 `vendor_boot_a` 并投递到 `0x66F00000`，`Tb375fcRamDisk` 与 `UniXNU` 读取全通） |
| 完整载荷 | c911113d + 5e862b4b / Fastboot | 离线回读 100% PASS | 刷前/后：`a / yes / 1`（`b / no / 0`） | **macOS 27.3 XNU 裸机实机启动全通！** `AMFI` / `ACM` / `CoreAnalyticsHub` / `APFS v3288.60.7` / `ASP` / `bsd_init` 0 Panic 跑通至 `rooting via boot-uuid` → `Waiting on boot-uuid-media` | 关键破案：(1) `DeviceBootManagerAfterConsole` 移至 `EndOfDxe` 后解除 `XnuLz.efi` `Access Denied`；(2) 开启 `-v serial=0 vc-text=1`；(3) 修补 `vc_colors` 32bpp Alpha `0x00RRGGBB -> 0xFFRRGGBB` 解决 MT6897 OVL 透明不可见 |

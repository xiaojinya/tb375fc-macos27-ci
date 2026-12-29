# 06. Mali-G615 GPU 硬件加速与 120Hz 实现深度分析

> **审计结论**：通过逐文件源码审查 `liimagination/UniXNU-tb375fc` (`feat/ipados27-nativemali-120hz` 与 `feat/mali-panvk-m2v2`)，`nativemali` 与 `120hz` **并非营销噱头，也不是软件渲染伪装**——该分支真实实现了**完整的 ARM Mali-G615 硬件 GPU 驱动、硬件 CSF 命令流提交与直接从 Apple AIR 编译到 Mali Valhall 机器码的原生 Metal 渲染管线**；但必须严格区分其在不同 OS 分支（iPadOS 27 vs macOS 27）与不同面板（天马 vs BOE）上的实际运行状态。

---

## 一、Mali-G615 硬件规格与驱动底层事实（源码核实）

- **GPU 型号与架构**：ARM **Mali-G615**（4th-Gen **Valhall `Arch 11.8`**，`GPU_ID = 0xB8A31030`，Command Stream Frontend **CSF**，非旧款 Job Manager）。
  - *核心数说明*：满血 MT6897 硅片为 6 核 MC6（`SHADER_PRESENT = 0x130013`，如 `buntos` Linux 实测），部分平板批次屏蔽 1 核为 5 核 MC5（`0x130011`，如 `liimagination` 实机）；内核驱动 `Tb375fcMaliDriver.cpp` 动态读取 `GPU_SHADER_PRESENT_LO` 写入 `glbIn->core_en_mask`，**同时兼容 5 核与 6 核批次**。
- **GPU 上电与频率解锁（源码：`kdriver/Tb375fcMaliDriver.cpp:82-202`）**：
  - 联发科不能直接访问 `0x13000000` Mali 寄存器，必须先映射 `MFG_RPC (0x13F90000)`、`GPUEB_GPR (0x13C2F000)`、`GPUEB_MBOX (0x13C62000)` 与 `GPUEB_DRAM (0x7FE70000)`，通过邮箱通道 `MBOX_CH_GPUFREQ (ch=1)` 依次发送 `CMD_INIT_SHARED_MEM (0)`（校验魔数 `0xBABADADA`）→ `CMD_POWER_CONTROL (6, 1)` → `CMD_ACTIVE_SLEEP_CONTROL (7, 1)` → `CMD_COMMIT (8)`，将 GPU 从默认 26 MHz 解锁至 **1206–1400 MHz**（空闲降至 `265 MHz @ 0.60 V`）。
- **GPU 固件与 MMU 内存管理**：
  - **固件**：加载 290,816 B 的 `mali_csffw.bin`（头部魔数 `0xC3F13A6E`，接口版本 `v2.5 / 0x02050000`，SHA-256 `4e41030636f7...`）至 4 MiB `csfArenaDesc`，建立 4 级 ARM64 LPAE 页表映射到 `AS0`，刷缓存（`dc civac` + `dsb sy`，因 `coherency=0`）后写 `MCU_CONTROL = AUTO (2)` 启动片上 Cortex-M MCU。
  - **关键 Valhall 陷阱修复**：`AS_MEMATTR` 必须设为 `0x4C4C4C4C4C4C8F4C`（Valhall 合法 Inner WB 编码为 `0x8F` 而非 ARM CPU 标准 `0xFF`）。
  - **多进程隔离与调度**：硬件仅有 `AS0..AS7`（8 个地址空间）。`AS0` 归 MCU，`Slot 0`（`AS1 + CSG0`）永久钉死给主合成器（iPadOS 为 `backboardd`，macOS 为 `WindowServer`），其余进程按 LRU 通过真实 **`CSG_STATE_SUSPEND` / `CSG_STATE_RESUME`**（保留 96 个 CSF 寄存器与独立 `suspend_buf`）复用 `Slots 1..6`，彻底避免多进程崩溃拖垮主界面。

---

## 二、两代 Metal 硬件加速架构对比（源码实证）

`liimagination/UniXNU-tb375fc` 仓库内完整保留了两代真实 GPU 加速架构：

### 1. 第一代：进程内 `metal2vulkan` + Mesa PanVK v11（macOS 27.3 `feat/mali-panvk-m2v2`）
- **源码路径**：`userspace/metal-plugin/NativeAdrenoMetalPlugin.mm` + `userspace/panvk-darwin/panthor_darwin_shim.c` + `mesa-panvk-darwin.patch` + `v11.xml` + `drivers/gpu/Tb375fcMaliDriver.cpp`。
- **工作链路**：`Metal.framework` → `NativeAdrenoMetal.bundle` (`arm64e` PAC 桥接) → `metal2vulkan` (AIR → SPIR-V) → `libvulkan_panfrost.dylib` (Mesa PanVK v11) → `panthor_darwin_shim.c` (1460 行 C，将 Linux DRM IOCTL 与 Timeline Syncobj 翻译为 15 个 `MALI_SEL_*` IOKit Selector) → `Tb375fcMaliDriver.cpp` → Mali-G615 硬件。
- **优缺点**：在 macOS 27.3 Boot 161 跑通硬件 AFBC 与 BGRA8 77–88 FPS，但存在 `ALL_COMMANDS` 屏障过重（55 pass 舞台调度重动画卡顿）与多层转译开销。

### 2. 第二代：纯原生 `NativeMaliMetalV2`（iPadOS 27 `feat/ipados27-nativemali-120hz`）
- **这就是分支名 `nativemali` 的真实含义**：**零 Vulkan、零 PanVK、零 `metal2vulkan`、零 `libLLVM` 运行时依赖！**
- **实查源码模块组成（位于 `drivers/ipados27-nativemali/`）**：
  1. **`air-to-valhall/`（C++20 编译器）**：`mtlb_parser.cpp` + `bitcode_reader.cpp` + `air_to_nir.cpp`（590 KB）+ `valhall_pipeline.cpp` 直接将 Apple Metal `.metallib`（AIR 位码）转为 Mesa NIR，再调用 Mesa Bifrost/Valhall 后端直出 **Mali-G615 Valhall v11 原生机器码**（文档记录 111/119 个 QuartzCore 片段着色器达成 `r=32, tls=0` 满速寄存器分配）。
  2. **`rust/` + `schema/`（Rust 2024 执行规划器，本阶段已在 Windows 成功通过全部单元测试并交叉编译为 ARM64 静态库）**：`native-metal-schema`、`metal-plan`、`backend-xnu-mali`、`native-metal-mali-ffi` 负责命令批次打包、资源生命周期、围栏同步与零拷贝 `IOSurface` 布局。
  3. **`csf-mali-v11/`（C11 描述符与 CSF 命令流发射器）**：`descriptors_mali_v11.c` + `csf_mali_v11.c`（188 KB）直接编码 Mali Valhall v11 硬件描述符、双计分板（Tiler/Fragment 并行）与 52 种硬件压缩纹理（10 ETC2/EAC + 42 ASTC 2D）。
  4. **`objc/NativeMaliMetalV2.mm`（1.57 MB Objective-C++ 前端）**：实现原生 `MTLDevice` / `MTLCommandQueue` / `MTLRenderCommandEncoder`，通过 PAC 跳板（`RustPacBoundary.c` + `rust-pac-rewrite.py`）封装为 `arm64e` `NativeAdrenoMetal.bundle`。
  5. **`vdec/`（硬件视频解码）**：`Tb375fcVdec.cpp`（207 KB）+ `Tb375fcVideoToolbox.mm`（107 KB）实现 MT6897 硬件 H.264/HEVC/AV1 解码与无锁 `copyToUserTask`，输出原生 `'420v'`/`CrYCb8` 并通过 NEON 加速转换。

---

## 三、`120hz` 刷新实现机制源码核查

通过审查 `drivers/ipados27-nativemali/kdriver/NativeLegacyDisplay.cpp`（3,728 行），`120hz` 由三层机制共同实现，绝非单纯改写刷新率字符串：

1. **VSync 节拍与显示属性发布（`NativeLegacyDisplay.cpp:106-130`）**：解析启动参数 `disp-hz=120` / `vsync=120`，通过 `native_legacy_set_refresh_properties()` 向 `IOMobileFramebuffer` / `QuartzCore` 发布 120 Hz 刷新周期，并由高优先级 WorkLoop 定时器以 `8.33 ms`（实测 `8380 µs` / `119.34 Hz`）节拍触发 `native_legacy_vsync_notify()`；配合 `CA_FORCE_TRIPLE_BUFFERED_LATENCY` 与 `freeWakeup` 解除 16.7 ms 网格对齐限制。
2. **GPU-显示精确同步（`tb375fc_mali_wait_ws_seq`）**：在翻转/读取 IOSurface 前精确等待 `CSG0` 上对应渲染序号完成并将 L2+LSC 刷回 DRAM，防止画面撕裂或半成品图层闪烁。
3. **两条扫描输出路径（决定最终帧率上限）**：
   - **路径 A：4 线程无锁 Work-Stealing CPU Blit（`NativeLegacyDisplay.cpp:185-650`）**：将渲染好的 `RGhA`（4 KiB L1 常驻 LUT）或 `BGRA8` IOSurface 按 16 行切条，配合脏行双哈希跳过未变行，由主线程 + 3 个 P 核 Worker 并行搬运至显存。在 macOS 27 BGRA8 下可达 `0.53–1.58 ms`（77–88 FPS）；在 BOE 4 GiB 高位窗口下暂锁 60 Hz。
   - **路径 B：硬件 OVL 零拷贝直扫（`mtk-zerocopy=1`）**：解锁低 4 GiB 物理内存后，直接分配 `< 4 GiB` 8 槽连续显存池，每帧仅微秒级更新 `DISP_OVL` 物理地址寄存器直出 2944×1840 @ `119.34 Hz`（天马版 `v20at` 源码已实现，BOE 版列为 Phase 2 攻关目标）。

---

## 四、七级图形能力严格区分与现状判定

| 能力层级 | 定义 | iPadOS 27 (`NativeMali`) 状态 | macOS 27.3 (`PanVK+m2v2`) 状态 | 核验依据 |
| :---: | :--- | :---: | :---: | :--- |
| **1** | 屏幕能够点亮 | **已实机验证** | **有完整源码** | `yuannengliang` 实拍图、`otti83` 日志、UEFI 菜单实证 |
| **2** | Framebuffer 能正常输出 | **已实机验证** | **有完整源码** | LK `0xFD619000` 线性帧缓冲与 `NativeLegacyDisplay` 实拍输出 |
| **3** | 系统桌面能够显示 | **已实机验证** | **有完整源码** | `yuannengliang` 液态玻璃锁屏实拍、`otti83` 17.7.11 SpringBoard 日志 |
| **4** | 屏幕能够以 120Hz 刷新 | **有完整源码（天马实测文档）/ BOE 暂为 60Hz** | **有完整源码（77–88 FPS）** | `NativeLegacyDisplay.cpp` 源码；BOE 需先解锁低 4G 内存 |
| **5** | 系统界面具备 GPU 硬件加速 | **已实机验证（锁屏渲染）/ 完整负载有源码** | **有完整源码** | `yuannengliang` 控制台日志 `Tb375fcMali READY` + `AGXAccelerator PUBLISHED` |
| **6** | Metal 应用能够正常运行 | **有完整源码（含 `MaliBench`、Safari、B站测试记录）** | **有完整源码** | `air-to-valhall` + `csf-mali-v11` + `NativeMaliMetalV2.mm` 全量源码 |
| **7** | 具备完整图形驱动能力 | **部分达成（约 85–90%）** | **部分达成（约 70%）** | 仍无硬件光线追踪、部分极端重着色器退回 64-reg、3D 大型商业游戏兼容性未经大规模第三方实机验证 |

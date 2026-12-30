# 16. 国行 TB375FC（ZUXOS 1.5.10.103）原厂救砖包与安全解锁核验清单

> **目标实机（已只读 ADB 核验）**：Lenovo Xiaoxin Pad Pro 12.7 2025 / **`TB375FC`**（`P98300DA2`，`mt6897` / `mt8792`，**12 GiB RAM**，**256 GB 存储档**，国行 **`ZUXOS_1.5.10.103_260525_PRC`**，Android 16，`slot=_a`，`flash.locked=1`）。
> **安全铁律**：本清单仅用于**事前准备与人工逐项核验**。在阶段 A（原厂救砖包就绪 + 关键分区只读全备）未 100% 打勾前，**严禁执行任何写入或解锁操作**。

---

## 一、你的 `ZUXOS 1.5.10.103` 为什么必须按专用流程走？

1. **官方 `zui.com/iunlock` 通道已失效**：社区多方实测证实，`TB375FC` 原厂 `lk` 拒绝直接 `fastboot flashing unlock`，官网申请的 `sn.img` 会报错 `ERROR: Sn Image Auth fail`。
2. **`ZUXOS 1.5.10.103` 轮换了 AVB 根密钥**：自 `.103` 起 `lk.img` 切换为 **RSA-4096 AVB 根密钥**并加强区域校验，不能直接强刷旧工程 `lk` 或跨刷国际版 `TB373FU`（否则直接触发 Red State）。
3. **安全降级窗口已验证存在**：国行 `ZUI 16.0.20.091`（Android 14）与 `ZUXOS 1.5.10.103`（Android 16）官方 `rollback_index` 均为 **`0`**，通过官方 `SPFlashToolV6.exe`（`Download Only`，**绝不勾选 `preloader`**）可安全降级至 `ZUI 16.0.20.091` 完成解锁。
4. **MT6897 救砖真相**：`MT6897` 启用了 V6 DAA + SLA，`mtkclient` 免认证 BROM 漏洞**不可用**；唯一可靠的救砖生命线是 **Preloader VCOM 模式（彻底关机 + 按住音量加插 USB）+ 官方签名 `SPFlashToolV6.exe` (`DA_BR.bin` + `da.auth`)**。

---

## 二、绝对不可触碰的 4 条防砖红线

1. **🔴 严禁勾选/刷写 `preloader_a` / `preloader_b`（`preloader_raw_a/b`、`LU0`/`LU1`）**：一旦写坏 Preloader，失去 VCOM 救砖入口，跌落至 SLA 封死的 BROM 将变成硬件真砖。
2. **🔴 严禁在 SP Flash Tool V6 中使用 `Format All + Download` 或 `Firmware Upgrade`**：全程只允许使用 **`ReadBack`（只读备份）** 与 **`Download Only`（取消勾选 `preloader`）**。
3. **🔴 严禁在任何非原厂分区存在时重新上锁（Relock）**：必然触发 Red State 无法开机。
4. **🔴 严禁跨区刷入国际版 `TB373FU` 固件**：未解锁/未配对 `lk` 直接刷入国际版固件会触发区域校验 Red State。

---

## 三、阶段 A：离线救砖材料准备与核验（零风险，不动平板）

- [ ] **A1. 安装 MediaTek USB VCOM 驱动（Windows 主力机）**
  - 准备并安装官方 MediaTek VCOM / Preloader USB 驱动（确认设备管理器在“彻底关机 + 按住音量加插 USB”时能识别出 `MediaTek PreLoader USB VCOM (Android)` 端口）。
- [ ] **A2. 下载并校验国行 `TB375FC_PRC` 原厂线刷包（至少备齐以下两版之一，推荐两版都备）**
  1. **当前同版本救砖底包**：`TB375FC_PRC` **`ZUXOS_1.5.10.103`**（用于随时无损还原出厂当前状态）。
  2. **经验证的解锁基线包**：`TB375FC_PRC` **`ZUI 16.0.20.091`**（Android 14，含明文 `MT6897_Android_scatter.xml`）。
  - *核验要素*：解压后检查目录内必须同时包含：
    - `SPFlashToolV6.exe`（或配套官方 V6 刷机工具）
    - 联想官方签名的 `DA_BR.bin`（Download Agent）与 `da.auth`（Auth File）
    - `MT6897_Android_scatter.xml`（或 V6 `flash.xml`）
    - `boot.img`、`vendor_boot.img`、`init_boot.img`、`lk.img`、`dtbo.img`、`vbmeta.img`、`vbmeta_system.img`、`vbmeta_vendor.img`、`super.img`
- [ ] **A3. 核验工程解锁 `lk` 校验和（仅当准备走阶段 B 解锁时）**
  - 确认工程 `userdebug` `lk_a` 镜像的 MD5 与社区已验证哈希严格一致：**`2c01c2ecf1768555d75abf0e42cf7a78`**（绝不使用来历不明或校验不符的 `lk`）。
- [ ] **A4. 准备本地只读备份存放空间**
  - 确认 `m:\jinxuemeng-fndrive\codex\pad2macos\backups\tb375fc-stock-backup\`（及第二份 U 盘/NAS 备份）至少有 **30 GB** 可用空间。

---

## 四、阶段 B：Preloader VCOM 全量只读备份（在任何写入前强制完成）

- [ ] **B1. 使用 SP Flash Tool V6 `ReadBack` 回读全部不可再生分区**
  - 必含：`nvram`、`nvdata`、`nvcfg`、`protect1`、`protect2`、`persist`、`proinfo`、`seccfg`、`preloader_raw_a/b`（只读备份，绝不回写！）。
- [ ] **B2. 单独回读并保存当前 `ZUXOS 1.5.10.103` 的启动分区原件**
  - 对应本机实测槽位 `_a`：`boot_a` (`sdc36`)、`vendor_boot_a` (`sdc37`)、`init_boot_a` (`sdc38`)、`vbmeta_a` (`sdc10`)、`vbmeta_system_a` (`sdc11`)、`vbmeta_vendor_a` (`sdc12`)、`lk_a`、`dtbo_a`、`boot_para` (`sdc50`)。
- [ ] **B3. 计算并记录全部备份镜像的 SHA-256**，确认文件非全零且大小与 GPT 一致后，再离线冷备一份。

---

## 五、阶段 C：解锁与 12 GiB 专属硬件参数提取（解锁后第一时间执行）

> 注意：解锁会**强制清空平板全部用户数据（Factory Reset）**，请先备份个人文件并在开发者选项打开「OEM 解锁」与关闭系统自动更新。

- [ ] **C1. 降级至 `ZUI 16.0.20.091`（仅 `Download Only`，绝对取消勾选 `preloader`）**
- [ ] **C2. 执行工程 `lk` 解锁并立即刷回原厂 `lk.img`**
  - 确认 `fastboot getvar unlocked` 返回 `yes` 后，立刻刷回匹配版本的原厂 `lk.img`。
- [ ] **C3. 提取本机 12 GiB 移植 `macOS 27.3` 所需的最后 3 项关键数据**（放进 `firmware/extracted/`，已被 `.gitignore` 忽略）：
  1. **12 GiB 真实物理内存表**：抓取完整 `/proc/iomem` 与 `/sys/firmware/fdt`（用 `dtc -I dtb -O dts` 反编译），确认 12 GiB DRAM 上限、`mblock-15-framebuffer` 精确地址与 `Secure Top` 保留区地址 → 用于定制本机专属 **12 GiB `MemoryMapLib.c`** 与核验 **`xnu-start-s-ram8g.patch`**。
  2. **实装面板型号**：读取 `/proc/cmdline` 与 `dmesg` 确认内置屏是 **天马（Tianma）** 还是 **京东方（BOE）**。
  3. **从本机 `/vendor/firmware/` 拉取 5 个原生驱动闭源固件**：
     - `mali_csffw.bin`（Mali-G615 CSF v11 GPU 加速必需）
     - `WIFI_RAM_CODE_soc7_0_1_1.bin` + `soc7_0_ram_wmmcu_1_1_hdr.bin`（原生 Wi-Fi 6 `soc7_0` 必需，及同目录 `soc7_0_ram_*.bin` / `wifi.cfg`）
     - `novatek_ts_fw_tm.bin` 与 `novatek_ts_fw_boe.bin`（NT36532 触控驱动必需）
  4. **本机 256 GB UFS 精确 GPT 表**：导出 `sgdisk --print /dev/block/sdc`（确认总 LBA 与尾部安全切分边界，不与 Android 冲突）。

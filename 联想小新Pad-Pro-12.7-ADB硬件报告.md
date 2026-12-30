# 联想小新 Pad Pro 12.7 · ADB 硬件报告

**设备 TB375FC｜Android 16｜12 GiB RAM｜256 GB 存储档｜2944 × 1840，最高 144 Hz**

采集使用普通 USB 调试权限，仅执行只读 ADB 命令。平板文件和设置未被修改。报告已过滤真实序列号、MAC 地址和 IMEI。

## 1. 基础身份

以下项目均已获取。

| 属性 | 读取值 |
| --- | --- |
| `ro.product.model` | `TB375FC` |
| `ro.product.device` | `TB375FC` |
| `ro.product.board` | `P98300DA2` |
| `ro.board.platform` | `mt6897` |
| `ro.hardware` | `mt8792` |
| `ro.build.fingerprint` | `Lenovo/TB375FC_PRC/TB375FC:16/BP2A.250605.031.A3/ZUXOS_1.5.10.103_260525_PRC:user/release-keys` |
| `ro.build.version.release` | `16` |
| `ro.boot.slot_suffix` | `_a` |
| `ro.boot.verifiedbootstate` | `green` |
| `ro.boot.flash.locked` | `1`（已锁定） |

`uname -a` 输出

```text
Linux localhost 6.1.138-android14-11-g151cf2b6bfbe-ab13719792 #1 SMP PREEMPT Sat Jun 28 07:50:58 UTC 2025 aarch64 Toybox
```

## 2. 内存

**已获取。** `ro.boot.ddr_size=12884901888` 字节，正好为 **12 GiB**。内核报告的 `MemTotal` 为 **11.42 GiB**，相差约 598 MiB。设备树目录可列出，`reserved-memory` 下可见 `mblock-8-dramc-rk0`、`mblock-9-dramc-rk1`、`mblock-14-me_gpu_reserved`、`mblock-15-framebuffer` 和 `mblock-24-tee-secmem` 等节点。

`/proc/meminfo` 前六行

```text
MemTotal:       11970668 kB
MemFree:          219540 kB
MemAvailable:    6755020 kB
Buffers:            2708 kB
Cached:          6585460 kB
SwapCached:         1804 kB
```

**无权限。** `/proc/cmdline`、`/proc/iomem`、`/sys/firmware/fdt`、`/proc/device-tree/memory/reg`、根节点的 `#address-cells` 和 `#size-cells`，以及两个 `dramc-rk*` 保留节点的 `reg` 均返回 `Permission denied`。物理地址范围、每个 rank 的容量和分布未能核实。

## 3. 屏幕与触控

**已获取。** `dumpsys display` 报告内置屏幕为 **2944 × 1840**（横屏），支持 **30 / 60 / 120 / 144 Hz**，采集时为 **60 Hz**。固件目录命中 `novatek_ts_fw_boe.bin`、`novatek_ts_fw_tm.bin`、`novatek_ts_mp_boe.bin`、`novatek_ts_mp_tm.bin`、`mali_csffw.bin`、六个 `soc7_0_ram_*.bin` 及 `wifi.cfg`。

**无权限。** `/proc/cmdline` 和 `dmesg` 返回 `Permission denied`，无法检查其中的面板字段。`/proc/bus/input/devices` 无法打开，多数 `/dev/input/event*` 也拒绝读取。

**未确认。** 显示转储未提供可识别的面板型号。固件目录同时包含 BOE 和 Tianma 两套 Novatek 触控固件，能读取的输入设备名 `tn_touchpad` 也未给出芯片型号。当前实装面板供应商、是否为柔光版，以及触控芯片是否为 NT36532 均未核实。

## 4. 存储与 UFS

**已获取。** `df -h /data` 显示总计 **227G**、已用 **15G**、可用 **212G**（7%），可判断为 **256 GB 容量档**。系统可见 UFS 控制器 `112b0000.ufshci`。

`/dev/block/by-name/` 中读到的分区链接如下。除特别标注外，目标均在 `/dev/block/` 下。

| 分区 | 链接目标 |
| --- | --- |
| `userdata` / `super` | `sdc80` / `sdc79` |
| `boot_a` / `boot_b` | `sdc36` / `sdc66` |
| `boot_para` | `sdc50` |
| `init_boot_a` / `init_boot_b` | `sdc38` / `sdc68` |
| `vendor_boot_a` / `vendor_boot_b` | `sdc37` / `sdc67` |
| `vbmeta_a` / `vbmeta_b` | `sdc10` / `sdc13` |
| `vbmeta_system_a` / `vbmeta_system_b` | `sdc11` / `sdc14` |
| `vbmeta_vendor_a` / `vbmeta_vendor_b` | `sdc12` / `sdc15` |
| `preloader_raw_a` / `preloader_raw_b` | `mapper/pl_a` / `mapper/pl_b` |

**无权限。** `/proc/partitions`、`/sys/block/sd{a,b,c}/size`、UFS 描述符的 `specification_version` 和 `manufacturer_id`，以及 `sdc` 的 `vendor`、`model`、`rev` 均返回 `Permission denied`。原始块设备容量、UFS 芯片型号及是否为 UFS 4.0 未能核实。

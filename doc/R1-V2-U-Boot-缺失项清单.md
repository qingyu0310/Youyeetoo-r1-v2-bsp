# R1 V2 U-Boot 缺失项清单

整理日期 2026-12-01。汇总 `doc/` 下三份采集文档、采集包与 `doc/youyeetoo+R1原理图.pdf` 里尚未闭环的证据，逐项写明**缺什么、为什么卡、从哪里拿、拿到后怎么验证**。

状态标记：**无** = 完全没有；**部分** = 有但不完整；**待验证** = 文件在，但没上机证实。

## 0. 采集环境前提

上次采集没拿到引导区，不是板卡不给，是采集环境里没有块设备节点（`summary.md`：没有 eMMC 块设备节点，boot0/boot1 未导出）。`lsblk` 能看设备是因为读 `/sys`，但 `/dev/mmcblk0` 不存在就无法 `dd`；查询 systemd/logind 总线也被拒。

后续采集必须在**真实系统的 root 权限**下执行，不能是在容器/chroot 或受限 SSH 会话里。

## 0.1 2026-12-01 补采包核对结果

`doc/r1-v2-uboot-package-2026-12-01.tar.gz`（外层 sha256 `c97ed7d6…ad01a`）已解到 `.work/r1-v2-uboot-package-2026-12-01/`，包内 `SHA256SUMS` 与 `FIT-SHA256SUMS` 均通过。以下为**候选件**，是否就是实机在跑的那份尚未证实。

| 文件 | 核对结果 |
| --- | --- |
| `idbloader.img` | 307200 B；含 DDR `9fa84341ce`、`fwver: v1.18`、`U-Boot SPL 2017.09 (Jul 02 2026 02:56:42)` |
| `u-boot.itb` | 1590784 B；FIT 含 uboot（load `0x00200000`）、atf-1/2/3（`bl31-v1.47`）、fdt（11684 B）；默认配置 `rk3588s-lubancat-4` |
| `uboot.bin` | 1309760 B；`U-Boot 2017.09 (Jul 02 2026 02:56:42)` |
| 默认环境 | `kernel_addr_r=0x00400000`、`fdt_addr_r=0x08300000`、`ramdisk_addr_r=0x0a200000`、`fdtoverlay_addr_r=0x08200000`；`boot_targets=mmc1 mmc0 mtd2 mtd1 mtd0 usb0 pxe dhcp` |
| 安装脚本 | `u-boot-install`：LBA 64 写 `idbloader.img`、LBA 16384 写 `u-boot.itb`；存在 `u-boot-rockchip.bin` 时改为 `seek=1 bs=32k`。`u-boot-install-mtd` 写 SPI |
| U-Boot 控制 DTB | model `lubancat-4`；`stdout-path=/serial@feb50000`；`spl-boot-order` = SD(`fe2c0000`) → eMMC(`fe2e0000`) → SPI(`fe2b0000`) |
| SPI 候选 | `rkspi_loader.img` 16 MiB；存在不等于本板从 SPI 启动 |

注意：`u-boot-install` 会写盘，只能在可回退的测试介质上执行，不要对在用 eMMC 直接跑。

## 1. 板级硬件资料

| 项目 | 状态 | 为什么需要 | 怎么拿 |
| --- | --- | --- | --- |
| 原理图 | **已确认** | 引脚/供电/启动模式的权威依据 | `doc/youyeetoo+R1原理图.pdf` 已确认为 R1 V2 官方原理图（用户确认）。第 15 页有 BOOT MODE CONFIG 与 BOARD ID CONFIG 两张 SARADC 分压表，可直接按图核对 |
| PCB 丝印/正反面照片 | **无** | 确认实物版本、器件档位 | 拍照；并对照第 15 页 BOARD ID CONFIG：SARADC_VIN5 分压电阻区分 V1.0/V2.0/V3.0，运行时可从 IIO 读回核对 |
| DDR 颗粒型号、位宽、速率 | **无** | 选 DDR bin、改时序 | 原理图只标了 LPDDR4/4x、2×32bit、200-ball；颗粒型号在 BOM 里，需向 youyeetoo 要 BOM 或看实物丝印 |
| PMIC 供电关系 | **部分** | RK806 输出与各域对应关系 | 原理图 RK806 页 + 运行态 regulator 名（`spi2.0 rk806`、`rk8602/8603`）互相对照 |
| TF I/O 电压 | **部分** | vqmmc/vmmc 配置 | 原理图 SDMMC 页（VCC_3V3_S3、SDMMC_DET_L 等）+ 运行态 `vccio_sd_s0` |
| HDMI HPD/DDC | **部分** | U-Boot 显示/内核 HPD 初始化 | 原理图 HDMI 页；运行态 `enable-gpios`、`rockchip,grf` |
| USB VBUS 使能 | **部分** | U-Boot USB host 供电 | 原理图 USB 页 + 运行态 `vcc5v0_usb20_host`/`vcc5v0_usb30_host` |
| GMAC PHY reset/IRQ | **部分** | U-Boot 网口可用性 | 运行态 `snps,reset-gpio`（pin 10 低有效）、`GMAC1_INT`；原理图 PHY 页确认网络 |
| E-key PCIe PERST | **已确认** | Wi-Fi 复位脚 | GPIO4_A7（overlay 与 live DT 一致） |

## 2. DDR 初始化与 loader

| 项目 | 状态 | 为什么需要 | 怎么拿 |
| --- | --- | --- | --- |
| 可用的 DDR 初始化件 | **部分** | 自研 SPL 起不来就卡在这里 | 已从补采包取得 `idbloader.img`（DDR v1.18 + SPL 2017.09）；仍需 root 读 eMMC LBA 64 起 307200 B，与包内文件比对哈希，确认实机用的就是这份 |
| DDR bin 版本/参数 | **部分** | 判断能否复用 | 已确认 `9fa84341ce`、`fwver: v1.18`；实机颗粒型号、训练结果和容量仍需串口首屏确认 |
| BL31 / Loader / SPL 版本 | **部分** | mainline 迁移时配 ATF | 已从 `u-boot.itb` 拆出 SPL 2017.09、BL31 v1.47 及三段 ATF；确切源码提交未锁定 |

验证方法：把拿到的 loader 烧到 TF 或板子，串口第一屏应出现 `DDR Version V1.xx` 和内存容量；卡住或乱码即 DDR 段/颗粒不匹配。

## 3. 早期引导与启动介质

| 项目 | 状态 | 为什么需要 | 怎么拿 |
| --- | --- | --- | --- |
| 上电串口日志 | **无** | BootROM 选介质、SPL、U-Boot 版本、加载路径的唯一现场证据 | UART2 M0（GPIO0_B5/B6，J23）、1500000 8N1；先开 `picocom -b 1500000 --logfile boot.log /dev/ttyUSB0` 再冷启动 |
| 启动介质 | **部分** | p1 从 32768 扇区开始；补采包的安装脚本写明 LBA 64/16384，控制 DTB 的 `spl-boot-order` 是 SD→eMMC→SPI | 串口 `Trying to boot from MMCx`；U-Boot 里 `mmc list`、`mmc dev`、`part list`；另见下一行 SARADC |
| 原盘 loader 区比对 | **无** | 确认实机引导件与补采包是否同一份 | root 下按 LBA 64（600 扇区）和 LBA 16384（3107 扇区）只读 `dd`，与包内 `idbloader.img`/`u-boot.itb` 比 sha256 |
| 启动模式电阻 | **无** | BootROM 按 SARADC_VIN0 分档选介质（USB/SD-USB/EMMC-USB/FSPI…） | 原理图第 15 页 BOOT MODE CONFIG；运行时读 `/sys/bus/iio/devices/iio:device*/in_voltage0_raw` 对照 ADC 分档 |
| boot0/boot1 内容 | **无** | 排除 loader 放在 eMMC 启动分区 | `sudo dd if=/dev/mmcblk0boot0 of=/tmp/boot0.img bs=1M`（boot1 同理），`strings`/`xxd` 看有无 loader |
| 内核/DTB 实际加载分区 | **待验证** | 确认 distro boot 路径 | 串口日志里的 `mmcX is current device`、`Found boot.scr`、`Loading ...` 行 |

## 4. U-Boot 二进制与环境

| 项目 | 状态 | 为什么需要 | 怎么拿 |
| --- | --- | --- | --- |
| 实机运行的 U-Boot 二进制与版本 | **部分** | 回退与对比；包版本 `2017.09+20230711.gitddc91cd0-2` 只是离线痕迹 | 已取得候选 `u-boot.itb`/`uboot.bin`（`U-Boot 2017.09 (Jul 02 2026)`）；实机是否同一份待串口首屏或原盘哈希比对 |
| U-Boot 环境变量 | **部分** | 需要 `kernel_addr_r`、`fdt_addr_r`、`ramdisk_addr_r`、`fdtoverlay_addr_r` | 已从二进制读到默认值（见 0.1）；实机 `printenv` 仍缺，`/etc/fw_env.config` 不存在 |
| 环境变量存储位置 | **无** | 烧录/恢复前提 | `fw_env.config`；或按 Rockchip 常见偏移扫描 loader 区 |
| 启动配置最终值 | **部分** | 已读 `boot.cmd`/`ubuntuEnv.txt`，但实际生效值未知 | `cat /proc/cmdline`、`/sys/firmware/devicetree/base/chosen/bootargs`；串口 `printenv bootargs` |

## 5. 设备树与 overlay

| 项目 | 状态 | 为什么需要 | 怎么拿 |
| --- | --- | --- | --- |
| 基础 DTB vs 运行 FDT 差异 | **部分** | 判断哪些节点被 overlay 改过 | 板上有 `dtc` 时：`dtc -I fs -O dts /sys/firmware/devicetree/base > live.dts`，与 `dtbs/rockchip/rk3588s-lubancat-4-v1.dtb` 反编译后 diff |
| 运行 FDT 的 SHA-256 | **无** | 固定基线 | root 下 `sha256sum /sys/firmware/fdt` |
| overlay 应用结果 | **部分** | 配置列了 4 个，成功/回退只看得到结果 | 串口日志 `Applying device tree overlay`；live DT 已证实 Wi-Fi/NPU 生效 |
| R1 自定义 overlay 源码 | **部分** | 只有反编译 DTS；NPU 手写源码与构建记录缺失 | 向来源方要 `r1-wifi-fix-overlay.dts`、`r1-npu-fix-overlay.dts` 及构建脚本 |
| R1 V2 专用 DTB | **无** | 首版 BSP 的目标 | 目前只有 LubanCat-4 V1；需按原理图自行改 |

## 6. 版本溯源与构建记录

| 项目 | 状态 | 为什么需要 | 怎么拿 |
| --- | --- | --- | --- |
| 原始镜像文件名/下载出处/SHA-256 | **无** | 复现基线 | 找原始 `.img`；`sha256sum`；对照 `2026-07-02-...lubancat-4.img` 与 `20260618-...26.04...img` |
| Ubuntu 26.04 实测结果 | **待验证** | 另一条基线 | 需要换卡/换镜像启动后记录 |
| 内核源码版本/提交 | **部分** | `6.1.118` 与公开 `lbc-develop-6.1` 的 6.1.99 不同 | 向镜像发布方要内核仓库、分支、提交、defconfig、工具链 |
| U-Boot 源码版本/提交 | **部分** | 包版本给出短提交 `ddc91cd0`，未证实构建来源 | `u-boot-lubancat-rk3588` 源包；确认提交与 defconfig |
| BL31/DDR/Loader 版本 | **部分** | 自研镜像要配齐 | 已确认 DDR v1.18、BL31 v1.47、SPL 2017.09；Loader 与 rkbin 的确切版本记录仍缺 |
| 镜像构建记录/烧录方式 | **无** | 确认是整盘写卡还是 RKDevTool | 发布方记录；串口启动行为反推 |

## 7. 现场行为验证（需人、显示器、串口）

| 项目 | 状态 | 为什么需要 | 怎么验证 |
| --- | --- | --- | --- |
| TF 独立冷启动 | **未测** | 首版计划从 TF 启动 | 独立 TF（唯一 PARTUUID）+ 串口日志，确认 BootROM 选 TF、根分区不是 eMMC |
| 板载 HDMI 冷启动到桌面 | **未测** | 首版目标含桌面 | 显示器直连 HDMI，记录无信号/控制台/登录/桌面，及分辨率刷新率 |
| 有线 USB 键鼠 | **未测** | 桌面可操作 | 各 USB 2.0/3.x 口分别接键鼠，桌面开终端输入 |
| 网口链路与收发 | **未测** | 调试通路 | 插线后 `ethtool`、`ip link`、ping；记录协商速率 |
| RTC/音频/风扇/LED/排针 | **未测** | 后续移植 | 按 `doc/R1-V2-Ubuntu-BSP-实机采集问题.md` 第 6 节逐项 |
| 启动失败现场 | **无** | 调试 U-Boot 的第一手资料 | 串口全程；至少保留一次正常冷启动和一次故意破坏后的日志 |

## 8. 优先级

1. **loader/DDR 件**（第 2 节）——候选件已取得，剩“原盘是否就是这份”的比对。
2. **上电串口日志**（第 3 节）——决定烧录布局和介质选择。
3. **BOM 中的 DDR 颗粒型号**（第 1 节）——原理图已确认，剩颗粒型号决定 DDR 参数。
4. **U-Boot 环境变量**（第 4 节）——决定地址与启动接口兼容。
5. 其余现场验证可并行，不阻塞开工。

## 9. 最小行动清单（一次上板做完）

```bash
# 以 root、真实系统执行
dpkg -L u-boot-lubancat-4
sudo dd if=/dev/mmcblk0 of=/tmp/loader-16m.img bs=1M count=16
# 与补采包逐字节比对（只读）
sudo dd if=/dev/mmcblk0 of=/tmp/disk-lba64.img bs=512 skip=64 count=600
sudo dd if=/dev/mmcblk0 of=/tmp/disk-lba16384.img bs=512 skip=16384 count=3107
sha256sum /tmp/disk-lba64.img /tmp/disk-lba16384.img
sudo dd if=/dev/mmcblk0boot0 of=/tmp/boot0.img bs=1M
sudo dd if=/dev/mmcblk0boot1 of=/tmp/boot1.img bs=1M
sudo sha256sum /sys/firmware/fdt
cat /proc/cmdline
cat /sys/firmware/devicetree/base/chosen/bootargs
fw_printenv 2>/dev/null || echo "no fw_env.config"
for f in /sys/bus/iio/devices/iio:device*/in_voltage0_raw \
         /sys/bus/iio/devices/iio:device*/in_voltage5_raw; do
    [ -r "$f" ] && printf '%s: %s\n' "$f" "$(cat "$f")"
done
```

同时：`picocom -b 1500000 --logfile boot.log /dev/ttyUSB0` 冷启动一次。

回传时按采集包既有做法：去敏、附 SHA256SUMS、写 `summary.md`。

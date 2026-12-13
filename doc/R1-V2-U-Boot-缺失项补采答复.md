# R1 V2 U-Boot 缺失项补采答复

2026-12-01｜对照《R1 V2 U-Boot 缺失项清单》进行只读检查。**板上已安装包提供了一套完整的候选早期引导件，仍需确认 eMMC/TF 上电时实际执行的是哪份。**

## 本次补齐

| 项目 | 实测证据 |
| --- | --- |
| 已安装包 | `u-boot-lubancat-4`，包版本 `2017.09+20230711.gitddc91cd0-2`。短提交是包版本线索，确切源码提交、defconfig 和实际运行版本未锁定。 |
| DDR 和 SPL | `/usr/lib/u-boot/idbloader.img`，307200 B。包含 `ddr-v1.18-9fa84341ce`、`fwver: v1.18`、`U-Boot SPL 2017.09 (Jul 02 2026 - 02:56:42)`。这些是包内字符串，实际 DDR 颗粒、训练结果和容量待确认。 |
| BL31 / U-Boot | 同目录 `u-boot.itb`，1590784 B，默认配置 `rk3588s-lubancat-4`。含 U-Boot、`atf-1/2/3`、U-Boot 控制 DTB。ATF 主段可见 `bl31-v1.47`。三个 ATF 段是 FIT 中的分段二进制。 |
| SPI 候选镜像 | `rkspi_loader.img`，16777216 B。它的存在未证明本板从 SPI 启动。 |
| 安装脚本布局 | 包内 `u-boot-install` 的分段写入分支使用 LBA 64 写 `idbloader.img`、LBA 16384 写 `u-boot.itb`（512 B 扇区）。当前首分区从 LBA 32768 开始。脚本布局可用于与原盘比较。 |
| 包内默认环境 | 从 U-Boot 二进制读到 `kernel_addr_r=0x00400000`、`fdt_addr_r=0x08300000`、`ramdisk_addr_r=0x0a200000`、`fdtoverlay_addr_r=0x08200000`，另有 `boot_targets=mmc1 mmc0 mtd2 mtd1 mtd0 usb0 pxe dhcp`。实机环境需通过串口 `printenv` 确认。 |
| 当前内核参数 | `root=LABEL=writable`、`rootfstype=ext4`、`rootwait`、`console=ttyFIQ0`、`console=tty1`、`earlycon=uart8250,mmio32,0xfeb50000`。它们来自当前内核 cmdline。 |

附包包含三个原始包文件、只供参考的安装脚本、FIT 清单和五个提取段。此 FIT 的外部数据起点是 `0x800`。本机 `dumpimage -l` 可列目录，`dumpimage -p` 提取的内容偏移不符；按 `0x800 + data-offset`、`data-size` 重新读取后，五段 SHA-256 全部匹配 FIT 的 hash。提取的 U-Boot 控制树 model 是 `lubancat-4`，可作板级移植参考。

## 仍缺的证据

- 沙箱外确认 `/dev/mmcblk0`、`mmcblk0boot0`、`mmcblk0boot1` 确实存在，由 root/disk 控制。非交互 sudo 需要密码，因此本次未读原盘引导区、boot0/boot1 或计算 raw live FDT 的 SHA-256。没有发现 `/etc/fw_env.config`，环境持久化位置未知。
- 工作区和相邻项目未找到清单中所述原理图 PDF。V2 原理图、PCB 丝印、DDR BOM 和各接口电平仍引用原清单中的线索，未在本次复核。
- BootROM 实际选用的介质、SPL/BL31/U-Boot 串口首屏、内核/DTB 实际加载路径、TF 独立冷启、HDMI 桌面及有线 USB 键鼠仍需现场记录。乱码也可能来自串口电平、波特率或接线，不能单独归因于 DDR。

下一次上板优先收集**一次正常的冷启动串口日志**。若要核对原盘是否使用附包的引导件，可在真实系统上只读比较当前 eMMC 用户区 LBA 64 和 16384 的对应字节范围。哈希匹配可确认这些字节一致，介质选择仍结合串口证据判断。附包里的安装脚本会写盘，使用前应在可回退的测试介质和明确的目标布局上验证。

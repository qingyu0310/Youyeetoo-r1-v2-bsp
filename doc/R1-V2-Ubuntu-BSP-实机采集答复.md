# R1 V2 Ubuntu BSP 实机采集答复

采集日期：2026-11-30。对象为用户确认的 youyeetoo R1 V2（RK3588S）。以下区分**本机实测**、**已有记录**与**待验证**。本次通过只读命令检查运行中的系统，未重启、插拔或修改板卡配置。回传省略了账号名、主机名、IP、MAC、设备序列号及分区 UUID。

## 1. 实测通过的是哪份镜像？

| 项目 | 答复 |
| --- | --- |
| Ubuntu 24.04 | **本机实测**为 Ubuntu 24.04.4 LTS（Noble），aarch64，Linux `6.1.118`。当前 Linux 正常运行，HDMI 驱动已启用输出。原始镜像文件与安装记录未找到，无法确认是否确切来自 `2026-07-02-ubuntu-24.04-desktop-arm64-lubancat-4.img`。冷启动是否到了图形登录或完整桌面待现场确认。 |
| Ubuntu 26.04 | **已有记录**称 LubanCat 26.04、Linux 6.1.118 曾从 eMMC 正常启动，并做过 Wi-Fi overlay 调试。记录未给出串口登录、HDMI 登录或完整桌面的可核对结果，无法确认原文件是否为 `20260618-ubuntu-26.04-desktop-arm64-lubancat-4.img`。 |
| 当前根分区与启动文件 | **实测** `/dev/mmcblk0p2`（ext4）挂载为 `/`，`/dev/mmcblk0p1`（FAT）挂载为 `/boot/firmware`，介质是 MMC 类型的 eMMC。当前未枚举 TF 卡、USB 磁盘或 NVMe。 |
| 烧录和备份介质 | **用户已有记录**：此前多次刷写 eMMC，旧 U 盘可以作为系统盘。具体使用整盘写入还是 RKDevTool、当次是否插有其他存储、USB 能否脱离原早期引导独立冷启，均待确认。 |
| 早期引导与冷启动日志 | 搜索可访问的项目、桌面及下载目录，未找到可归属本次启动的上电串口日志。DDR 初始化版本和容量、SPL/Loader、BL31、实机 U-Boot 版本、BootROM 的介质选择、实际加载内核和 DTB 的设备及分区均未知。题面两个镜像里读到的 U-Boot 2017.09 属于镜像离线证据。 |

关键输出：

```text
Ubuntu 24.04.4 LTS / Linux 6.1.118 / aarch64
/               /dev/mmcblk0p2  ext4
/boot/firmware  /dev/mmcblk0p1  vfat
mmcblk0  58.2G GPT  |  p1 512M  |  p2 57.7G
mmcblk0boot0 4M    |  mmcblk0boot1 4M
[5.742796] mmc0: SDHCI controller on fe2e0000.mmc [fe2e0000.mmc] using ADMA
[5.812120] mmc0: new HS400 Enhanced strobe MMC card at address 0001
```

可读 `boot.cmd` 用 U-Boot 的 `devtype/devnum/distro_bootpart` 加载 `/vmlinuz`、`/initrd.img`、`/dtbs/rockchip/${fdtfile}`，通过 `booti` 启动。脚本追加 `root=LABEL=writable`。这些是当前 FAT 分区的脚本内容，实际运行时变量仍待串口验证。TF 测试应给根分区使用唯一 PARTUUID，避免选中 eMMC 的同名根分区。

## 2. Linux 实际拿到了什么设备树？

```text
# 运行中设备树
model=Embedfire LubanCat-4 V1
compatible=rockchip,rk3588s-lubancat-4-v1
compatible=rockchip,rk3588
/chosen/stdout-path: 不存在
/aliases/serial2=/serial@feb50000
/aliases/mmc0=/mmc@fe2e0000
/aliases/mmc1=/mmc@fe2c0000

# /boot/firmware/ubuntuEnv.txt
fdtfile=rk3588s-lubancat-4-v1.dtb
overlay_prefix=rk3588
overlays=rk3588s-lubancat-dp0-in-vp1-overlay rk3588s-lubancat-4-hdmi0-overlay r1-wifi-fix-overlay r1-npu-fix-overlay
```

- **运行态串口。** `/proc/cmdline` 的相关项是 `console=ttyFIQ0 console=tty1 console=ttyFIQ0 earlycon=uart8250,mmio32,0xfeb50000`，活跃控制台为 `tty1 ttyFIQ0`。普通 `serial@feb50000` 节点为 `disabled`，`fiq-debugger` 为 `okay`，内核日志确认注册 `ttyFIQ0`。启动配置文件另有 `console=ttyS2,1500000`，因此 1500000 是文件中的配值。实际排针、电平、BootROM/U-Boot 波特率以及现场收发均待确认。
- **运行态节点。** `mmc@fe2e0000`（Rockchip DWC MSHC/SDHCI）、`mmc@fe2c0000`（Rockchip DW MSHC）、`hdmi@fde80000`（DW HDMI）、`usbdrd3_0` 与 `usbhost3_0`（DWC3）均为 `okay`。RK806 的实际驱动见第 5 节。`/sys/firmware/fdt` 存在但当前权限不可读，FDT 的 SHA-256 未采集。
- **本机启动文件。** 在 `/boot/firmware/` 下有 `boot.cmd`、`boot.scr`、`ubuntuEnv.txt`、`vmlinuz`、`initrd.img`、`dtbs/rockchip/rk3588s-lubancat-4-v1.dtb`；overlay 位于 `dtbs/rockchip/overlay/`。还可见数份 `ubuntuEnv.txt.bak-*`。板外完整启动文件备份未核验。配置表明计划应用这些 overlay，实际应用顺序和各项成败待串口确认。

## 3. 板载 HDMI 和桌面实际能用到哪一步？

- **内核实测。** `card0-HDMI-A-1` 为 `connected` 且 `enabled`；`card0-DP-1` 为 `disconnected`、`disabled`。内核日志明确报告 `HDMI0`，与板载 HDMI 路径一致。可读模式包括 `2560x1440`、`1920x1200`、`1920x1080`、`1920x1080i`。这是连接器报告的模式列表。
- **模式证据。** 开机日志显示 VOP2 在 HDMI0 设置了 `2560x1440p60`，HDMI PHY PLL/lane 锁定。当前 `rockchipdrmfb` 的 `virtual_size` 为 `2560,1440`，32 bpp。图形会话当前实际刷新率待在本地图形会话确认。
- **桌面与操作。** 磁盘上有 GDM 的 display-manager 链接和 Ubuntu Xorg/Wayland 会话定义。当前会话查询 systemd/logind 总线被拒，无法判定实际选择的会话。显示器物理接线、冷启动画面、图形登录、完整桌面和用键鼠操作终端均待现场验证。
- **键鼠证据。** 已注册 AULA-F87Pro 3.0 键盘/鼠标接口和 Inphic In9 鼠标，绑定 `hid-generic`。这些当前输入路径是蓝牙 HID（总线 `0005`）。AULA 从 USB 上的蓝牙控制器进入内核输入子系统，首版所需的有线 USB 键鼠仍需实测。

## 4. 首版必需硬件通路

| 通路 | 枚举 / 驱动 | 读写或实际使用 |
| --- | --- | --- |
| TF | `mmc1` 对应 `fe2c0000.mmc`，已绑定 `dwmmc_rockchip`，本次无卡设备或对应块设备。 | TF 读写、冷启动以及 eMMC 留在板上时的介质优先级待测。 |
| eMMC | `mmc0` 对应 `fe2e0000.mmc`，绑定 `sdhci-dwcmshc`，枚举为 HS400 Enhanced Strobe。 | 当前根分区和启动文件分区均挂载于此。筛选可读日志未见 MMC 超时/降速记录。 |
| USB 键鼠 / 存储 | xHCI 根集线器报告 480M 与 5000M，也有 EHCI/OHCI。USB2 树上可见七口 hub 和 `btusb` 两个接口；当前无 USB Mass Storage 或有线 USB HID。 | 用户确认以前可用 U 盘作系统盘；当时物理口及协商速度未知。待测各 USB 2.0/3.x 物理口的有线键鼠操作。 |
| 千兆网口 | `eth0` 已创建，驱动 `rk_gmac-dwmac`。采集时 `operstate=down`、`carrier=0`、`speed=-1`、`duplex=unknown`。 | 没有当前链路或实际收发证据，插线协商与通信待验证。 |

## 5. R1 V2 的真实硬件资料

- **版本与容量。** 用户确认物理板为 R1 V2，PCB 丝印照片和采购记录本次未核验。Linux `MemTotal: 8121676 kB`（约 7.75 GiB），与 8 GiB 档相符；系统枚举的 eMMC 用户区为 62,537,072,640 B（58.2 GiB）。DDR 颗粒型号与 DDR 初始化日志容量待核验。
- **原理图和现有资料。** 工作区旧调研引用 `youyeetoo R1 v3.pdf` 和从 `R1_UbuntuCamera_ImageV2V3.img` 提取的 DTB。当前可访问目录未找到对应文件，也没有核验到 V2 专用原理图。旧记录提到 V3 图上 E-key 复位用 GPIO4_A7、有线 PHY 为 RTL8211F。移植到 V2 时仍需用板图、板级源码或实测核实。TF I/O 电压、HDMI HPD/DDC、USB VBUS 及网口 PHY reset/IRQ 的物理接法待确认。
- **当前供电软件证据。** `spi2.0` 绑定 `rk806`，I²C `rk8602/rk8603` 绑定 `rk860-regulator`。可见 `vccio_sd_s0`、`vcc_3v3_sd_s3`、`vdd_ddr_s0`、`vbus5v0_typec`、`vcc5v0_usb20_host`、`vcc5v0_usb30_host`、`vcc3v3_pcie20`、`vdd_npu_s0` 等 regulator。名称和绑定来自运行中系统，实际供电拓扑仍待 V2 原理图确认。

## 6. 其他外设与复用

| 外设 | 枚举 / 绑定证据 | 实际使用 |
| --- | --- | --- |
| Type-C USB / DP | FUSB302 绑定 `typec_fusb302`；DP 连接器已注册，当前断开。 | Type-C 的 USB、DP 输出、角色切换及速度未测。 |
| NVMe / SATA | 本次无 NVMe 块设备，ATA 端口类无实例。 | 未测；与 USB 3.x 的组合或复用关系未知。 |
| Wi-Fi | E-key 路径有 RTL8822CE（`10ec:c822`），绑定 `rtl88x2ce`，有 `wlan0`，采集时为 down。 | 旧记录确认 overlay 后 PCIe 枚举成功。当前关联、收发与重连未测。 |
| 蓝牙 | USB `btusb` 已绑定，存在 `hci0` 和蓝牙 HID 输入节点。 | 当前内核有已注册的蓝牙键鼠输入；没有做按键、移动或重连测试。 |
| 音频 | I²C `es8388` 绑定的驱动名为 `ES8323`；ALSA 有三张卡。 | HDMI / 耳机播放及录音未测。 |
| RTC | `hym8563` I²C 客户端出现，probe 读 I²C 失败 `-6`，未见绑定或 RTC 类设备。 | 未测。 |
| 风扇 / LED | 运行树有 `pwm-fan` 节点；LED 类有 `sys_led`。 | 调速、物理 LED 状态未测。 |
| GPIO / UART / I²C / SPI / CAN / PWM 排针 | 内核板载控制器与外设有活动证据，串口详情见第 2 节。 | 排针电平、引脚复用和收发均未测。 |
| NPU、摄像头、硬编解码 | 有 `fdab0000.npu` devfreq 项；视频编码器有供电告警。 | 本次按要求未跑专项。 |

## 7. 可追溯版本、配置和已有异常

- 实测 `uname -r=6.1.118`，仅发现模块目录 `/lib/modules/6.1.118`。运行中 `/proc/config.gz` 可读，下列配置来自该处；`/boot/config-6.1.118` 亦在。野火 `LubanCat/kernel` 的 `lbc-develop-6.1` 是可能的复现起点。当前镜像的确切发布链接、内核及 U-Boot 仓库/分支/提交、Loader/DDR/BL31 文件名与版本均未查实。

```text
串口      SERIAL_8250, SERIAL_8250_DW, SERIAL_8250_CONSOLE, SERIAL_EARLYCON, FIQ_DEBUGGER
MMC       MMC, MMC_BLOCK, MMC_SDHCI, MMC_SDHCI_OF_DWCMSHC, MMC_DW, MMC_DW_ROCKCHIP
显示      DRM_ROCKCHIP, ROCKCHIP_VOP2, ROCKCHIP_DW_HDMI, DRM_DW_HDMI, PHY_ROCKCHIP_SAMSUNG_HDPTX_HDMI
USB       USB_XHCI_HCD, USB_EHCI_HCD, USB_OHCI_HCD, USB_DWC3, USB_STORAGE, USB_HID, HID_GENERIC
USB PHY   PHY_ROCKCHIP_INNO_USB2, PHY_ROCKCHIP_USBDP
网口      STMMAC_ETH, DWMAC_ROCKCHIP
根分区    EXT4_FS, VFAT_FS, BLK_DEV_INITRD
以上均为 CONFIG_<项>=y
```

本次 `dmesg` 可读。以下为删去身份字段后保留的关键日志：

```text
rockchip-vop2: Update mode to 2560x1440p60, type: 11(if:HDMI0, flag:0x0) for vp0
rockchip-hdptx-phy-hdmi: hdptx phy lane locked!
rockchip-vop2: _opp_set_regulators: no regulator (vop) found
rockchip-drm display-subsystem: failed to parse loader memory
rk806 spi2.0: no sleep-setting state / no reset-setting pinctrl state / no dvs-setting pinctrl state
rk_gmac-dwmac: supply phy not found, using dummy regulator
rk_gmac-dwmac: Can not read property: rx_delay.
dw-pcie: probe of fe190000.pcie failed with error -22
rtc-hym8563: could not init device, -6
Direct firmware load for PHY_REG_PG.txt failed with error -2
```

PCIe 的日志包含一个 probe 失败，最终仍可见 PCI bridge 与已绑定的 RTL8822CE，需结合实际驱动路径判断。显示也有保留内存与 overlay plane 告警，和成功设定 HDMI 模式的日志同时存在。筛选结果未见明确的 MMC 或 USB 超时，尚无插拔和压力测试。

**给首版 BSP 的结论**：eMMC 启动后的 Linux、HDMI0 模式设置、TF 控制器和 USB Host 驱动已有基线。还缺三项现场证据：TF 卡独立冷启动及串口记录，从板载 HDMI 看到登录或桌面，以及用有线 USB 键鼠打开并操作终端。

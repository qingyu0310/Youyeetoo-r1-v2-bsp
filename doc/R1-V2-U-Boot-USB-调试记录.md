# R1 V2 U-Boot USB 调试记录与现状

整理日期 2026-12-07。记录 U-Boot 板级移植、启动链修复和 USB 调试的全部过程与当前状态，供后续继续。

## 1. 结论摘要

**已经完成**

- `qingyudd01` 板级 port 能编译，产出 loader 和 FIT
- 自己的 SPL + 自己的 U-Boot proper 能从 eMMC 冷启动
- UART5 M1 console 正常，1500000 8B1N
- `boot.scr` 正常执行，5 个 overlay 全部应用，内核能加载并 `booti`
- USB3 XHCI 控制器（`usb@fc000000`、`usb@fcd00000`）能初始化
- USB2 EHCI 控制器（`usb@fc800000`、`usb@fc880000`）能初始化并完成总线扫描
- 设备端验证：同一 U 盘在 PC 直连 USB3 口能跑 5000M，设备本身正常

**当前卡住**

- U-Boot 里 `usb start` 扫不到任何存储设备，EHCI 总线上只有 root hub
- OHCI 控制器 probe 会卡死；目前通过禁用 OHCI 绕过
- 官方 R1 固件本身把 `usbhost3_0`（USB30_2）关掉，TYPE-A “USB3.0”口在官方系统里只跑 USB2

**下一步最可疑**

- U-Boot 的 EHCI 驱动没有给端口写 `PORT_POWER`（PP）位；若控制器 HCS_PPC=1，端口默认不供电，设备不会连接

## 2. 硬件与基线事实

| 项目 | 值 | 来源 |
| --- | --- | --- |
| 板卡 | youyeetoo R1 V2，RK3588S，8 GiB | 用户确认、实机采集 |
| eMMC | 58.2 GiB，`mmcblk0`，GPT；p1 512M FAT @LBA 32768；p2 ext4 @LBA 1081344 | 实机采集 |
| TF | `mmc1`，`fe2c0000.mmc`，dwmmc | live DTS |
| eMMC 控制器 | `mmc0`，`fe2e0000.mmc`，sdhci-dwcmshc | live DTS |
| 调试串口 | UART5 M1，GPIO3_C4(TX)/C5(RX)，J23 未用；1500000 | 原理图、实机 |
| 启动布局 | idbloader @LBA 64，u-boot.itb @LBA 16384 | 恢复验证 |
| 原厂引导件 | DDR v1.18、SPL 2017.09(2026-07-02)、BL31 v1.47；sha256 `8605cfa9…`/`ea9f60aa…` | `boot-chain-rk3588s-2026-12-01.tar.gz` |

## 3. U-Boot 板级 port

**工作区**：`/home/qingyudd01/projects/vscode/temp/u-boot/`

新建/修改的文件：

| 文件 | 内容 |
| --- | --- |
| `configs/rk3588-qingyudd01_defconfig` | 板级配置；`DEBUG_UART_BASE=0xFEB80000`、`ROCKCHIP_UART_MUX_SEL_M=1`、`BAUDRATE=1500000`、`# CONFIG_ROCKCHIP_PRELOADER_SERIAL is not set`、`CONFIG_BOOTDELAY=-1`、USB/PHY 配置 |
| `arch/arm/dts/qingyudd01.dts` | 板级设备树：USB2/3、VBUS regulator、PHY 使能 |
| `arch/arm/dts/rk3588-u-boot.dtsi` | `stdout-path=&uart5`、`&uart5` 使能 + M1 复用 |
| `board/qingyudd01/qingyudd01/` | 板级目录、Kconfig、Makefile、`qingyudd01.c`（仍为 EVB USB gadget） |
| `include/configs/qingyudd01.h` | 板级头文件 |
| `include/configs/rk3588_common.h` | 补 `fdtoverlay_addr_r=0x08200000` |
| `arch/arm/mach-rockchip/rk3588/rk3588.c` | UART5 M1 分支：使能 pclk/sclk 门控、时钟源切 xin24m |
| `cmd/source.c` | 兼容 `[size][0]` 与 `[size][0xffffffff]` 两种脚本结尾 |

## 4. 启动链上修过的问题

### 4.1 预加载器串口接管

`CONFIG_ROCKCHIP_PRELOADER_SERIAL=y` 时，DDR bin 通过 ATAG 告知 SPL 串口已初始化（UART2），SPL 跳过 `debug_uart_init()`，板级 UART5 初始化完全不执行。关闭该选项后 SPL 自己初始化 UART5，日志出现。

### 4.2 UART5 时钟

UART5 默认时钟门控未开、时钟源未选。`board_debug_uart_init()` 的 UART5 M1 分支里补：

- `pclk_uart5` 门控：CRU `0xfd7c0830` bit6
- `sclk_uart5` 门控：CRU `0xfd7c0834` bit9
- 时钟源：`CLKSEL_CON(51)=0xfd7c03cc` 选 xin24m

### 4.3 boot.scr 解析失败

板上的 `boot.scr` 由 Ubuntu 的 `u-boot-tools 2025.10` 生成，数据区是 `[长度][0]`；这棵 2017.09 的 `source` 按 `[长度][0xffffffff]` 找结尾，导致 `SCRIPT FAILED`。修改为同时接受两种结束符后脚本正常。

### 4.4 overlay 未应用

`fdtoverlay_addr_r` 在默认环境缺失，`load` 参数不足，overlay 全部跳过。补 `0x08200000` 后 5 个 overlay 全部应用。

## 5. USB 调试过程（时间线）

1. **启用 XHCI**：`usbdrd3_0`（Type-C，`fc000000`）和 `usbhost3_0`（USB30_2，`fcd00000`）都能初始化，`usb info` 只有 hub。
2. **EHCI 卡死**：打开 EHCI 后停在 `USB EHCI 1.00`。一度怀疑 reset/common_init。
3. **定位为 OHCI**：关掉 OHCI、保留 EHCI 后，两条 EHCI 都打印完成并进入扫描。**卡死根因是 OHCI probe。**
4. **UDisk 测试**：EHCI 扫描时只看到 root hub，插 U 盘无变化。
5. **设备端对照**：同一 SanDisk 3.2Gen1（`0781:55b8`）在 PC 直连 USB3 口枚举为 `5000M`，经 USB2 HUB 为 `480M`，设备正常。
6. **官方固件对照**：`rk3588s-evb4-lp4x-yyt.dtsi` 中 `#define USBHOST3_0 0`，`usbhost3_0` 关闭，`SATA2` 使用 combo PHY2。官方 TYPE-A “USB3.0”口只跑 USB2。
7. **PHY 寄存器确认**：`0xfd5c4000=0x104`（USB3 模式 0x04）、`0xfd5c4034=0x80`（状态使能）、`0xfd5b0100=0x1`（1-lane）；`0xfd5c400c` 位 14:13 写不进去，属 rk3568 路径，RK3588 不需要。
8. **VBUS 映射**（原理图第 4 页）：
   - U12 SY6282，EN=GPIO4_A6 → `VBUS_TYPEC0`
   - U13 SY6282，EN=GPIO0_B0 → `VCC5V0_USB30`（TYPE-A 3.0 口）
   - USB2.0 口由 `DC_5V` 直接供电
9. **GPIO 实测**：GPIO1_C1、GPIO4_A6、GPIO0_B0 均为高；VBUS 有 5V（手机可充电）。

## 6. 当前 USB 设备树配置

`qingyudd01.dts` 现状：

- `usbhost3_0` / `usbhost_dwc3_0`：**disabled**（与官方一致，combo PHY2 留给 SATA）
- `u2phy2_host` / `u2phy3_host`：okay，`phy-supply = <&vcc5v0_usb20_host>`
- `usb_host0_ehci` / `usb_host1_ehci`：okay
- `usb_host0_ohci` / `usb_host1_ohci`：**disabled**（probe 卡死）
- `usbdrd3_0` / `usbdrd_dwc3_0`：okay，OTG，Type-C
- regulator：
  - `vcc5v0_usb20_host`：GPIO0_B0，always-on + boot-on
  - `vbus5v0_typec`：GPIO1_C1，always-on + boot-on（注：按原理图应为 GPIO4_A6，命名与实际功能有交叉）
  - `vcc5v0_usb30_host`：GPIO4_A6，always-on + boot-on（注：按原理图应为 GPIO0_B0）

## 7. 关键寄存器读数

| 地址 | 读数 | 解释 |
| --- | --- | --- |
| `0xfd5c4000` | `0x00000104` | Combo PHY2 模式 = 0x04（USB3） |
| `0xfd5c4004` | `0x00004000` | pipe_clk_100m（bits14:13=2） |
| `0xfd5c4008` | `0x00000401` | phymode/rxterm 配置 |
| `0xfd5c400c` | `0x00000002` | pipe_clk_ext；写 hiword mask 也无效 |
| `0xfd5c4034` | `0x00000080` | PHY 状态使能（bit6=0） |
| `0xfd5b0100` | `0x00000001` | 1-lane 选择（bit1=0） |
| `0xfd8a0000`(GPIO0) | `DR_L/DDR_L=0x100` | B0 输出高（USB VBUS 开关） |
| `0xfec20000`(GPIO1) | `DR_H/DDR_H=0x2` | C1 输出高 |
| `0xfec50000`(GPIO4) | `DR_L/DDR_L=0x40` | A6 输出高 |
| `0xfcd0c110` | `0x30c12004` | DWC3 GCTL |
| `0xfcd0c2c0` | `0x010c0002` | GUSB3PIPECTL0，PHY 未软禁用 |
| `0xfcd0c508` | `0x00000000` | DSTS，无 link |

## 8. 剩余可疑点与下一步

### 8.1 EHCI 端口没有供电（最可疑）

U-Boot 的 `ehci-hcd.c` 里没有任何写 `PORT_POWER` 的代码。若控制器 `HCS_PPC=1`，端口默认不上电，插设备也不会出现 connect。

验证/修复方式：在 `ehci_common_init` 里对所有端口置 `PORT_POWER`（PORTSC bit12），或临时在 `=>` 里用 `mw` 写 PORTSC 之后再插设备。

```text
PORTSC 基址：hcor + 0x44 + port*4
```

具体地址需要先读出 `hcor`（`HC_LENGTH` 之后），或直接按控制器基址 + 已知偏移计算。

### 8.2 OHCI 卡死

`usb_host0_ohci`/`usb_host1_ohci` probe 无输出卡死。当前禁用绕过。若能接受只支持 USB2.0 高速设备，可保持禁用。

### 8.3 TYPE-A USB3.0 不 link 属预期

官方固件 `USBHOST3_0=0`，combo PHY2 给 SATA。要启用 USB3，需要与 SATA2/背面 PCIe 二选一，并在 DT 里打开 `usbhost3_0`。此前做过，PHY 模式正确但未 link，可能与端口供电/PHY PIPE 有关，优先级低于 EHCI。

## 9. 常用命令

**写 loader 和 FIT**（每次 `WL` 前先 `DB`）：

```bash
cd /home/qingyudd01/projects/vscode/temp/.work/upgrade_tool_v2.17/upgrade_tool_v2.17_for_linux
sudo ./upgrade_tool DB /home/qingyudd01/projects/vscode/temp/r1-sdk/u-boot/rk3588_spl_loader_v1.09.111.bin
sudo ./upgrade_tool WL 64    /tmp/our_idb.bin
sudo ./upgrade_tool WL 16384 /home/qingyudd01/projects/vscode/temp/u-boot/fit/uboot.itb
```

**生成正确的裸 idblock**（`make.sh --idblock` 产物的 Init Data 是 2048，坏的）：

```bash
U=/home/qingyudd01/projects/vscode/temp/u-boot
R=/home/qingyudd01/projects/vscode/temp/r1-sdk/rkbin/bin/rk35
$U/tools/mkimage -n rk3588 -T rksd \
  -d $R/rk3588_ddr_lp4_2112MHz_lp5_2736MHz_v1.09.bin:$U/spl/u-boot-spl.bin /tmp/our_idb.bin
```

**恢复原厂引导**：

```bash
P=/home/qingyudd01/projects/vscode/temp/temp/r1-v2-uboot-package-2026-12-01
sudo ./upgrade_tool WL 64    $P/idbloader.img
sudo ./upgrade_tool WL 16384 $P/u-boot.itb
```

## 10. 文件与路径

| 内容 | 路径 |
| --- | --- |
| U-Boot 工作树 | `projects/vscode/temp/u-boot/` |
| SDK 参考树 | `projects/vscode/temp/r1-sdk/u-boot/` |
| rkbin | `projects/vscode/temp/r1-sdk/rkbin/` |
| 工具链 | `projects/vscode/temp/r1-sdk/prebuilts/` |
| 烧录工具 v2.17 | `projects/vscode/temp/.work/upgrade_tool_v2.17/` |
| 原厂引导件 | `projects/vscode/temp/temp/r1-v2-uboot-package-2026-12-01/` |
| 板卡启动链包 | `projects/vscode/temp/temp/boot-chain-rk3588s-2026-12-01.tar.gz` |
| 原理图 | `projects/vscode/temp/temp/youyeetoo+R1原理图.pdf` |
| 引脚复用表 | `projects/vscode/temp/temp/RK3588s引脚复用表.xlsx` |
| 官方内核 DTS | kernel 仓库 `arch/arm64/boot/dts/rockchip/rk3588s-evb4-lp4x-yyt.dtsi` |

## 11. 待决策

1. EHCI 端口供电：是否在 U-Boot 里补 `PORT_POWER`，这是让 USB2 设备枚举的最可能一步
2. OHCI：保持禁用，还是继续查卡死原因
3. TYPE-A USB3：是否要为了 USB3 放弃 SATA/背面 PCIe（官方默认不这么做）

# R1 V2 U-Boot USB 修复记录

记录日期：2026-12-13。接续 [R1-V2-U-Boot-USB-调试记录.md](file:///home/qingyudd01/projects/vscode/temp/doc/R1-V2-U-Boot-USB-调试记录.md)，记录对照原理图排查并修复 R1 V2 U-Boot USB2.0（`HOST0` / `HOST1`）以及验证 USB3.0（`usbhost3_0`）的完整过程与最终修改。

## 1. 结论摘要

**已解决**

- **双层 USB2.0 口（`HOST0` → `u2phy2` → 板载 `FE2.1` Hub）**：已打通。可正常枚举 `FE2.1`（`0x1a40:0x0201`，480 Mb/s），下游已实测枚举 USB 2.0 读卡器（`0x14cd:0x1212`，480 Mb/s `Mass Storage`）和 USB 1.1 无线键鼠接收器（`0x248a:0x5b2f`，12 Mb/s，经 `FE2.1 [MTT]`）。
- **蓝色 USB3 Type-A 口 J9（`HOST1` → `u2phy3`）的 USB2.0 链路**：已打通。USB 2.0 读卡器插在 J9 上可直接枚举为 `Mass Storage (480 Mb/s)`。
- **VBUS 与 GPIO 映射修正**：与 [youyeetoo+R1原理图.pdf](file:///home/qingyudd01/projects/vscode/temp/temp/youyeetoo+R1原理图.pdf) 第 4 页对齐。

**已确认边界（暂保持禁用或未启用）**

- **J9 的 USB3.0 超高速链路（`usbhost3_0` / `combphy2_psu`）**：实测 `xHCI` Port 2 寄存器 `0xfcd00430 = 0x000002a0`（`PP=1`，`PLS=RxDetect`，`CCS=0`），对端未检测到 3.0 终端；J9 旁相关耦合器件存在空焊盘且官方固件默认关闭 `USBHOST3_0`（Combo PHY2 留给 `CON1` M.2），当前在 DTS 中设为 `"disabled"`。
- **OHCI（`usb_host0_ohci` / `usb_host1_ohci`）与 Type-C（`usbdrd3_0`）**：本次保持 `"disabled"`。双层 USB2.0 口因经过 `FE2.1 [MTT]`，无需 `OHCI0` 即可枚举 USB 1.1 设备；J9 口直连 USB 1.1 设备（测试时 `0xfc880054 = 0x00003002`，`PO=1`）仍会移交给禁用的 `OHCI1`。
- **特定 U 盘兼容性**：手头 SanDisk USB 3.2 Gen1 U 盘（`0781:55b8`）在 `HOST1` 上能枚举出设备名（`480 Mb/s`），但会在 SCSI `inquiry` 阶段超时（`EHCI timed out on TD - token=0x80008d80`）；普通 USB 2.0 读卡器在 `HOST0` 与 `HOST1` 均正常。

## 2. 根因分析与排查过程

### 2.1 最初猜测“EHCI 缺 `PORT_POWER`”并不成立

检查 [ehci-hcd.c](file:///home/qingyudd01/projects/vscode/temp/u-boot/drivers/usb/host/ehci-hcd.c#L846-L851) 可知，驱动在 `USB_PORT_FEAT_POWER` 分支中已实现写 `EHCI_PS_PP`（当 `HCS_PPC` 置位时）；实机读取 `PORTSC` 亦为 `0x00001005`（`PP=1`、`PE=1`、`CCS=1`）。

### 2.2 `HOST0`（`FE2.1`）完全不识别的根因

1. 对照原理图第 4 页：`FE2.1` 由 `VCC5V0_SYS` 供电、无 CPU 复位 GPIO，双层 USB2.0 口由 `DC_5V` 直供。此前 `qingyudd01.dts` 中 `vcc5v0_usb20_host` 错绑了 `GPIO0_B0`（实际为 J9 的 `VCC5V0_USB30`），且 `vbus5v0_typec` 与 `vcc5v0_usb30_host` 的 GPIO（`GPIO1_C1` / `GPIO4_A6` / `GPIO0_B0`）存在交叉。
2. 修正供电并单独打开 `HOST0` 后，实测 `0xfc800054 = 0x00001000`（`PP=1`、`CCS=0`），`u2phy2` GRF（`0xfd5d8000`）已配置但完全检测不到板载 `FE2.1`。
3. 对比 `u2phy2` 与 `u2phy3` 节点，发现 `phy-rockchip-inno-usb2.c` 的 `rk3588_usb2phy_tuning()` 在退出 IDDQ 后会调用 `rockchip_usb2phy_reset()`：
   - `u2phy3` 配了 `resets = <&cru SRST_OTGPHY_U2_1>; reset-names = "phy";`；
   - `u2phy2` 漏了 `resets = <&cru SRST_OTGPHY_U2_0>; reset-names = "phy";`。
4. 给 `u2phy2` 补上 `SRST_OTGPHY_U2_0` 后，`0xfc800054` 变为 `0x00001005`，`FE2.1` 及其下游 USB 2.0/1.1 设备立即全部枚举成功。

### 2.3 `common/usb.c` 临时诊断代码清理

此前调试时在 [common/usb.c](file:///home/qingyudd01/projects/vscode/temp/u-boot/common/usb.c) 中加入的 `usb_r1_rear_probe_addr0()`（在 `SET_ADDRESS` 前强行对 `0xfc880000` 端口读 18 字节描述符）会触发超时干扰，移除并恢复标准 `SET_ADDRESS` → `GET_DESCRIPTOR` 流程后，`HOST1` 对标准 USB 2.0 读卡器枚举正常。

## 3. 最终代码改动

仅修改以下两个文件：

1. **[qingyudd01.dts](file:///home/qingyudd01/projects/vscode/temp/u-boot/arch/arm/dts/qingyudd01.dts)**
   - **Regulator 对齐原理图**：
     - `vbus5v0_typec`：`gpio = <&gpio4 6 GPIO_ACTIVE_HIGH>;`（`GPIO4_A6`）
     - `vcc5v0_usb30_host`：`gpio = <&gpio0 8 GPIO_ACTIVE_HIGH>;`（`GPIO0_B0`）
     - 移除不存在的 `vcc5v0_usb20_host`
   - **USB2 PHY 与控制器**：
     - `&u2phy2` 补充 `resets = <&cru SRST_OTGPHY_U2_0>;`、`reset-names = "phy";`，`&u2phy2_host` 去掉多余的 `phy-supply`
     - `&u2phy3` 保持 `resets = <&cru SRST_OTGPHY_U2_1>;`、`reset-names = "phy";`，`&u2phy3_host` 设置 `phy-supply = <&vcc5v0_usb30_host>;`
     - `usb_host0_ehci`、`usb_host1_ehci` 为 `"okay"`；`usb_host0_ohci`、`usb_host1_ohci` 为 `"disabled"`
   - **USB3 / Type-C**：
     - `usbdrd3_0`、`usbdrd_dwc3_0`、`usbdp_phy0`、`usbdp_phy0_u3` 为 `"disabled"`
     - `usbhost3_0`、`usbhost_dwc3_0`、`combphy2_psu` 为 `"disabled"`
2. **[common/usb.c](file:///home/qingyudd01/projects/vscode/temp/u-boot/common/usb.c)**
   - 移除临时诊断函数 `usb_r1_rear_probe_addr0()` 及其在 `usb_prepare_device()` 中的调用。

## 4. 编译、打包与烧录命令

因当前环境缺少 `python2`，`./make.sh itb` 会在调用 `decode_bl31.py` 时失败；可直接使用 `make` 编译并用 `python3` + `mkimage` 打包 `fit/uboot.itb`：

```bash
cd /home/qingyudd01/projects/vscode/temp/u-boot
make CROSS_COMPILE=/home/qingyudd01/projects/vscode/temp/r1-sdk/prebuilts/gcc/linux-x86/aarch64/gcc-arm-10.3-2021.07-x86_64-aarch64-none-linux-gnu/bin/aarch64-none-linux-gnu- -j8
python3 arch/arm/mach-rockchip/decode_bl31.py
PATH="$PWD/scripts/dtc:$PATH" ./tools/mkimage -f u-boot.its -E fit/uboot.itb
```

Maskrom 下烧录（每次 `WL` 前先执行 `DB`）：

```bash
cd /home/qingyudd01/projects/vscode/temp/.work/upgrade_tool_v2.17/upgrade_tool_v2.17_for_linux
sudo ./upgrade_tool DB /home/qingyudd01/projects/vscode/temp/r1-sdk/u-boot/rk3588_spl_loader_v1.09.111.bin
sudo ./upgrade_tool WL 16384 /home/qingyudd01/projects/vscode/temp/u-boot/fit/uboot.itb
sudo ./upgrade_tool RD
```

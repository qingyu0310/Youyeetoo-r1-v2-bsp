# Youyeetoo R1 V2 (RK3588S) 原生 Ubuntu 22.04.5 LTS 定制系统

本项目为 **Youyeetoo R1 V2（优易通 R1 V2，RK3588S, 8 GiB LPDDR4X）开发板** 从零构建的原生 Ubuntu 22.04.5 LTS（Jammy）BSP 与系统镜像，完全脱离第三方魔改固件，默认提供轻量纯净的 **命令行基础镜像（CLI Base Image）**，便于在此基础上自由定制桌面或服务环境。

## 目录结构

```text
.
├── assets/                     # 自定义开机动画与桌面壁纸素材
│   ├── character.png
│   ├── logo.png
│   └── qingyudd01_splash_1080p.png
├── patches/                    # U-Boot 与 Linux 6.1 补丁及设备树
│   ├── u-boot-r1-v2.patch
│   ├── u-boot-qingyudd01.dts
│   ├── u-boot-v147.its
│   ├── kernel-6.1-r1-v2.patch
│   ├── kernel-6.1-errata.fragment
│   └── rk3588s-qingyudd01.dts
├── doc/                        # 硬件排查与调试记录
├── build_r1_ubuntu_img.sh      # Ubuntu 22.04.5 arm64 镜像一键构建脚本
└── README.md
```

## 已验证硬件功能

| 模块 | 状态 | 说明 |
|---|---|---|
| **U-Boot + SPL + ATF** | 已验证 | `DDR v1.18` + 自编 `u-boot-spl.bin` + `BL31 v1.47`，启动顺序 `usb0 -> mmc1 -> mmc0` |
| **Linux 内核** | 已验证 | 基于 `LubanCat/kernel` (`lbc-develop-6.1`, `6.1.99-rk3588`) |
| **存储** | 已验证 | 板载 TF 卡槽（`mmc1`）、eMMC（`mmc0`）、USB 2.0 读卡器（`ehci-platform`） |
| **网络与蓝牙** | 已验证 | 千兆有线 `gmac1`（RTL8211F）、Wi-Fi `pcie2x1l2`（RTL8822CE）、USB 蓝牙 |
| **显示与算力** | 已验证 | HDMI0（VP1, 1080p60）、Mali-G610 GPU（`/dev/mali0`）、NPU（`fdab0000.npu`） |
| **调试串口** | 已验证 | UART5 M1（`ttyS5`, `1500000 8N1`） |

## 关键修复记录

1. **U-Boot USB 2.0 供电与 PHY 复位**：修复 `vbus5v0_typec`（`gpio4 6`）与 `vcc5v0_usb30_host`（`gpio0 8`），为 `u2phy2` 添加 `SRST_OTGPHY_U2_0` 复位。
2. **千兆有线网卡（RTL8211F）**：`gmac1` 设置 `clock_in_out = "output"`、`phy@1`（`reg = <0x1>`），并禁用冲突的 `uart8`（释放 `gpio3-5`）。
3. **PCIe Wi-Fi（RTL8822CE）**：将 `pcie2x1l2` 的 `reset-gpios` 修正为 `<&gpio4 7 0>`。
4. **系统稳定性（核心发现）**：
   - 使用与 `DDR v1.18` 匹配的 `BL31 v1.47` 和 Linux `6.1` 内核；
   - 启用 Cortex-A76/A55 勘误补丁（`ARM64_ERRATUM_1286807`、`2441009`、`2441007` 等）；
   - 禁用 `dmc` 动态调频以及导致低电压崩溃的 CPU `operating-points-v2`（避免 `1.416 GHz` 被 PVTM 降压至 `687.5 mV`）。

## 快速构建与使用

### 1. 编译内核（Linux 6.1）
```bash
git clone --depth=1 -b lbc-develop-6.1 https://github.com/LubanCat/kernel.git kernel-6.1
cp patches/rk3588s-qingyudd01.dts kernel-6.1/arch/arm64/boot/dts/rockchip/
git -C kernel-6.1 apply ../patches/kernel-6.1-r1-v2.patch

cd kernel-6.1
make ARCH=arm64 CROSS_COMPILE=aarch64-none-linux-gnu- lubancat_linux_rk3588_defconfig
./scripts/config -e ARM64_ERRATUM_1286807 -e ARM64_ERRATUM_2441009 -e ARM64_ERRATUM_2441007 \
                 -e ARM64_ERRATUM_1418040 -e ARM64_ERRATUM_1463225 -e ARM64_ERRATUM_1542419
make ARCH=arm64 CROSS_COMPILE=aarch64-none-linux-gnu- olddefconfig
make -j$(nproc) ARCH=arm64 CROSS_COMPILE=aarch64-none-linux-gnu- Image rockchip/rk3588s-qingyudd01.dtb modules
make ARCH=arm64 CROSS_COMPILE=aarch64-none-linux-gnu- INSTALL_MOD_PATH=../.work/modules-6.1 modules_install
```

### 2. 构建 Ubuntu 22.04.5 命令行基础镜像（CLI Image）并写入 TF 卡 / U 盘
```bash
sudo ./build_r1_ubuntu_img.sh
# 可选：压缩用于 GitHub Releases 分发
xz -T0 -k .work/qingyudd01-r1-ubuntu22.04.img

# 写入 TF 卡或 U 盘（将 /dev/sdX 替换为实际设备）
sudo dd if=.work/qingyudd01-r1-ubuntu22.04.img of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

### 3. 首次开机扩容与信息
- **默认账户**：用户名 `qingyudd01` / 密码 `1`（`root` 密码 `1`）
- **串口控制台**：UART5 M1（`1500000 8N1`）
- **首次开机扩容根分区**（将 2 GiB 镜像扩展到整张 TF 卡 / eMMC）：
  ```bash
  sudo growpart /dev/mmcblk1 2   # TF 卡为 mmcblk1p2，eMMC 为 mmcblk0p2，USB 为 sda2
  sudo resize2fs /dev/mmcblk1p2
  ```

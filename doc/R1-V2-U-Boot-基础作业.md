# R1 V2 U-Boot 基础作业

整理日期 2026-12-01。依据 `temp/r1-v2-bsp-2026-11-30.tar.gz`（外层 sha256 `f2a13d4e…c2b77a`，包内 `SHA256SUMS` 校验通过）、`doc/` 下三份采集文档，以及 2026-12-01 补采包 `doc/r1-v2-uboot-package-2026-12-01.tar.gz`（sha256 `c97ed7d6…ad01a`）。包已解到 `.work/`，下文路径均相对各包目录。

## 1. 结论：哪些可以拿去写 U-Boot

可以直接依赖的硬事实有三条：

1. 实机启动链是 **vendor U-Boot 2017.09 → distro boot → `boot.scr` → `booti`**，内核为 Ubuntu 24.04.4 / Linux 6.1.118，根文件系统在 eMMC。
2. 调试串口是 **UART2 M0（GPIO0_B5/B6），1500000 8N1**，由 `fiq-debugger` 占用。
3. 内核加载接口在 `boot/boot.cmd` 里是完整的，可直接复用或替换。

不能当已知条件的三件事（缺证据，别在 DTS 里当默认值）：

- **R1 V2 的真实硬件接法**。当前跑的是 LubanCat-4 V1 设备树，能启动不等于引脚与 R1 V2 一致。
- **DDR 初始化参数**。首批包里没有；2026-12-01 补采包已提供候选 loader（DDR v1.18 + SPL 2017.09）与 U-Boot 二进制，但尚未证实就是实机在跑的那份。
- **实机上电串口日志**。BootROM → idbloader → U-Boot → 内核的实际介质与路径仍是推断。

## 2. 已核实事实

| 项目 | 实测值 | 证据 |
| --- | --- | --- |
| 系统 / 内核 | Ubuntu 24.04.4 LTS，Linux 6.1.118，aarch64 | `runtime/system.txt`、`kernel/packages.tsv` |
| 内存 | `MemTotal: 8121676 kB`（运行态未导出 `/memory` 节点） | 答复第 5 节；`dt/live-from-sysfs-redacted.dts` 无 memory 节点 |
| 根分区 | `/dev/mmcblk0p2` ext4，LABEL `writable` | `runtime/system.txt` |
| 启动分区 | `/dev/mmcblk0p1` vfat，LABEL `system-boot`，挂 `/boot/firmware` | 同上 |
| 分区表 | `mmcblk0` 58.2G GPT；p1 512M @32768 扇区；p2 57.7G @1081344；boot0/boot1 各 4M | 同上 |
| eMMC 控制器 | `mmc0` = `fe2e0000.mmc`，`sdhci-dwcmshc`，HS400 Enhanced Strobe | `runtime/dmesg-excerpts.txt` |
| TF 控制器 | `mmc1` = `fe2c0000.mmc`，`dwmmc_rockchip`，采集时无卡 | `runtime/system.txt`、答复第 4 节 |
| 运行 DT | `model=Embedfire LubanCat-4 V1`，`compatible=rockchip,rk3588s-lubancat-4-v1,rockchip,rk3588` | `dt/live-from-sysfs-redacted.dts` |
| 基础 DTB | `rk3588s-lubancat-4-v1.dtb`（281,930 B） | `boot/dtbs/rockchip/` |
| 启动配置 | `fdtfile=rk3588s-lubancat-4-v1.dtb`，`overlay_prefix=rk3588`，四个 overlay | `boot/ubuntuEnv.txt` |
| 串口 | `console=ttyFIQ0 tty1`；`earlycon=uart8250,mmio32,0xfeb50000`；`fiq-debugger` 波特率 `0x16e360`=1500000，pinctrl 为 `uart2m0-xfer`（GPIO0_B5/B6，原理图 UART2_TX_M0/RX_M0） | `runtime/system.txt`、live DTS `fiq-debugger` / `uart2m0-xfer` |
| ubuntuEnv 配的串口 | `console=ttyS2,1500000` | `boot/ubuntuEnv.txt` |
| PMIC | `spi@feb20000` 挂 `rk806single@0`；i2c 侧 `rk8602/rk8603` 为 `rk860-regulator` | live DTS、答复第 5 节 |
| 网口 | `ethernet@fe1c0000`，`rk_gmac-dwmac`，`rgmii-rxid`，`tx_delay=0x1b`，`phy@1`，`snps,reset-gpio` 为 pin 10 低有效；采集时 down | live DTS、答复第 4 节 |
| 现有 U-Boot 包 | `u-boot-lubancat-4 2017.09+20230711.gitddc91cd0-2`，源包 `u-boot-lubancat-rk3588`；候选二进制已由补采包取得：`idbloader.img` 307200 B（DDR v1.18 + SPL 2017.09）、`u-boot.itb` 1590784 B（BL31 v1.47） | `kernel/packages.tsv`、`source/package-provenance.txt`、`.work/r1-v2-uboot-package-2026-12-01/` |

overlay 生效的反向验证（live DTS 里能看到结果）：

- `r1-wifi-fix`：`pcie@fe190000` 的 `reset-gpios` = GPIO4_A7，`disable-gpios` 为空属性 → 已应用。
- `r1-npu-fix`：`i2c2` 下新增 `rk8602@42`（`vdd_npu_s0`），且 `r1_vdd_npu` 符号存在 → 已应用。
- 显示：`route-hdmi0`、`route-dp0` 均 `status=okay`，HDMI0 已设 2560x1440p60。

## 3. 对 U-Boot 的硬约束

**串口别选错复用。** 运行态调试口是 UART2 M0（GPIO0_B5/B6）。`serial@feb50000` 节点是 `disabled`，且它的 pinctrl 是 **M1（GPIO4_C0/C1）**；写 U-Boot 时按 M0 配，别照抄内核 serial 节点。

**启动接口。** `boot/boot.cmd` 的流程是：`env import` 读 `/ubuntuEnv.txt` → 追加 `root=LABEL=writable` → 从 `/dtbs/rockchip/${fdtfile}` 加载 FDT 并 `fdt resize 0x10000` → 逐个 `fdt apply` overlay → `load /vmlinuz`、`/initrd.img` → `booti`。自研 U-Boot 要么保持这套变量（`fdt_addr_r`/`kernel_addr_r`/`ramdisk_addr_r`/`fdtoverlay_addr_r`），要么同步改 `boot.cmd`。

**加载地址。** 补采包的 U-Boot 二进制里读到默认值：`kernel_addr_r=0x00400000`、`fdt_addr_r=0x08300000`、`ramdisk_addr_r=0x0a200000`、`fdtoverlay_addr_r=0x08200000`；运行态 `chosen` 的 initrd 起点 `0xa200000` 与 `ramdisk_addr_r` 一致。实机环境仍需串口 `printenv` 确认。

**分区与 loader 区。** p1 从 32768 扇区（16 MiB）开始；补采包的 `u-boot-install` 写明 LBA 64 写 `idbloader.img`、LBA 16384 写 `u-boot.itb`，与分区起点吻合。原盘是否确实这样写仍待只读比对或串口日志确认。

**根分区标识。** 现在用 `LABEL=writable`。TF 与 eMMC 若同名，会挂错根分区；首版镜像应改 `PARTUUID`。

**DTS 起点。** `rk3588s-lubancat-4-v1` 是当前唯一验证能启动的基线，可作为 U-Boot DTS 的起点；但它是 LubanCat-4 V1，R1 V2 的差异必须另行核实，不能默认相同。

## 4. 缺口清单（开工前按序补齐）

完整清单（含获取命令与验证方法）见 [R1-V2-U-Boot-缺失项清单.md](R1-V2-U-Boot-缺失项清单.md)。以下只列开工前必须补的。

1. **R1 V2 板级资料**：原理图已确认；还剩 PCB 丝印/照片与 BOM（DDR 颗粒型号）。引脚/供电按原理图核对：PMIC、TF I/O 电压、HDMI HPD/DDC、USB VBUS、GMAC PHY reset/中断。
2. **DDR 参数**：颗粒型号、容量档位、vendor DDR bin 版本。没有它 SPL 起不来，只能沿用 vendor loader。
3. **现有 U-Boot 二进制**：从 `/usr/lib/u-boot/`、eMMC loader 区或原镜像提取，用于版本核对与回退；需要 root 或串口。
4. **上电串口日志**：确认 BootROM 选介质、idbloader/u-boot.itb 位置、U-Boot 版本、内核与 DTB 的加载分区。
5. **原始镜像与发布记录**：锁定内核、U-Boot、BL31 的源码提交与工具链。

## 5. 开工顺序建议

- **M0 串口可见**：先用与现镜像同代的 vendor U-Boot（或最小配置）确认 UART2 M0 1.5M 有输出。
- **M1 TF 冷启动**：`idbloader` + `u-boot.itb` 写独立 TF，拔掉 eMMC 依赖，验证 BootROM 从 TF 启动。
- **M2 加载内核**：复用现有 `boot.cmd`/`ubuntuEnv.txt`，从 FAT 分区加载内核、DTB、overlay，`booti` 进系统。
- **M3 DTS R1 V2 化**：以 LubanCat-4 V1 DTS 为底，按原理图逐节点改，优先串口、TF/eMMC、PMIC、HDMI、USB、网口。

## 6. 需要先定的一项

U-Boot 基线二选一，决定后续 DTS 和构建方式：

- **vendor 2017.09（`u-boot-lubancat-rk3588`，提交 `ddc91cd0`）**：与现镜像、内核、启动脚本完全匹配，DDR/loader 现成，风险最低；版本老，需跟 Rockchip 私有分支走。
- **mainline**：长期可维护，但需自行确认 rk3588s 支持、DDR/ATF（rkbin）组合，并从零补 R1 V2 DTS，首个里程碑会慢。

未定之前，M0/M1 可以先用 vendor 件做串口与 TF 启动验证，不阻塞。

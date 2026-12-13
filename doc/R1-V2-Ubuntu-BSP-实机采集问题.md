# R1 V2 Ubuntu BSP 实机采集问题

我们要为 youyeetoo R1 V2（RK3588S）开发自己的 Ubuntu BSP。首版考虑从 TF 卡启动，通过板载 HDMI 进入 Linux 桌面，并能用 USB 键鼠操作。当前板子上跑的是能启动的 LubanCat 镜像，请帮忙记录实机基线。

请先回答第 1 到 4 节，它们决定首版 BSP 的启动、存储和桌面配置。第 5 到 7 节收集后续移植所需的硬件资料、外设状态和源码线索。

请通过只读命令采集。每项请说明是当前系统实测、已有记录，还是无法确认。外设请区分「内核已枚举」「驱动已绑定」「实际用过」。保留关键原始输出即可，回传前去掉账号名、主机名、IP、MAC 和设备序列号。需要重启、换启动介质、接线或改配置才能确认的项目，直接记为待验证。

## 1. 实测通过的是哪份镜像？

- 我们手头有 `2026-07-02-ubuntu-24.04-desktop-arm64-lubancat-4.img` 和 `20260618-ubuntu-26.04-desktop-arm64-lubancat-4.img`。当前系统是哪一版？原始镜像文件名如果有记录，请直接给出。另一版如果也试过，请分别说明到了串口登录、HDMI 登录界面还是完整桌面。
- 当前根文件系统在 TF 卡、eMMC 还是其他介质？如果有上电串口日志，请另外说明 U-Boot 从哪里启动、内核从哪里加载。根文件系统的位置只能证明 Linux 挂载了哪个设备。
- 当时具体怎么写入镜像，使用整盘写卡还是 RKDevTool？启动时是否还插着其他存储，或已有 eMMC/SPI 中的引导程序？如果有冷启动日志，请提供从 DDR 初始化、SPL 或 Loader、BL31、U-Boot 到内核启动的现有片段。请标出能看到的版本、DDR 容量，以及加载内核和 DTB 的介质、分区和路径；日志没覆盖的阶段填未知。

```sh
cat /etc/os-release
uname -srmo
findmnt -n -o SOURCE,FSTYPE --target /
findmnt -n -o SOURCE,FSTYPE --mountpoint /boot
findmnt -n -o SOURCE,FSTYPE --mountpoint /boot/efi
lsblk -o NAME,TYPE,SIZE,PTTYPE,PARTLABEL,FSTYPE,LABEL,MOUNTPOINTS
for mmc in /sys/class/block/mmcblk[0-9]*/device/type; do
    [ -r "$mmc" ] || continue
    printf '%s ' "$mmc"
    cat "$mmc"
done
```

## 2. Linux 实际拿到了什么设备树？

- 请给出运行中设备树的 `model` 和 `compatible`。如果能访问当前启动分区，再给出 `ubuntuEnv.txt` 中的 `fdtfile` 和 `overlays`。配置文件内容和运行中设备树请各自标明。硬件版本如果有 PCB 丝印或现成记录，请单独说明。
- 调试串口实际用哪个接口、什么波特率？请记录设备树 `stdout-path` 和内核的串口参数。转接器电平与板端排针定义请注明来源。
- 如果已有启动文件备份，请列出引导脚本、内核、initrd、DTB 和 DTBO 的路径。运行中 FDT 若可读，可以回传 SHA-256 和与移植相关的节点片段，重点是 UART2、SD/eMMC、PMIC、HDMI 和 USB。启动配置选中的 DTB 和最终 FDT 可能因 overlay 或引导器修改而不同。

```sh
dt=/sys/firmware/devicetree/base
for prop in model compatible; do
    if [ -r "$dt/$prop" ]; then
        printf '%s\n' "$prop"
        tr '\000' '\n' < "$dt/$prop"
    fi
done

if [ -r "$dt/chosen/stdout-path" ]; then
    tr '\000' '\n' < "$dt/chosen/stdout-path"
fi
tr ' ' '\n' < /proc/cmdline | grep -E '^(console=|earlycon(=|$)|rootfstype=|rootwait(=|$))'
if [ -r /sys/firmware/fdt ]; then
    sha256sum /sys/firmware/fdt
fi

for env_file in /boot/ubuntuEnv.txt /boot/firmware/ubuntuEnv.txt /boot/efi/ubuntuEnv.txt; do
    if [ -r "$env_file" ]; then
        printf '%s\n' "$env_file"
        grep -E '^(fdtfile|overlay_prefix|overlays)=' "$env_file"
    fi
done
```

## 3. 板载 HDMI 和桌面实际能用到哪一步？

- 确认显示器接的是板载 HDMI 还是 Type-C 转接。板载 HDMI 如果测过，请说明冷启动后看到的是无信号、控制台、图形登录界面，还是已经登录桌面。能进桌面的话，请给出桌面环境、实际分辨率和刷新率，以及 USB 键鼠能否打开并操作终端。
- 请贴 DRM 连接器状态和可用显示模式。在图形会话里有现成工具时，可以用桌面显示设置或 `xrandr --current` 查当前模式。通过 SSH 或串口采集时，请把内核报告的连接状态和屏幕上实际看到的现象分别说明。

```sh
for connector in /sys/class/drm/card*-HDMI-* /sys/class/drm/card*-DP-*; do
    [ -r "$connector/status" ] || continue
    printf '%s\n' "$connector"
    cat "$connector/status"
    [ ! -r "$connector/modes" ] || sed -n '1,12p' "$connector/modes"
done

systemctl is-active display-manager.service
```

## 4. 首版必需的几个硬件通路是什么状态？

- **TF 卡和 eMMC**。哪些设备实际可见，哪些已经用来启动或正常读写过？如果两者都在，分别对应哪个 `mmcblk`，已出现过哪些超时、降速或枚举问题？
- **USB 键鼠**。测过哪个物理口？如果有现成测试记录，请说明 USB 2.0 / 3.x 口各自能否识别设备。记录键鼠所接的口和控制器，方便首版只启用所需端口。
- **千兆网口**。如果接过网线，请区分内核创建网卡、PHY 建立链路和实际网络通信。贴网卡驱动与协商速率即可。网口可作调试通路，桌面首版是否必需由项目决定。

```sh
if command -v lsusb >/dev/null; then
    lsusb -t
fi
for iface in /sys/class/net/*; do
    [ -e "$iface/device" ] || continue
    printf '%s\n' "${iface##*/}"
    if command -v ethtool >/dev/null; then
        ethtool -i "${iface##*/}"
        ethtool "${iface##*/}" | grep -E '^[[:space:]]*(Speed|Duplex|Link detected):'
    fi
done
```

## 5. 有哪些资料能确认 R1 V2 的真实硬件？

- 如果手边有实物照片、丝印或采购记录，请确认 PCB 版本、内存容量、eMMC 容量和实际焊装的器件。Linux 识别到的内存与存储容量也请单独记录。LubanCat 的 `model` 字符串只记录当前设备树声明。
- 有没有对应 **R1 V2** 的原理图、接口定义或板级源码？有的话给文件名、版本和来源。优先找 PMIC 型号与供电关系、SD/eMMC 引脚和 I/O 电压、HDMI 的 HPD/DDC、USB VBUS 使能、网口 PHY 的复位及中断 GPIO。暂时只有 V3 PDF 的话，请注明。
- 如果内核已经枚举 PMIC 或 regulator，请提供能读到的名称和相关日志。原理图确认的供电关系和现用镜像声明的供电关系分别记录。

```sh
grep '^MemTotal:' /proc/meminfo
for regulator in /sys/class/regulator/regulator.*/name; do
    [ -r "$regulator" ] || continue
    cat "$regulator"
done
```

## 6. 哪些外设已经测过，哪些留到后续？

- 请按已实际使用过的记录，列出 Type-C 的 USB/DP、NVMe/SATA、Wi-Fi/蓝牙、音频、RTC、风扇、LED，以及排针上的 GPIO/UART/I²C/SPI/CAN/PWM。每项注明物理接口、使用场景和结果。未接器件或未测试的项目填「未测」即可。
- 如果已试过 USB 3.0、NVMe 或 SATA 的不同组合，请记录用了哪些接口、是否只能启用其中一项。若某个扩展口已有占用或复用冲突，也请记录。首版 NPU、摄像头和硬件编解码无需专门跑测试。

## 7. 当前能跑的内核和镜像能追溯到哪个版本？

- 我们在两个本地镜像中都读到了 Linux 6.1.118 和 U-Boot 2017.09。请报告实机的 `uname -r`、镜像发布来源以及已有构建记录中的内核/U-Boot 仓库、分支、提交和 Rockchip Loader/DDR/BL31 文件名或版本。只知道版本字符串时，请注明源码提交未知。
- 如能读到内核配置，请告知来源，优先回传串口、MMC、Rockchip DRM/HDMI/PHY、USB、网口和根文件系统相关配置。请同时说明内核模块目录版本，以及日志里已有的固件缺失、PHY/供电初始化失败、MMC 或 USB 错误。无需安装工具或复现故障。

```sh
kernel_release=$(uname -r)
printf '%s\n' "$kernel_release"
for dir in /lib/modules/*; do
    [ -d "$dir" ] && printf '%s\n' "${dir##*/}"
done
if [ -r /proc/config.gz ]; then
    printf '%s\n' /proc/config.gz
elif [ -r "/boot/config-$kernel_release" ]; then
    printf '%s\n' "/boot/config-$kernel_release"
fi

dmesg | grep -Ei 'rockchip|regulator|rk80[568]|rk817|mmc|drm|hdmi|usb|dwc3|stmmac|firmware' | tail -n 100
```

如果 `dmesg` 访问受限，记录权限情况，或使用已有权限可读的内核启动日志。

## 回传格式

- 24.04 实测结果：
- 26.04 实测结果：
- 当前 Ubuntu / 内核 / 根文件系统所在介质：
- 当时的烧录方法 / U-Boot 启动介质 / 内核加载介质：
- DDR、Loader、BL31、U-Boot 版本或现有启动日志：
- 运行中 DT 的 `model` / `compatible`：
- 启动配置中的 DTB / overlay / 调试串口参数：
- 板载 HDMI 冷启动表现 / 当前分辨率 / 键鼠：
- TF 卡 / eMMC / USB / 网口实测：
- PCB 丝印 / 内存 / V2 原理图来源：
- 其他外设实测与互斥情况：
- 内核配置来源 / 源码版本 / 已知驱动异常：
- 关键命令输出或已有的串口日志：

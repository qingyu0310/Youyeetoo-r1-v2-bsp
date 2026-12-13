# R1 V2 Ubuntu BSP 一次性采集与回传

给板上运行的 AI。以当前能运行的 Ubuntu 24.04.4 / Linux 6.1.118 为基线，一次性回传原始文件、已有资料和现场结果，供开发独立的 R1 V2 Ubuntu BSP。上次报告里的结论可以引用，这次请把实际文件带上。

先导出当前系统，再补手头资料与现场验收。脚本只读取系统数据，写入当前用户目录下新建的采集目录。遇到文件缺失、权限不足或需要接线、重启的项目，在 `summary.md` 记录原因，继续采集其余项目。

## 1. 导出当前启动与内核文件

运行下面整段 Bash。它会复制完整内核配置、内核镜像、initrd、启动配置、基础 DTB、配置中启用的 DTBO，以及能读到的最终运行设备树。还会采集内核/固件包、模块目录版本、分区与关键启动参数、USB/DRM 状态和内核日志。默认启动分区为上次测到的 `/boot/firmware`，如实际路径不同，请先设置 `BOOT_DIR`。

```bash
set -euo pipefail
umask 077
out=$(mktemp -d "$HOME/r1-v2-bsp.XXXXXX")
boot=${BOOT_DIR:-/boot/firmware}
release=$(uname -r)
mkdir -p "$out/boot" "$out/dt" "$out/kernel" "$out/runtime" "$out/source"
missing="$out/missing.txt"
: > "$missing"

copy_file() {
    local src=$1 dest=$2
    if [[ -f $src && -r $src ]]; then
        mkdir -p "$(dirname "$dest")"
        if cp -L -- "$src" "$dest"; then
            return
        fi
    fi
    printf 'Missing or unreadable: %s\n' "$src" >> "$missing"
}

copy_file /proc/config.gz "$out/kernel/config.gz"
for name in "config-$release" "System.map-$release"; do
    copy_file "/boot/$name" "$out/kernel/$name"
done
for name in modules.order modules.builtin modules.builtin.modinfo; do
    copy_file "/lib/modules/$release/$name" "$out/kernel/$name"
done
for name in boot.cmd boot.scr ubuntuEnv.txt vmlinuz initrd.img; do
    copy_file "$boot/$name" "$out/boot/$name"
done

env_file="$out/boot/ubuntuEnv.txt"
if [[ -s $env_file ]]; then
    fdtfile=$(sed -n 's/^fdtfile=//p' "$env_file" | tr -d '\r' | tail -n 1)
    prefix=$(sed -n 's/^overlay_prefix=//p' "$env_file" | tr -d '\r' | tail -n 1)
    overlays=$(sed -n 's/^overlays=//p' "$env_file" | tr -d '\r' | tail -n 1)
    if [[ $fdtfile =~ ^[[:alnum:]_.+-]+\.dtb$ ]]; then
        copy_file "$boot/dtbs/rockchip/$fdtfile" "$out/boot/dtbs/rockchip/$fdtfile"
    else
        printf 'Resolve fdtfile manually: %s\n' "$fdtfile" >> "$missing"
    fi
    read -r -a overlay_names <<< "$overlays"
    for name in "${overlay_names[@]}"; do
        found=0
        if [[ $name =~ ^[[:alnum:]_.+-]+$ && $prefix =~ ^[[:alnum:]_.+-]*$ ]]; then
            for candidate in "$prefix-$name.dtbo" "$prefix-$name" "$name.dtbo" "$name"; do
                rel="dtbs/rockchip/overlay/$candidate"
                if [[ -f $boot/$rel && -r $boot/$rel ]]; then
                    copy_file "$boot/$rel" "$out/boot/$rel"
                    found=1
                fi
            done
        fi
        if [[ $found == 0 ]]; then
            printf 'Resolve overlay manually: %s\n' "$name" >> "$missing"
        fi
    done
fi

if [[ -r /sys/firmware/fdt ]]; then
    copy_file /sys/firmware/fdt "$out/dt/live.dtb"
elif [[ -e /sys/firmware/fdt ]] && command -v sudo >/dev/null; then
    sudo -n cat /sys/firmware/fdt > "$out/dt/live.dtb" 2> "$out/dt/fdt-error.txt" || true
fi
if [[ ! -s $out/dt/live.dtb ]]; then
    printf 'Raw live FDT unavailable\n' >> "$missing"
fi
if command -v dtc >/dev/null; then
    if [[ -s $out/dt/live.dtb ]]; then
        dtc -I dtb -O dts "$out/dt/live.dtb" > "$out/dt/live.dts" 2> "$out/dt/dtc.log" ||
            printf 'Could not decode live FDT\n' >> "$missing"
    elif [[ -d /sys/firmware/devicetree/base ]]; then
        dtc -I fs -O dts /sys/firmware/devicetree/base > "$out/dt/live-from-sysfs.dts" 2> "$out/dt/dtc.log" ||
            printf 'Could not export live tree from sysfs\n' >> "$missing"
    fi
fi

{
    cat /etc/os-release /proc/version
    uname -r
    uname -m
    findmnt -n -o SOURCE,FSTYPE --target /
    findmnt -n -o SOURCE,FSTYPE --mountpoint "$boot" || true
    lsblk -o NAME,TYPE,SIZE,START,PTTYPE,PARTLABEL,FSTYPE,LABEL,MOUNTPOINTS
    ls -1 /lib/modules/
    tr ' ' '\n' < /proc/cmdline | grep -E '^(console=|earlycon(=|$)|root=|rootfstype=|rootwait(=|$))' || true
    for prop in model compatible chosen/stdout-path aliases/serial2 aliases/mmc0 aliases/mmc1; do
        file="/sys/firmware/devicetree/base/$prop"
        [[ -r $file ]] || continue
        printf '%s\n' "$prop"
        tr '\000' '\n' < "$file"
    done
    for connector in /sys/class/drm/card*-HDMI-* /sys/class/drm/card*-DP-*; do
        [[ -r $connector/status ]] || continue
        printf '%s\n' "$connector"
        for attr in status enabled modes; do
            [[ -r $connector/$attr ]] || continue
            printf '%s\n' "$attr"
            cat "$connector/$attr"
        done
    done
    if command -v lsusb >/dev/null; then
        lsusb -t || true
    fi
    systemctl is-active display-manager.service || true
} > "$out/runtime/system.txt" 2>&1

dpkg-query -W -f='${binary:Package}\t${Version}\n' 'linux-image*' 'linux-modules*' 'linux-firmware*' 'u-boot*' \
    > "$out/kernel/packages.tsv" 2>/dev/null || true
if ! dmesg > "$out/runtime/dmesg.txt" 2> "$out/runtime/dmesg-error.txt"; then
    if ! command -v sudo >/dev/null ||
        ! sudo -n dmesg > "$out/runtime/dmesg.txt" 2>> "$out/runtime/dmesg-error.txt"; then
        printf 'Kernel log unavailable\n' >> "$missing"
    fi
fi
printf '采集目录：%s\n' "$out"
```

请核对至少找齐 `rk3588s-lubancat-4-v1.dtb` 和当前配置中的 HDMI、DP、`r1-wifi-fix-overlay`、`r1-npu-fix-overlay` 对应文件。若自定义 overlay 有 DTS/DTSo 源码、补丁或旧构建记录，一并交付。若能看到启动日志，请注明哪些 overlay 确认应用成功。

## 2. 把有助于复现的资料一起放进 `source/`

- **版本与来源**。现用原始镜像文件名、下载出处和已有 SHA-256。附上确切的内核及 U-Boot 仓库、分支、提交、defconfig 和工具链记录。实机 `6.1.118` 与公开 `lbc-develop-6.1` 的 `6.1.99` 不同，缺少提交就标为未锁定。可提供已安装的对应内核模块包、私有补丁或模块目录的现成备份。
- **引导与打包**。已有的 DDR、Loader/SPL、BL31、U-Boot 文件，连同版本、烧录方式、加载偏移、分区表模板、构建脚本或生产记录。若只能读取当前 eMMC，先核实设备和分区布局。可在有权限时另存第一分区前的引导区和可读的 eMMC boot0/boot1，注明来源、扇区范围和哈希。只读取到普通文件。现用引导副本仍以串口证据为准。
- **R1 V2 硬件**。PCB 丝印或正反面照片、V2 原理图/下载出处、DDR 和 eMMC 档位，以及现成的官方 V2/V3 DTB、对应原固件文件名与提取记录。优先定位 RK806 和供电、UART2 电平、TF/eMMC 引脚与 I/O 电压、HDMI HPD/DDC、USB VBUS、网口 PHY。图纸和引脚信息请标明 PCB 版本。

## 3. 一次上板补齐现场证据

先保留上一轮能运行的系统和第一节的采集文件。有现场人员和设备时，用独立 TF 卡做一轮，串口、板载 HDMI、有线 USB 键鼠同时接好。缺少硬件或权限时就在摘要记「未测」，随包回传已有结果。

1. **启动链与介质**。记录 TF 使用的镜像和写卡方式，以及上电时有哪些存储设备。在 UART2 保存从上电到 Linux 的日志，记录串口电平和波特率、DDR/SPL/BL31/U-Boot、内核与 DTB 从哪个设备和分区加载。进系统后再记录 `findmnt -no SOURCE --target /` 和 `lsblk`。现用脚本含 `root=LABEL=writable`，若 TF 和 eMMC 同名，需核对实际挂载设备。开发镜像可使用唯一 PARTUUID。
2. **HDMI 桌面**。显示器直连板载 HDMI，记录到无信号、控制台、图形登录还是完整桌面。能进桌面时，记录桌面环境和当前分辨率、刷新率。
3. **有线 USB**。记下键鼠所接的物理口，在桌面打开终端并输入字符，记录是否成功。已有蓝牙 HID 结果单独保留。如果同轮也测了网口收发、TF/eMMC 读写或 USB 存储，把结果一起带上。

## 4. 整理与回传

在采集目录补 `summary.md`，逐项写结果并引用包内路径。

- 实测 Ubuntu、内核、原始镜像标识
- 早期引导介质、内核加载介质、根分区及证据
- 基础 DTB、实际配置的 overlay、运行 FDT、UART2
- 源码版本、原始引导组件、V2 原理图与板卡照片
- TF 冷启动、HDMI 桌面、有线键鼠、额外外设结果
- 缺失文件、权限问题和待现场验证项目

回传前检查日志、照片、DTB、initrd 和引导区是否带账号、地址、设备标识或本地配置。含敏感内容的原始文件可单独留存，并在摘要记录文件名和哈希。从采集目录的父目录打包，将目录名替换为实际值。

```bash
bundle=r1-v2-bsp.XXXXXX
(
    cd "$bundle" &&
    find . -type f ! -name SHA256SUMS -print0 |
        sort -z | xargs -0 sha256sum > SHA256SUMS
)
tar -czf "$bundle.tar.gz" "$bundle"
sha256sum "$bundle.tar.gz"
```

**回传一份压缩包、包的 SHA-256 和摘要。** 如果传输大小受限，优先传完整内核配置、DTB/DTBO、启动配置和日志。大文件统一保留路径、大小和哈希。

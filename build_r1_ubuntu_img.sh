#!/usr/bin/env bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
	echo "Please run with sudo: sudo $0"
	exit 1
fi

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK_DIR="${ROOT_DIR}/.work"
KERNEL_DIR="${ROOT_DIR}/kernel-6.1"
MOD_DIR="${WORK_DIR}/modules-6.1"
BASE_TAR="${WORK_DIR}/ubuntu-base-22.04.5-base-arm64.tar.gz"
BASE_URL="https://cdimage.ubuntu.com/ubuntu-base/releases/22.04/release/ubuntu-base-22.04.5-base-arm64.tar.gz"
ROOTFS_DIR="${WORK_DIR}/ubuntu-rootfs"
OUT_IMG="${WORK_DIR}/qingyudd01-r1-ubuntu22.04.img"

IMAGE_BIN="${KERNEL_DIR}/arch/arm64/boot/Image"
DTB_BIN="${KERNEL_DIR}/arch/arm64/boot/dts/rockchip/rk3588s-qingyudd01.dtb"

for f in "${IMAGE_BIN}" "${DTB_BIN}" /usr/bin/qemu-aarch64-static; do
	if [ ! -f "$f" ]; then
		echo "Missing required file: $f"
		exit 1
	fi
done

mkdir -p "${WORK_DIR}"
if [ ! -f "${BASE_TAR}" ]; then
	echo "Downloading Ubuntu Base 22.04.5 arm64..."
	curl -fL "${BASE_URL}" -o "${BASE_TAR}"
fi

cleanup() {
	set +e
	umount -lf "${ROOTFS_DIR}/dev/pts" 2>/dev/null
	umount -lf "${ROOTFS_DIR}/dev" 2>/dev/null
	umount -lf "${ROOTFS_DIR}/proc" 2>/dev/null
	umount -lf "${ROOTFS_DIR}/sys" 2>/dev/null
	umount -lf "${WORK_DIR}/mnt-boot" 2>/dev/null
	umount -lf "${WORK_DIR}/mnt-root" 2>/dev/null
	if [ -n "${LOOP_DEV:-}" ]; then
		losetup -d "${LOOP_DEV}" 2>/dev/null
	fi
}
trap cleanup EXIT

rm -rf "${ROOTFS_DIR}"
mkdir -p "${ROOTFS_DIR}"
echo "Extracting Ubuntu Base..."
tar -xpf "${BASE_TAR}" -C "${ROOTFS_DIR}"

cp /usr/bin/qemu-aarch64-static "${ROOTFS_DIR}/usr/bin/"
cp /etc/resolv.conf "${ROOTFS_DIR}/etc/resolv.conf"

mount --bind /dev "${ROOTFS_DIR}/dev"
mount --bind /dev/pts "${ROOTFS_DIR}/dev/pts"
mount -t proc proc "${ROOTFS_DIR}/proc"
mount -t sysfs sysfs "${ROOTFS_DIR}/sys"

echo "Configuring Ubuntu rootfs inside chroot..."
chroot "${ROOTFS_DIR}" /usr/bin/qemu-aarch64-static /bin/bash -e <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive
export LC_ALL=C

apt-get update
apt-get install -y --no-install-recommends \
	systemd systemd-sysv udev kmod \
	iproute2 iputils-ping netplan.io networkd-dispatcher \
	openssh-server sudo nano ca-certificates locales \
	e2fsprogs dosfstools parted usbutils pciutils \
	ifupdown isc-dhcp-client

apt-get clean
rm -rf /var/lib/apt/lists/*

echo "qingyudd01-r1" > /etc/hostname
cat > /etc/hosts <<'EOF'
127.0.0.1 localhost
127.0.1.1 qingyudd01-r1
EOF

locale-gen en_US.UTF-8 || true

if ! id -u qingyudd01 >/dev/null 2>&1; then
	useradd -m -s /bin/bash -G sudo,adm,dialout,plugdev,netdev qingyudd01
fi
echo "qingyudd01:1" | chpasswd
echo "root:1" | chpasswd

cat > /etc/netplan/01-netcfg.yaml <<'EOF'
network:
  version: 2
  renderer: networkd
  ethernets:
    eth0:
      match:
        name: "e*"
      dhcp4: true
      optional: true
EOF
chmod 600 /etc/netplan/01-netcfg.yaml

systemctl enable systemd-networkd
systemctl enable ssh
systemctl enable serial-getty@ttyS5.service
CHROOT_EOF

rm -f "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"

if [ -d "${MOD_DIR}/lib/modules" ]; then
	mkdir -p "${ROOTFS_DIR}/lib/modules"
	cp -a "${MOD_DIR}/lib/modules/." "${ROOTFS_DIR}/lib/modules/"
fi

cat > "${ROOTFS_DIR}/etc/fstab" <<'EOF'
PARTLABEL=rootfs  /      ext4  defaults,noatime,errors=remount-ro  0  1
LABEL=USBBOOT     /boot  vfat  defaults,nofail                     0  2
EOF

umount -lf "${ROOTFS_DIR}/dev/pts"
umount -lf "${ROOTFS_DIR}/dev"
umount -lf "${ROOTFS_DIR}/proc"
umount -lf "${ROOTFS_DIR}/sys"

echo "Creating 2 GiB GPT disk image: ${OUT_IMG}"
rm -f "${OUT_IMG}"
truncate -s 2048M "${OUT_IMG}"
parted -s "${OUT_IMG}" mklabel gpt
parted -s "${OUT_IMG}" mkpart boot fat32 16MiB 272MiB
parted -s "${OUT_IMG}" set 1 boot on
parted -s "${OUT_IMG}" mkpart rootfs ext4 272MiB 100%

LOOP_DEV="$(losetup -fP --show "${OUT_IMG}")"
mkfs.vfat -F 32 -n USBBOOT "${LOOP_DEV}p1"
mkfs.ext4 -F -L rootfs "${LOOP_DEV}p2"

mkdir -p "${WORK_DIR}/mnt-boot" "${WORK_DIR}/mnt-root"
mount "${LOOP_DEV}p1" "${WORK_DIR}/mnt-boot"
mount "${LOOP_DEV}p2" "${WORK_DIR}/mnt-root"

cp "${IMAGE_BIN}" "${WORK_DIR}/mnt-boot/Image"
cp "${DTB_BIN}" "${WORK_DIR}/mnt-boot/rk3588s-qingyudd01.dtb"
mkdir -p "${WORK_DIR}/mnt-boot/extlinux"
cat > "${WORK_DIR}/mnt-boot/extlinux/extlinux.conf" <<'EOF'
default qingyudd01-linux
timeout 10

label qingyudd01-linux
    kernel /Image
    fdt /rk3588s-qingyudd01.dtb
    append earlycon=uart8250,mmio32,0xfeb80000 console=ttyS5,1500000n8 console=tty1 irqchip.gicv3_pseudo_nmi=0 quiet splash plymouth.ignore-serial-consoles root=PARTLABEL=rootfs rootfstype=ext4 rootwait rw
EOF

echo "Copying rootfs to ext4 partition..."
cp -a "${ROOTFS_DIR}/." "${WORK_DIR}/mnt-root/"
sync

umount "${WORK_DIR}/mnt-boot"
umount "${WORK_DIR}/mnt-root"
losetup -d "${LOOP_DEV}"
unset LOOP_DEV

chown "${SUDO_USER:-qingyudd01}:${SUDO_USER:-qingyudd01}" "${OUT_IMG}" || true
echo "Done! Image created at: ${OUT_IMG}"

#!/usr/bin/env bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
	echo "Please run with sudo: sudo $0 [/dev/sda]"
	exit 1
fi

SRC_DEV="${1:-/dev/sda}"
SRC_P1="${SRC_DEV}1"
SRC_P2="${SRC_DEV}2"

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK_DIR="${ROOT_DIR}/.work"
OUT_IMG="${WORK_DIR}/qingyudd01-r1-ubuntu22.04-desktop.img"

IDB_BIN="/tmp/our_idb.bin"
ITB_BIN="${ROOT_DIR}/u-boot/fit/uboot-v147.itb"

for f in "${SRC_P1}" "${SRC_P2}" "${IDB_BIN}" "${ITB_BIN}"; do
	if [ ! -e "$f" ]; then
		echo "Missing required path/device: $f"
		exit 1
	fi
done

cleanup() {
	set +e
	umount -lf "${WORK_DIR}/src-boot" 2>/dev/null
	umount -lf "${WORK_DIR}/src-root" 2>/dev/null
	umount -lf "${WORK_DIR}/dst-boot" 2>/dev/null
	umount -lf "${WORK_DIR}/dst-root" 2>/dev/null
	if [ -n "${LOOP_DEV:-}" ]; then
		losetup -d "${LOOP_DEV}" 2>/dev/null
	fi
}
trap cleanup EXIT

umount "${SRC_P1}" "${SRC_P2}" 2>/dev/null || true
fsck.vfat -a "${SRC_P1}"
fsck.ext4 -y "${SRC_P2}"

mkdir -p "${WORK_DIR}/src-boot" "${WORK_DIR}/src-root" "${WORK_DIR}/dst-boot" "${WORK_DIR}/dst-root"
mount -o ro "${SRC_P1}" "${WORK_DIR}/src-boot"
mount -o ro "${SRC_P2}" "${WORK_DIR}/src-root"

USED_MB=$(df -BM --output=used "${WORK_DIR}/src-root" | tail -n1 | tr -dc '0-9')
IMG_MB=$((USED_MB + 2048))
echo "Source rootfs used: ${USED_MB} MiB -> Creating ${IMG_MB} MiB self-bootable GPT image..."

rm -f "${OUT_IMG}"
truncate -s "${IMG_MB}M" "${OUT_IMG}"
parted -s "${OUT_IMG}" mklabel gpt
parted -s "${OUT_IMG}" mkpart boot fat32 16MiB 272MiB
parted -s "${OUT_IMG}" set 1 boot on
parted -s "${OUT_IMG}" mkpart rootfs ext4 272MiB 100%

# Embed DDR v1.18 + SPL (sector 64) and BL31 v1.47 + U-Boot (sector 16384)
dd if="${IDB_BIN}" of="${OUT_IMG}" seek=64 conv=notrunc status=none
dd if="${ITB_BIN}" of="${OUT_IMG}" seek=16384 conv=notrunc status=none

LOOP_DEV="$(losetup -fP --show "${OUT_IMG}")"
mkfs.vfat -F 32 -n USBBOOT "${LOOP_DEV}p1"
mkfs.ext4 -F -L rootfs "${LOOP_DEV}p2"

mount "${LOOP_DEV}p1" "${WORK_DIR}/dst-boot"
mount "${LOOP_DEV}p2" "${WORK_DIR}/dst-root"

echo "Copying /boot..."
cp -a "${WORK_DIR}/src-boot/." "${WORK_DIR}/dst-boot/"

echo "Copying / (rootfs, ~9-10 GB, please wait)..."
cp -a "${WORK_DIR}/src-root/." "${WORK_DIR}/dst-root/"
rm -f "${WORK_DIR}/dst-root/var/cache/apt/archives/"*.deb 2>/dev/null || true
sync

umount "${WORK_DIR}/src-boot" "${WORK_DIR}/src-root" "${WORK_DIR}/dst-boot" "${WORK_DIR}/dst-root"
losetup -d "${LOOP_DEV}"
unset LOOP_DEV

chown "${SUDO_USER:-qingyudd01}:${SUDO_USER:-qingyudd01}" "${OUT_IMG}" || true
echo "Done! Desktop image created at: ${OUT_IMG}"

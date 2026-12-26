#!/usr/bin/env bash
set -Eeuo pipefail

: "${ROOTFS:?ROOTFS is required}"
: "${OUT:?OUT is required}"
: "${DEBIAN_SUITE:=trixie}"
: "${SD_IMAGE_SIZE_GIB:=4}"
for cmd in truncate parted losetup mkfs.vfat mkfs.ext4 mount umount rsync mkimage xz sha256sum; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "Missing required command: $cmd" >&2; exit 1; }
done
REL="$OUT/release"
IMAGE="$REL/tronsmart-mxiii-plus-debian-${DEBIAN_SUITE}.img"
BOOT_MNT="$(mktemp -d)"
ROOT_MNT="$(mktemp -d)"
LOOP=""
cleanup() {
  set +e
  mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
  mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
  [[ -n "$LOOP" ]] && losetup -d "$LOOP"
  rmdir "$BOOT_MNT" "$ROOT_MNT" 2>/dev/null
}
trap cleanup EXIT
mkdir -p "$REL"
[[ -s "$REL/boot/uImage" && -s "$REL/boot/uInitrd" ]] || {
  echo "Missing uImage/uInitrd. Run scripts/package.sh first." >&2; exit 1;
}
[[ -s "$OUT/kernel/meson8m2-mxiii-plus.dtb" ]] || {
  echo "Missing upstream MXIII Plus DTB" >&2; exit 1;
}
[[ -s "$GITHUB_WORKSPACE/config/boot/s805_autoscript" ]] || {
  echo "Missing supplied s805_autoscript" >&2; exit 1;
}
[[ "$SD_IMAGE_SIZE_GIB" =~ ^[0-9]+$ ]] && (( SD_IMAGE_SIZE_GIB >= 4 )) || {
  echo "SD_IMAGE_SIZE_GIB must be an integer >= 4" >&2; exit 1;
}
rm -f "$IMAGE" "$IMAGE.xz"
truncate -s "${SD_IMAGE_SIZE_GIB}G" "$IMAGE"
parted -s "$IMAGE" mklabel msdos
parted -s "$IMAGE" mkpart primary fat32 1MiB 257MiB
parted -s "$IMAGE" set 1 boot on
parted -s "$IMAGE" mkpart primary ext4 257MiB 100%
LOOP="$(losetup --find --show --partscan "$IMAGE")"
udevadm settle
BOOT_DEV="${LOOP}p1"; ROOT_DEV="${LOOP}p2"
for _ in $(seq 1 20); do
  [[ -b "$BOOT_DEV" && -b "$ROOT_DEV" ]] && break
  sleep 1
done
[[ -b "$BOOT_DEV" && -b "$ROOT_DEV" ]] || { echo "Loop partitions unavailable" >&2; exit 1; }
mkfs.vfat -F 32 -n MXIII_BOOT "$BOOT_DEV"
mkfs.ext4 -F -L ROOTFS "$ROOT_DEV"
mount "$BOOT_DEV" "$BOOT_MNT"
mount "$ROOT_DEV" "$ROOT_MNT"
rsync -aHAX --numeric-ids "$ROOTFS/" "$ROOT_MNT/"
install -m 0644 "$REL/boot/uImage" "$BOOT_MNT/uImage"
install -m 0644 "$REL/boot/uInitrd" "$BOOT_MNT/uInitrd"
install -m 0644 "$GITHUB_WORKSPACE/config/boot/uEnv.txt" "$BOOT_MNT/uEnv.txt"
install -m 0644 "$GITHUB_WORKSPACE/config/boot/s805_autoscript" "$BOOT_MNT/s805_autoscript"
install -m 0644 "$GITHUB_WORKSPACE/config/boot/s805_autoscript.cmd" "$BOOT_MNT/s805_autoscript.cmd"
mkdir -p "$BOOT_MNT/dtb"
install -m 0644 "$OUT/kernel/meson8m2-mxiii-plus.dtb" "$BOOT_MNT/dtb/meson8m2-mxiii-plus.dtb"
cat > "$BOOT_MNT/BOOT-README.txt" <<'BOOTINFO'
Tronsmart MXIII Plus / Amlogic S812 / Meson8m2

This boot partition uses the supplied legacy balbes150/Armbian-style layout:
- s805_autoscript: supplied U-Boot script (bootm)
- uEnv.txt: kernel/initrd/DTB paths and kernel command line
- uImage: ARM zImage wrapped in a legacy U-Boot kernel header
- uInitrd: matching Debian initramfs wrapped as a U-Boot ramdisk
- dtb/meson8m2-mxiii-plus.dtb: upstream board DTB
The root filesystem partition is labelled ROOTFS.
The aml_autoscript activation files are deliberately not installed. This
image does not contain commands to write internal eMMC.
The original s805_autoscript attempts USB first, then MMC, as supplied.
BOOTINFO
sync
umount "$BOOT_MNT"; umount "$ROOT_MNT"
losetup -d "$LOOP"; LOOP=""
rmdir "$BOOT_MNT" "$ROOT_MNT"
trap - EXIT
parted -s "$IMAGE" print >/dev/null
LOOP="$(losetup --find --show --partscan --read-only "$IMAGE")"
udevadm settle
fsck.fat -n "${LOOP}p1"
e2fsck -fn "${LOOP}p2"
losetup -d "$LOOP"; LOOP=""
xz -T0 -6 "$IMAGE"
sha256sum "$IMAGE.xz" > "$IMAGE.xz.sha256"
printf 'Created %s\n' "$IMAGE.xz"

#!/usr/bin/env bash
set -Eeuo pipefail

: "${ROOTFS:?ROOTFS is required}"
: "${OUT:?OUT is required}"
: "${DEBIAN_SUITE:=trixie}"
: "${SD_IMAGE_SIZE_GIB:=4}"

for cmd in truncate parted losetup mkfs.vfat mkfs.ext4 mount umount rsync mkimage xz sha256sum; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "Missing required command: $cmd" >&2; exit 1; }
done
[[ -d "$ROOTFS/etc" ]] || { echo "ROOTFS is not a populated Debian rootfs: $ROOTFS" >&2; exit 1; }
[[ -s "$OUT/kernel/zImage" ]] || { echo "Missing kernel zImage" >&2; exit 1; }
[[ -s "$OUT/kernel/meson8m2-mxiii-plus.dtb" ]] || { echo "Missing MXIII Plus DTB" >&2; exit 1; }
[[ "$SD_IMAGE_SIZE_GIB" =~ ^[0-9]+$ ]] || { echo "SD_IMAGE_SIZE_GIB must be an integer" >&2; exit 1; }
(( SD_IMAGE_SIZE_GIB >= 4 )) || { echo "SD_IMAGE_SIZE_GIB must be at least 4 GiB" >&2; exit 1; }

REL="$OUT/release"
mkdir -p "$REL"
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

rm -f "$IMAGE" "$IMAGE.xz"
truncate -s "${SD_IMAGE_SIZE_GIB}G" "$IMAGE"
parted -s "$IMAGE" mklabel msdos
parted -s "$IMAGE" mkpart primary fat32 1MiB 257MiB
parted -s "$IMAGE" set 1 boot on
parted -s "$IMAGE" mkpart primary ext4 257MiB 100%

LOOP="$(losetup --find --show --partscan "$IMAGE")"
udevadm settle
BOOT_DEV="${LOOP}p1"
ROOT_DEV="${LOOP}p2"
for _ in $(seq 1 20); do
  [[ -b "$BOOT_DEV" && -b "$ROOT_DEV" ]] && break
  sleep 1
done
[[ -b "$BOOT_DEV" && -b "$ROOT_DEV" ]] || { echo "Loop partition devices did not appear" >&2; exit 1; }

mkfs.vfat -F 32 -n MXIII_BOOT "$BOOT_DEV"
mkfs.ext4 -F -L debian-root "$ROOT_DEV"
mount "$BOOT_DEV" "$BOOT_MNT"
mount "$ROOT_DEV" "$ROOT_MNT"
rsync -aHAX --numeric-ids "$ROOTFS/" "$ROOT_MNT/"
install -m 0644 "$OUT/kernel/zImage" "$BOOT_MNT/zImage"
install -m 0644 "$OUT/kernel/meson8m2-mxiii-plus.dtb" "$BOOT_MNT/dtb.img"
install -m 0644 "$OUT/kernel/meson8m2-mxiii-plus.dtb" "$BOOT_MNT/meson8m2-mxiii-plus.dtb"

# Legacy Amlogic S8xx U-Boot script: load only from removable media.
cat > "$BOOT_MNT/s805_autoscript.txt" <<'UBOOT_SCRIPT'
setenv bootargs "console=ttyAML0,115200n8 console=tty0 root=LABEL=debian-root rootwait rw rootfstype=ext4 fsck.repair=yes"
setenv loadaddr 0x11000000
setenv dtb_addr 0x1000000
if mmc dev 0; then
  if fatload mmc 0:1 ${loadaddr} zImage; then
    if fatload mmc 0:1 ${dtb_addr} dtb.img; then
      bootz ${loadaddr} - ${dtb_addr}
    fi
  fi
fi
if usb start; then
  if fatload usb 0:1 ${loadaddr} zImage; then
    if fatload usb 0:1 ${dtb_addr} dtb.img; then
      bootz ${loadaddr} - ${dtb_addr}
    fi
  fi
fi
echo "MXIII Plus Debian: unable to load kernel/DTB from SD or USB"
UBOOT_SCRIPT
mkimage -A arm -O linux -T script -C none -n "MXIII Plus Debian SD boot" \
  -d "$BOOT_MNT/s805_autoscript.txt" "$BOOT_MNT/s805_autoscript"

cat > "$BOOT_MNT/BOOT-README.txt" <<'BOOTINFO'
Tronsmart MXIII Plus / Amlogic S812 / Meson8m2

BOOT partition contents:
- zImage: Linux ARM kernel
- dtb.img: meson8m2-mxiii-plus device tree
- s805_autoscript: legacy Amlogic S8xx U-Boot boot script
- s805_autoscript.txt: readable source of the boot script

The boot script loads kernel and DTB from removable media and uses
LABEL=debian-root for the ext4 root filesystem. It contains no eMMC write
commands. The board's existing U-Boot must support the legacy S805 autoscript
flow and bootz. The script is not a universal multiboot-enabler.
BOOTINFO

sync
umount "$BOOT_MNT"
umount "$ROOT_MNT"
losetup -d "$LOOP"
LOOP=""
rmdir "$BOOT_MNT" "$ROOT_MNT"
trap - EXIT

# Structural validation before publishing the image.
parted -s "$IMAGE" print >/dev/null
LOOP="$(losetup --find --show --partscan --read-only "$IMAGE")"
udevadm settle
BOOT_DEV="${LOOP}p1"
ROOT_DEV="${LOOP}p2"
fsck.fat -n "$BOOT_DEV"
e2fsck -fn "$ROOT_DEV"
losetup -d "$LOOP"
LOOP=""

xz -T0 -6 "$IMAGE"
sha256sum "$IMAGE.xz" > "$IMAGE.xz.sha256"
printf 'Created %s\n' "$IMAGE.xz"

#!/usr/bin/env bash
set -Eeuo pipefail

: "${ROOTFS:?ROOTFS is required}"
: "${OUT:?OUT is required}"
: "${DEBIAN_SUITE:=trixie}"

REL="$OUT/release"
mkdir -p "$REL/boot" "$REL/modules"
mkdir -p "$ROOTFS/lib"
# Remove kernel build/source references before packaging.
find "$OUT/modules/lib/modules" \
  \( -name build -o -name source \) -exec rm -rf -- {} +

cp -a "$OUT/modules/lib/modules" "$ROOTFS/lib/"
cp "$OUT/kernel/zImage" "$REL/boot/"
cp "$OUT/kernel/meson8m2-mxiii-plus.dtb" "$REL/boot/"
cp "$OUT/kernel/kernel.config" "$REL/"
cp "$OUT/kernel/kernel.commit" "$REL/"
cp -a "$OUT/modules/lib/modules" "$REL/modules/"
# Build an initramfs matching the just-installed kernel modules.
KVER="$(find "$ROOTFS/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -V | tail -n1)"
[[ -n "$KVER" ]] || { echo "No installed kernel modules found" >&2; exit 1; }
mkdir -p "$ROOTFS/boot"
chroot "$ROOTFS" update-initramfs -c -k "$KVER"
install -D "$ROOTFS/boot/initrd.img-$KVER" "$REL/boot/initrd.img-$KVER"
# Wrap the ARM zImage in a legacy U-Boot uImage header for the supplied bootm script.
mkimage -A arm -O linux -T kernel -C none -a 0x00208000 -e 0x00208000 \
  -n "Linux ${KVER}" -d "$OUT/kernel/zImage" "$REL/boot/uImage"
mkimage -A arm -O linux -T ramdisk -C gzip -n "Debian initramfs ${KVER}" \
  -d "$REL/boot/initrd.img-$KVER" "$REL/boot/uInitrd"
tar --numeric-owner --xattrs --acls -C "$ROOTFS" \
  -czf "$REL/debian-${DEBIAN_SUITE}-armhf-rootfs.tar.gz" .

cat > "$REL/BOOT-NOTES.txt" <<EOF_NOTES
Tronsmart MXIII Plus / Amlogic S812 / Meson8m2
Boot layout is based on the s805_autoscript and uEnv.txt supplied by the user.
The FAT32 BOOT partition contains uImage, uInitrd, uEnv.txt, s805_autoscript,
s805_autoscript.cmd and dtb/meson8m2-mxiii-plus.dtb.
The ext4 root partition is labelled ROOTFS.
The aml_autoscript activation files are intentionally not included.
No commands write to internal eMMC. Actual boot compatibility requires
testing on the physical MXIII Plus; image structure validation is not a
hardware boot test.

Root filesystem:
- Debian suite: ${DEBIAN_SUITE}
- Architecture: armhf
- Hostname: tronsmart-mxiii
- SSH service enabled.
- Default SSH user: user (member of sudo); change the initial password after first login.
EOF_NOTES
bash scripts/create-sd-image.sh
(
  cd "$REL"
  sha256sum boot/* debian-*-rootfs.tar.gz kernel.config kernel.commit \
    tronsmart-mxiii-plus-debian-*.img.xz > SHA256SUMS
)

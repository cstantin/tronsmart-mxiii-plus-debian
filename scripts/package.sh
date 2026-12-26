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

tar --numeric-owner --xattrs --acls -C "$ROOTFS" \
  -czf "$REL/debian-${DEBIAN_SUITE}-armhf-rootfs.tar.gz" .

cat > "$REL/BOOT-NOTES.txt" <<EOF_NOTES
Tronsmart MXIII Plus / Amlogic S812 / Meson8m2

This release contains:
- boot/zImage: ARMv7 Linux kernel
- boot/meson8m2-mxiii-plus.dtb: upstream board DTB
- debian-${DEBIAN_SUITE}-armhf-rootfs.tar.gz: Debian ARMHF root filesystem
- modules/: matching kernel modules
- kernel.config and kernel.commit: build provenance
- tronsmart-mxiii-plus-debian-${DEBIAN_SUITE}.img.xz: SD-card disk image

The SD image uses an MBR partition table with a 256 MiB FAT32 BOOT partition
and an ext4 ROOTFS partition labelled debian-root. Its legacy S805 U-Boot
script is included as s805_autoscript. It does not write to internal eMMC.

Boot compatibility still depends on the vendor U-Boot already present on the
box: it must scan removable media for s805_autoscript and support bootz.
The image builder validates partition/filesystem structure, not actual boot
on physical MXIII Plus hardware. No universal multiboot activation script
or eMMC installation is included.

Root filesystem:
- Debian suite: ${DEBIAN_SUITE}
- Architecture: armhf
- Hostname: tronsmart-mxiii
- SSH service enabled; no default user/password is created.
EOF_NOTES

bash scripts/create-sd-image.sh
(
  cd "$REL"
  sha256sum boot/* debian-*-rootfs.tar.gz kernel.config kernel.commit \
    tronsmart-mxiii-plus-debian-*.img.xz > SHA256SUMS
)

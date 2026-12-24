#!/usr/bin/env bash
set -Eeuo pipefail

: "${ROOTFS:?ROOTFS is required}"
: "${OUT:?OUT is required}"
: "${DEBIAN_SUITE:=trixie}"

REL="$OUT/release"
mkdir -p "$REL/boot" "$REL/modules"

# Put the matching modules into the root filesystem as well as a separate bundle.
mkdir -p "$ROOTFS/lib"
cp -a "$OUT/modules/lib/modules" "$ROOTFS/lib/"
cp "$OUT/kernel/zImage" "$REL/boot/"
cp "$OUT/kernel/meson8m2-mxiii-plus.dtb" "$REL/boot/"
cp "$OUT/kernel/kernel.config" "$REL/"
cp "$OUT/kernel/kernel.commit" "$REL/"
cp -a "$OUT/modules/lib/modules" "$REL/modules/"

# A boot.scr is deliberately NOT generated: the stock vendor U-Boot command
# environment differs between MXIII board revisions. A generic script could
# fail to boot or, worse, write to eMMC if copied into the wrong environment.
tar --numeric-owner --xattrs --acls -C "$ROOTFS" -czf "$REL/debian-${DEBIAN_SUITE}-armhf-rootfs.tar.gz" .

cat > "$REL/BOOT-NOTES.txt" <<EOF
Tronsmart MXIII Plus / Amlogic S812 / Meson8m2

This release contains:
- boot/zImage: ARMv7 Linux kernel
- boot/meson8m2-mxiii-plus.dtb: upstream board DTB
- debian-${DEBIAN_SUITE}-armhf-rootfs.tar.gz: Debian ARMHF root filesystem
- modules/: matching kernel modules
- kernel.config and kernel.commit: build provenance

IMPORTANT:
This is a build bundle, NOT a guaranteed directly bootable SD/USB disk image.
The existing vendor U-Boot on S812 TV boxes is board/revision-specific. Do not
write anything to internal eMMC. Do not run install scripts targeting eMMC.
Before first boot, identify the board PCB revision and capture the current
U-Boot environment / bootargs. A boot script must then be tailored to the
actual vendor U-Boot and tested from removable media.

Root filesystem:
- Debian suite: ${DEBIAN_SUITE}
- Architecture: armhf
- Hostname: tronsmart-mxiii
- SSH enabled
- No default password or user is created.
EOF

(cd "$REL" && sha256sum boot/* debian-*-rootfs.tar.gz kernel.config kernel.commit > SHA256SUMS)

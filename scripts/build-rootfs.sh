#!/usr/bin/env bash
set -Eeuo pipefail

: "${ROOTFS:?ROOTFS is required}"
: "${DEBIAN_SUITE:=trixie}"
: "${OUT:?OUT is required}"

mkdir -p "$ROOTFS" "$OUT/rootfs"
if [[ ! -e "$ROOTFS/etc/debian_version" ]]; then
  debootstrap --arch=armhf --foreign "$DEBIAN_SUITE" "$ROOTFS" http://deb.debian.org/debian
fi

# Register qemu-arm so the second debootstrap stage can execute ARM binaries.
if command -v update-binfmts >/dev/null 2>&1; then
  update-binfmts --enable qemu-arm || true
fi
cp /usr/bin/qemu-arm-static "$ROOTFS/usr/bin/qemu-arm-static"
chroot "$ROOTFS" /debootstrap/debootstrap --second-stage

cat > "$ROOTFS/etc/hostname" <<'EOF'
tronsmart-mxiii
EOF

cat > "$ROOTFS/etc/fstab" <<'EOF'
LABEL=debian-root / ext4 defaults,noatime,errors=remount-ro 0 1
tmpfs /tmp tmpfs defaults,nosuid,nodev 0 0
EOF

chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get update
chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  systemd-sysv systemd-timesyncd udev dbus sudo openssh-server \
  ifupdown iproute2 iputils-ping isc-dhcp-client ca-certificates \
  nano less locales console-setup kmod initramfs-tools \
  network-manager firmware-linux-free
chroot "$ROOTFS" /usr/sbin/locale-gen en_US.UTF-8 || true
chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get clean

# Enable SSH for first boot; user setup is intentionally left to the owner.
mkdir -p "$ROOTFS/etc/ssh/sshd_config.d"
printf '%s\n' 'PermitRootLogin prohibit-password' 'PasswordAuthentication yes' \
  > "$ROOTFS/etc/ssh/sshd_config.d/10-mxiii.conf"
chroot "$ROOTFS" systemctl enable ssh
rm -f "$ROOTFS/usr/bin/qemu-arm-static"

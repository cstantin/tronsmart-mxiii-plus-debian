#!/usr/bin/env bash
set -Eeuo pipefail

: "${ROOTFS:?ROOTFS is required}"
: "${DEBIAN_SUITE:=trixie}"
: "${OUT:?OUT is required}"
mkdir -p "$ROOTFS" "$OUT/rootfs"
if [[ ! -e "$ROOTFS/etc/debian_version" ]]; then
  debootstrap --arch=armhf --foreign "$DEBIAN_SUITE" "$ROOTFS" http://deb.debian.org/debian
fi
if command -v update-binfmts >/dev/null 2>&1; then
  update-binfmts --enable qemu-arm || true
fi
install -D /usr/bin/qemu-arm-static "$ROOTFS/usr/bin/qemu-arm-static"
chroot "$ROOTFS" /debootstrap/debootstrap --second-stage
printf '%s\n' 'tronsmart-mxiii' > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/fstab" <<'FSTAB'
LABEL=ROOTFS / ext4 defaults,noatime,errors=remount-ro 0 1
tmpfs /tmp tmpfs defaults,nosuid,nodev 0 0
FSTAB
chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get update
chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  systemd-sysv systemd-timesyncd udev dbus sudo openssh-server \
  ifupdown iproute2 iputils-ping isc-dhcp-client ca-certificates \
  nano less locales console-setup kmod initramfs-tools \
  network-manager firmware-linux-free
chroot "$ROOTFS" /usr/sbin/locale-gen en_US.UTF-8 || true

# Create the default SSH user and grant sudo access.
if ! chroot "$ROOTFS" id -u user >/dev/null 2>&1; then
  chroot "$ROOTFS" /usr/sbin/useradd --create-home --shell /bin/bash --groups sudo user
else
  chroot "$ROOTFS" /usr/sbin/usermod --append --groups sudo user
fi
printf '%s\n' 'user:mxiii' | chroot "$ROOTFS" /usr/sbin/chpasswd

chroot "$ROOTFS" /usr/bin/env DEBIAN_FRONTEND=noninteractive apt-get clean
mkdir -p "$ROOTFS/etc/ssh/sshd_config.d"
printf '%s\n' 'PermitRootLogin prohibit-password' 'PasswordAuthentication yes' \
  > "$ROOTFS/etc/ssh/sshd_config.d/10-mxiii.conf"
chroot "$ROOTFS" systemctl enable ssh
rm -f "$ROOTFS/usr/bin/qemu-arm-static"

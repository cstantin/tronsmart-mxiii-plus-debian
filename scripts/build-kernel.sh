#!/usr/bin/env bash
set -Eeuo pipefail

: "${OUT:?OUT is required}"
: "${KERNEL_REF:=v6.12}"
: "${CROSS_COMPILE:=arm-linux-gnueabihf-}"
: "${ARCH:=arm}"

WORK="${GITHUB_WORKSPACE:-$PWD}/work"
SRC="$WORK/linux"
mkdir -p "$WORK" "$OUT/kernel"
if [[ ! -d "$SRC/.git" ]]; then
  git clone --depth 1 --branch "$KERNEL_REF" https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git "$SRC"
else
  git -C "$SRC" fetch --depth 1 origin "refs/tags/$KERNEL_REF:refs/tags/$KERNEL_REF"
  git -C "$SRC" checkout "$KERNEL_REF"
fi

cd "$SRC"
make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" multi_v7_defconfig
scripts/kconfig/merge_config.sh -m .config "$GITHUB_WORKSPACE/config/kernel.fragment"
make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig

test -f arch/arm/boot/dts/amlogic/meson8m2-mxiii-plus.dts
make -j"$(nproc)" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" zImage dtbs modules
install -D arch/arm/boot/zImage "$OUT/kernel/zImage"
install -D arch/arm/boot/dts/amlogic/meson8m2-mxiii-plus.dtb "$OUT/kernel/meson8m2-mxiii-plus.dtb"
make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" INSTALL_MOD_PATH="$OUT/modules" modules_install

# Remove kernel build/source references from the installed modules tree.
# They are not required at runtime and may point to inaccessible build files.
find "$OUT/modules/lib/modules" -mindepth 2 -maxdepth 2 \
  \( -name build -o -name source \) -exec rm -rf -- {} +

# Verify that no build/source references remain.
if find "$OUT/modules/lib/modules" \
  \( -name build -o -name source \) -print -quit | grep -q .; then
    echo "ERROR: kernel build/source references remain in modules tree" >&2
    exit 1
fi

cp .config "$OUT/kernel/kernel.config"
git rev-parse HEAD > "$OUT/kernel/kernel.commit"

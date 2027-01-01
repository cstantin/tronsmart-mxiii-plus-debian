#!/usr/bin/env bash
set -Eeuo pipefail

: "${OUT:?OUT is required}"
: "${KERNEL_REF:=v7.3.11}"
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

# Apply complete MXIII Plus downstream patch.
PATCH_FILE="$GITHUB_WORKSPACE/patches/linux-7.3.11/linux-7.3.10B.patch"
if [[ ! -f "$PATCH_FILE" ]]; then
    echo "ERROR: Missing downstream patch: $PATCH_FILE" >&2
    exit 1
fi
echo "Checking Linux downstream patch..."
patch --dry-run --batch --forward --fuzz=0 -p1 \
    -d "$SRC" < "$PATCH_FILE"
echo "Applying Linux downstream patch..."
patch --batch --forward --fuzz=0 -p1 \
    -d "$SRC" < "$PATCH_FILE"
sha256sum "$PATCH_FILE" > "$OUT/kernel/downstream-patch.sha256"

make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" multi_v7_defconfig
scripts/kconfig/merge_config.sh -m .config "$GITHUB_WORKSPACE/config/kernel.fragment"
make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig
test -f arch/arm/boot/dts/amlogic/meson8m2-mxiii-plus.dts
make -j"$(nproc)" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" zImage dtbs modules
install -D arch/arm/boot/zImage "$OUT/kernel/zImage"

# Use the prebuilt MXIII Plus DTB supplied with the downstream patch.
PREBUILT_DTB="$GITHUB_WORKSPACE/config/boot/dtb/meson8m2-mxiii-plus.dtb"
if [[ ! -s "$PREBUILT_DTB" ]]; then
    echo "ERROR: Prebuilt MXIII Plus DTB not found" >&2
    exit 1
fi
install -D "$PREBUILT_DTB" "$OUT/kernel/meson8m2-mxiii-plus.dtb"

make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" INSTALL_MOD_PATH="$OUT/modules" modules_install
# Remove kernel build/source references before packaging.
find "$OUT/modules/lib/modules" \
  \( -name build -o -name source \) -exec rm -rf -- {} +
# Verify that no build/source references remain.
if find "$OUT/modules/lib/modules" \
  \( -name build -o -name source \) -print -quit | grep -q .; then
    echo "ERROR: kernel build/source references remain in modules tree" >&2
    exit 1
fi
cp .config "$OUT/kernel/kernel.config"
git rev-parse HEAD > "$OUT/kernel/kernel.commit"

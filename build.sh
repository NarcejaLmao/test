#!/usr/bin/env bash
# Build NELOS natively on a Linux PC.
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BUILDROOT_VERSION="${BUILDROOT_VERSION:-2025.02.12}"
BUILDROOT_DIR="${BUILDROOT_DIR:-$ROOT_DIR/.build/buildroot-$BUILDROOT_VERSION}"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/out}"
DL_DIR="${DL_DIR:-$ROOT_DIR/dl}"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || nproc 2>/dev/null || echo 1)}"
KERNEL_REPO="${KERNEL_REPO:-https://github.com/beebono/linux-mainline-sprd.git}"
KERNEL_REF="${KERNEL_REF:-rg-rotate}"
UBOOT_IMG="${UBOOT_IMG:-}"

log() { printf '\n\033[1;32m[NELOS]\033[0m %s\n' "$*"; }
die() { printf '\n\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$(uname -s)" == Linux ]] || die "build.sh must be run on Linux."
command -v make >/dev/null || die "make is missing. Install your distribution's build tools first."
command -v tar >/dev/null || die "tar is missing."
command -v wget >/dev/null || command -v curl >/dev/null || die "Install wget or curl to download Buildroot."

# Buildroot's documented host dependencies, plus tools used by this project.
required=(gcc g++ make patch perl python3 rsync cpio unzip file bc bison flex git)
missing=()
for cmd in "${required[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
if ((${#missing[@]})); then
    printf 'Missing build dependencies: %s\n' "${missing[*]}" >&2
    cat >&2 <<'MSG'
Install your distribution's equivalents before running this script.
For Debian/Ubuntu:
  sudo apt update
  sudo apt install build-essential gcc g++ make patch perl python3 rsync cpio \
    unzip file bc bison flex wget git libncurses-dev libssl-dev libelf-dev \
    device-tree-compiler mtools dosfstools fdisk
MSG
    exit 1
fi

mkdir -p "$(dirname "$BUILDROOT_DIR")" "$DL_DIR" "$BUILD_DIR"
ARCHIVE="$ROOT_DIR/.build/buildroot-$BUILDROOT_VERSION.tar.xz"

if [[ ! -f "$BUILDROOT_DIR/Makefile" ]]; then
    mkdir -p "$ROOT_DIR/.build"
    if [[ ! -s "$ARCHIVE" ]]; then
        URL="https://buildroot.org/downloads/buildroot-$BUILDROOT_VERSION.tar.xz"
        log "Downloading Buildroot $BUILDROOT_VERSION"
        if command -v wget >/dev/null 2>&1; then
            wget --https-only -O "$ARCHIVE.part" "$URL"
        else
            curl -fL --retry 3 -o "$ARCHIVE.part" "$URL"
        fi
        mv "$ARCHIVE.part" "$ARCHIVE"
    fi
    log "Extracting Buildroot into $BUILDROOT_DIR"
    tmp_extract="$ROOT_DIR/.build/extract-$$"
    mkdir -p "$tmp_extract"
    tar -xf "$ARCHIVE" -C "$tmp_extract"
    extracted="$tmp_extract/buildroot-$BUILDROOT_VERSION"
    [[ -f "$extracted/Makefile" ]] || die "Buildroot archive did not contain the expected source directory."
    rm -rf "$BUILDROOT_DIR"
    mv "$extracted" "$BUILDROOT_DIR"
    rmdir "$tmp_extract"
fi

export BR2_DL_DIR="$DL_DIR"
log "Configuring NELOS (Buildroot $BUILDROOT_VERSION)"
make -C "$BUILDROOT_DIR" O="$BUILD_DIR" BR2_EXTERNAL="$ROOT_DIR/br2-external" nelos_defconfig

# Allow the kernel repository/ref to be overridden without editing defconfig.
if [[ -n "$KERNEL_REPO" || -n "$KERNEL_REF" ]]; then
    sed -i '/^BR2_LINUX_KERNEL_CUSTOM_REPO_URL=/d; /^BR2_LINUX_KERNEL_CUSTOM_REPO_VERSION=/d' "$BUILD_DIR/.config"
    {
        printf 'BR2_LINUX_KERNEL_CUSTOM_REPO_URL="%s"\n' "$KERNEL_REPO"
        printf 'BR2_LINUX_KERNEL_CUSTOM_REPO_VERSION="%s"\n' "$KERNEL_REF"
    } >> "$BUILD_DIR/.config"
    make -C "$BUILDROOT_DIR" O="$BUILD_DIR" BR2_EXTERNAL="$ROOT_DIR/br2-external" olddefconfig
fi

log "Building NELOS with $JOBS parallel job(s)"
make -C "$BUILDROOT_DIR" O="$BUILD_DIR" BR2_EXTERNAL="$ROOT_DIR/br2-external" -j"$JOBS"

[[ -s "$BUILD_DIR/images/Image" ]] || die "Build completed but $BUILD_DIR/images/Image is missing."
[[ -s "$BUILD_DIR/images/rootfs.cpio.gz" ]] || die "Build completed but rootfs.cpio.gz is missing."
DTB_FILE="$(find "$BUILD_DIR/images" -name ums512-rg-rotate.dtb -type f -print -quit)"
[[ -n "$DTB_FILE" ]] || die "Build completed but ums512-rg-rotate.dtb is missing."

log "Build completed successfully"
printf 'Kernel:     %s\nDTB:        %s\nInitramfs:  %s\n' \
    "$BUILD_DIR/images/Image" "$DTB_FILE" "$BUILD_DIR/images/rootfs.cpio.gz"

if [[ -n "$UBOOT_IMG" ]]; then
    [[ -f "$UBOOT_IMG" ]] || die "UBOOT_IMG does not exist: $UBOOT_IMG"
    command -v mkfs.vfat >/dev/null || die "dosfstools (mkfs.vfat) is required to create an SD-card image."
    command -v mcopy >/dev/null || die "mtools (mcopy) is required to create an SD-card image."
    command -v sfdisk >/dev/null || die "fdisk (sfdisk) is required to create an SD-card image."
    command -v dd >/dev/null || die "dd is required to create an SD-card image."
    IMAGE_OUT="${IMAGE_OUT:-$ROOT_DIR/nelos-sdcard.img}"
    log "Creating SD-card image at $IMAGE_OUT"
    UBOOT_IMG="$UBOOT_IMG" bash "$ROOT_DIR/scripts/make-sdcard.sh" "$BUILD_DIR/images" "$IMAGE_OUT"
else
    log "Skipping SD-card image (set UBOOT_IMG=/path/to/uboot_dhtb.img to enable it)."
fi

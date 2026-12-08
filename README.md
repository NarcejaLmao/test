# NELOS

Minimal Buildroot Linux for the Anbernic RG Rotate (Unisoc UMS512/T618). It boots straight into EmulationStation from the NELOS-maintained fork; if graphics fail to come up it falls back to the built-in framebuffer screen.
It uses GallaCFW's boot approach unchanged:

- Kernel: `beebono/linux-mainline-sprd`, branch `rg-rotate`, `ums512_defconfig`, DTB `sprd/ums512-rg-rotate`
- Whole OS is an initramfs embedded in the kernel `Image` (`BR2_TARGET_ROOTFS_INITRAMFS`), booted with `rdinit=/init`
- SD card: GPT, p1 = raw `uboot` slot, p2 = FAT32 (`NELOS`) with `/Image`, the DTB and `/extlinux/extlinux.conf`
  (U-Boot scans `mmc 1:2`, so the boot partition must stay partition 2)
- Same prerequisite: a custom SPL on the eMMC and a DHTB-wrapped U-Boot (`UBOOT_IMG`)

EmulationStation (`br2-external/package/emulationstation`) is downloaded from https://github.com/NotEnoughLinuxOS/NELOS-EmulationStation (branch `master`; pin via `EMULATIONSTATION_VERSION`) and compiled by Buildroot on every build, on SDL2 KMSDRM + Mesa Panfrost (GLES1). `/etc/inittab` starts `/usr/bin/start-es`; config lives in `/root/.emulationstation`.

`nelos-screen` runs with `-w` (watchdog feeding only) and is the visible fallback if `/dev/dri/card0` never appears. Without `-w`, it waits for `/dev/fb0`,
mutes printk, unbinds fbcon, fills the panel orange (255,128,0) and then feeds `/dev/watchdog0/1`
so the SoC doesn't reset (same as `galla-watchdog`).

## Build

```bash
wget https://buildroot.org/downloads/buildroot-2025.02.12.tar.xz && tar xf buildroot-*.tar.xz
make -C buildroot-2025.02.12 O=$PWD/out BR2_EXTERNAL=$PWD/br2-external nelos_defconfig
make -C buildroot-2025.02.12 O=$PWD/out BR2_EXTERNAL=$PWD/br2-external
UBOOT_IMG=/path/to/uboot_dhtb.img scripts/make-sdcard.sh out/images nelos-sdcard.img
sudo dd if=nelos-sdcard.img of=/dev/sdX bs=4M conv=fsync status=progress
```

CI: `.github/workflows/build.yml` builds on push/PR/tag (or manually via Actions > Build NELOS) and uploads `nelos-sdcard.img.gz`, `Image`, the DTB and `rootfs.cpio.gz`; `v*` tags publish a release.

Untested on hardware. Needs a normal Linux host with internet access (kernel clone + Bootlin toolchain download).
Change the colour via `OR_R/OR_G/OR_B` in `nelos-screen.c`.

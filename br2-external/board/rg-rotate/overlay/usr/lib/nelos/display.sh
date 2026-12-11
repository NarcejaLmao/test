#!/bin/sh
# Wait (bounded) for a DRM device instead of spinning forever on a blank screen.
n=0
until ls /dev/dri/card* >/dev/null 2>&1; do
	n=$((n + 1))
	[ "$n" -gt 300 ] && { log "no /dev/dri/card* after 30s"; break; }
	sleep 0.1
done

# Record what the input stack looks like so a "no controls" report can be
# diagnosed from the card (nelos-boot.log is copied to the SD below).
n=0
until [ -n "$(ls /dev/input/event* 2>/dev/null)" ] || [ "$n" -gt 50 ]; do n=$((n + 1)); sleep 0.1; done
# Some boards register gpio-keys before udev has finished loading its rules.
# Re-apply input rules now so SDL2's libudev backend sees ID_INPUT_JOYSTICK.
if command -v udevadm >/dev/null 2>&1; then
	udevadm trigger --action=add --subsystem-match=input >> "$LOG" 2>&1
	udevadm settle --timeout=5 >> "$LOG" 2>&1
fi
log "input devices: $(ls /dev/input 2>&1 | tr '\n' ' ')"
log "$(grep -E '^(N: Name|H: Handlers)' /proc/bus/input/devices 2>&1 | tr '\n' ' ')"
for e in /dev/input/event*; do
	[ -e "$e" ] || continue
	log "$e: $(udevadm info -q property -n "$e" 2>/dev/null | grep -E 'ID_INPUT(_JOYSTICK|_KEY)?=' | tr '\n' ' ')"
done
if mountpoint -q /mnt/sd; then
	cp "$LOG" /mnt/sd/system/nelos-boot.log 2>/dev/null
	cp /tmp/serialpad.log /mnt/sd/system/serialpad.log 2>/dev/null
fi
save_diagnostics

# Keep the boot console off the display while SDL/DRM takes over.
echo "0 0 0 0" > /proc/sys/kernel/printk 2>/dev/null
for b in /sys/class/vtconsole/vtcon*/bind; do echo 0 > "$b" 2>/dev/null; done

# The display controller is a "sprd" DRM device with no GPU of its own; the
# GPU is Panfrost on a separate render node. Mesa picks its driver by the
# display device's name and has no "sprd" one, so EGL fails to initialise
# ("failed to open sprd: /usr/lib/dri/sprd_dri.so"). Mesa's kmsro aliases
# (rockchip, meson, ...) all mean "scan out on this display, render on the
# GPU render node", independent of the real display name, so point the
# loader at one of the aliases that is installed.
if [ -z "$MESA_LOADER_DRIVER_OVERRIDE" ] && [ ! -e /usr/lib/dri/sprd_dri.so ]; then
	alias=""
	for f in /usr/lib/dri/*_dri.so; do
		[ -e "$f" ] || continue
		n="$(basename "$f" _dri.so)"
		case "$n" in panfrost|swrast|kms_swrast|sprd) continue ;; esac
		alias="$n"
		break
	done
	[ -n "$alias" ] || alias=panfrost
	export MESA_LOADER_DRIVER_OVERRIDE="$alias"
fi
log "dri dir: $(ls /usr/lib/dri 2>&1 | tr '\n' ' ')"
log "render nodes: $(ls /dev/dri 2>&1 | tr '\n' ' ') override=${MESA_LOADER_DRIVER_OVERRIDE:-none}"


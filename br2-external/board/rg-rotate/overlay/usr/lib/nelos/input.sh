#!/bin/sh
# Built-in pad: its buttons come over a UART, not the kernel input layer.
# nelos-serialpad decodes them and re-creates the pad through /dev/uinput. It
# starts here (after the ROMS card is mounted) so system/serialpad.conf on the
# card can override /etc/nelos/serialpad.conf. This script is respawned by
# init, so only start it when it is not already running.
PADPID=/run/nelos-serialpad.pid
PADCONF=/etc/nelos/serialpad.conf
[ -f /mnt/sd/system/serialpad.conf ] && PADCONF=/mnt/sd/system/serialpad.conf
start_pad() {
	[ -x /usr/bin/nelos-serialpad ] || return 0
	[ -f "$PADPID" ] && kill -0 "$(cat "$PADPID")" 2>/dev/null && return 0
	[ -e /dev/uinput ] || [ -e /dev/input/uinput ] || modprobe uinput 2>/dev/null
	# Do not leave a decoder spinning forever against a UART node that this
	# kernel/device tree never registered. The physical GPIO gamepad remains
	# available and is the primary fallback on this board.
	PAD_DEVICE="$(sed -n 's/^[[:space:]]*device[[:space:]]*=[[:space:]]*//p' "$PADCONF" | tail -n 1)"
	[ -n "$PAD_DEVICE" ] || PAD_DEVICE=/dev/ttyS1
	n=0
	while [ ! -c "$PAD_DEVICE" ] && [ "$n" -lt 30 ]; do
		n=$((n + 1)); sleep 0.1
	done
	if [ ! -c "$PAD_DEVICE" ]; then
		echo "nelos-serialpad: UART $PAD_DEVICE is absent; using gpio-keys-gamepad" > /tmp/serialpad.log
		log "serial pad UART $PAD_DEVICE absent; GPIO gamepad fallback enabled"
		return 0
	fi
	set -- -c /etc/nelos/serialpad.conf
	[ "$PADCONF" = /etc/nelos/serialpad.conf ] || set -- "$@" -c "$PADCONF"
	if mountpoint -q /boot; then set -- "$@" --capture /tmp/serialpad-raw.log; fi
	/usr/bin/nelos-serialpad "$@" > /tmp/serialpad.log 2>&1 &
	echo $! > "$PADPID"
	log "serial pad started on $PAD_DEVICE (pid $!)"
}
start_pad

# Ensure the kernel input/uinput paths are available before SDL enumerates.
modprobe evdev 2>/dev/null || true
modprobe uinput 2>/dev/null || true
n=0
while [ "$n" -lt 50 ]; do
	grep -q 'nelos-serialpad' /proc/bus/input/devices 2>/dev/null && break
	n=$((n + 1))
	sleep 0.1
done
log "uinput node: $(ls -l /dev/uinput /dev/input/uinput 2>&1 | tr '\012' ' ')"
log "serialpad process: $(cat "$PADPID" 2>/dev/null)"
log "input kernel modules: $(lsmod 2>/dev/null | grep -E 'uinput|evdev|gpio_keys' | tr '\012' ' ')"

# Seed default controls/settings the first time only (never overwrite a
# mapping the user made in ES). The gamepad mapping is matched by device name.
# BackgroundJoystickInput: with no keyboard attached SDL can consider the
# window unfocused and silently drop joystick events when this is off.
ESDIR=/root/.emulationstation
[ -e "$ESDIR/es_input.cfg" ] || cp /etc/emulationstation/es_input.cfg "$ESDIR/es_input.cfg" 2>/dev/null
# A mapping saved by an older build may contain only one of the built-in
# input devices. Both the UART virtual pad and the GPIO gamepad need entries.
# Keep the old file as a backup before restoring the complete default mapping.
if [ -e "$ESDIR/es_input.cfg" ] && {
	! grep -q 'deviceName="nelos-serialpad"' "$ESDIR/es_input.cfg" ||
	! grep -q 'deviceName="gpio-keys-gamepad"' "$ESDIR/es_input.cfg"
}; then
	cp "$ESDIR/es_input.cfg" "$ESDIR/es_input.cfg.old" 2>/dev/null
	cp /etc/emulationstation/es_input.cfg "$ESDIR/es_input.cfg" 2>/dev/null
fi
[ -e "$ESDIR/es_settings.cfg" ] || cat > "$ESDIR/es_settings.cfg" <<'CFG'
<bool name="BackgroundJoystickInput" value="true" />
CFG


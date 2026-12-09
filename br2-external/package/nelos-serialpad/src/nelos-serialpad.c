/*
 * nelos-serialpad: bridge the RG Rotate's built-in serial pad to the Linux input layer.
 *
 * The pad is not a kernel input device: its buttons are reported by a controller on a UART. This reads fixed-length
 * state frames from that UART and mirrors them through /dev/uinput as a gamepad with 17 gamepad keys
 * (BTN_SOUTH 304 ... BTN_DPAD_RIGHT 547). Always registering all 17 keys keeps the joydev button numbers fixed at
 * 0-16, which is what es_input.cfg and retroarch-nelos.cfg expect.
 *
 * The virtual pad only appears once a valid frame has been decoded, so a wrong layout never shadows a working pad.
 *
 * The frame layout is described in a config file (see /etc/nelos/serialpad.conf), not hardcoded, because it has to
 * match the pad's firmware. Use --dump on the device to see the raw bytes while pressing buttons.
 *
 * Usage: nelos-serialpad [-c conf]... [--dump] [--dry-run]
 *   -c conf      read a config file; may be repeated, later files override earlier ones
 *   --dump       print every received byte (hex) and every decoded frame to stdout, create no input device
 *   --dry-run    decode and print key events to stdout instead of writing to /dev/uinput (also what the tests use)
 *   --capture f  append raw UART bytes as hex to file while continuing normal operation
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <linux/uinput.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#define NKEYS 17
#define MAXBITS 32
#define MAXFRAME 64

static const struct { const char *name; int code; } PAD[NKEYS] = {
	{ "b", BTN_SOUTH }, { "a", BTN_EAST }, { "x", BTN_NORTH }, { "y", BTN_WEST },
	{ "l", BTN_TL }, { "r", BTN_TR }, { "l2", BTN_TL2 }, { "r2", BTN_TR2 },
	{ "select", BTN_SELECT }, { "start", BTN_START }, { "menu", BTN_MODE },
	{ "l3", BTN_THUMBL }, { "r3", BTN_THUMBR },
	{ "up", BTN_DPAD_UP }, { "down", BTN_DPAD_DOWN }, { "left", BTN_DPAD_LEFT }, { "right", BTN_DPAD_RIGHT },
};

static char dev_path[128] = "/dev/ttyS1";
static int baud = 115200;
static unsigned char sync_b[8];
static int nsync = 2;
static int frame_len = 6;
static int mask_off = 2, mask_len = 2;
static int invert;
static int release_ms;                /* 0 = off. >0: no valid frame for this long releases every button (for pads that stream frames) */
static long last_frame_ms;
static enum { CK_NONE, CK_SUM8, CK_XOR8 } checksum = CK_NONE;
static int bit_key[MAXBITS];          /* bit number -> index into PAD, -1 = unused */
static int dump_mode, dry_run;
static FILE *capture_file;

static volatile sig_atomic_t quit;
static void on_sig(int s) { (void)s; quit = 1; }

static int key_index(const char *name)
{
	for (int i = 0; i < NKEYS; i++) if (!strcmp(PAD[i].name, name)) return i;
	return -1;
}

static void default_config(void)
{
	/* UNVERIFIED placeholder layout: AA 55 <mask lo> <mask hi> <xor8>. Replace it from --dump output. */
	sync_b[0] = 0xAA; sync_b[1] = 0x55; nsync = 2;
	frame_len = 5; mask_off = 2; mask_len = 2; checksum = CK_XOR8;
	for (int i = 0; i < MAXBITS; i++) bit_key[i] = -1;
	for (int i = 0; i < NKEYS; i++) bit_key[i] = i;   /* bit n = n-th key in PAD[] order */
}

static int parse_baud(int v)
{
	switch (v) {
	case 9600: return B9600;     case 19200: return B19200;   case 38400: return B38400;
	case 57600: return B57600;   case 115200: return B115200; case 230400: return B230400;
	case 460800: return B460800; case 921600: return B921600; case 1000000: return B1000000;
	case 1500000: return B1500000; case 2000000: return B2000000; case 3000000: return B3000000;
	}
	return -1;
}

/* key=value lines, '#' comments. Unknown keys are reported on stderr and ignored. */
static void load_config(const char *path)
{
	FILE *f = fopen(path, "r");
	char line[256];
	if (!f) { fprintf(stderr, "nelos-serialpad: cannot read %s: %s\n", path, strerror(errno)); return; }
	while (fgets(line, sizeof(line), f)) {
		char *p = line, *eq, *c;
		while (*p == ' ' || *p == '\t') p++;
		if ((c = strchr(p, '#'))) *c = 0;
		if (!(eq = strchr(p, '='))) continue;
		*eq++ = 0;
		for (c = p + strlen(p); c > p && (c[-1] == ' ' || c[-1] == '\t'); ) *--c = 0;
		while (*eq == ' ' || *eq == '\t') eq++;
		for (c = eq + strlen(eq); c > eq && (c[-1] == '\n' || c[-1] == '\r' || c[-1] == ' ' || c[-1] == '\t'); ) *--c = 0;
		if (!strcmp(p, "device")) snprintf(dev_path, sizeof(dev_path), "%s", eq);
		else if (!strcmp(p, "baud")) baud = atoi(eq);
		else if (!strcmp(p, "sync")) {
			nsync = 0;
			for (char *t = strtok(eq, " \t,"); t && nsync < 8; t = strtok(NULL, " \t,"))
				sync_b[nsync++] = (unsigned char)strtol(t, NULL, 0);
		}
		else if (!strcmp(p, "frame_len")) frame_len = atoi(eq);
		else if (!strcmp(p, "mask_offset")) mask_off = atoi(eq);
		else if (!strcmp(p, "mask_bytes")) mask_len = atoi(eq);
		else if (!strcmp(p, "invert")) invert = atoi(eq);
		else if (!strcmp(p, "release_ms")) release_ms = atoi(eq);
		else if (!strcmp(p, "checksum"))
			checksum = !strcmp(eq, "sum8") ? CK_SUM8 : !strcmp(eq, "xor8") ? CK_XOR8 : CK_NONE;
		else if (!strcmp(p, "map_reset")) for (int i = 0; i < MAXBITS; i++) bit_key[i] = -1;
		else if (!strncmp(p, "bit", 3) && p[3] >= '0' && p[3] <= '9') {
			int b = atoi(p + 3), k = key_index(eq);
			if (b < 0 || b >= MAXBITS || (k < 0 && strcmp(eq, "none")))
				fprintf(stderr, "nelos-serialpad: bad mapping '%s=%s'\n", p, eq);
			else bit_key[b] = k;
		}
		else fprintf(stderr, "nelos-serialpad: unknown setting '%s'\n", p);
	}
	fclose(f);
}

static int config_ok(void)
{
	if (parse_baud(baud) < 0) { fprintf(stderr, "nelos-serialpad: unsupported baud %d\n", baud); return 0; }
	if (frame_len < 1 || frame_len > MAXFRAME || nsync < 0 || nsync > frame_len ||
	    mask_len < 1 || mask_len > 4 || mask_off < nsync || mask_off + mask_len > frame_len - (checksum != CK_NONE)) {
		fprintf(stderr, "nelos-serialpad: inconsistent frame settings (len %d, sync %d, mask %d+%d)\n",
			frame_len, nsync, mask_off, mask_len);
		return 0;
	}
	return 1;
}

static int open_port(void)
{
	struct termios t;
	int fd = open(dev_path, O_RDWR | O_NOCTTY | O_NONBLOCK);
	if (fd < 0) return -1;
	if (tcgetattr(fd, &t) < 0) {
		/* not a tty (e.g. a pipe in tests): use it as it is */
		return fd;
	}
	cfmakeraw(&t);
	t.c_cflag |= CLOCAL | CREAD;
	t.c_cflag &= ~(CSTOPB | PARENB | CRTSCTS);
	cfsetispeed(&t, parse_baud(baud));
	cfsetospeed(&t, parse_baud(baud));
	/* With O_NONBLOCK, VMIN=1 makes an empty read return EAGAIN. VMIN=0
	 * can return 0 for 'no bytes yet', which the caller mistakes for UART EOF
	 * and responds to by closing/reopening the port (and flushing input). */
	t.c_cc[VMIN] = 1; t.c_cc[VTIME] = 0;
	tcsetattr(fd, TCSANOW, &t);
	tcflush(fd, TCIFLUSH);
	return fd;
}

static int ufd = -1;

static void emit(int type, int code, int value)
{
	struct input_event ev;
	memset(&ev, 0, sizeof(ev));
	ev.type = type; ev.code = code; ev.value = value;
	if (write(ufd, &ev, sizeof(ev)) < 0) { /* uinput gone: nothing sensible to do */ }
}

static int uinput_create(void)
{
	struct uinput_setup us;
	ufd = open("/dev/uinput", O_WRONLY | O_NONBLOCK);
	if (ufd < 0) ufd = open("/dev/input/uinput", O_WRONLY | O_NONBLOCK);
	if (ufd < 0) { fprintf(stderr, "nelos-serialpad: no /dev/uinput (CONFIG_INPUT_UINPUT?): %s\n", strerror(errno)); return -1; }
	ioctl(ufd, UI_SET_EVBIT, EV_KEY);
	ioctl(ufd, UI_SET_EVBIT, EV_SYN);
	for (int i = 0; i < NKEYS; i++) ioctl(ufd, UI_SET_KEYBIT, PAD[i].code);
	memset(&us, 0, sizeof(us));
	us.id.bustype = BUS_VIRTUAL; us.id.vendor = 0x4e4c; us.id.product = 0x0001; us.id.version = 1;
	snprintf(us.name, sizeof(us.name), "nelos-serialpad");
	if (ioctl(ufd, UI_DEV_SETUP, &us) < 0 || ioctl(ufd, UI_DEV_CREATE) < 0) {
		fprintf(stderr, "nelos-serialpad: uinput setup failed: %s\n", strerror(errno));
		close(ufd); ufd = -1;
		return -1;
	}
	return 0;
}

static unsigned pad_state;   /* bit i = PAD[i] held */

/* The virtual pad is registered lazily, on the first frame that really decodes (sync bytes + checksum). Registering it at
 * start-up meant a wrong/placeholder layout or a silent UART still left a dead "nelos-serialpad" device that nothing could use. */
static void ensure_pad(void)
{
	static int failed;
	if (dry_run || dump_mode || ufd >= 0 || failed) return;
	if (uinput_create() < 0) failed = 1;   /* already reported; don't retry on every frame */
	else fprintf(stderr, "nelos-serialpad: valid frame received, virtual pad registered\n");
}

static void apply(unsigned newstate)
{
	unsigned diff = newstate ^ pad_state;
	if (!diff) return;
	for (int i = 0; i < NKEYS; i++) {
		if (!(diff & (1u << i))) continue;
		int v = (newstate >> i) & 1;
		if (dry_run) printf("%s %s\n", PAD[i].name, v ? "down" : "up");
		else if (ufd >= 0) emit(EV_KEY, PAD[i].code, v);
	}
	if (dry_run) fflush(stdout); else if (ufd >= 0) emit(EV_SYN, SYN_REPORT, 0);
	pad_state = newstate;
}

static unsigned decode(const unsigned char *fr)
{
	unsigned long mask = 0;
	unsigned st = 0;
	for (int i = 0; i < mask_len; i++) mask |= (unsigned long)fr[mask_off + i] << (8 * i);
	if (invert) mask = ~mask;
	for (int b = 0; b < MAXBITS; b++)
		if (bit_key[b] >= 0 && ((mask >> b) & 1)) st |= 1u << bit_key[b];
	return st;
}

static int frame_valid(const unsigned char *fr)
{
	unsigned char c = 0;
	if (checksum == CK_NONE) return 1;
	for (int i = 0; i < frame_len - 1; i++) c = (checksum == CK_SUM8) ? (unsigned char)(c + fr[i]) : (unsigned char)(c ^ fr[i]);
	return c == fr[frame_len - 1];
}

static long now_ms(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

static unsigned char buf[MAXFRAME * 2];
static int blen;

static void feed(const unsigned char *d, int n)
{
	if (capture_file) {
		for (int i = 0; i < n; i++) fprintf(capture_file, "%02x%s", d[i], i + 1 == n ? "\n" : " ");
		fflush(capture_file);
	}
	for (int k = 0; k < n; k++) {
		if (dump_mode) { printf("%02x ", d[k]); }
		if (blen < (int)sizeof(buf)) buf[blen++] = d[k];
		/* resync: the buffer must start with the sync bytes, otherwise drop its first byte */
		while (blen > 0) {
			int m = blen < nsync ? blen : nsync, ok = 1;
			for (int i = 0; i < m; i++) if (buf[i] != sync_b[i]) { ok = 0; break; }
			if (ok) break;
			memmove(buf, buf + 1, --blen);
		}
		if (blen >= frame_len) {
			if (frame_valid(buf)) {
				unsigned st = decode(buf);
				ensure_pad();
				if (dump_mode) {
					printf("| mask");
					for (int i = 0; i < mask_len; i++) printf(" %02x", buf[mask_off + i]);
					printf(" -> keys 0x%05x\n", st);
					fflush(stdout);
				}
				apply(st);
				last_frame_ms = now_ms();
				blen -= frame_len;
				memmove(buf, buf + frame_len, blen);
			} else {
				if (dump_mode) { printf("| bad checksum\n"); fflush(stdout); }
				memmove(buf, buf + 1, --blen);   /* false sync: slide by one byte and look again */
			}
		}
	}
	if (dump_mode) fflush(stdout);
}

int main(int argc, char **argv)
{
	int fd = -1;
	default_config();
	for (int i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "-c") && i + 1 < argc) load_config(argv[++i]);
		else if (!strcmp(argv[i], "--dump")) dump_mode = 1;
		else if (!strcmp(argv[i], "--dry-run")) dry_run = 1;
		else if (!strcmp(argv[i], "--capture") && i + 1 < argc) {
			capture_file = fopen(argv[++i], "w");
			if (!capture_file) fprintf(stderr, "nelos-serialpad: cannot open capture file: %s\n", strerror(errno));
		}
		else { fprintf(stderr, "usage: nelos-serialpad [-c conf]... [--dump] [--dry-run] [--capture file]\n"); return 2; }
	}
	if (!config_ok()) return 2;
	signal(SIGTERM, on_sig); signal(SIGINT, on_sig);
	fprintf(stderr, "nelos-serialpad: %s @ %d baud, %d-byte frames\n", dev_path, baud, frame_len);

	while (!quit) {
		unsigned char tmp[128];
		ssize_t n;
		struct pollfd p;
		if (fd < 0) {
			fd = open_port();
			if (fd < 0) { sleep(1); continue; }   /* port not there (yet): keep trying, EmulationStation still starts with no pad */
			blen = 0;
		}
		p.fd = fd; p.events = POLLIN;
		if (poll(&p, 1, release_ms > 0 && pad_state ? release_ms : 1000) < 0 && errno != EINTR) { close(fd); fd = -1; continue; }
		if (release_ms > 0 && pad_state && now_ms() - last_frame_ms >= release_ms) apply(0);   /* frames stopped: nothing is held */
		if (!(p.revents & (POLLIN | POLLERR | POLLHUP))) continue;
		n = read(fd, tmp, sizeof(tmp));
		if (n > 0) feed(tmp, (int)n);
		else if (n == 0 || (errno != EAGAIN && errno != EINTR)) {
			/* EOF or I/O error: let go of every button so nothing stays stuck, then reopen */
			apply(0);
			close(fd); fd = -1;
			if (dry_run || dump_mode) break;
			sleep(1);
		}
	}
	apply(0);
	if (ufd >= 0) { ioctl(ufd, UI_DEV_DESTROY); close(ufd); }
	if (capture_file) fclose(capture_file);
	return 0;
}

/* orange-screen: paint /dev/fb0 solid orange, then feed the watchdogs forever.
 * Same fb handling as GallaCFW's galla-display (poll for fb0, unbind fbcon,
 * pack pixels from fb_var_screeninfo) and same watchdog feeding as galla-watchdog.
 */
#include <fcntl.h>
#include <linux/fb.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#define OR_R 255
#define OR_G 128
#define OR_B 0

static void write_str(const char *path, const char *s)
{
	int fd = open(path, O_WRONLY);
	if (fd >= 0) { (void)!write(fd, s, strlen(s)); close(fd); }
}

static unsigned pack(const struct fb_var_screeninfo *v, unsigned r, unsigned g, unsigned b)
{
	return ((r >> (8 - v->red.length)) << v->red.offset) |
	       ((g >> (8 - v->green.length)) << v->green.offset) |
	       ((b >> (8 - v->blue.length)) << v->blue.offset);
}

static int paint(void)
{
	struct fb_fix_screeninfo fix;
	struct fb_var_screeninfo var;
	int fd = -1;

	/* the display driver registers late: poll every 20 ms for up to ~20 s */
	for (int i = 0; i < 1000 && fd < 0; i++) {
		fd = open("/dev/fb0", O_RDWR);
		if (fd < 0) usleep(20000);
	}
	if (fd < 0) { perror("orange-screen: /dev/fb0"); return -1; }
	if (ioctl(fd, FBIOGET_FSCREENINFO, &fix) || ioctl(fd, FBIOGET_VSCREENINFO, &var)) {
		perror("orange-screen: FBIOGET"); close(fd); return -1;
	}

	/* silence kernel messages and unbind fbcon so it can't scribble over us */
	write_str("/proc/sys/kernel/printk", "0 0 0 0\n");
	for (int i = 0; i < 4; i++) {
		char p[64];
		snprintf(p, sizeof(p), "/sys/class/vtconsole/vtcon%d/bind", i);
		write_str(p, "0\n");
	}

	unsigned char *map = mmap(NULL, fix.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (map == MAP_FAILED) { perror("orange-screen: mmap"); close(fd); return -1; }

	if (var.bits_per_pixel != 32) {
		fprintf(stderr, "orange-screen: %u bpp unsupported\n", var.bits_per_pixel);
	} else {
		unsigned px = pack(&var, OR_R, OR_G, OR_B);
		for (unsigned y = 0; y < var.yres; y++) {
			unsigned *row = (unsigned *)(map + (size_t)y * fix.line_length);
			for (unsigned x = 0; x < var.xres; x++) row[x] = px;
		}
	}
	var.yoffset = 0;
	ioctl(fd, FBIOPAN_DISPLAY, &var);
	fprintf(stderr, "orange-screen: %ux%u orange\n", var.xres, var.yres);
	munmap(map, fix.smem_len);
	close(fd);
	return 0;
}

int main(int argc, char **argv)
{
	int wd[2];

	/* -w: watchdog only (EmulationStation owns the display) */
	if (!(argc > 1 && !strcmp(argv[1], "-w")))
		paint();

	/* keep the SoC's hardware watchdogs fed (like galla-watchdog), else it reboots */
	wd[0] = open("/dev/watchdog0", O_WRONLY);
	wd[1] = open("/dev/watchdog1", O_WRONLY);
	for (;;) {
		for (int i = 0; i < 2; i++)
			if (wd[i] >= 0) (void)!write(wd[i], "x", 1);
		sleep(2);
	}
}

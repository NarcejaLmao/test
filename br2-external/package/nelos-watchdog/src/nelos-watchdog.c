/* Keep the RG Rotate hardware watchdogs fed without drawing to the display. */
#include <fcntl.h>
#include <unistd.h>

int main(void)
{
	int wd[2];

	wd[0] = open("/dev/watchdog0", O_WRONLY);
	wd[1] = open("/dev/watchdog1", O_WRONLY);

	for (;;) {
		for (int i = 0; i < 2; i++)
			if (wd[i] >= 0)
				(void)!write(wd[i], "x", 1);
		sleep(2);
	}
}

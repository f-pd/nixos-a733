// SPDX-License-Identifier: GPL-2.0-only
/*
 * a733-bt-setup: bring up the Bluetooth core of the AIC8800D80 on a UART
 * and attach it to the kernel as an H4 HCI.
 *
 * The core boots from the patch the Wi-Fi driver (aic8800_bsp) writes over
 * SDIO. It then answers on the UART at 1.5 Mbaud, but the kernel's HCI
 * setup only works after a vendor sequence: HCI_Reset, the BD address
 * (0xfc70), a configuration block (0xfc4d) and three mode commands
 * (0xfc50, 0xfc51, 0xfc52). The configuration block is the one of the
 * AIC8800D80 (rev u02) Bluetooth patch. The line discipline then has to be
 * set on the same open line: reopened, the core does not answer the
 * kernel's HCI_Reset. So this tool stays in the foreground, holding the
 * line, until it is stopped.
 *
 * The BD address is derived from the SoC's chip ID (the first 16 bytes of
 * the SID), as a locally administered unicast address, unless one is given.
 *
 * usage: a733-bt-setup [-a aa:bb:cc:dd:ee:ff] [-s sid] [tty]
 */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <unistd.h>
#include <sys/ioctl.h>

#define N_HCI		15
#define HCIUARTSETPROTO	_IOW('U', 200, int)
#define HCI_UART_H4	0

static const uint8_t aic8800d80_config[] = {
	0x00, 0xd7, 0x18, 0x00, 0x00, 0xf7, 0x18, 0x00, 0x40, 0x00, 0x00, 0x00,
	0x28, 0x00, 0x90, 0x01, 0x90, 0x01, 0x03, 0x00, 0x02, 0x00, 0x03, 0x00,
	0x02, 0x00, 0x28, 0x00, 0x00, 0x02, 0x14, 0x00, 0x15, 0x00, 0x14, 0x00,
	0x20, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0xff,
	0x00, 0x00, 0x00, 0x00, 0x20, 0x4e, 0x00, 0x00, 0x13, 0x01, 0x00, 0x00,
	0x02, 0x73, 0x06, 0x20, 0x07, 0x00, 0x40, 0x00, 0x48, 0x00, 0x47, 0x00,
	0x20, 0x00, 0x00, 0x02, 0xa4, 0x01, 0x64, 0x00, 0x64, 0x00, 0x08, 0x00,
	0x18, 0x00, 0x28, 0x00, 0x8c, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00,
	0x20, 0x4e, 0x00, 0x00, 0x32, 0x00, 0x00, 0x00,
};

static int fd = -1;

static int read_exact(uint8_t *buf, size_t n, int timeout_ms)
{
	size_t got = 0;

	while (got < n) {
		struct pollfd p = { .fd = fd, .events = POLLIN };
		ssize_t r;

		if (poll(&p, 1, timeout_ms) <= 0)
			return -1;
		r = read(fd, buf + got, n - got);
		if (r <= 0)
			return -1;
		got += r;
	}
	return 0;
}

/* Send one command and wait for its Command Complete; 0 on status 0. */
static int command(uint16_t op, const uint8_t *param, uint8_t len)
{
	uint8_t pkt[4 + 255];
	int attempt;

	pkt[0] = 0x01;
	pkt[1] = op & 0xff;
	pkt[2] = op >> 8;
	pkt[3] = len;
	if (len)
		memcpy(pkt + 4, param, len);

	for (attempt = 1; attempt <= 3; attempt++) {
		uint8_t hdr[3], body[255];

		if (write(fd, pkt, 4 + len) != 4 + len) {
			perror("write");
			return -1;
		}
		/* Skip any other event until the matching Command Complete. */
		while (read_exact(hdr, 3, 2000) == 0 && hdr[0] == 0x04 &&
		       read_exact(body, hdr[2], 2000) == 0) {
			if (hdr[1] == 0x0e && hdr[2] >= 4 &&
			    (body[1] | body[2] << 8) == op) {
				if (body[3]) {
					fprintf(stderr, "command %04x: status %02x\n",
						op, body[3]);
					return -1;
				}
				return 0;
			}
		}
		fprintf(stderr, "command %04x: no answer, attempt %d\n", op, attempt);
		tcflush(fd, TCIFLUSH);
	}
	return -1;
}

/* FNV-1a, 64 bits: enough to spread the chip ID over 48 bits. */
static int address_from_sid(const char *sid, uint8_t addr[6])
{
	uint8_t id[16];
	uint64_t h = 0xcbf29ce484222325ULL;
	int i, f = open(sid, O_RDONLY);

	if (f < 0 || read(f, id, sizeof(id)) != sizeof(id)) {
		perror(sid);
		if (f >= 0)
			close(f);
		return -1;
	}
	close(f);
	for (i = 0; i < 16; i++) {
		h ^= id[i];
		h *= 0x100000001b3ULL;
	}
	for (i = 0; i < 6; i++)
		addr[i] = h >> (8 * (5 - i));
	addr[0] = (addr[0] & 0xfc) | 0x02;	/* local, unicast */
	return 0;
}

int main(int argc, char **argv)
{
	const char *tty = "/dev/ttyS1";
	const char *sid = "/sys/bus/nvmem/devices/sunxi-sid0/nvmem";
	const char *given = NULL;
	uint8_t addr[6], le[6];
	struct termios t;
	int opt, i, ldisc = N_HCI;
	static const uint8_t two = 2, one = 1;

	while ((opt = getopt(argc, argv, "a:s:")) != -1) {
		switch (opt) {
		case 'a':
			given = optarg;
			break;
		case 's':
			sid = optarg;
			break;
		default:
			fprintf(stderr, "usage: %s [-a bdaddr] [-s sid] [tty]\n", argv[0]);
			return 2;
		}
	}
	if (optind < argc)
		tty = argv[optind];

	if (given) {
		unsigned int b[6];

		if (sscanf(given, "%2x:%2x:%2x:%2x:%2x:%2x", &b[0], &b[1], &b[2],
			   &b[3], &b[4], &b[5]) != 6) {
			fprintf(stderr, "bad address %s\n", given);
			return 2;
		}
		for (i = 0; i < 6; i++)
			addr[i] = b[i];
	} else if (address_from_sid(sid, addr)) {
		return 1;
	}

	fd = open(tty, O_RDWR | O_NOCTTY);
	if (fd < 0) {
		perror(tty);
		return 1;
	}
	if (tcgetattr(fd, &t)) {
		perror("tcgetattr");
		return 1;
	}
	cfmakeraw(&t);
	t.c_cflag |= CLOCAL | CREAD | CRTSCTS;
	t.c_cflag &= ~(CSTOPB | PARENB | HUPCL);
	cfsetispeed(&t, B1500000);
	cfsetospeed(&t, B1500000);
	if (tcsetattr(fd, TCSANOW, &t)) {
		perror("tcsetattr");
		return 1;
	}
	tcflush(fd, TCIOFLUSH);

	for (i = 0; i < 6; i++)
		le[i] = addr[5 - i];
	if (command(0x0c03, NULL, 0) ||
	    command(0xfc70, le, sizeof(le)) ||
	    command(0xfc4d, aic8800d80_config, sizeof(aic8800d80_config)) ||
	    command(0xfc50, &two, 1) ||
	    command(0xfc51, &one, 1) ||
	    command(0xfc52, &one, 1))
		return 1;

	if (ioctl(fd, TIOCSETD, &ldisc)) {
		perror("TIOCSETD");
		return 1;
	}
	if (ioctl(fd, HCIUARTSETPROTO, HCI_UART_H4)) {
		perror("HCIUARTSETPROTO");
		return 1;
	}
	printf("%s attached, address %02x:%02x:%02x:%02x:%02x:%02x\n", tty,
	       addr[0], addr[1], addr[2], addr[3], addr[4], addr[5]);
	fflush(stdout);

	/* The HCI lives as long as the line stays open. */
	for (;;)
		pause();
}

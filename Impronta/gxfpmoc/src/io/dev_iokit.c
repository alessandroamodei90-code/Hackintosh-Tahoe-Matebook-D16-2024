/*
 * macOS transport for gxfpmoc: replaces src/io/dev.c (Linux /dev/gxfp).
 *
 * Linux model (kernel/gxfp.c): on every GpioInt the kernel copies the whole
 * 0xE00-byte RX window, pulses read-done and queues the copy; userspace
 * read()s queued records and poll()s for new ones.
 *
 * Here GXFP5130.kext has no interrupt: the doorbell GPIO is level-high and the
 * EC keeps it high (and the window unchanged) until read-done is pulsed, so the
 * same record is taken on demand: wait for the GPIO, copy the window, pulse
 * read-done. One taken record is kept in dev->rx_chunk until read.
 */
#include "gxfp/io/dev.h"

#include "gxfp/io/uapi.h"
#include "gxfp/proto/mp_proto.h"

#include <IOKit/IOKitLib.h>

#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

enum { kSelGetInfo = 0, kSelReadWindow, kSelWriteFrame, kSelSetReadDone,
       kSelPulseReadDone, kSelWaitIrq };

#define GXFP_RX_WINDOW_OFF	0x200u
#define GXFP_BLOCKING_WAIT_MS	30000u	/* the kext caps one wait at 30 s */
#define GXFP_FLUSH_MAX		64

static io_connect_t conn(const struct gxfp_dev *dev)
{
	return (io_connect_t)dev->fd;
}

static int kr_to_errno(kern_return_t kr)
{
	switch (kr) {
	case KERN_SUCCESS:		return 0;
	case kIOReturnTimeout:		return -EAGAIN;
	case kIOReturnNotPermitted:	return -EPERM;
	case kIOReturnNotPrivileged:	return -EPERM;
	case kIOReturnNotReady:		return -EHOSTDOWN;
	case kIOReturnBadArgument:	return -EINVAL;
	case kIOReturnNoDevice:		return -ENODEV;
	default:			return -EIO;
	}
}

static uint64_t now_ns(void)
{
	struct timespec ts;

	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

/* Wait up to timeout_ms for the doorbell, then take the window into rx_chunk. */
static int gxfp_take_record(struct gxfp_dev *dev, unsigned int timeout_ms)
{
	struct gxfp_rx_record *rec = (struct gxfp_rx_record *)dev->rx_chunk;
	uint64_t in[2] = { 1, timeout_ms }, out[2] = { 0, 0 };
	uint32_t n = 2;
	size_t sz = GXFP_RX_MAX;
	kern_return_t kr;

	if (dev->rx_pending)
		return 0;

	kr = IOConnectCallScalarMethod(conn(dev), kSelWaitIrq, in, 2, out, &n);
	if (kr != KERN_SUCCESS)
		return kr_to_errno(kr);

	rec->len = GXFP_RX_MAX;
	rec->reserved = 0;
	rec->timestamp_ns = now_ns();

	in[0] = GXFP_RX_WINDOW_OFF;
	in[1] = GXFP_RX_MAX;
	kr = IOConnectCallMethod(conn(dev), kSelReadWindow, in, 2, NULL, 0,
				 NULL, NULL, rec->data, &sz);
	/* Acknowledge even after a failed copy, or the EC keeps the doorbell high. */
	(void)IOConnectCallScalarMethod(conn(dev), kSelPulseReadDone, NULL, 0,
					NULL, NULL);
	if (kr != KERN_SUCCESS)
		return kr_to_errno(kr);
	if (sz != GXFP_RX_MAX)
		return -EIO;

	dev->rx_pending = 1;
	return 0;
}

static int gxfp_read_chunk(struct gxfp_dev *dev,
			   const struct gxfp_rx_record **out)
{
	const struct gxfp_rx_record *rec;
	int rc;

	if (!dev->rx_pending) {
		if (dev->nonblock)
			return -EAGAIN;
		do {
			rc = gxfp_take_record(dev, GXFP_BLOCKING_WAIT_MS);
		} while (rc == -EAGAIN);
		if (rc)
			return rc;
	}

	dev->rx_pending = 0;
	rec = (const struct gxfp_rx_record *)dev->rx_chunk;
	if (rec->reserved != 0 || rec->len == 0 || rec->len > GXFP_RX_MAX)
		return -EBADMSG;

	*out = rec;
	return 0;
}

/* ---- the rest matches src/io/dev.c ---------------------------------------- */

static ssize_t gxfp_rx_assemble(struct gxfp_dev *dev, void *buf, size_t buf_cap,
				struct gxfp_tap_hdr *out_hdr,
				const uint8_t **out_payload,
				size_t *out_payload_len)
{
	struct gxfp_tap_hdr hdr;
	const struct gxfp_rx_record *rec;
	uint8_t *frame;
	uint16_t mp_len = 0;
	size_t total;
	size_t copied;
	int rc;

	if (buf_cap < sizeof(hdr) + GXFP_MP_CHUNK_MAX)
		return -EMSGSIZE;

	frame = (uint8_t *)buf + sizeof(hdr);

	rc = gxfp_read_chunk(dev, &rec);
	if (rc)
		return rc;

	if (!gxfp_mp_check_head(rec->data, rec->len, &mp_len))
		return -EAGAIN;

	total = 4u + (size_t)mp_len;
	if (total > buf_cap - sizeof(hdr))
		return -EMSGSIZE;

	copied = gxfp_mp_rx_chunk(total);
	if (copied > rec->len)
		copied = rec->len;
	memcpy(frame, rec->data, copied);

	while (copied < total) {
		size_t chunk = gxfp_mp_rx_chunk(total - copied);

		rc = gxfp_dev_poll_readable(dev, (int)dev->irq_timeout_ms);
		if (rc)
			return rc;

		rc = gxfp_read_chunk(dev, &rec);
		if (rc)
			return rc;

		if (chunk > rec->len)
			chunk = rec->len;
		memcpy(frame + copied, rec->data, chunk);
		copied += chunk;
	}

	memset(&hdr, 0, sizeof(hdr));
	hdr.len = mp_len;
	hdr.type = frame[0] >> 4;
	hdr.ts_ns = now_ns();
	memcpy(hdr.head16, frame + 4,
	       mp_len < sizeof(hdr.head16) ? mp_len : sizeof(hdr.head16));

	*out_hdr = hdr;
	if (out_payload)
		*out_payload = frame + 4;
	if (out_payload_len)
		*out_payload_len = mp_len;

	return (ssize_t)(sizeof(hdr) + mp_len);
}

static int gxfp_ec_headcount_seed(uint16_t *out)
{
	struct timespec ts;
	struct tm tm;

	if (!out)
		return -EINVAL;

	if (clock_gettime(CLOCK_REALTIME, &ts) != 0)
		return -errno;
	if (localtime_r(&ts.tv_sec, &tm) == NULL)
		return errno ? -errno : -EINVAL;

	*out = (uint16_t)(((uint32_t)tm.tm_sec * 1000u +
			   (uint32_t)(ts.tv_nsec / 1000000L)) & 0xffffu);
	return 0;
}

int gxfp_dev_open(struct gxfp_dev *dev, const char *path, int flags)
{
	io_service_t svc;
	io_connect_t c = IO_OBJECT_NULL;
	kern_return_t kr;
	int rc;

	(void)path;	/* "/dev/gxfp" in the demos; the kext is found by class */
	if (!dev)
		return -EINVAL;

	memset(dev, 0, sizeof(*dev));
	dev->fd = -1;
	dev->irq_timeout_ms = 500;
	dev->nonblock = (flags & O_NONBLOCK) != 0;

	svc = IOServiceGetMatchingService(kIOMainPortDefault,
					  IOServiceMatching("GXFP5130"));
	if (!svc)
		return -ENODEV;
	kr = IOServiceOpen(svc, mach_task_self(), 0, &c);
	IOObjectRelease(svc);
	if (kr != KERN_SUCCESS)
		return kr == kIOReturnNotPrivileged ? -EPERM : kr_to_errno(kr);
	dev->fd = (int)c;

	dev->rx_chunk = malloc(GXFP_RX_RECORD_SIZE);
	if (!dev->rx_chunk) {
		gxfp_dev_close(dev);
		return -ENOMEM;
	}

	rc = gxfp_ec_headcount_seed(&dev->seq16);
	if (rc != 0) {
		gxfp_dev_close(dev);
		return rc;
	}

	return 0;
}

void gxfp_dev_close(struct gxfp_dev *dev)
{
	if (!dev)
		return;

	if (dev->fd != -1) {
		IOServiceClose(conn(dev));
		dev->fd = -1;
	}
	free(dev->rx_chunk);
	dev->rx_chunk = NULL;
	dev->rx_pending = 0;
}

int gxfp_dev_poll_readable(struct gxfp_dev *dev, int timeout_ms)
{
	if (!dev || dev->fd == -1 || !dev->rx_chunk)
		return -EINVAL;

	return gxfp_take_record(dev, timeout_ms > 0 ? (unsigned int)timeout_ms : 1u);
}

ssize_t gxfp_dev_read_record(struct gxfp_dev *dev,
			     void *buf,
			     size_t buf_cap,
			     struct gxfp_tap_hdr *out_hdr,
			     const uint8_t **out_payload,
			     size_t *out_payload_len)
{
	int pr;

	if (!dev || dev->fd == -1 || !dev->rx_chunk || !buf || !out_hdr)
		return -EINVAL;

	pr = gxfp_dev_poll_readable(dev, 0);
	if (pr)
		return pr;

	return gxfp_rx_assemble(dev, buf, buf_cap, out_hdr, out_payload,
				out_payload_len);
}

int gxfp_dev_send_packet(struct gxfp_dev *dev,
			 uint8_t mp_type,
			 const void *payload,
			 uint16_t payload_len)
{
	uint8_t mp[4u + GXFP_MP_MAX_PAYLOAD];
	uint8_t tx[GXFP_MP_TX_BUFFER_SIZE];
	int mp_len;
	int tx_len;
	kern_return_t kr;

	if (!dev || dev->fd == -1)
		return -EINVAL;
	if (payload_len && !payload)
		return -EINVAL;
	if (payload_len > GXFP_MP_MAX_PAYLOAD)
		return -EMSGSIZE;

	mp_len = gxfp_mp_build(mp_type, (const uint8_t *)payload, payload_len,
			       mp, sizeof(mp));
	if (mp_len < 0)
		return mp_len;

	tx_len = gxfp_mp_wrap(mp, (size_t)mp_len, &dev->seq16, tx, sizeof(tx));
	if (tx_len < 0)
		return tx_len;
	if (tx_len & 7)
		return -EINVAL;	/* gxfp_mp_wrap always pads to 8 */

	kr = IOConnectCallStructMethod(conn(dev), kSelWriteFrame, tx,
				       (size_t)tx_len, NULL, NULL);
	return kr_to_errno(kr);
}

/* Linux drops the records the IRQ thread already queued. Here those are the
 * kept record plus whatever the EC is signalling right now. */
int gxfp_dev_flush_rxq(struct gxfp_dev *dev)
{
	int i;

	if (!dev || dev->fd == -1 || !dev->rx_chunk)
		return -EINVAL;

	dev->rx_pending = 0;
	for (i = 0; i < GXFP_FLUSH_MAX; i++) {
		int rc = gxfp_take_record(dev, 0);

		if (rc == -EAGAIN)
			break;
		if (rc)
			return rc;
		dev->rx_pending = 0;
	}
	return 0;
}

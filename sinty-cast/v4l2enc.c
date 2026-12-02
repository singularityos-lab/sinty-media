#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include <linux/videodev2.h>
#include "v4l2enc.h"

#define NOUT 2
#define NCAP 4
#define WAIT_MS 2000

struct mapping {
	void *mem;
	size_t len;
};

struct v4l2_enc {
	int fd;
	int mplane;
	uint32_t out_type, cap_type;
	uint32_t raw, coded;
	uint32_t width, height;
	uint32_t bpl, rows, raw_size;
	struct mapping out[NOUT];
	struct mapping cap[NCAP];
	int queued[NOUT];
	int streaming;
	size_t cap_size;
	char name[64];
};

static void fail(char *why, size_t len, const char *fmt, ...)
{
	va_list ap;
	if (!why || len == 0)
		return;
	va_start(ap, fmt);
	vsnprintf(why, len, fmt, ap);
	va_end(ap);
}

static int xioctl(int fd, unsigned long req, void *arg)
{
	int r;
	do
		r = ioctl(fd, req, arg);
	while (r < 0 && errno == EINTR);
	return r;
}

static int has_format(int fd, uint32_t type, uint32_t want)
{
	struct v4l2_fmtdesc d = { .type = type };
	for (d.index = 0; xioctl(fd, VIDIOC_ENUM_FMT, &d) == 0; d.index++)
		if (d.pixelformat == want)
			return 1;
	return 0;
}

static void control(int fd, uint32_t id, int32_t value)
{
	struct v4l2_control c = { .id = id, .value = value };
	xioctl(fd, VIDIOC_S_CTRL, &c);
}

static int set_format(struct v4l2_enc *e, uint32_t type, uint32_t fourcc, uint32_t size, struct v4l2_format *f)
{
	memset(f, 0, sizeof(*f));
	f->type = type;
	if (e->mplane) {
		f->fmt.pix_mp.width = e->width;
		f->fmt.pix_mp.height = e->height;
		f->fmt.pix_mp.pixelformat = fourcc;
		f->fmt.pix_mp.field = V4L2_FIELD_NONE;
		f->fmt.pix_mp.num_planes = 1;
		f->fmt.pix_mp.plane_fmt[0].sizeimage = size;
	} else {
		f->fmt.pix.width = e->width;
		f->fmt.pix.height = e->height;
		f->fmt.pix.pixelformat = fourcc;
		f->fmt.pix.field = V4L2_FIELD_NONE;
		f->fmt.pix.sizeimage = size;
	}
	if (xioctl(e->fd, VIDIOC_S_FMT, f) < 0)
		return 0;
	return (e->mplane ? f->fmt.pix_mp.pixelformat : f->fmt.pix.pixelformat) == fourcc &&
	       (!e->mplane || f->fmt.pix_mp.num_planes == 1);
}

static int map_buffers(struct v4l2_enc *e, uint32_t type, struct mapping *maps, unsigned count)
{
	struct v4l2_requestbuffers req = { .count = count, .type = type, .memory = V4L2_MEMORY_MMAP };
	if (xioctl(e->fd, VIDIOC_REQBUFS, &req) < 0 || req.count < count)
		return 0;
	for (unsigned i = 0; i < count; i++) {
		struct v4l2_plane plane = { 0 };
		struct v4l2_buffer b = { .index = i, .type = type, .memory = V4L2_MEMORY_MMAP };
		uint32_t offset, length;
		if (e->mplane) {
			b.m.planes = &plane;
			b.length = 1;
		}
		if (xioctl(e->fd, VIDIOC_QUERYBUF, &b) < 0)
			return 0;
		offset = e->mplane ? plane.m.mem_offset : b.m.offset;
		length = e->mplane ? plane.length : b.length;
		maps[i].mem = mmap(NULL, length, PROT_READ | PROT_WRITE, MAP_SHARED, e->fd, offset);
		if (maps[i].mem == MAP_FAILED) {
			maps[i].mem = NULL;
			return 0;
		}
		maps[i].len = length;
	}
	return 1;
}

static int queue(struct v4l2_enc *e, uint32_t type, unsigned index, uint32_t used)
{
	struct v4l2_plane plane = { .bytesused = used };
	struct v4l2_buffer b = { .index = index, .type = type, .memory = V4L2_MEMORY_MMAP, .bytesused = used };
	if (e->mplane) {
		b.m.planes = &plane;
		b.length = 1;
	}
	return xioctl(e->fd, VIDIOC_QBUF, &b) == 0;
}

static int dequeue(struct v4l2_enc *e, uint32_t type, short events, unsigned *index, uint32_t *used, uint32_t *flags)
{
	struct v4l2_plane plane = { 0 };
	struct v4l2_buffer b = { .type = type, .memory = V4L2_MEMORY_MMAP };
	struct pollfd p = { .fd = e->fd, .events = events };
	if (e->mplane) {
		b.m.planes = &plane;
		b.length = 1;
	}
	for (;;) {
		if (xioctl(e->fd, VIDIOC_DQBUF, &b) == 0)
			break;
		if (errno != EAGAIN)
			return 0;
		if (poll(&p, 1, WAIT_MS) <= 0 || (p.revents & POLLERR))
			return 0;
	}
	*index = b.index;
	if (used)
		*used = e->mplane ? plane.bytesused - plane.data_offset : b.bytesused;
	if (flags)
		*flags = b.flags;
	return 1;
}

static int configure(struct v4l2_enc *e, uint32_t fps, uint32_t gop)
{
	struct v4l2_format f;
	struct v4l2_streamparm parm = { .type = e->out_type };
	uint64_t bits = (uint64_t)e->width * e->height * fps / 10;
	uint32_t raws[] = { V4L2_PIX_FMT_NV12, V4L2_PIX_FMT_YUV420 };

	if (!set_format(e, e->cap_type, e->coded, e->width * e->height * 3 / 2 + 65536, &f))
		return 0;
	e->cap_size = e->mplane ? f.fmt.pix_mp.plane_fmt[0].sizeimage : f.fmt.pix.sizeimage;
	e->raw = 0;
	for (size_t i = 0; i < sizeof(raws) / sizeof(raws[0]) && !e->raw; i++) {
		if (has_format(e->fd, e->out_type, raws[i]) && set_format(e, e->out_type, raws[i], 0, &f))
			e->raw = raws[i];
	}
	if (!e->raw)
		return 0;
	if (e->mplane) {
		e->bpl = f.fmt.pix_mp.plane_fmt[0].bytesperline;
		e->raw_size = f.fmt.pix_mp.plane_fmt[0].sizeimage;
		e->rows = f.fmt.pix_mp.height;
	} else {
		e->bpl = f.fmt.pix.bytesperline;
		e->raw_size = f.fmt.pix.sizeimage;
		e->rows = f.fmt.pix.height;
	}
	if (e->bpl < e->width || e->rows < e->height || e->raw_size < e->bpl * e->rows * 3 / 2)
		return 0;
	{
		struct v4l2_selection sel = { .type = V4L2_BUF_TYPE_VIDEO_OUTPUT,
					      .target = V4L2_SEL_TGT_CROP,
					      .r = { .width = e->width, .height = e->height } };
		xioctl(e->fd, VIDIOC_S_SELECTION, &sel);
	}
	parm.parm.output.timeperframe.numerator = 1;
	parm.parm.output.timeperframe.denominator = fps;
	xioctl(e->fd, VIDIOC_S_PARM, &parm);

	if (bits < 1000000)
		bits = 1000000;
	if (bits > 20000000)
		bits = 20000000;
	control(e->fd, V4L2_CID_MPEG_VIDEO_GOP_SIZE, (int32_t)gop);
	if (e->coded == V4L2_PIX_FMT_H264) {
		control(e->fd, V4L2_CID_MPEG_VIDEO_BITRATE_MODE, V4L2_MPEG_VIDEO_BITRATE_MODE_CBR);
		control(e->fd, V4L2_CID_MPEG_VIDEO_BITRATE, (int32_t)bits);
		control(e->fd, V4L2_CID_MPEG_VIDEO_B_FRAMES, 0);
		control(e->fd, V4L2_CID_MPEG_VIDEO_H264_I_PERIOD, (int32_t)gop);
		control(e->fd, V4L2_CID_MPEG_VIDEO_H264_PROFILE, V4L2_MPEG_VIDEO_H264_PROFILE_CONSTRAINED_BASELINE);
		control(e->fd, V4L2_CID_MPEG_VIDEO_HEADER_MODE, V4L2_MPEG_VIDEO_HEADER_MODE_JOINED_WITH_1ST_FRAME);
		control(e->fd, V4L2_CID_MPEG_VIDEO_REPEAT_SEQ_HEADER, 1);
		control(e->fd, V4L2_CID_MPEG_VIDEO_PREPEND_SPSPPS_TO_IDR, 1);
	}

	if (!map_buffers(e, e->out_type, e->out, NOUT) || !map_buffers(e, e->cap_type, e->cap, NCAP))
		return 0;
	for (unsigned i = 0; i < NCAP; i++)
		if (!queue(e, e->cap_type, i, 0))
			return 0;
	if (xioctl(e->fd, VIDIOC_STREAMON, &e->out_type) < 0 || xioctl(e->fd, VIDIOC_STREAMON, &e->cap_type) < 0)
		return 0;
	e->streaming = 1;
	return 1;
}

static void release(struct v4l2_enc *e)
{
	if (e->streaming) {
		xioctl(e->fd, VIDIOC_STREAMOFF, &e->out_type);
		xioctl(e->fd, VIDIOC_STREAMOFF, &e->cap_type);
		e->streaming = 0;
	}
	for (unsigned i = 0; i < NOUT; i++) {
		if (e->out[i].mem)
			munmap(e->out[i].mem, e->out[i].len);
		e->out[i].mem = NULL;
		e->queued[i] = 0;
	}
	for (unsigned i = 0; i < NCAP; i++) {
		if (e->cap[i].mem)
			munmap(e->cap[i].mem, e->cap[i].len);
		e->cap[i].mem = NULL;
	}
	close(e->fd);
	e->fd = -1;
}

struct v4l2_enc *v4l2_enc_open(uint32_t width, uint32_t height, uint32_t fps, uint32_t gop, uint32_t coded,
			       char *why, size_t why_len)
{
	struct v4l2_enc *e = calloc(1, sizeof(*e));
	char path[32];

	if (!e) {
		fail(why, why_len, "out of memory");
		return NULL;
	}
	fail(why, why_len, "no V4L2 memory-to-memory encoder");
	for (int n = 0; n < 64; n++) {
		struct v4l2_capability cap = { 0 };
		uint32_t caps;
		snprintf(path, sizeof(path), "/dev/video%d", n);
		e->fd = open(path, O_RDWR | O_NONBLOCK | O_CLOEXEC);
		if (e->fd < 0)
			continue;
		if (xioctl(e->fd, VIDIOC_QUERYCAP, &cap) < 0) {
			close(e->fd);
			continue;
		}
		caps = (cap.capabilities & V4L2_CAP_DEVICE_CAPS) ? cap.device_caps : cap.capabilities;
		if (!(caps & V4L2_CAP_STREAMING) || !(caps & (V4L2_CAP_VIDEO_M2M_MPLANE | V4L2_CAP_VIDEO_M2M))) {
			close(e->fd);
			continue;
		}
		e->mplane = (caps & V4L2_CAP_VIDEO_M2M_MPLANE) != 0;
		e->out_type = e->mplane ? V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE : V4L2_BUF_TYPE_VIDEO_OUTPUT;
		e->cap_type = e->mplane ? V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE : V4L2_BUF_TYPE_VIDEO_CAPTURE;
		e->coded = coded;
		e->width = width;
		e->height = height;
		if (!has_format(e->fd, e->cap_type, coded)) {
			close(e->fd);
			continue;
		}
		if (configure(e, fps ? fps : 30, gop ? gop : 120)) {
			snprintf(e->name, sizeof(e->name), "%s (%s)", (const char *)cap.card, path);
			return e;
		}
		fail(why, why_len, "%s refused the encoder configuration", (const char *)cap.card);
		release(e);
	}
	free(e);
	return NULL;
}

size_t v4l2_enc_max_output(const struct v4l2_enc *e)
{
	return e->cap_size * 2;
}

const char *v4l2_enc_name(const struct v4l2_enc *e)
{
	return e->name;
}

static void fill(struct v4l2_enc *e, uint8_t *dst, const uint8_t *y, uint32_t ys, const uint8_t *u, const uint8_t *v,
		 uint32_t cs)
{
	uint32_t cw = (e->width + 1) / 2, ch = (e->height + 1) / 2;
	uint8_t *chroma = dst + (size_t)e->bpl * e->rows;
	for (uint32_t r = 0; r < e->height; r++)
		memcpy(dst + (size_t)r * e->bpl, y + (size_t)r * ys, e->width);
	if (e->raw == V4L2_PIX_FMT_NV12) {
		for (uint32_t r = 0; r < ch; r++) {
			uint8_t *row = chroma + (size_t)r * e->bpl;
			for (uint32_t x = 0; x < cw; x++) {
				row[2 * x] = u[(size_t)r * cs + x];
				row[2 * x + 1] = v[(size_t)r * cs + x];
			}
		}
	} else {
		uint32_t half = e->bpl / 2;
		uint8_t *vp = chroma + (size_t)half * (e->rows / 2);
		for (uint32_t r = 0; r < ch; r++) {
			memcpy(chroma + (size_t)r * half, u + (size_t)r * cs, cw);
			memcpy(vp + (size_t)r * half, v + (size_t)r * cs, cw);
		}
	}
}

static int has_picture(const uint8_t *data, size_t len)
{
	for (size_t i = 0; i + 3 < len; i++) {
		if (data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1) {
			uint8_t kind = data[i + 3] & 0x1f;
			if (kind == 1 || kind == 5)
				return kind;
		}
	}
	return 0;
}

long v4l2_enc_frame(struct v4l2_enc *e, const uint8_t *y, uint32_t y_stride, const uint8_t *u, const uint8_t *v,
		    uint32_t c_stride, int force_idr, uint8_t *out, size_t cap, int *idr)
{
	unsigned slot = NOUT, index;
	uint32_t used, flags, key = 0;
	size_t len = 0;

	for (unsigned i = 0; i < NOUT; i++)
		if (!e->queued[i])
			slot = i;
	if (slot == NOUT) {
		if (!dequeue(e, e->out_type, POLLOUT, &index, NULL, NULL))
			return -1;
		e->queued[index] = 0;
		slot = index;
	}
	fill(e, e->out[slot].mem, y, y_stride, u, v, c_stride);
	if (force_idr)
		control(e->fd, V4L2_CID_MPEG_VIDEO_FORCE_KEY_FRAME, 1);
	if (!queue(e, e->out_type, slot, e->raw_size))
		return -1;
	e->queued[slot] = 1;
	for (;;) {
		if (!dequeue(e, e->cap_type, POLLIN, &index, &used, &flags))
			return -1;
		if (len + used > cap) {
			queue(e, e->cap_type, index, 0);
			return -1;
		}
		memcpy(out + len, e->cap[index].mem, used);
		len += used;
		key |= flags & V4L2_BUF_FLAG_KEYFRAME;
		if (!queue(e, e->cap_type, index, 0))
			return -1;
		if (e->coded != V4L2_PIX_FMT_H264 || has_picture(out, len))
			break;
	}
	if (dequeue(e, e->out_type, POLLOUT, &index, NULL, NULL))
		e->queued[index] = 0;
	*idr = key || (e->coded == V4L2_PIX_FMT_H264 && has_picture(out, len) == 5);
	return (long)len;
}

void v4l2_enc_close(struct v4l2_enc *e)
{
	if (!e)
		return;
	if (e->fd >= 0)
		release(e);
	free(e);
}

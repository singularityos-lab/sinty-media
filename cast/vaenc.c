#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <va/va.h>
#include <va/va_drm.h>
#include "vaenc.h"

#define REFS 2
#define MAX_FRAME_NUM 256

struct va_enc {
	int fd;
	VADisplay dpy;
	VAProfile profile;
	VAEntrypoint entrypoint;
	VAConfigID config;
	VAContextID context;
	VASurfaceID input;
	VASurfaceID recon[REFS];
	VABufferID coded;
	uint32_t rc;
	uint32_t width, height, mbw, mbh, fps, gop, bitrate;
	uint32_t frame_num, since_idr, idr_id, cur;
	int have_ref;
	int packed;
	size_t coded_size;
	uint8_t headers[256];
	size_t headers_len;
	size_t sps_len;
	char name[96];
};

static int param(struct va_enc *e, VABufferType type, unsigned size, void *data, VABufferID *ids, int *n);
static void write_headers(struct va_enc *e);

struct bits {
	uint8_t buf[128];
	size_t bits;
};

static void put(struct bits *b, uint32_t value, int n)
{
	for (int i = n - 1; i >= 0; i--) {
		size_t byte = b->bits / 8;
		if (byte >= sizeof(b->buf))
			return;
		if (b->bits % 8 == 0)
			b->buf[byte] = 0;
		if ((value >> i) & 1)
			b->buf[byte] |= (uint8_t)(0x80 >> (b->bits % 8));
		b->bits++;
	}
}

static void ue(struct bits *b, uint32_t value)
{
	uint32_t v = value + 1;
	int len = 0;
	while ((v >> len) > 1)
		len++;
	put(b, 0, len);
	put(b, v, len + 1);
}

static void se(struct bits *b, int32_t value)
{
	ue(b, value > 0 ? (uint32_t)(2 * value - 1) : (uint32_t)(-2 * value));
}

static void trailing(struct bits *b)
{
	put(b, 1, 1);
	while (b->bits % 8)
		put(b, 0, 1);
}

static size_t nal(uint8_t *out, size_t cap, uint8_t header, const struct bits *b)
{
	size_t n = 0, zeros = 0, len = b->bits / 8;
	static const uint8_t start[] = { 0, 0, 0, 1 };
	if (cap < sizeof(start) + 1 + len * 3 / 2 + 1)
		return 0;
	memcpy(out, start, sizeof(start));
	n = sizeof(start);
	out[n++] = header;
	for (size_t i = 0; i < len; i++) {
		if (zeros == 2 && b->buf[i] <= 3) {
			out[n++] = 3;
			zeros = 0;
		}
		out[n++] = b->buf[i];
		zeros = b->buf[i] == 0 ? zeros + 1 : 0;
	}
	return n;
}

static void fail(char *why, size_t len, const char *fmt, ...)
{
	va_list ap;
	if (!why || len == 0)
		return;
	va_start(ap, fmt);
	vsnprintf(why, len, fmt, ap);
	va_end(ap);
}

static int has_entrypoint(VADisplay dpy, VAProfile profile, VAEntrypoint want)
{
	int n = vaMaxNumEntrypoints(dpy);
	VAEntrypoint *eps = calloc((size_t)n, sizeof(*eps));
	int found = 0;
	if (!eps)
		return 0;
	if (vaQueryConfigEntrypoints(dpy, profile, eps, &n) == VA_STATUS_SUCCESS) {
		for (int i = 0; i < n; i++)
			if (eps[i] == want)
				found = 1;
	}
	free(eps);
	return found;
}

static int pick(struct va_enc *e)
{
	static const VAProfile profiles[] = { VAProfileH264ConstrainedBaseline, VAProfileH264Main };
	static const VAEntrypoint entrypoints[] = { VAEntrypointEncSlice, VAEntrypointEncSliceLP };
	for (size_t p = 0; p < sizeof(profiles) / sizeof(profiles[0]); p++) {
		for (size_t i = 0; i < sizeof(entrypoints) / sizeof(entrypoints[0]); i++) {
			if (has_entrypoint(e->dpy, profiles[p], entrypoints[i])) {
				e->profile = profiles[p];
				e->entrypoint = entrypoints[i];
				return 1;
			}
		}
	}
	return 0;
}

static int open_display(struct va_enc *e)
{
	char path[32];
	for (int n = 128; n < 136; n++) {
		snprintf(path, sizeof(path), "/dev/dri/renderD%d", n);
		int fd = open(path, O_RDWR | O_CLOEXEC);
		if (fd < 0)
			continue;
		VADisplay dpy = vaGetDisplayDRM(fd);
		int major, minor;
		if (dpy) {
			vaSetErrorCallback(dpy, NULL, NULL);
			vaSetInfoCallback(dpy, NULL, NULL);
		}
		if (dpy && vaInitialize(dpy, &major, &minor) == VA_STATUS_SUCCESS) {
			e->fd = fd;
			e->dpy = dpy;
			if (pick(e)) {
				const char *vendor = vaQueryVendorString(dpy);
				snprintf(e->name, sizeof(e->name), "%s", vendor ? vendor : path);
				return 1;
			}
			vaTerminate(dpy);
		}
		close(fd);
		e->dpy = NULL;
		e->fd = -1;
	}
	return 0;
}

static uint32_t rate_control(struct va_enc *e)
{
	VAConfigAttrib attr = { .type = VAConfigAttribRateControl };
	if (vaGetConfigAttributes(e->dpy, e->profile, e->entrypoint, &attr, 1) != VA_STATUS_SUCCESS ||
	    attr.value == VA_ATTRIB_NOT_SUPPORTED)
		return 0;
	if (attr.value & VA_RC_CBR)
		return VA_RC_CBR;
	if (attr.value & VA_RC_VBR)
		return VA_RC_VBR;
	if (attr.value & VA_RC_CQP)
		return VA_RC_CQP;
	return 0;
}

struct va_enc *va_enc_open(uint32_t width, uint32_t height, uint32_t fps, uint32_t gop, char *why, size_t why_len)
{
	struct va_enc *e = calloc(1, sizeof(*e));
	VAConfigAttrib attrs[3];
	VAConfigAttrib want = { .type = VAConfigAttribEncPackedHeaders };
	int nattrs = 0;
	VASurfaceID surfaces[1 + REFS];
	uint32_t aw, ah;
	uint64_t bits;

	if (!e) {
		fail(why, why_len, "out of memory");
		return NULL;
	}
	e->fd = -1;
	e->config = VA_INVALID_ID;
	e->context = VA_INVALID_ID;
	e->coded = VA_INVALID_ID;
	e->input = VA_INVALID_SURFACE;
	if (!open_display(e)) {
		fail(why, why_len, "no VA-API device encodes H.264");
		free(e);
		return NULL;
	}
	e->width = width;
	e->height = height;
	e->mbw = (width + 15) / 16;
	e->mbh = (height + 15) / 16;
	e->fps = fps ? fps : 30;
	e->gop = gop ? gop : 120;
	bits = (uint64_t)width * height * e->fps / 10;
	if (bits < 1000000)
		bits = 1000000;
	if (bits > 20000000)
		bits = 20000000;
	e->bitrate = (uint32_t)bits;
	e->rc = rate_control(e);
	aw = e->mbw * 16;
	ah = e->mbh * 16;
	write_headers(e);

	attrs[nattrs++] = (VAConfigAttrib){ .type = VAConfigAttribRTFormat, .value = VA_RT_FORMAT_YUV420 };
	if (e->rc)
		attrs[nattrs++] = (VAConfigAttrib){ .type = VAConfigAttribRateControl, .value = e->rc };
	if (vaGetConfigAttributes(e->dpy, e->profile, e->entrypoint, &want, 1) == VA_STATUS_SUCCESS &&
	    want.value != VA_ATTRIB_NOT_SUPPORTED &&
	    (want.value & (VA_ENC_PACKED_HEADER_SEQUENCE | VA_ENC_PACKED_HEADER_PICTURE)) ==
		    (VA_ENC_PACKED_HEADER_SEQUENCE | VA_ENC_PACKED_HEADER_PICTURE)) {
		e->packed = 1;
		attrs[nattrs++] = (VAConfigAttrib){ .type = VAConfigAttribEncPackedHeaders,
						    .value = VA_ENC_PACKED_HEADER_SEQUENCE | VA_ENC_PACKED_HEADER_PICTURE };
	}
	if (vaCreateConfig(e->dpy, e->profile, e->entrypoint, attrs, nattrs, &e->config) != VA_STATUS_SUCCESS) {
		fail(why, why_len, "%s refused the H.264 encoder configuration", e->name);
		goto err;
	}
	if (vaCreateSurfaces(e->dpy, VA_RT_FORMAT_YUV420, aw, ah, surfaces, 1 + REFS, NULL, 0) != VA_STATUS_SUCCESS) {
		fail(why, why_len, "%s cannot allocate %ux%u surfaces", e->name, aw, ah);
		goto err;
	}
	e->input = surfaces[0];
	for (int i = 0; i < REFS; i++)
		e->recon[i] = surfaces[1 + i];
	if (vaCreateContext(e->dpy, e->config, (int)aw, (int)ah, VA_PROGRESSIVE, surfaces, 1 + REFS, &e->context) !=
	    VA_STATUS_SUCCESS) {
		fail(why, why_len, "%s cannot create an encoder context", e->name);
		goto err;
	}
	e->coded_size = (size_t)aw * ah * 3 / 2 + 65536;
	if (vaCreateBuffer(e->dpy, e->context, VAEncCodedBufferType, (unsigned)e->coded_size, 1, NULL, &e->coded) !=
	    VA_STATUS_SUCCESS) {
		fail(why, why_len, "%s cannot allocate the coded buffer", e->name);
		goto err;
	}
	{
		size_t used = strlen(e->name);
		snprintf(e->name + used, sizeof(e->name) - used, ", %s%s",
			 e->profile == VAProfileH264ConstrainedBaseline ? "constrained baseline" : "main",
			 e->entrypoint == VAEntrypointEncSliceLP ? " low power" : "");
	}
	return e;
err:
	va_enc_close(e);
	return NULL;
}

size_t va_enc_max_output(const struct va_enc *e)
{
	return e->coded_size;
}

const char *va_enc_name(const struct va_enc *e)
{
	return e->name;
}

static int upload(struct va_enc *e, const uint8_t *y, uint32_t ys, const uint8_t *u, const uint8_t *v, uint32_t cs)
{
	VAImage img;
	uint8_t *map;
	uint32_t cw = (e->width + 1) / 2, ch = (e->height + 1) / 2;
	int derived = vaDeriveImage(e->dpy, e->input, &img) == VA_STATUS_SUCCESS;

	if (!derived) {
		VAImageFormat fmt = { .fourcc = VA_FOURCC_NV12, .byte_order = VA_LSB_FIRST, .bits_per_pixel = 12 };
		if (vaCreateImage(e->dpy, &fmt, (int)(e->mbw * 16), (int)(e->mbh * 16), &img) != VA_STATUS_SUCCESS)
			return 0;
	}
	if (img.format.fourcc != VA_FOURCC_NV12 || vaMapBuffer(e->dpy, img.buf, (void **)&map) != VA_STATUS_SUCCESS) {
		vaDestroyImage(e->dpy, img.image_id);
		return 0;
	}
	for (uint32_t r = 0; r < e->height; r++)
		memcpy(map + img.offsets[0] + (size_t)r * img.pitches[0], y + (size_t)r * ys, e->width);
	for (uint32_t r = 0; r < ch; r++) {
		uint8_t *dst = map + img.offsets[1] + (size_t)r * img.pitches[1];
		const uint8_t *su = u + (size_t)r * cs, *sv = v + (size_t)r * cs;
		for (uint32_t x = 0; x < cw; x++) {
			dst[2 * x] = su[x];
			dst[2 * x + 1] = sv[x];
		}
	}
	vaUnmapBuffer(e->dpy, img.buf);
	if (!derived && vaPutImage(e->dpy, e->input, img.image_id, 0, 0, e->width, e->height, 0, 0, e->width,
				   e->height) != VA_STATUS_SUCCESS) {
		vaDestroyImage(e->dpy, img.image_id);
		return 0;
	}
	vaDestroyImage(e->dpy, img.image_id);
	return 1;
}

static int param(struct va_enc *e, VABufferType type, unsigned size, void *data, VABufferID *ids, int *n)
{
	if (vaCreateBuffer(e->dpy, e->context, type, size, 1, data, &ids[*n]) != VA_STATUS_SUCCESS)
		return 0;
	(*n)++;
	return 1;
}

static int misc(struct va_enc *e, VAEncMiscParameterType type, size_t size, const void *data, VABufferID *ids, int *n)
{
	VAEncMiscParameterBuffer *buf;
	size_t total = sizeof(VAEncMiscParameterBuffer) + size;
	if (vaCreateBuffer(e->dpy, e->context, VAEncMiscParameterBufferType, (unsigned)total, 1, NULL, &ids[*n]) !=
	    VA_STATUS_SUCCESS)
		return 0;
	if (vaMapBuffer(e->dpy, ids[*n], (void **)&buf) != VA_STATUS_SUCCESS) {
		vaDestroyBuffer(e->dpy, ids[*n]);
		return 0;
	}
	buf->type = type;
	memcpy(buf->data, data, size);
	vaUnmapBuffer(e->dpy, ids[*n]);
	(*n)++;
	return 1;
}

static void invalid(VAPictureH264 *p)
{
	p->picture_id = VA_INVALID_SURFACE;
	p->frame_idx = 0;
	p->flags = VA_PICTURE_H264_INVALID;
	p->TopFieldOrderCnt = 0;
	p->BottomFieldOrderCnt = 0;
}

static void write_headers(struct va_enc *e)
{
	struct bits sps = { 0 }, pps = { 0 };
	uint32_t mbs = e->mbw * e->mbh;
	int baseline = e->profile == VAProfileH264ConstrainedBaseline;

	put(&sps, baseline ? 66 : 77, 8);
	put(&sps, baseline ? 0xc0 : 0x40, 8);
	put(&sps, mbs > 3600 ? 42 : mbs > 1620 ? 40 : 31, 8);
	ue(&sps, 0);
	ue(&sps, 4);
	ue(&sps, 2);
	ue(&sps, 1);
	put(&sps, 0, 1);
	ue(&sps, e->mbw - 1);
	ue(&sps, e->mbh - 1);
	put(&sps, 1, 1);
	put(&sps, 1, 1);
	if (e->mbw * 16 != e->width || e->mbh * 16 != e->height) {
		put(&sps, 1, 1);
		ue(&sps, 0);
		ue(&sps, (e->mbw * 16 - e->width) / 2);
		ue(&sps, 0);
		ue(&sps, (e->mbh * 16 - e->height) / 2);
	} else {
		put(&sps, 0, 1);
	}
	put(&sps, 1, 1);
	put(&sps, 0, 1);
	put(&sps, 0, 1);
	put(&sps, 0, 1);
	put(&sps, 0, 1);
	put(&sps, 1, 1);
	put(&sps, 1, 32);
	put(&sps, e->fps * 2, 32);
	put(&sps, 1, 1);
	put(&sps, 0, 1);
	put(&sps, 0, 1);
	put(&sps, 0, 1);
	put(&sps, 1, 1);
	put(&sps, 1, 1);
	ue(&sps, 0);
	ue(&sps, 0);
	ue(&sps, 16);
	ue(&sps, 16);
	ue(&sps, 0);
	ue(&sps, 1);
	trailing(&sps);

	ue(&pps, 0);
	ue(&pps, 0);
	put(&pps, baseline ? 0 : 1, 1);
	put(&pps, 0, 1);
	ue(&pps, 0);
	ue(&pps, 0);
	ue(&pps, 0);
	put(&pps, 0, 1);
	put(&pps, 0, 2);
	se(&pps, 0);
	se(&pps, 0);
	se(&pps, 0);
	put(&pps, 1, 1);
	put(&pps, 0, 1);
	put(&pps, 0, 1);
	trailing(&pps);

	e->sps_len = nal(e->headers, sizeof(e->headers), 0x67, &sps);
	e->headers_len = e->sps_len + nal(e->headers + e->sps_len, sizeof(e->headers) - e->sps_len, 0x68, &pps);
}

static int packed(struct va_enc *e, VAEncPackedHeaderType type, const uint8_t *data, size_t len, VABufferID *ids, int *n)
{
	VAEncPackedHeaderParameterBuffer hdr = { .type = type, .bit_length = (uint32_t)(len * 8), .has_emulation_bytes = 1 };
	return param(e, VAEncPackedHeaderParameterBufferType, sizeof(hdr), &hdr, ids, n) &&
	       param(e, VAEncPackedHeaderDataBufferType, (unsigned)len, (void *)data, ids, n);
}

static int sequence(struct va_enc *e, VABufferID *ids, int *n)
{
	VAEncSequenceParameterBufferH264 sps = { 0 };
	uint32_t mbs = e->mbw * e->mbh;
	sps.seq_parameter_set_id = 0;
	sps.level_idc = mbs > 3600 ? 42 : mbs > 1620 ? 40 : 31;
	sps.intra_period = e->gop;
	sps.intra_idr_period = e->gop;
	sps.ip_period = 1;
	sps.bits_per_second = e->bitrate;
	sps.max_num_ref_frames = 1;
	sps.picture_width_in_mbs = (uint16_t)e->mbw;
	sps.picture_height_in_mbs = (uint16_t)e->mbh;
	sps.seq_fields.bits.chroma_format_idc = 1;
	sps.seq_fields.bits.frame_mbs_only_flag = 1;
	sps.seq_fields.bits.direct_8x8_inference_flag = 1;
	sps.seq_fields.bits.log2_max_frame_num_minus4 = 4;
	sps.seq_fields.bits.pic_order_cnt_type = 2;
	if (e->mbw * 16 != e->width || e->mbh * 16 != e->height) {
		sps.frame_cropping_flag = 1;
		sps.frame_crop_right_offset = (e->mbw * 16 - e->width) / 2;
		sps.frame_crop_bottom_offset = (e->mbh * 16 - e->height) / 2;
	}
	sps.vui_parameters_present_flag = 1;
	sps.vui_fields.bits.timing_info_present_flag = 1;
	sps.vui_fields.bits.fixed_frame_rate_flag = 1;
	sps.num_units_in_tick = 1;
	sps.time_scale = e->fps * 2;
	if (!param(e, VAEncSequenceParameterBufferType, sizeof(sps), &sps, ids, n))
		return 0;
	if (e->rc == VA_RC_CBR || e->rc == VA_RC_VBR) {
		VAEncMiscParameterRateControl rc = { 0 };
		VAEncMiscParameterHRD hrd = { 0 };
		VAEncMiscParameterFrameRate rate = { 0 };
		rc.bits_per_second = e->bitrate;
		rc.target_percentage = e->rc == VA_RC_CBR ? 100 : 80;
		rc.window_size = 1000;
		rc.initial_qp = 26;
		rc.min_qp = 10;
		hrd.buffer_size = e->bitrate;
		hrd.initial_buffer_fullness = e->bitrate / 2;
		rate.framerate = e->fps;
		if (!misc(e, VAEncMiscParameterTypeRateControl, sizeof(rc), &rc, ids, n) ||
		    !misc(e, VAEncMiscParameterTypeHRD, sizeof(hrd), &hrd, ids, n) ||
		    !misc(e, VAEncMiscParameterTypeFrameRate, sizeof(rate), &rate, ids, n))
			return 0;
	}
	if (e->packed)
		return packed(e, VAEncPackedHeaderSequence, e->headers, e->sps_len, ids, n) &&
		       packed(e, VAEncPackedHeaderPicture, e->headers + e->sps_len, e->headers_len - e->sps_len, ids, n);
	return 1;
}

long va_enc_frame(struct va_enc *e, const uint8_t *y, uint32_t y_stride, const uint8_t *u, const uint8_t *v,
		  uint32_t c_stride, int force_idr, uint8_t *out, size_t cap, int *idr_out)
{
	VABufferID ids[16];
	int n = 0;
	long len = -1;
	int idr = force_idr || !e->have_ref || e->since_idr >= e->gop;
	VAEncPictureParameterBufferH264 pp = { 0 };
	VAEncSliceParameterBufferH264 sl = { 0 };
	VACodedBufferSegment *seg;
	VASurfaceID recon = e->recon[e->cur];
	VASurfaceID ref = e->recon[e->cur ^ 1];

	if (!upload(e, y, y_stride, u, v, c_stride))
		return -1;
	if (idr) {
		e->frame_num = 0;
		e->since_idr = 0;
		if (!sequence(e, ids, &n))
			goto out;
	}

	pp.CurrPic.picture_id = recon;
	pp.CurrPic.frame_idx = e->frame_num;
	pp.CurrPic.TopFieldOrderCnt = (int32_t)(e->since_idr * 2);
	pp.CurrPic.BottomFieldOrderCnt = pp.CurrPic.TopFieldOrderCnt;
	for (int i = 0; i < 16; i++)
		invalid(&pp.ReferenceFrames[i]);
	if (!idr) {
		pp.ReferenceFrames[0].picture_id = ref;
		pp.ReferenceFrames[0].frame_idx = (e->frame_num + MAX_FRAME_NUM - 1) % MAX_FRAME_NUM;
		pp.ReferenceFrames[0].flags = VA_PICTURE_H264_SHORT_TERM_REFERENCE;
		pp.ReferenceFrames[0].TopFieldOrderCnt = (int32_t)((e->since_idr - 1) * 2);
		pp.ReferenceFrames[0].BottomFieldOrderCnt = pp.ReferenceFrames[0].TopFieldOrderCnt;
	}
	pp.coded_buf = e->coded;
	pp.frame_num = (uint16_t)e->frame_num;
	pp.pic_init_qp = 26;
	pp.pic_fields.bits.idr_pic_flag = idr;
	pp.pic_fields.bits.reference_pic_flag = 1;
	pp.pic_fields.bits.entropy_coding_mode_flag = e->profile == VAProfileH264Main;
	pp.pic_fields.bits.deblocking_filter_control_present_flag = 1;
	if (!param(e, VAEncPictureParameterBufferType, sizeof(pp), &pp, ids, &n))
		goto out;

	sl.macroblock_address = 0;
	sl.num_macroblocks = e->mbw * e->mbh;
	sl.slice_type = idr ? 2 : 0;
	sl.idr_pic_id = (uint16_t)e->idr_id;
	for (int i = 0; i < 32; i++) {
		invalid(&sl.RefPicList0[i]);
		invalid(&sl.RefPicList1[i]);
	}
	if (!idr)
		sl.RefPicList0[0] = pp.ReferenceFrames[0];
	if (!param(e, VAEncSliceParameterBufferType, sizeof(sl), &sl, ids, &n))
		goto out;

	if (vaBeginPicture(e->dpy, e->context, e->input) != VA_STATUS_SUCCESS)
		goto out;
	if (vaRenderPicture(e->dpy, e->context, ids, n) != VA_STATUS_SUCCESS) {
		vaEndPicture(e->dpy, e->context);
		goto out;
	}
	if (vaEndPicture(e->dpy, e->context) != VA_STATUS_SUCCESS || vaSyncSurface(e->dpy, e->input) != VA_STATUS_SUCCESS)
		goto out;
	if (vaMapBuffer(e->dpy, e->coded, (void **)&seg) != VA_STATUS_SUCCESS)
		goto out;
	len = 0;
	if (idr && !e->packed) {
		if (e->headers_len > cap) {
			vaUnmapBuffer(e->dpy, e->coded);
			len = -1;
			goto out;
		}
		memcpy(out, e->headers, e->headers_len);
		len = (long)e->headers_len;
	}
	for (; seg; seg = seg->next) {
		if ((size_t)len + seg->size > cap) {
			len = -1;
			break;
		}
		memcpy(out + len, seg->buf, seg->size);
		len += seg->size;
	}
	vaUnmapBuffer(e->dpy, e->coded);
	if (len < 0)
		goto out;

	if (idr)
		e->idr_id = (e->idr_id + 1) & 0xffff;
	e->have_ref = 1;
	e->cur ^= 1;
	e->frame_num = (e->frame_num + 1) % MAX_FRAME_NUM;
	e->since_idr++;
	*idr_out = idr;
out:
	for (int i = 0; i < n; i++)
		vaDestroyBuffer(e->dpy, ids[i]);
	return len;
}

void va_enc_close(struct va_enc *e)
{
	if (!e)
		return;
	if (e->dpy) {
		if (e->coded != VA_INVALID_ID)
			vaDestroyBuffer(e->dpy, e->coded);
		if (e->context != VA_INVALID_ID)
			vaDestroyContext(e->dpy, e->context);
		if (e->input != VA_INVALID_SURFACE) {
			VASurfaceID surfaces[1 + REFS] = { e->input, e->recon[0], e->recon[1] };
			vaDestroySurfaces(e->dpy, surfaces, 1 + REFS);
		}
		if (e->config != VA_INVALID_ID)
			vaDestroyConfig(e->dpy, e->config);
		vaTerminate(e->dpy);
	}
	if (e->fd >= 0)
		close(e->fd);
	free(e);
}

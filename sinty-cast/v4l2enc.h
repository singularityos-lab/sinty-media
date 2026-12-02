#ifndef SINTY_CAST_V4L2ENC_H
#define SINTY_CAST_V4L2ENC_H

#include <stddef.h>
#include <stdint.h>

struct v4l2_enc;

struct v4l2_enc *v4l2_enc_open(uint32_t width, uint32_t height, uint32_t fps, uint32_t gop, uint32_t coded,
			       char *why, size_t why_len);
size_t v4l2_enc_max_output(const struct v4l2_enc *e);
const char *v4l2_enc_name(const struct v4l2_enc *e);
long v4l2_enc_frame(struct v4l2_enc *e, const uint8_t *y, uint32_t y_stride, const uint8_t *u, const uint8_t *v,
		    uint32_t c_stride, int force_idr, uint8_t *out, size_t cap, int *idr);
void v4l2_enc_close(struct v4l2_enc *e);

#endif

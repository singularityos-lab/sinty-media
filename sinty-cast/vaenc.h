#ifndef SINTY_CAST_VAENC_H
#define SINTY_CAST_VAENC_H

#include <stddef.h>
#include <stdint.h>

struct va_enc;

struct va_enc *va_enc_open(uint32_t width, uint32_t height, uint32_t fps, uint32_t gop, char *why, size_t why_len);
size_t va_enc_max_output(const struct va_enc *e);
const char *va_enc_name(const struct va_enc *e);
long va_enc_frame(struct va_enc *e, const uint8_t *y, uint32_t y_stride, const uint8_t *u, const uint8_t *v,
		  uint32_t c_stride, int force_idr, uint8_t *out, size_t cap, int *idr);
void va_enc_close(struct va_enc *e);

#endif

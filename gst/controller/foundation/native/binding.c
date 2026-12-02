#include <dlfcn.h>
#include <gst/gst.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

int64_t sinty_controller_truncate_binding_signed(double value)
{
	return (int64_t)value;
}

float sinty_controller_narrow_binding_float(double value)
{
	return (float)value;
}

uint64_t sinty_controller_binding_signed_bits(int64_t value)
{
	return (uint64_t)value;
}

static pthread_once_t round_once = PTHREAD_ONCE_INIT;
static double (*libm_rint)(double);

static void resolve_round(void)
{
	void *handle = dlopen("libm.so.6", RTLD_LAZY);
	if (!handle)
		abort();
	libm_rint = (double (*)(double))dlsym(handle, "rint");
	if (!libm_rint)
		abort();
}

double (*sinty_controller_binding_round(void))(double)
{
	pthread_once(&round_once, resolve_round);
	return libm_rint;
}

GValue *sinty_controller_allocate_value(void)
{
	return g_new0(GValue, 1);
}

GValue *sinty_controller_index_value(GValue *values, size_t i)
{
	return values + i;
}

void sinty_controller_box_argb(GValue *value, guint color)
{
	g_value_init(value, G_TYPE_UINT);
	g_value_set_uint(value, color);
}

void sinty_controller_write_argb(void *array, size_t i, guint color)
{
	memcpy((char *)array + i * sizeof(color), &color, sizeof(color));
}

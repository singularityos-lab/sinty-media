#include <dlfcn.h>
#include <glib.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>

int16_t sinty_fft_i16(double value)
{
	return (int16_t)value;
}

int32_t sinty_fft_i32(double value)
{
	return (int32_t)value;
}

float sinty_fft_f32(double value)
{
	return (float)value;
}

static pthread_once_t libm_once = PTHREAD_ONCE_INIT;
static double (*libm_cos)(double);
static double (*libm_sin)(double);

static void resolve_libm(void)
{
	void *handle = dlopen("libm.so.6", RTLD_LAZY);
	if (!handle)
		abort();
	libm_cos = (double (*)(double))dlsym(handle, "cos");
	libm_sin = (double (*)(double))dlsym(handle, "sin");
	if (!libm_cos || !libm_sin)
		abort();
}

double (*sinty_fft_cosine(void))(double)
{
	pthread_once(&libm_once, resolve_libm);
	return libm_cos;
}


double (*sinty_fft_sine(void))(double)
{
	pthread_once(&libm_once, resolve_libm);
	return libm_sin;
}


void *sinty_fft_alloc_f32(size_t n, size_t width)
{
	return g_malloc_n(n, width);
}

void *sinty_fft_alloc_f64(size_t n, size_t width)
{
	return g_malloc_n(n, width);
}

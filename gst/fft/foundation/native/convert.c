#include <dlfcn.h>
#include <pthread.h>
#include <stdlib.h>
#include <stdint.h>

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

static void resolve_libm(void)
{
	void *handle = dlopen("libm.so.6", RTLD_LAZY);
	if (handle)
		libm_cos = (double (*)(double))dlsym(handle, "cos");
	if (!libm_cos)
		abort();
}

double (*sinty_fft_cosine(void))(double)
{
	pthread_once(&libm_once, resolve_libm);
	return libm_cos;
}

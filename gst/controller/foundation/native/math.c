#include <dlfcn.h>
#include <gst/controller/gsttimedvaluecontrolsource.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

_Static_assert(offsetof(GstControlPoint, timestamp) == 0, "controller timestamp");
_Static_assert(offsetof(GstControlPoint, value) == 8, "controller value");
_Static_assert(offsetof(GstControlPoint, cache.cubic.h) == 16, "controller cubic h");
_Static_assert(offsetof(GstControlPoint, cache.cubic.z) == 24, "controller cubic z");
_Static_assert(offsetof(GstControlPoint, cache.cubic_monotonic.c3s) == 32,
               "controller monotonic c3");

double sinty_controller_time_as_float(uint64_t value)
{
	return (double)value;
}

static pthread_once_t libm_once = PTHREAD_ONCE_INIT;
static double (*libm_sin)(double);

static void resolve_libm(void)
{
	void *handle = dlopen("libm.so.6", RTLD_LAZY);
	if (!handle)
		abort();
	libm_sin = (double (*)(double))dlsym(handle, "sin");
	if (!libm_sin)
		abort();
}

double (*sinty_controller_sine(void))(double)
{
	pthread_once(&libm_once, resolve_libm);
	return libm_sin;
}

uint64_t sinty_controller_truncate_time(double value)
{
	return (uint64_t)value;
}

void sinty_controller_begin_sample(GstObject *object, GMutex *mutex, GstClockTime time)
{
	gst_object_sync_values(object, time);
	g_mutex_lock(mutex);
}

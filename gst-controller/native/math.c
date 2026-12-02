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

static void begin_sample(GstObject *object, GMutex *mutex, GstClockTime time)
{
	gst_object_sync_values(object, time);
	g_mutex_lock(mutex);
}

void (*sinty_controller_sample_begin(void))(GstObject *, GMutex *, GstClockTime)
{
	return begin_sample;
}

void (*sinty_controller_sample_end(void))(GMutex *)
{
	return g_mutex_unlock;
}

GSequenceIter *sinty_controller_search(GSequence *sequence, GstClockTime time,
				     GCompareDataFunc compare)
{
	return g_sequence_search(sequence, &time, compare, NULL);
}

GSequenceIter *sinty_controller_lookup(GSequence *sequence, GstClockTime time,
				     GCompareDataFunc compare)
{
	return g_sequence_lookup(sequence, &time, compare, NULL);
}

static void release_point(gpointer point)
{
	gst_control_point_free(point);
}

GSequence *sinty_controller_sequence_new(void)
{
	return g_sequence_new(release_point);
}

size_t sinty_controller_point_size(void)
{
	return sizeof(GstControlPoint);
}

void sinty_controller_release_point_memory(GstControlPoint *point)
{
	g_free(point);
}

GstControlPoint *sinty_controller_allocate_point(void)
{
	return g_new0(GstControlPoint, 1);
}

static guint timed_signal_ids[3];

void sinty_controller_emit_point(GstTimedValueControlSource *source, guint signal,
				GstControlPoint *point)
{
	g_signal_emit(source, timed_signal_ids[signal], 0, point);
}

_Static_assert(offsetof(GstTimedValue, value) == 8, "timed value layout");
_Static_assert(sizeof(GstTimedValue) == 16, "timed value size");
_Static_assert(offsetof(GSList, next) == sizeof(gpointer), "GSList next");
_Static_assert(offsetof(GQueue, length) == sizeof(gpointer) * 2, "GQueue length");

const GSList *sinty_controller_list_next(const GSList *list)
{
	return list->next;
}

typedef struct {
	GstTimedValueControlSource *object;
	GMutex *lock;
	GSequence **sequence;
	gint *count;
	gboolean *cache;
} TimedStore;

guint *sinty_controller_timed_signal_storage(void)
{
	return timed_signal_ids;
}

void sinty_controller_timed_store(GstTimedValueControlSource *source, TimedStore *store)
{
	*store = (TimedStore) {
		.object = source,
		.lock = &source->lock,
		.sequence = &source->values,
		.count = &source->nvalues,
		.cache = &source->valid_cache,
	};
}

GSequence *sinty_controller_timed_sequence(GstTimedValueControlSource *source)
{
	return source->values;
}

gint sinty_controller_timed_count(GstTimedValueControlSource *source)
{
	return source->nvalues;
}

gboolean *sinty_controller_timed_cache(GstTimedValueControlSource *source)
{
	return &source->valid_cache;
}

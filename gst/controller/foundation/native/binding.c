#include <dlfcn.h>
#include <gst/gst.h>
#include <gst/controller/gstdirectcontrolbinding.h>
#include <gst/controller/gstproxycontrolbinding.h>
#include <pthread.h>
#include <stdint.h>
#include <stdatomic.h>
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

typedef double (*BindingRound)(double);

static pthread_once_t round_once = PTHREAD_ONCE_INIT;
static _Atomic(BindingRound) libm_rint;

static void resolve_round(void)
{
	void *handle = dlopen("libm.so.6", RTLD_LAZY);
	if (!handle)
		abort();
	BindingRound round = (BindingRound)dlsym(handle, "rint");
	if (!round)
		abort();
	atomic_store_explicit(&libm_rint, round, memory_order_release);
}

static __attribute__((noinline, cold)) BindingRound resolve_binding_round(void)
{
	pthread_once(&round_once, resolve_round);
	return atomic_load_explicit(&libm_rint, memory_order_acquire);
}

BindingRound sinty_controller_binding_round(void)
{
	BindingRound ready = atomic_load_explicit(&libm_rint, memory_order_acquire);
	return ready ? ready : resolve_binding_round();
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

typedef struct {
	const char *name;
	GType type;
	GObject *object;
	const char *text;
	gboolean flag;
} BindingProperty;

GObject *sinty_controller_new_binding(GType type, const BindingProperty *props,
				      guint count)
{
	const char *names[6];
	GValue values[6] = { G_VALUE_INIT };

	for (guint i = 0; i < count; i++) {
		names[i] = props[i].name;
		g_value_init(&values[i], props[i].type);
		switch (G_TYPE_FUNDAMENTAL(props[i].type)) {
		case G_TYPE_BOOLEAN:
			g_value_set_boolean(&values[i], props[i].flag);
			break;
		case G_TYPE_STRING:
			g_value_set_static_string(&values[i], props[i].text);
			break;
		default:
			g_value_set_object(&values[i], props[i].object);
			break;
		}
	}
	GObject *binding = g_object_new_with_properties(type, count, names, values);
	for (guint i = 0; i < count; i++)
		g_value_unset(&values[i]);
	return binding;
}

GWeakRef *sinty_controller_proxy_reference(GstProxyControlBinding *binding)
{
	return &binding->ref_object;
}

char **sinty_controller_proxy_property(GstProxyControlBinding *binding)
{
	return &binding->property_name;
}

GType sinty_controller_value_type(const GValue *value)
{
	return G_VALUE_TYPE(value);
}

gboolean sinty_controller_has_binding_spec(const GstControlBinding *binding)
{
	return binding->pspec != NULL;
}

typedef struct {
	GstDirectControlBinding *self;
	GstControlSource *source;
	const char *property;
	GValue *current;
	double *last;
	GstDirectControlBindingConvertGValue box;
} DirectSyncState;

gboolean sinty_controller_read_direct_sync(GstDirectControlBinding *binding, DirectSyncState *state)
{
	if (binding->parent.pspec == NULL)
		return FALSE;

	*state = (DirectSyncState) {
		.self = binding,
		.source = binding->cs,
		.property = binding->parent.name,
		.current = &binding->cur_value,
		.last = &binding->last_value,
		.box = binding->convert_g_value,
	};
	return TRUE;
}

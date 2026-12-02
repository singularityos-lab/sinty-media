#include <dlfcn.h>
#include <gst/gst.h>
#include <gst/controller/gstargbcontrolbinding.h>
#include <gst/controller/gstdirectcontrolbinding.h>
#include <gst/controller/gstproxycontrolbinding.h>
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

typedef struct {
	guint class_size;
	guint instance_size;
} ObjectTypeLayout;

const ObjectTypeLayout *sinty_controller_binding_layout(guint index)
{
	static const ObjectTypeLayout layouts[] = {
		{ sizeof(GstDirectControlBindingClass), sizeof(GstDirectControlBinding) },
		{ sizeof(GstARGBControlBindingClass), sizeof(GstARGBControlBinding) },
		{ sizeof(GstProxyControlBindingClass), sizeof(GstProxyControlBinding) },
	};
	return &layouts[index];
}

GstDebugCategory *sinty_controller_debug_category(const char *name, guint color,
						 const char *description)
{
	return _gst_debug_category_new(name, color, description);
}

GType sinty_controller_define_direct_type(void);
GType sinty_controller_define_argb_type(void);
GType sinty_controller_define_proxy_type(void);

static __attribute__((noinline, cold)) GType
define_binding_type(gsize *slot, GType (*define_type)(void))
{
	if (g_once_init_enter(slot))
		g_once_init_leave(slot, define_type());
	return g_atomic_pointer_get(slot);
}

static inline GType get_binding_type(gsize *slot, GType (*define_type)(void))
{
	const GType ready = g_atomic_pointer_get(slot);
	if (ready)
		return ready;
	return define_binding_type(slot, define_type);
}

GType gst_direct_control_binding_get_type(void)
{
	static gsize type;
	return get_binding_type(&type, sinty_controller_define_direct_type);
}

GType gst_argb_control_binding_get_type(void)
{
	static gsize type;
	return get_binding_type(&type, sinty_controller_define_argb_type);
}

GType gst_proxy_control_binding_get_type(void)
{
	static gsize type;
	return get_binding_type(&type, sinty_controller_define_proxy_type);
}

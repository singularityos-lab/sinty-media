#include <gst/gst.h>
#include <gst/controller/controller.h>
#include <stdint.h>
#include <string.h>

#include "binding-layout.h"

typedef struct {
	GstControlBinding *binding;
	const char *caller;
	GType type;
	const char *type_check;
} BindingCall;

typedef struct {
	GstDirectControlBindingConvertValue write;
	GstDirectControlBindingConvertGValue box;
} ValueConverters;

typedef struct {
	GType type;
	gint size;
	ValueConverters relative;
	ValueConverters absolute;
} PropertyConverters;

typedef struct {
	GParamSpec **spec;
	GType type;
	GValue *current;
	gint *size;
	gboolean absolute;
	ValueConverters *callbacks;
} ConverterSetup;

typedef struct {
	GstControlSource **source;
	gboolean *absolute;
} DirectProperties;

typedef struct {
	DirectSyncState sync;
	GType type;
	gsize size;
	GstDirectControlBindingConvertValue write;
} DirectState;

typedef struct {
	GstControlSource **alpha;
	GstControlSource **red;
	GstControlSource **green;
	GstControlSource **blue;
} ArgbProperties;

typedef struct {
	GstControlSource *alpha;
	GstControlSource *red;
	GstControlSource *green;
	GstControlSource *blue;
	const char *property;
	GValue *current;
	guint32 *last;
} ArgbState;

gboolean sinty_controller_validate_binding_sync(const BindingCall *);
gboolean sinty_controller_validate_binding_sample(const BindingCall *, GstClockTime);
gboolean sinty_controller_validate_binding_array(const BindingCall *, GstClockTime,
						 GstClockTime, gpointer);
uint64_t sinty_controller_binding_integer(gint, gint, double, double, double);
float sinty_controller_binding_float(gint, double, double, double);
double sinty_controller_binding_double(gint, double, double, double);
gboolean sinty_controller_binding_boolean(double);
gint sinty_controller_binding_enum_index(double, guint);
void sinty_controller_configure_direct_value(const ConverterSetup *, const PropertyConverters *,
					     gsize);
void sinty_controller_configure_argb_value(GParamSpec **, GType, GValue *, GType);
gboolean sinty_controller_set_direct_property(const DirectProperties *, guint, const GValue *);
gboolean sinty_controller_get_direct_property(const DirectProperties *, guint, GValue *);
void sinty_controller_initialize_direct_value(double *);
void sinty_controller_dispose_direct_source(GstControlSource **);
void sinty_controller_finalize_binding_value(GValue *, gboolean);
gboolean sinty_controller_direct_sync(GstControlBinding *, GstObject *, GstClockTime, GstClockTime);
GValue *sinty_controller_direct_value(const DirectState *, GstClockTime);
gboolean sinty_controller_direct_array(const DirectState *, GstClockTime, GstClockTime,
				       guint, gpointer);
gboolean sinty_controller_direct_values(const DirectState *, GstClockTime, GstClockTime,
					guint, GValue *);
void sinty_controller_install_direct_properties(GObjectClass *, GType);
void sinty_controller_install_argb_properties(GObjectClass *, GType);
gboolean sinty_controller_set_argb_property(const ArgbProperties *, guint, const GValue *);
gboolean sinty_controller_get_argb_property(const ArgbProperties *, guint, GValue *);
void sinty_controller_dispose_argb_sources(const ArgbProperties *);
gboolean sinty_controller_argb_sync(const ArgbState *, GstObject *, GstClockTime, GstClockTime);
GValue *sinty_controller_argb_value(const ArgbState *, GstClockTime);
gboolean sinty_controller_argb_array(const ArgbState *, GstClockTime, GstClockTime,
				     guint, gpointer, gint);
gboolean sinty_controller_proxy_sync(GWeakRef *, const char *, GstClockTime, GstClockTime);
GValue *sinty_controller_proxy_value(GWeakRef *, const char *, GstClockTime);
gboolean sinty_controller_proxy_array(GWeakRef *, const char *, GstClockTime, GstClockTime,
				      guint, gpointer, gint);
void sinty_controller_init_proxy_reference(GWeakRef *);
void sinty_controller_finalize_proxy_reference(GWeakRef *, char *);

static GObjectClass *direct_parent;
static GObjectClass *argb_parent;
static GObjectClass *proxy_parent;

static void warn_property(GObject *object, guint id, GParamSpec *spec, const char *file, int line)
{
	g_log("GStreamer-Controller", G_LOG_LEVEL_WARNING,
	      "%s:%d: invalid property id %u for \"%s\" of type '%s' in '%s'",
	      file, line, id, spec->name, G_PARAM_SPEC_TYPE_NAME(spec), G_OBJECT_TYPE_NAME(object));
}

#define VALUE_CALLBACKS(name, type, spec_type, setter)				\
static void name##_write(GstDirectControlBinding *self, double sample, gpointer dest) \
{										\
	const spec_type *spec = (const spec_type *) self->parent.pspec;		\
	const type value = name##_convert(FALSE, sample, spec->minimum, spec->maximum); \
	memcpy(dest, &value, sizeof(value));					\
}										\
static void name##_box(GstDirectControlBinding *self, double sample, GValue *dest) \
{										\
	const spec_type *spec = (const spec_type *) self->parent.pspec;		\
	setter(dest, name##_convert(FALSE, sample, spec->minimum, spec->maximum)); \
}										\
static void name##_absolute_write(GstDirectControlBinding *self, double sample, gpointer dest) \
{										\
	(void) self;								\
	const type value = name##_convert(TRUE, sample, 0, 0);			\
	memcpy(dest, &value, sizeof(value));					\
}										\
static void name##_absolute_box(GstDirectControlBinding *self, double sample, GValue *dest) \
{										\
	(void) self;								\
	setter(dest, name##_convert(TRUE, sample, 0, 0));				\
}

#define INTEGER_CALLBACKS(name, type, unsigned_type, spec, setter, kind)		\
static type name##_convert(gboolean absolute, double sample, double low, double high) \
{										\
	const unsigned_type bits = sinty_controller_binding_integer(kind, absolute, sample, low, high); \
	type value;								\
	memcpy(&value, &bits, sizeof(value));					\
	return value;								\
}										\
VALUE_CALLBACKS(name, type, spec, setter)

INTEGER_CALLBACKS(int, gint, guint, GParamSpecInt, g_value_set_int, 0)
INTEGER_CALLBACKS(uint, guint, guint, GParamSpecUInt, g_value_set_uint, 1)
INTEGER_CALLBACKS(long, glong, gulong, GParamSpecLong, g_value_set_long, 2)
INTEGER_CALLBACKS(ulong, gulong, gulong, GParamSpecULong, g_value_set_ulong, 3)
INTEGER_CALLBACKS(int64, gint64, guint64, GParamSpecInt64, g_value_set_int64, 2)
INTEGER_CALLBACKS(uint64, guint64, guint64, GParamSpecUInt64, g_value_set_uint64, 3)

#define float_convert sinty_controller_binding_float
VALUE_CALLBACKS(float, float, GParamSpecFloat, g_value_set_float)
#undef float_convert

#define double_convert sinty_controller_binding_double
VALUE_CALLBACKS(double, double, GParamSpecDouble, g_value_set_double)
#undef double_convert
#undef INTEGER_CALLBACKS
#undef VALUE_CALLBACKS

static void boolean_write(GstDirectControlBinding *self, double sample, gpointer dest)
{
	(void) self;
	const gboolean value = sinty_controller_binding_boolean(sample);
	memcpy(dest, &value, sizeof(value));
}

static void boolean_box(GstDirectControlBinding *self, double sample, GValue *dest)
{
	(void) self;
	g_value_set_boolean(dest, sinty_controller_binding_boolean(sample));
}

static gint enum_value(GstDirectControlBinding *self, double sample)
{
	const GParamSpecEnum *spec = (const GParamSpecEnum *) self->parent.pspec;
	const GEnumClass *type = spec->enum_class;
	const gint index = sinty_controller_binding_enum_index(sample, type->n_values);
	return type->values[index].value;
}

static void enum_write(GstDirectControlBinding *self, double sample, gpointer dest)
{
	const gint value = enum_value(self, sample);
	memcpy(dest, &value, sizeof(value));
}

static void enum_box(GstDirectControlBinding *self, double sample, GValue *dest)
{
	g_value_set_enum(dest, enum_value(self, sample));
}

#define CONVERTER(name, type, width) \
	{ type, width, { name##_write, name##_box }, { name##_absolute_write, name##_absolute_box } }

static const PropertyConverters converters[] = {
	CONVERTER(int, G_TYPE_INT, 4),
	CONVERTER(uint, G_TYPE_UINT, 4),
	CONVERTER(long, G_TYPE_LONG, 8),
	CONVERTER(ulong, G_TYPE_ULONG, 8),
	CONVERTER(int64, G_TYPE_INT64, 8),
	CONVERTER(uint64, G_TYPE_UINT64, 8),
	CONVERTER(float, G_TYPE_FLOAT, 4),
	CONVERTER(double, G_TYPE_DOUBLE, 8),
	{ G_TYPE_BOOLEAN, sizeof(gboolean), { boolean_write, boolean_box }, { boolean_write, boolean_box } },
	{ G_TYPE_ENUM, sizeof(gint), { enum_write, enum_box }, { enum_write, enum_box } },
};
#undef CONVERTER

static GObject *direct_constructor(GType type, guint n, GObjectConstructParam *params)
{
	GObject *object = direct_parent->constructor(type, n, params);
	GstDirectControlBinding *self = (GstDirectControlBinding *) object;
	GParamSpec **spec = &self->parent.pspec;
	ValueConverters callbacks = { self->convert_value, self->convert_g_value };
	const ConverterSetup setup = {
		spec, *spec ? (*spec)->value_type : 0, &self->cur_value,
		&self->byte_size, self->ABI.abi.want_absolute, &callbacks,
	};
	sinty_controller_configure_direct_value(&setup, converters, G_N_ELEMENTS(converters));
	self->convert_value = callbacks.write;
	self->convert_g_value = callbacks.box;
	return object;
}

static DirectProperties direct_properties(GObject *object)
{
	GstDirectControlBinding *self = (GstDirectControlBinding *) object;
	return (DirectProperties) { &self->cs, &self->ABI.abi.want_absolute };
}

static void direct_set(GObject *object, guint id, const GValue *value, GParamSpec *spec)
{
	const DirectProperties props = direct_properties(object);
	if (!sinty_controller_set_direct_property(&props, id, value))
		warn_property(object, id, spec, "../libs/gst/controller/gstdirectcontrolbinding.c", 316);
}

static void direct_get(GObject *object, guint id, GValue *value, GParamSpec *spec)
{
	const DirectProperties props = direct_properties(object);
	if (!sinty_controller_get_direct_property(&props, id, value))
		warn_property(object, id, spec, "../libs/gst/controller/gstdirectcontrolbinding.c", 335);
}

static void direct_dispose(GObject *object)
{
	GstDirectControlBinding *self = (GstDirectControlBinding *) object;
	sinty_controller_dispose_direct_source(&self->cs);
	direct_parent->dispose(object);
}

static void direct_finalize(GObject *object)
{
	GstDirectControlBinding *self = (GstDirectControlBinding *) object;
	sinty_controller_finalize_binding_value(&self->cur_value, TRUE);
	direct_parent->finalize(object);
}

static DirectState direct_state(GstControlBinding *binding)
{
	GstDirectControlBinding *self = (GstDirectControlBinding *) binding;
	return (DirectState) {
		direct_sync_state(self),
		binding->pspec->value_type, self->byte_size, self->convert_value,
	};
}

static BindingCall direct_call(GstControlBinding *binding, const char *caller)
{
	return (BindingCall) { binding, caller, GST_TYPE_DIRECT_CONTROL_BINDING,
			      "GST_IS_DIRECT_CONTROL_BINDING (self)" };
}

static GValue *direct_get_value(GstControlBinding *binding, GstClockTime time)
{
	const BindingCall call = direct_call(binding, "gst_direct_control_binding_get_value");
	if (!sinty_controller_validate_binding_sample(&call, time))
		return NULL;
	const DirectState state = direct_state(binding);
	return sinty_controller_direct_value(&state, time);
}

static gboolean direct_get_array(GstControlBinding *binding, GstClockTime time,
				 GstClockTime interval, guint n, gpointer out)
{
	const BindingCall call = direct_call(binding, "gst_direct_control_binding_get_value_array");
	if (!sinty_controller_validate_binding_array(&call, time, interval, out))
		return FALSE;
	const DirectState state = direct_state(binding);
	return sinty_controller_direct_array(&state, time, interval, n, out);
}

static gboolean direct_get_values(GstControlBinding *binding, GstClockTime time,
				  GstClockTime interval, guint n, GValue *out)
{
	const BindingCall call = direct_call(binding, "gst_direct_control_binding_get_g_value_array");
	if (!sinty_controller_validate_binding_array(&call, time, interval, out))
		return FALSE;
	const DirectState state = direct_state(binding);
	return sinty_controller_direct_values(&state, time, interval, n, out);
}

void sinty_controller_direct_instance_init(GTypeInstance *instance, gpointer data)
{
	(void) data;
	GstDirectControlBinding *self = (GstDirectControlBinding *) instance;
	sinty_controller_initialize_direct_value(&self->last_value);
}

void sinty_controller_direct_class_init(gpointer klass, gpointer data)
{
	(void) data;
	GObjectClass *object = klass;
	GstControlBindingClass *binding = klass;
	direct_parent = g_type_class_peek_parent(klass);
	object->constructor = direct_constructor;
	object->set_property = direct_set;
	object->get_property = direct_get;
	object->dispose = direct_dispose;
	object->finalize = direct_finalize;
	binding->sync_values = sinty_controller_direct_sync;
	binding->get_value = direct_get_value;
	binding->get_value_array = direct_get_array;
	binding->get_g_value_array = direct_get_values;
	sinty_controller_install_direct_properties(object, GST_TYPE_CONTROL_SOURCE);
}

static GObject *argb_constructor(GType type, guint n, GObjectConstructParam *params)
{
	GObject *object = argb_parent->constructor(type, n, params);
	GstARGBControlBinding *self = (GstARGBControlBinding *) object;
	GParamSpec **spec = &self->parent.pspec;
	sinty_controller_configure_argb_value(spec, *spec ? (*spec)->value_type : 0,
					      &self->cur_value, G_TYPE_UINT);
	return object;
}

static ArgbProperties argb_properties(GObject *object)
{
	GstARGBControlBinding *self = (GstARGBControlBinding *) object;
	return (ArgbProperties) { &self->cs_a, &self->cs_r, &self->cs_g, &self->cs_b };
}

static void argb_set(GObject *object, guint id, const GValue *value, GParamSpec *spec)
{
	const ArgbProperties props = argb_properties(object);
	if (!sinty_controller_set_argb_property(&props, id, value))
		warn_property(object, id, spec, "../libs/gst/controller/gstargbcontrolbinding.c", 187);
}

static void argb_get(GObject *object, guint id, GValue *value, GParamSpec *spec)
{
	const ArgbProperties props = argb_properties(object);
	if (!sinty_controller_get_argb_property(&props, id, value))
		warn_property(object, id, spec, "../libs/gst/controller/gstargbcontrolbinding.c", 212);
}

static void argb_dispose(GObject *object)
{
	const ArgbProperties props = argb_properties(object);
	sinty_controller_dispose_argb_sources(&props);
	argb_parent->dispose(object);
}

static void argb_finalize(GObject *object)
{
	GstARGBControlBinding *self = (GstARGBControlBinding *) object;
	sinty_controller_finalize_binding_value(&self->cur_value, FALSE);
	argb_parent->finalize(object);
}

static ArgbState argb_state(GstControlBinding *binding)
{
	GstARGBControlBinding *self = (GstARGBControlBinding *) binding;
	return (ArgbState) {
		self->cs_a, self->cs_r, self->cs_g, self->cs_b,
		binding->name, &self->cur_value, &self->last_value,
	};
}

static BindingCall argb_call(GstControlBinding *binding, const char *caller)
{
	return (BindingCall) { binding, caller, GST_TYPE_ARGB_CONTROL_BINDING,
			      "GST_IS_ARGB_CONTROL_BINDING (self)" };
}

static gboolean argb_sync(GstControlBinding *binding, GstObject *object, GstClockTime time,
			  GstClockTime last)
{
	const BindingCall call = argb_call(binding, "gst_argb_control_binding_sync_values");
	if (!sinty_controller_validate_binding_sync(&call))
		return FALSE;
	const ArgbState state = argb_state(binding);
	return sinty_controller_argb_sync(&state, object, time, last);
}

static GValue *argb_get_value(GstControlBinding *binding, GstClockTime time)
{
	const BindingCall call = argb_call(binding, "gst_argb_control_binding_get_value");
	if (!sinty_controller_validate_binding_sample(&call, time))
		return NULL;
	const ArgbState state = argb_state(binding);
	return sinty_controller_argb_value(&state, time);
}

static gboolean argb_array(GstControlBinding *binding, GstClockTime time, GstClockTime interval,
			   guint n, gpointer out, gboolean boxed, const char *caller)
{
	const BindingCall call = argb_call(binding, caller);
	if (!sinty_controller_validate_binding_array(&call, time, interval, out))
		return FALSE;
	const ArgbState state = argb_state(binding);
	return sinty_controller_argb_array(&state, time, interval, n, out, boxed);
}

static gboolean argb_get_array(GstControlBinding *binding, GstClockTime time,
			       GstClockTime interval, guint n, gpointer out)
{
	return argb_array(binding, time, interval, n, out, FALSE,
			  "gst_argb_control_binding_get_value_array");
}

static gboolean argb_get_values(GstControlBinding *binding, GstClockTime time,
				GstClockTime interval, guint n, GValue *out)
{
	return argb_array(binding, time, interval, n, out, TRUE,
			  "gst_argb_control_binding_get_g_value_array");
}

void sinty_controller_argb_instance_init(GTypeInstance *instance, gpointer data)
{
	(void) instance;
	(void) data;
}

void sinty_controller_argb_class_init(gpointer klass, gpointer data)
{
	(void) data;
	GObjectClass *object = klass;
	GstControlBindingClass *binding = klass;
	argb_parent = g_type_class_peek_parent(klass);
	object->constructor = argb_constructor;
	object->set_property = argb_set;
	object->get_property = argb_get;
	object->dispose = argb_dispose;
	object->finalize = argb_finalize;
	binding->sync_values = argb_sync;
	binding->get_value = argb_get_value;
	binding->get_value_array = argb_get_array;
	binding->get_g_value_array = argb_get_values;
	sinty_controller_install_argb_properties(object, GST_TYPE_CONTROL_SOURCE);
}

static gboolean proxy_sync(GstControlBinding *binding, GstObject *object, GstClockTime time,
			   GstClockTime last)
{
	(void) object;
	GstProxyControlBinding *self = (GstProxyControlBinding *) binding;
	return sinty_controller_proxy_sync(&self->ref_object, self->property_name, time, last);
}

static GValue *proxy_get_value(GstControlBinding *binding, GstClockTime time)
{
	GstProxyControlBinding *self = (GstProxyControlBinding *) binding;
	return sinty_controller_proxy_value(&self->ref_object, self->property_name, time);
}

static gboolean proxy_get_array(GstControlBinding *binding, GstClockTime time,
				GstClockTime interval, guint n, gpointer out)
{
	GstProxyControlBinding *self = (GstProxyControlBinding *) binding;
	return sinty_controller_proxy_array(&self->ref_object, self->property_name,
					     time, interval, n, out, FALSE);
}

static gboolean proxy_get_values(GstControlBinding *binding, GstClockTime time,
				 GstClockTime interval, guint n, GValue *out)
{
	GstProxyControlBinding *self = (GstProxyControlBinding *) binding;
	return sinty_controller_proxy_array(&self->ref_object, self->property_name,
					     time, interval, n, out, TRUE);
}

static void proxy_finalize(GObject *object)
{
	GstProxyControlBinding *self = (GstProxyControlBinding *) object;
	sinty_controller_finalize_proxy_reference(&self->ref_object, self->property_name);
	proxy_parent->finalize(object);
}

void sinty_controller_proxy_instance_init(GTypeInstance *instance, gpointer data)
{
	(void) data;
	GstProxyControlBinding *self = (GstProxyControlBinding *) instance;
	sinty_controller_init_proxy_reference(&self->ref_object);
}

void sinty_controller_proxy_class_init(gpointer klass, gpointer data)
{
	(void) data;
	GObjectClass *object = klass;
	GstControlBindingClass *binding = klass;
	proxy_parent = g_type_class_peek_parent(klass);
	object->finalize = proxy_finalize;
	binding->sync_values = proxy_sync;
	binding->get_value = proxy_get_value;
	binding->get_value_array = proxy_get_array;
	binding->get_g_value_array = proxy_get_values;
}

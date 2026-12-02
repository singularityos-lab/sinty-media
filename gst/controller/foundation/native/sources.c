#include <gst/gst.h>
#include <gst/controller/controller.h>
#include <math.h>
#include <stddef.h>

struct _GstInterpolationControlSourcePrivate {
	guint mode;
};

struct _GstTriggerControlSourcePrivate {
	gint64 tolerance;
};

struct _GstLFOControlSourcePrivate {
	gint waveform;
	gdouble frequency;
	guint64 period;
	guint64 timeshift;
	gdouble amplitude;
	gdouble offset;
};

typedef struct {
	GstControlSourceGetValue sample;
	GstControlSourceGetValueArray array;
} SourceCallbacks;

typedef struct {
	GSequence *sequence;
	gsize count;
	gboolean *cache;
} Series;

typedef struct {
	GstTimedValueControlSource *object;
	GMutex *lock;
	guint *mode;
	SourceCallbacks *callbacks;
} InterpolationSetup;

typedef struct {
	gint *waveform;
	gdouble *frequency;
	guint64 *period;
	guint64 *shift;
	gdouble *amplitude;
	gdouble *offset;
	GMutex *lock;
	SourceCallbacks *callbacks;
} LfoSetup;

typedef struct {
	gint *offset;
	gsize size;
} SourcePrivateLayout;

_Static_assert(offsetof(GstControlSource, get_value_array) -
	       offsetof(GstControlSource, get_value) == offsetof(SourceCallbacks, array),
	       "controller callback layout");
_Static_assert(offsetof(GstLFOControlSourcePrivate, frequency) == 8, "LFO frequency");
_Static_assert(offsetof(GstLFOControlSourcePrivate, period) == 16, "LFO period");
_Static_assert(offsetof(GstLFOControlSourcePrivate, timeshift) == 24, "LFO timeshift");
_Static_assert(offsetof(GstLFOControlSourcePrivate, amplitude) == 32, "LFO amplitude");
_Static_assert(offsetof(GstLFOControlSourcePrivate, offset) == 40, "LFO offset");
_Static_assert(sizeof(GstLFOControlSourcePrivate) == 48, "LFO state");

void sinty_controller_register_timed_signals(GType);
void sinty_controller_finalize_timed_source(GstTimedValueControlSource *, GMutex *);
gboolean sinty_controller_interpolate_sample(const Series *, gint, guint64, gdouble *);
gboolean sinty_controller_interpolate_array(const Series *, gint, guint64, guint64, guint,
					   gdouble *, gdouble);
gboolean sinty_controller_trigger_sample(GSequence *, gint64, guint64, gdouble *, gdouble);
gboolean sinty_controller_trigger_array(GSequence *, gint64, guint64, guint64, guint,
				       gdouble *, gdouble);
gboolean sinty_controller_lfo_sample(gint, GstLFOControlSource *, GMutex *,
				    const GstLFOControlSourcePrivate *, guint64, gdouble *);
gboolean sinty_controller_lfo_array(gint, GstLFOControlSource *, GMutex *,
				   const GstLFOControlSourcePrivate *, guint64, guint64,
				   guint, gdouble *);
void sinty_controller_configure_interpolation(const InterpolationSetup *, const SourceCallbacks *,
					     gint);
void sinty_controller_set_interpolation_mode(const InterpolationSetup *, const SourceCallbacks *,
					    const GValue *);
void sinty_controller_get_interpolation_mode(guint, GValue *);
void sinty_controller_set_trigger_tolerance(GMutex *, gint64 *, const GValue *);
void sinty_controller_get_trigger_tolerance(gint64, GValue *);
void sinty_controller_install_interpolation_properties(GObjectClass *, GType);
void sinty_controller_install_trigger_properties(GObjectClass *);
void sinty_controller_install_lfo_properties(GObjectClass *, GType);
void sinty_controller_initialize_lfo(const LfoSetup *, const SourceCallbacks *);
void sinty_controller_set_lfo_wave(const LfoSetup *, const SourceCallbacks *, const GValue *);
void sinty_controller_set_lfo_frequency(GMutex *, gdouble *, guint64 *, const GValue *);
void sinty_controller_set_lfo_shift(GMutex *, guint64 *, const GValue *);
void sinty_controller_set_lfo_double(GMutex *, gdouble *, const GValue *);
gboolean sinty_controller_get_lfo_property(const GstLFOControlSourcePrivate *, guint, GValue *);

static GObjectClass *timed_parent;
static GObjectClass *lfo_parent;
static gint interp_offset;
static gint trigger_offset;
static gint lfo_offset;

const SourcePrivateLayout *sinty_controller_source_private_layout(guint index)
{
	static const SourcePrivateLayout layouts[] = {
		{ NULL, 0 },
		{ &interp_offset, sizeof(GstInterpolationControlSourcePrivate) },
		{ &trigger_offset, sizeof(GstTriggerControlSourcePrivate) },
		{ &lfo_offset, sizeof(GstLFOControlSourcePrivate) },
	};
	return &layouts[index];
}

void sinty_controller_warn_invalid_property(GObject *object, guint id, GParamSpec *spec,
					    const char *file, gint line)
{
	g_log("GStreamer-Controller", G_LOG_LEVEL_WARNING,
	      "%s:%d: invalid %s id %u for \"%s\" of type '%s' in '%s'",
	      file, line, "property", id, spec->name,
	      G_PARAM_SPEC_TYPE_NAME(spec), G_OBJECT_TYPE_NAME(object));
}

void sinty_controller_clear_source_callbacks(GstControlSource *source)
{
	source->get_value = NULL;
	source->get_value_array = NULL;
}

void sinty_controller_timed_instance_init(GTypeInstance *instance, gpointer klass)
{
	(void)klass;
	GstTimedValueControlSource *source = (GstTimedValueControlSource *)instance;
	g_mutex_init(&source->lock);
}

static void timed_finalize(GObject *object)
{
	GstTimedValueControlSource *source = (GstTimedValueControlSource *)object;
	sinty_controller_finalize_timed_source(source, &source->lock);
	timed_parent->finalize(object);
}

void sinty_controller_timed_class_init(gpointer klass, gpointer data)
{
	(void)data;
	timed_parent = g_type_class_peek_parent(klass);
	sinty_controller_register_timed_signals(G_TYPE_FROM_CLASS(klass));
	((GObjectClass *)klass)->finalize = timed_finalize;
}

#define INTERP_CALLBACKS(name, mode)							\
static gboolean name##_sample(GstControlSource *source, guint64 time, gdouble *out)	\
{											\
	GstTimedValueControlSource *timed = (GstTimedValueControlSource *)source;		\
	g_mutex_lock(&timed->lock);							\
	const Series state = { timed->values, timed->nvalues, &timed->valid_cache };	\
	gboolean result = sinty_controller_interpolate_sample(&state, mode, time, out);	\
	g_mutex_unlock(&timed->lock);							\
	return result;									\
}											\
static gboolean name##_array(GstControlSource *source, guint64 time, guint64 interval,	\
			     guint count, gdouble *out)					\
{											\
	GstTimedValueControlSource *timed = (GstTimedValueControlSource *)source;		\
	g_mutex_lock(&timed->lock);							\
	const Series state = { timed->values, timed->nvalues, &timed->valid_cache };	\
	gboolean result = sinty_controller_interpolate_array(&state, mode, time,		\
							    interval, count, out, NAN);	\
	g_mutex_unlock(&timed->lock);							\
	return result;									\
}

INTERP_CALLBACKS(none, GST_INTERPOLATION_MODE_NONE)
INTERP_CALLBACKS(linear, GST_INTERPOLATION_MODE_LINEAR)
INTERP_CALLBACKS(cubic, GST_INTERPOLATION_MODE_CUBIC)
INTERP_CALLBACKS(monotonic, GST_INTERPOLATION_MODE_CUBIC_MONOTONIC)

static const SourceCallbacks interpolation_callbacks[] = {
	{ none_sample, none_array },
	{ linear_sample, linear_array },
	{ cubic_sample, cubic_array },
	{ monotonic_sample, monotonic_array },
};

static InterpolationSetup interpolation_setup(GstInterpolationControlSource *source)
{
	GstTimedValueControlSource *timed = (GstTimedValueControlSource *)source;
	GstControlSource *base = (GstControlSource *)source;
	return (InterpolationSetup) {
		timed, &timed->lock, &source->priv->mode, (SourceCallbacks *)&base->get_value,
	};
}

void sinty_controller_interp_instance_init(GTypeInstance *instance, gpointer klass)
{
	(void)klass;
	GstInterpolationControlSource *source = (GstInterpolationControlSource *)instance;
	source->priv = G_STRUCT_MEMBER_P(source, interp_offset);
	const InterpolationSetup setup = interpolation_setup(source);
	sinty_controller_configure_interpolation(&setup, interpolation_callbacks,
						 GST_INTERPOLATION_MODE_NONE);
}

static void interp_set(GObject *object, guint id, const GValue *value, GParamSpec *spec)
{
	if (id == 1) {
		const InterpolationSetup setup = interpolation_setup((GstInterpolationControlSource *)object);
		sinty_controller_set_interpolation_mode(&setup, interpolation_callbacks, value);
	} else {
		sinty_controller_warn_invalid_property(object, id, spec,
			"../libs/gst/controller/gstinterpolationcontrolsource.c", 706);
	}
}

static void interp_get(GObject *object, guint id, GValue *value, GParamSpec *spec)
{
	GstInterpolationControlSource *source = (GstInterpolationControlSource *)object;
	if (id == 1) {
		sinty_controller_get_interpolation_mode(source->priv->mode, value);
	} else {
		sinty_controller_warn_invalid_property(object, id, spec,
			"../libs/gst/controller/gstinterpolationcontrolsource.c", 723);
	}
}

void sinty_controller_interp_class_init(gpointer klass, gpointer data)
{
	(void)data;
	g_type_class_adjust_private_offset(klass, &interp_offset);
	GObjectClass *object = klass;
	object->set_property = interp_set;
	object->get_property = interp_get;
	sinty_controller_install_interpolation_properties(object, gst_interpolation_mode_get_type());
}

static gboolean trigger_sample(GstControlSource *source, guint64 time, gdouble *out)
{
	GstTimedValueControlSource *timed = (GstTimedValueControlSource *)source;
	GstTriggerControlSource *trigger = (GstTriggerControlSource *)source;
	g_mutex_lock(&timed->lock);
	gboolean result = sinty_controller_trigger_sample(timed->values, trigger->priv->tolerance,
							  time, out, NAN);
	g_mutex_unlock(&timed->lock);
	return result;
}

static gboolean trigger_array(GstControlSource *source, guint64 time, guint64 interval,
			      guint count, gdouble *out)
{
	GstTimedValueControlSource *timed = (GstTimedValueControlSource *)source;
	GstTriggerControlSource *trigger = (GstTriggerControlSource *)source;
	g_mutex_lock(&timed->lock);
	gboolean result = sinty_controller_trigger_array(timed->values, trigger->priv->tolerance,
							 time, interval, count, out, NAN);
	g_mutex_unlock(&timed->lock);
	return result;
}

void sinty_controller_trigger_instance_init(GTypeInstance *instance, gpointer klass)
{
	(void)klass;
	GstTriggerControlSource *trigger = (GstTriggerControlSource *)instance;
	GstControlSource *source = (GstControlSource *)instance;
	trigger->priv = G_STRUCT_MEMBER_P(trigger, trigger_offset);
	source->get_value = trigger_sample;
	source->get_value_array = trigger_array;
}

static void trigger_set(GObject *object, guint id, const GValue *value, GParamSpec *spec)
{
	GstTriggerControlSource *trigger = (GstTriggerControlSource *)object;
	GstTimedValueControlSource *timed = (GstTimedValueControlSource *)object;
	if (id == 1) {
		sinty_controller_set_trigger_tolerance(&timed->lock, &trigger->priv->tolerance, value);
	} else {
		sinty_controller_warn_invalid_property(object, id, spec,
			"../libs/gst/controller/gsttriggercontrolsource.c", 229);
	}
}

static void trigger_get(GObject *object, guint id, GValue *value, GParamSpec *spec)
{
	GstTriggerControlSource *trigger = (GstTriggerControlSource *)object;
	if (id == 1) {
		sinty_controller_get_trigger_tolerance(trigger->priv->tolerance, value);
	} else {
		sinty_controller_warn_invalid_property(object, id, spec,
			"../libs/gst/controller/gsttriggercontrolsource.c", 245);
	}
}

void sinty_controller_trigger_class_init(gpointer klass, gpointer data)
{
	(void)data;
	g_type_class_adjust_private_offset(klass, &trigger_offset);
	GObjectClass *object = klass;
	object->set_property = trigger_set;
	object->get_property = trigger_get;
	sinty_controller_install_trigger_properties(object);
}

#define LFO_CALLBACKS(name, mode)							\
static gboolean name##_sample(GstControlSource *source, guint64 time, gdouble *out)	\
{											\
	GstLFOControlSource *lfo = (GstLFOControlSource *)source;				\
	return sinty_controller_lfo_sample(mode, lfo, &lfo->lock, lfo->priv, time, out);	\
}											\
static gboolean name##_array(GstControlSource *source, guint64 time, guint64 interval,	\
			     guint count, gdouble *out)					\
{											\
	GstLFOControlSource *lfo = (GstLFOControlSource *)source;				\
	return sinty_controller_lfo_array(mode, lfo, &lfo->lock, lfo->priv, time,		\
					  interval, count, out);			\
}

LFO_CALLBACKS(sine, GST_LFO_WAVEFORM_SINE)
LFO_CALLBACKS(square, GST_LFO_WAVEFORM_SQUARE)
LFO_CALLBACKS(saw, GST_LFO_WAVEFORM_SAW)
LFO_CALLBACKS(reverse_saw, GST_LFO_WAVEFORM_REVERSE_SAW)
LFO_CALLBACKS(triangle, GST_LFO_WAVEFORM_TRIANGLE)

static const SourceCallbacks lfo_callbacks[] = {
	{ sine_sample, sine_array },
	{ square_sample, square_array },
	{ saw_sample, saw_array },
	{ reverse_saw_sample, reverse_saw_array },
	{ triangle_sample, triangle_array },
};

static LfoSetup lfo_setup(GstLFOControlSource *source)
{
	GstControlSource *base = (GstControlSource *)source;
	GstLFOControlSourcePrivate *priv = source->priv;
	return (LfoSetup) {
		&priv->waveform, &priv->frequency, &priv->period, &priv->timeshift,
		&priv->amplitude, &priv->offset, &source->lock, (SourceCallbacks *)&base->get_value,
	};
}

void sinty_controller_lfo_instance_init(GTypeInstance *instance, gpointer klass)
{
	(void)klass;
	GstLFOControlSource *source = (GstLFOControlSource *)instance;
	source->priv = G_STRUCT_MEMBER_P(source, lfo_offset);
	const LfoSetup setup = lfo_setup(source);
	sinty_controller_initialize_lfo(&setup, lfo_callbacks);
}

static void lfo_finalize(GObject *object)
{
	GstLFOControlSource *source = (GstLFOControlSource *)object;
	sinty_controller_clear_source_callbacks((GstControlSource *)source);
	g_mutex_clear(&source->lock);
	lfo_parent->finalize(object);
}

static void lfo_set(GObject *object, guint id, const GValue *value, GParamSpec *spec)
{
	GstLFOControlSource *source = (GstLFOControlSource *)object;
	GstLFOControlSourcePrivate *priv = source->priv;
	switch (id) {
	case 1: {
		const LfoSetup setup = lfo_setup(source);
		sinty_controller_set_lfo_wave(&setup, lfo_callbacks, value);
		break;
	}
	case 2:
		sinty_controller_set_lfo_frequency(&source->lock, &priv->frequency, &priv->period, value);
		break;
	case 3:
		sinty_controller_set_lfo_shift(&source->lock, &priv->timeshift, value);
		break;
	case 4:
		sinty_controller_set_lfo_double(&source->lock, &priv->amplitude, value);
		break;
	case 5:
		sinty_controller_set_lfo_double(&source->lock, &priv->offset, value);
		break;
	default:
		sinty_controller_warn_invalid_property(object, id, spec,
			"../libs/gst/controller/gstlfocontrolsource.c", 496);
	}
}

static void lfo_get(GObject *object, guint id, GValue *value, GParamSpec *spec)
{
	GstLFOControlSource *source = (GstLFOControlSource *)object;
	if (!sinty_controller_get_lfo_property(source->priv, id, value))
		sinty_controller_warn_invalid_property(object, id, spec,
			"../libs/gst/controller/gstlfocontrolsource.c", 524);
}

void sinty_controller_lfo_class_init(gpointer klass, gpointer data)
{
	(void)data;
	lfo_parent = g_type_class_peek_parent(klass);
	g_type_class_adjust_private_offset(klass, &lfo_offset);
	GObjectClass *object = klass;
	object->finalize = lfo_finalize;
	object->set_property = lfo_set;
	object->get_property = lfo_get;
	sinty_controller_install_lfo_properties(object, gst_lfo_waveform_get_type());
}

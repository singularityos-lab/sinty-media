#include <gst/gst.h>
#include <gst/controller/controller.h>

typedef struct {
	guint class_size;
	guint instance_size;
} ObjectTypeLayout;

const ObjectTypeLayout *sinty_controller_type_layout(guint index)
{
	static const ObjectTypeLayout layouts[] = {
		{ sizeof(GstDirectControlBindingClass), sizeof(GstDirectControlBinding) },
		{ sizeof(GstARGBControlBindingClass), sizeof(GstARGBControlBinding) },
		{ sizeof(GstProxyControlBindingClass), sizeof(GstProxyControlBinding) },
		{ sizeof(GstTimedValueControlSourceClass), sizeof(GstTimedValueControlSource) },
		{ sizeof(GstInterpolationControlSourceClass), sizeof(GstInterpolationControlSource) },
		{ sizeof(GstTriggerControlSourceClass), sizeof(GstTriggerControlSource) },
		{ sizeof(GstLFOControlSourceClass), sizeof(GstLFOControlSource) },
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
GType sinty_controller_define_timed_type(void);
GType sinty_controller_define_interp_type(void);
GType sinty_controller_define_trigger_type(void);
GType sinty_controller_define_lfo_type(void);
GType sinty_controller_register_control_point(void);
GType sinty_controller_register_interpolation_mode(GEnumValue *);
GType sinty_controller_register_lfo_waveform(GEnumValue *);

static GType define_interpolation_mode(void)
{
	static GEnumValue values[5];
	return sinty_controller_register_interpolation_mode(values);
}

static GType define_lfo_waveform(void)
{
	static GEnumValue values[6];
	return sinty_controller_register_lfo_waveform(values);
}

static __attribute__((noinline, cold)) GType
define_controller_type(gsize *slot, GType (*define_type)(void))
{
	if (g_once_init_enter(slot))
		g_once_init_leave(slot, define_type());
	return g_atomic_pointer_get(slot);
}

#define CONTROLLER_TYPE(symbol, define_type)				\
GType symbol(void)							\
{									\
	static gsize type;						\
	const GType ready = g_atomic_pointer_get(&type);			\
	return ready ? ready : define_controller_type(&type, define_type);	\
}

CONTROLLER_TYPE(gst_direct_control_binding_get_type, sinty_controller_define_direct_type)
CONTROLLER_TYPE(gst_argb_control_binding_get_type, sinty_controller_define_argb_type)
CONTROLLER_TYPE(gst_proxy_control_binding_get_type, sinty_controller_define_proxy_type)
CONTROLLER_TYPE(gst_timed_value_control_source_get_type, sinty_controller_define_timed_type)
CONTROLLER_TYPE(gst_interpolation_control_source_get_type, sinty_controller_define_interp_type)
CONTROLLER_TYPE(gst_trigger_control_source_get_type, sinty_controller_define_trigger_type)
CONTROLLER_TYPE(gst_lfo_control_source_get_type, sinty_controller_define_lfo_type)
CONTROLLER_TYPE(gst_control_point_get_type, sinty_controller_register_control_point)
CONTROLLER_TYPE(gst_interpolation_mode_get_type, define_interpolation_mode)
CONTROLLER_TYPE(gst_lfo_waveform_get_type, define_lfo_waveform)

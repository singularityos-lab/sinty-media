#include <gst/audio/audio.h>
#include <gst/base/gstadapter.h>
#include <gst/base/gstbasetransform.h>

#include "sinty_dsd.h"

#ifndef SINTY_PLUGIN_PACKAGE
#define SINTY_PLUGIN_PACKAGE "sinty-media"
#endif
#ifndef SINTY_PLUGIN_ORIGIN
#define SINTY_PLUGIN_ORIGIN "https://sinty.dev"
#endif
#define PACKAGE "gst-plugins-base"

#define CAPS "audio/x-dsd, format = (string) " GST_DSD_FORMATS_ALL \
	", rate = " GST_AUDIO_RATE_RANGE \
	", layout = (string) { interleaved, non-interleaved }" \
	", reversed-bytes = (gboolean) { false, true }" \
	", channels = " GST_AUDIO_CHANNELS_RANGE

typedef struct {
	GstBaseTransform parent;
	GstDsdInfo in_info;
	GstDsdInfo out_info;
	GstAdapter *adapter;
} GstDsdConvert;

typedef struct {
	GstBaseTransformClass parent;
} GstDsdConvertClass;

static GstStaticPadTemplate sink_template =
	GST_STATIC_PAD_TEMPLATE("sink", GST_PAD_SINK, GST_PAD_ALWAYS, GST_STATIC_CAPS(CAPS));
static GstStaticPadTemplate src_template =
	GST_STATIC_PAD_TEMPLATE("src", GST_PAD_SRC, GST_PAD_ALWAYS, GST_STATIC_CAPS(CAPS));

G_DEFINE_TYPE(GstDsdConvert, gst_dsd_convert_element, GST_TYPE_BASE_TRANSFORM)

G_STATIC_ASSERT(GST_AUDIO_LAYOUT_NON_INTERLEAVED == 1);
G_STATIC_ASSERT(GST_MAP_READ == 1 && GST_MAP_WRITE == 2);
G_STATIC_ASSERT(GST_FLOW_OK == 0 && GST_FLOW_ERROR == -5);

static gboolean set_caps(GstBaseTransform *base, GstCaps *input, GstCaps *output)
{
	GstDsdConvert *self = (GstDsdConvert *)base;
	return sinty_dsd_set_caps(base, input, output, &self->in_info, &self->out_info);
}

static GstFlowReturn prepare_output(GstBaseTransform *base, GstBuffer *input, GstBuffer **output)
{
	GstDsdConvert *self = (GstDsdConvert *)base;
	GstBaseTransformClass *parent = GST_BASE_TRANSFORM_CLASS(gst_dsd_convert_element_parent_class);
	GstFlowReturn status = parent->prepare_output_buffer(base, input, output);
	return sinty_dsd_prepare_output(status, status == GST_FLOW_OK ? *output : NULL,
		&self->out_info);
}

static GstCaps *transform_caps(GstBaseTransform *base, GstPadDirection direction,
	GstCaps *caps, GstCaps *filter)
{
	(void)base;
	(void)direction;
	return sinty_dsd_transform_caps(caps, filter, &sink_template, GST_CAPS_INTERSECT_FIRST);
}

static gboolean transform_size(GstBaseTransform *base, GstPadDirection direction,
	GstCaps *caps, gsize size, GstCaps *othercaps, gsize *othersize)
{
	const char *name = "gst_dsd_convert_transform_size";
	(void)base;
	(void)direction;
	if (!caps || !othercaps || !othersize) {
		const char *check = !caps ? "caps != NULL" :
			!othercaps ? "othercaps != NULL" : "othersize != NULL";
		g_return_if_fail_warning(NULL, name, check);
		return FALSE;
	}
	GstDsdInfo in_info, out_info;
	return sinty_dsd_transform_size(caps, othercaps, size, othersize, &in_info, &out_info);
}

static GstFlowReturn transform(GstBaseTransform *base, GstBuffer *input, GstBuffer *output)
{
	GstDsdConvert *self = (GstDsdConvert *)base;
	if (!input || !output) {
		g_return_if_fail_warning(NULL, "gst_dsd_convert_transform",
			!input ? "inbuf != NULL" : "outbuf != NULL");
		return GST_FLOW_ERROR;
	}
	GstMapInfo in_map, out_map;
	return sinty_dsd_transform(input, output, &self->in_info, &self->out_info,
		&in_map, &out_map);
}

static void gst_dsd_convert_element_class_init(GstDsdConvertClass *klass)
{
	GstElementClass *element = GST_ELEMENT_CLASS(klass);
	GstBaseTransformClass *base = GST_BASE_TRANSFORM_CLASS(klass);
	_gst_debug_category_new("dsdconvert", 0, "DSD grouping format converter");
	gst_element_class_add_static_pad_template(element, &sink_template);
	gst_element_class_add_static_pad_template(element, &src_template);
	base->set_caps = set_caps;
	base->prepare_output_buffer = prepare_output;
	base->transform_caps = transform_caps;
	base->transform_size = transform_size;
	base->transform = transform;
	gst_element_class_set_static_metadata(element, "DSD converter", "Filter/Converter/Audio",
		"Convert between different DSD grouping formats", "Carlos Rafael Giani <crg7475@mailbox.org>");
}

static void gst_dsd_convert_element_init(GstDsdConvert *self)
{
	(void)self;
}

static gboolean plugin_init(GstPlugin *plugin)
{
	return gst_element_register(plugin, "dsdconvert", GST_RANK_SECONDARY,
		gst_dsd_convert_element_get_type());
}

GST_PLUGIN_DEFINE(1, 28, dsd, "elements for processing DSD audio",
	plugin_init, "1.28.2", "LGPL", SINTY_PLUGIN_PACKAGE, SINTY_PLUGIN_ORIGIN)

size_t sinty_dsd_info_width(const GstDsdInfo *info)
{
	return gst_dsd_format_get_width(info->format);
}

uint32_t sinty_dsd_info_format(const GstDsdInfo *info) { return info->format; }
uint32_t sinty_dsd_info_layout(const GstDsdInfo *info) { return info->layout; }
int32_t sinty_dsd_info_channels(const GstDsdInfo *info) { return info->channels; }
int32_t sinty_dsd_info_reversed(const GstDsdInfo *info) { return info->reversed_bytes; }
uint8_t *sinty_dsd_map_data(const GstMapInfo *map) { return map->data; }
size_t sinty_dsd_map_size(const GstMapInfo *map) { return map->size; }
size_t *sinty_dsd_plane_length(GstDsdPlaneOffsetMeta *meta) { return &meta->num_bytes_per_channel; }
size_t *sinty_dsd_plane_offsets(GstDsdPlaneOffsetMeta *meta) { return meta->offsets; }

void sinty_dsd_assert_output(void)
{
	g_assertion_message_expr(NULL, "../gst/dsd/gstdsdconvert.c", 165,
		"gst_dsd_convert_prepare_output_buffer", "*outbuf != NULL");
}

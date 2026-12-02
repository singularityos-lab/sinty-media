#include <gst/gst.h>
#include <gst/riff/riff-ids.h>
#include <gst/tag/tag.h>
#include <stddef.h>

struct riff_map {
	void *memory;
	unsigned flags;
	guint8 *data;
	size_t size;
	size_t capacity;
	void *user[4];
	void *reserved[4];
};

_Static_assert(sizeof(struct riff_map) == sizeof(GstMapInfo), "GstMapInfo size");
_Static_assert(offsetof(struct riff_map, data) == offsetof(GstMapInfo, data), "GstMapInfo data");
_Static_assert(offsetof(struct riff_map, size) == offsetof(GstMapInfo, size), "GstMapInfo length");
_Static_assert(sizeof(gst_riff_strh) == 48, "RIFF stream header size");
_Static_assert(offsetof(gst_riff_strh, scale) == 20, "RIFF stream scale");
_Static_assert(offsetof(gst_riff_strh, rate) == 24, "RIFF stream rate");
_Static_assert(sizeof(gst_riff_strf_vids) == 40, "RIFF video header size");
_Static_assert(sizeof(gst_riff_strf_auds) == 16, "RIFF audio header size");
_Static_assert(sizeof(gst_riff_strf_iavs) == 32, "RIFF DV header size");

void sinty_riff_init_debug(void)
{
	_gst_debug_category_new("riff", 0, "RIFF I/O");
}

gboolean sinty_riff_map(GstBuffer *buffer, GstMapInfo *map)
{
	return gst_buffer_map(buffer, map, GST_MAP_READ);
}

GstBuffer *sinty_riff_copy_region(GstBuffer *buffer, size_t offset, size_t size)
{
	return gst_buffer_copy_region(buffer, GST_BUFFER_COPY_ALL, offset, size);
}

void sinty_riff_critical(const char *function, const char *expression)
{
	g_log("GStreamer-RIFF", G_LOG_LEVEL_CRITICAL,
	      "%s: assertion '%s' failed", function, expression);
}

char *sinty_riff_short_header(size_t size)
{
	return g_strdup_printf("Not enough data to parse RIFF header (%lu available, %d needed)",
	                       (unsigned long)size, 12);
}

char *sinty_riff_bad_signature(guint32 tag)
{
	return g_strdup_printf("Stream is no RIFF stream: 0x%x", tag);
}

void sinty_riff_wrong_type(GstElement *element, char *debug, gint line)
{
	gst_element_message_full(element, GST_MESSAGE_ERROR, gst_stream_error_quark(),
	                         GST_STREAM_ERROR_WRONG_TYPE, NULL, debug,
	                         "../gst-libs/gst/riff/riff-read.c", "gst_riff_parse_file_header", line);
}

char *sinty_riff_tag_utf8(const guint8 *data, gint length)
{
	const gchar *encodings[] = { "GST_AVI_TAG_ENCODING", "GST_RIFF_TAG_ENCODING",
	                             "GST_TAG_ENCODING", NULL };
	return gst_tag_freeform_string_to_utf8((const char *)data, length, encodings);
}

gboolean sinty_riff_string_tag(const char *kind)
{
	return gst_tag_get_type(kind) == G_TYPE_STRING;
}

void sinty_riff_add_string(GstTagList *list, const char *kind, const char *value)
{
	gst_tag_list_add(list, GST_TAG_MERGE_APPEND, kind, value, NULL);
}

void sinty_riff_deserialize_tag(GstTagList *list, const char *kind, const char *value)
{
	GValue parsed = G_VALUE_INIT;
	g_value_init(&parsed, gst_tag_get_type(kind));
	if (gst_value_deserialize(&parsed, value))
		gst_tag_list_add_value(list, GST_TAG_MERGE_APPEND, kind, &parsed);
	g_value_unset(&parsed);
}

struct riff_pulled {
	GstBuffer *buffer;
};

GstFlowReturn sinty_riff_pull(GstPad *pad, guint64 offset, guint size, struct riff_pulled *out)
{
	return gst_pad_pull_range(pad, offset, size, &out->buffer);
}

gsize sinty_riff_extract8(GstBuffer *buffer, gsize offset, gpointer bytes)
{
	return gst_buffer_extract(buffer, offset, bytes, 8);
}

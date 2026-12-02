#include <stdlib.h>

#include <gst/app/gstappsink.h>
#include <gst/app/gstappsrc.h>
#include <glib-unix.h>

struct media_sync {
	GMutex mutex;
	GCond ready;
};

void *sinty_media_sync_new(void)
{
	struct media_sync *sync = malloc(sizeof *sync);
	if (sync) {
		g_mutex_init(&sync->mutex);
		g_cond_init(&sync->ready);
	}
	return sync;
}

void sinty_media_sync_free(struct media_sync *sync)
{
	g_cond_clear(&sync->ready);
	g_mutex_clear(&sync->mutex);
	free(sync);
}

void sinty_media_lock(struct media_sync *sync)
{
	g_mutex_lock(&sync->mutex);
}

void sinty_media_unlock(struct media_sync *sync)
{
	g_mutex_unlock(&sync->mutex);
}

void sinty_media_wait(struct media_sync *sync)
{
	g_cond_wait(&sync->ready, &sync->mutex);
}

void sinty_media_wake(struct media_sync *sync)
{
	g_cond_broadcast(&sync->ready);
}


void sinty_media_buffer_offsets(GstBuffer *buf, guint64 start, guint64 end)
{
	GST_BUFFER_OFFSET(buf) = start;
	GST_BUFFER_OFFSET_END(buf) = end;
}

guint32 sinty_media_message_type(GstMessage *message)
{
	return GST_MESSAGE_TYPE(message);
}

void sinty_media_sink_callbacks(GstAppSink *sink,
	GstFlowReturn (*sample)(GstAppSink *, gpointer), gpointer data)
{
	GstAppSinkCallbacks callbacks = { .new_sample = sample };
	gst_app_sink_set_callbacks(sink, &callbacks, data, NULL);
}

void sinty_media_src_callbacks(GstAppSrc *src, void (*need)(GstAppSrc *, guint, gpointer),
	gboolean (*seek)(GstAppSrc *, guint64, gpointer), gpointer data)
{
	GstAppSrcCallbacks callbacks = { .need_data = need, .seek_data = seek };
	gst_app_src_set_callbacks(src, &callbacks, data, NULL);
}

struct media_frame {
	guint64 id;
	gint64 slot;
	guint32 flags;
	guint32 buffer_flags;
	guint64 offset;
	guint64 size;
	guint64 maxsize;
	guint64 pts;
	guint64 dts;
	guint64 duration;
};

void sinty_media_frame_info(GstBuffer *buf, struct media_frame *frame)
{
	frame->pts = GST_BUFFER_PTS(buf);
	frame->dts = GST_BUFFER_DTS(buf);
	frame->duration = GST_BUFFER_DURATION(buf);
	frame->buffer_flags = GST_BUFFER_FLAGS(buf);
}

void sinty_media_memory_info(GstMemory *memory, struct media_frame *frame)
{
	frame->offset = memory->offset;
	frame->size = memory->size;
	frame->maxsize = memory->maxsize;
}

const guint8 *sinty_media_frame_bytes(struct media_frame *frame)
{
	return (const guint8 *)frame;
}

void sinty_media_property_bool(GObject *object, const char *prop, gboolean value)
{
	g_object_set(object, prop, value, NULL);
}

void sinty_media_property_text(GObject *object, const char *prop, const char *value)
{
	g_object_set(object, prop, value, NULL);
}

void sinty_media_property_object(GObject *object, const char *prop, GObject *value)
{
	g_object_set(object, prop, value, NULL);
}

struct media_error {
	GError *error;
	gchar *debug;
};

GstElement *sinty_media_parse_bin(const gchar *description, gboolean ghost, struct media_error *out)
{
	return gst_parse_bin_from_description(description, ghost, &out->error);
}

void sinty_media_error_literal(struct media_error *out, GQuark domain, gint code,
	const gchar *message)
{
	g_set_error_literal(&out->error, domain, code, message);
}

void sinty_media_message_error(GstMessage *message, struct media_error *out)
{
	gst_message_parse_error(message, &out->error, &out->debug);
}

void sinty_media_property_int(GObject *object, const char *prop, gint value)
{
	g_object_set(object, prop, value, NULL);
}

void sinty_media_property_long(GObject *object, const char *prop, gint64 value)
{
	g_object_set(object, prop, value, NULL);
}

void sinty_media_property_double(GObject *object, const char *prop, gdouble value)
{
	g_object_set(object, prop, value, NULL);
}

const guint8 *sinty_media_need_bytes(void *need)
{
	return need;
}

const guint8 *sinty_media_phase_bytes(void *state)
{
	return state;
}

GObject *sinty_media_get_object(GObject *owner, const gchar *prop)
{
	GObject *value = NULL;
	g_object_get(owner, prop, &value, NULL);
	return value;
}

void sinty_media_player_setup(GstElement *pipe, GCallback callback, gpointer data)
{
	g_signal_connect_data(pipe, "source-setup", callback, data, NULL, 0);
}

void sinty_media_log(GLogLevelFlags level, const gchar *message)
{
	g_log("sinty-mediad", level, "%s", message);
}

guint sinty_media_watch_listener(int fd, GIOCondition condition, GUnixFDSourceFunc callback,
	gpointer data)
{
	return g_unix_fd_add(fd, condition, callback, data);
}

GstDebugCategory *sinty_media_debug_new(void)
{
	GstDebugCategory *category = NULL;
	GST_DEBUG_CATEGORY_INIT(category, "sinty-mediad", 0, "session media service");
	return category;
}

void sinty_media_note(GstDebugCategory *category, const gchar *label, const gchar *detail)
{
	gst_debug_log(category, GST_LEVEL_INFO, "mediad/main.fn", "sinty-mediad", 0, NULL,
		"%s%s", label, detail);
}

GList *sinty_media_decoders(void)
{
	return gst_element_factory_list_get_elements(GST_ELEMENT_FACTORY_TYPE_DECODER |
		GST_ELEMENT_FACTORY_TYPE_MEDIA_VIDEO, GST_RANK_NONE);
}

GList *sinty_media_decoders_next(GList *item)
{
	return item->next;
}

gpointer sinty_media_decoders_value(GList *item)
{
	return item->data;
}

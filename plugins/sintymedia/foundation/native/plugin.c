#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <gst/base/gstpushsrc.h>

#ifndef SINTY_PLUGIN_PACKAGE
#define SINTY_PLUGIN_PACKAGE "sinty-media"
#endif
#ifndef SINTY_PLUGIN_ORIGIN
#define SINTY_PLUGIN_ORIGIN "https://sinty.dev"
#endif
#define PACKAGE "sinty-media"

typedef struct {
	GstPushSrc parent;
	void *source;
} GstSintyMediaSrc;

typedef struct {
	GstPushSrcClass parent;
} GstSintyMediaSrcClass;

struct buffer_result {
	GstBuffer *value;
};

extern void *sinty_media_source_new(void *element);
extern void sinty_media_source_free(void *source);
extern void sinty_media_source_set_text(void *source, guint id, gchar *value);
extern void sinty_media_source_set_isolated(void *source, gboolean value);
extern const gchar *sinty_media_source_text(void *source, guint id);
extern gboolean sinty_media_source_isolated(void *source);
extern gint sinty_media_source_change(void *source, void *element, gint transition);
extern gboolean sinty_media_source_negotiate(void *source);
extern GstCaps *sinty_media_source_get_caps(void *source, GstCaps *filter);
extern GstFlowReturn sinty_media_source_create(void *source, struct buffer_result *out);
extern gboolean sinty_media_source_unlock(void *source);
extern gboolean sinty_media_source_unlock_stop(void *source);

G_DEFINE_TYPE(GstSintyMediaSrc, gst_sinty_media_src, GST_TYPE_PUSH_SRC)

enum {
	SOURCE_PROPERTY = 1,
	ISOLATED_PROPERTY,
	PATH_PROPERTY,
};

static void set_property(GObject *object, guint id, const GValue *value, GParamSpec *spec)
{
	GstSintyMediaSrc *self = (GstSintyMediaSrc *)object;
	switch (id) {
	case SOURCE_PROPERTY:
	case PATH_PROPERTY:
		sinty_media_source_set_text(self->source, id, g_value_dup_string(value));
		break;
	case ISOLATED_PROPERTY:
		sinty_media_source_set_isolated(self->source, g_value_get_boolean(value));
		break;
	default:
		G_OBJECT_WARN_INVALID_PROPERTY_ID(object, id, spec);
	}
}

static void get_property(GObject *object, guint id, GValue *value, GParamSpec *spec)
{
	GstSintyMediaSrc *self = (GstSintyMediaSrc *)object;
	switch (id) {
	case SOURCE_PROPERTY:
	case PATH_PROPERTY:
		g_value_set_string(value, sinty_media_source_text(self->source, id));
		break;
	case ISOLATED_PROPERTY:
		g_value_set_boolean(value, sinty_media_source_isolated(self->source));
		break;
	default:
		G_OBJECT_WARN_INVALID_PROPERTY_ID(object, id, spec);
	}
}

static void finalize(GObject *object)
{
	GstSintyMediaSrc *self = (GstSintyMediaSrc *)object;
	sinty_media_source_free(self->source);
	G_OBJECT_CLASS(gst_sinty_media_src_parent_class)->finalize(object);
}

static GstStateChangeReturn change_state(GstElement *element, GstStateChange change)
{
	GstSintyMediaSrc *self = (GstSintyMediaSrc *)element;
	return sinty_media_source_change(self->source, element, change);
}

GstStateChangeReturn sinty_media_source_parent_change(GstElement *element, GstStateChange change)
{
	return GST_ELEMENT_CLASS(gst_sinty_media_src_parent_class)->change_state(element, change);
}

static gboolean negotiate(GstBaseSrc *base)
{
	return sinty_media_source_negotiate(((GstSintyMediaSrc *)base)->source);
}

static GstCaps *get_caps(GstBaseSrc *base, GstCaps *filter)
{
	return sinty_media_source_get_caps(((GstSintyMediaSrc *)base)->source, filter);
}

static GstFlowReturn create(GstPushSrc *push, GstBuffer **out)
{
	struct buffer_result buffer = {0};
	GstFlowReturn flow = sinty_media_source_create(((GstSintyMediaSrc *)push)->source, &buffer);
	if (flow == GST_FLOW_OK)
		*out = buffer.value;
	return flow;
}

static gboolean unlock(GstBaseSrc *base)
{
	return sinty_media_source_unlock(((GstSintyMediaSrc *)base)->source);
}

static gboolean unlock_stop(GstBaseSrc *base)
{
	return sinty_media_source_unlock_stop(((GstSintyMediaSrc *)base)->source);
}

static gboolean is_seekable(GstBaseSrc *base)
{
	(void)base;
	return FALSE;
}

static GstStaticPadTemplate src_template = GST_STATIC_PAD_TEMPLATE("src", GST_PAD_SRC,
	GST_PAD_ALWAYS, GST_STATIC_CAPS_ANY);

static void gst_sinty_media_src_class_init(GstSintyMediaSrcClass *klass)
{
	GObjectClass *object = G_OBJECT_CLASS(klass);
	object->set_property = set_property;
	object->get_property = get_property;
	object->finalize = finalize;
	GParamFlags flags = G_PARAM_READWRITE | G_PARAM_STATIC_STRINGS | GST_PARAM_MUTABLE_READY;
	g_object_class_install_property(object, SOURCE_PROPERTY, g_param_spec_string("source", "Source",
		"Pipeline description run by the media service", NULL, flags));
	g_object_class_install_property(object, ISOLATED_PROPERTY,
		g_param_spec_boolean("isolated", "Isolated",
			"Run the source in a separate process without network access", FALSE, flags));
	g_object_class_install_property(object, PATH_PROPERTY,
		g_param_spec_string("socket-path", "Socket path",
			"Media service socket, the session default when unset", NULL, flags));

	GstElementClass *element = GST_ELEMENT_CLASS(klass);
	gst_element_class_set_static_metadata(element, "Sinty media service source", "Source",
		"Receives media from the sinty-mediad session service", "Sinty OS");
	gst_element_class_add_static_pad_template(element, &src_template);
	element->change_state = change_state;
	GstBaseSrcClass *base = GST_BASE_SRC_CLASS(klass);
	base->negotiate = negotiate;
	base->get_caps = get_caps;
	base->unlock = unlock;
	base->unlock_stop = unlock_stop;
	base->is_seekable = is_seekable;
	GST_PUSH_SRC_CLASS(klass)->create = create;
}

static void gst_sinty_media_src_init(GstSintyMediaSrc *self)
{
	self->source = sinty_media_source_new(self);
}

static gboolean plugin_init(GstPlugin *plugin)
{
	return gst_element_register(plugin, "sintymediasrc", GST_RANK_NONE,
		gst_sinty_media_src_get_type());
}

GST_PLUGIN_DEFINE(1, 28, sintymedia, "Client of the sinty-mediad session media service",
	plugin_init, "1.28.2", "GPL", SINTY_PLUGIN_PACKAGE, SINTY_PLUGIN_ORIGIN)

int sinty_media_source_poll(struct pollfd *fds, nfds_t count, int limit)
{
	int n;
	do {
		n = poll(fds, count, limit);
	} while (n < 0 && errno == EINTR);
	return n;
}

int sinty_media_dup_cloexec(int fd)
{
	return fcntl(fd, F_DUPFD_CLOEXEC, 0);
}

GstPad *sinty_media_source_pad(GstBaseSrc *source)
{
	return GST_BASE_SRC_PAD(source);
}

void sinty_media_source_error(GstElement *source, GQuark domain, gint code,
	gchar *message, gchar *debug, const gchar *origin, gint line)
{
	gst_element_message_full(source, GST_MESSAGE_ERROR, domain, code, message, debug,
		"sintymediasrc.fn", origin, line);
}

void sinty_media_source_flags(GstBuffer *buffer, guint32 flags, guint64 duration)
{
	GST_BUFFER_FLAGS(buffer) |= flags;
	GST_BUFFER_DURATION(buffer) = duration;
}

void sinty_media_source_times(GstBuffer *buffer, guint64 pts, guint64 dts)
{
	GST_BUFFER_PTS(buffer) = pts;
	GST_BUFFER_DTS(buffer) = dts;
}

void sinty_media_source_release(GstBuffer *buffer, gpointer notice, GDestroyNotify callback)
{
	GQuark quark = g_quark_from_static_string("sinty-media-release");
	gst_mini_object_set_qdata(GST_MINI_OBJECT(buffer), quark, notice, callback);
}

struct media_caps_ref {
	GstCaps *value;
};

gboolean sinty_media_caps_replace(struct media_caps_ref *location, GstCaps *caps)
{
	return gst_caps_replace(&location->value, caps);
}

#include <gst/net/gstnetaddressmeta.h>
#include <gst/net/gstnetcontrolmessagemeta.h>
#include <gst/net/gstnettimepacket.h>

GType sinty_net_define_address_api(void);
GType sinty_net_define_control_api(void);
GType sinty_net_define_packet_type(void);
const GstMetaInfo *sinty_net_define_address_meta(void);
const GstMetaInfo *sinty_net_define_control_meta(void);

static GMutex info_lock;

static __attribute__((noinline, cold)) GType
cached_type(gsize *slot, GMutex *lock, GType (*define)(void))
{
	g_mutex_lock(lock);
	GType type = g_atomic_pointer_get(slot);
	if (!type) {
		type = define();
		g_atomic_pointer_set(slot, type);
	}
	g_mutex_unlock(lock);
	return type;
}

#define NET_TYPE(symbol, define)							\
GType symbol(void)									\
{											\
	static gsize type;								\
	static GMutex lock;								\
	const GType ready = g_atomic_pointer_get(&type);					\
	return ready ? ready : cached_type(&type, &lock, define);			\
}

NET_TYPE(gst_net_address_meta_api_get_type, sinty_net_define_address_api)
NET_TYPE(gst_net_control_message_meta_api_get_type, sinty_net_define_control_api)
NET_TYPE(gst_net_time_packet_get_type, sinty_net_define_packet_type)
#undef NET_TYPE

static __attribute__((noinline, cold)) const GstMetaInfo *
cached_info(const GstMetaInfo **slot, const GstMetaInfo *(*define)(void))
{
	g_mutex_lock(&info_lock);
	const GstMetaInfo *info = g_atomic_pointer_get(slot);
	if (!info) {
		info = define();
		g_atomic_pointer_set(slot, info);
	}
	g_mutex_unlock(&info_lock);
	return info;
}

const GstMetaInfo *gst_net_address_meta_get_info(void)
{
	static const GstMetaInfo *info;
	const GstMetaInfo *ready = g_atomic_pointer_get(&info);
	return ready ? ready : cached_info(&info, sinty_net_define_address_meta);
}

const GstMetaInfo *gst_net_control_message_meta_get_info(void)
{
	static const GstMetaInfo *info;
	const GstMetaInfo *ready = g_atomic_pointer_get(&info);
	return ready ? ready : cached_info(&info, sinty_net_define_control_meta);
}

GType sinty_net_register_meta_api(const char *name, const char *tag)
{
	const char *tags[] = { tag, NULL };
	return gst_meta_api_type_register(name, tags);
}

static gpointer copy_packet(gpointer packet)
{
	return gst_net_time_packet_copy(packet);
}

static void free_packet(gpointer packet)
{
	gst_net_time_packet_free(packet);
}

GType sinty_net_register_packet_type(const char *name)
{
	return g_boxed_type_register_static(g_intern_static_string(name), copy_packet, free_packet);
}

gboolean sinty_net_is_buffer(const GstBuffer *buffer)
{
	return buffer && GST_IS_BUFFER(buffer);
}

gpointer sinty_net_meta_payload(GstMeta *meta, gboolean control)
{
	if (control)
		return ((GstNetControlMessageMeta *) meta)->message;
	return ((GstNetAddressMeta *) meta)->addr;
}

void sinty_net_set_meta_payload(GstMeta *meta, gboolean control, gpointer value)
{
	if (control)
		((GstNetControlMessageMeta *) meta)->message = value;
	else
		((GstNetAddressMeta *) meta)->addr = value;
}

gboolean sinty_net_meta_transform(GstBuffer *dest, GstMeta *meta, gboolean control);

#define META_CALLBACKS(name, control, MetaType, payload)				    \
static gboolean name##_init(GstMeta *meta, gpointer params, GstBuffer *buffer)	    \
{										    \
	(void) params;								    \
	(void) buffer;								    \
	((MetaType *) meta)->payload = NULL;					    \
	return TRUE;								    \
}										    \
static void name##_free(GstMeta *meta, GstBuffer *buffer)				    \
{										    \
	(void) buffer;								    \
	MetaType *typed = (MetaType *) meta;					    \
	if (typed->payload)							    \
		g_object_unref(typed->payload);					    \
	typed->payload = NULL;							    \
}										    \
static gboolean name##_transform(GstBuffer *dest, GstMeta *meta, GstBuffer *source, \
				   GQuark type, gpointer data)			    \
{										    \
	(void) source;								    \
	(void) type;								    \
	(void) data;								    \
	return sinty_net_meta_transform(dest, meta, control);			    \
}

META_CALLBACKS(address, FALSE, GstNetAddressMeta, addr)
META_CALLBACKS(control, TRUE, GstNetControlMessageMeta, message)
#undef META_CALLBACKS

const GstMetaInfo *sinty_net_register_meta(GType api, const char *name, gboolean control)
{
	if (control)
		return gst_meta_register(api, name, sizeof(GstNetControlMessageMeta),
					 control_init, control_free, control_transform);
	return gst_meta_register(api, name, sizeof(GstNetAddressMeta),
				 address_init, address_free, address_transform);
}

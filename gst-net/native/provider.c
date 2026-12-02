#include <gst/net/gstnettimepacket.h>
#include <gst/net/gstnettimeprovider.h>
#include <gio/gio.h>

typedef struct {
	char *address;
	gint port;
	gint dscp;
	GThread *thread;
	GstObject *clock;
	gboolean active;
	GSocket *socket;
	GCancellable *cancel;
	gboolean made_cancel_fd;
} ProviderState;

typedef struct {
	GError *value;
} ReceiveFailure;

static gint provider_offset;
static GObjectClass *parent_class;
static GstDebugCategory *category;

GType sinty_net_define_provider(void);
void sinty_net_provider_init(ProviderState *);
gboolean sinty_net_provider_start(GstNetTimeProvider *, ProviderState *, GError **);
void sinty_net_provider_finish(ProviderState *);
void sinty_net_provider_properties(GObjectClass *);
void sinty_net_provider_set(ProviderState *, GObject *, guint, const GValue *, GParamSpec *);
void sinty_net_provider_get(ProviderState *, GObject *, guint, GValue *, GParamSpec *);
gpointer sinty_net_provider_thread(ProviderState *);


static ProviderState *provider_state(gpointer object)
{
	return (ProviderState *) ((GstNetTimeProvider *) object)->priv;
}

static void provider_init(GTypeInstance *instance, gpointer klass)
{
	(void) klass;
	ProviderState *state = G_STRUCT_MEMBER_P(instance, provider_offset);
	((GstNetTimeProvider *) instance)->priv = (GstNetTimeProviderPrivate *) state;
	sinty_net_provider_init(state);
}

static void provider_finalize(GObject *object)
{
	sinty_net_provider_finish(provider_state(object));
	parent_class->finalize(object);
}

static void provider_set(GObject *object, guint id, const GValue *value, GParamSpec *spec)
{
	sinty_net_provider_set(provider_state(object), object, id, value, spec);
}

static void provider_get(GObject *object, guint id, GValue *value, GParamSpec *spec)
{
	sinty_net_provider_get(provider_state(object), object, id, value, spec);
}

static void provider_class_init(gpointer klass, gpointer data)
{
	(void) data;
	GObjectClass *object = klass;
	parent_class = g_type_class_peek_parent(klass);
	g_type_class_adjust_private_offset(klass, &provider_offset);
	object->finalize = provider_finalize;
	object->set_property = provider_set;
	object->get_property = provider_get;
	sinty_net_provider_properties(object);
}

static gboolean provider_initable_init(GInitable *object, GCancellable *cancel, GError **error)
{
	(void) cancel;
	return sinty_net_provider_start((GstNetTimeProvider *) object, provider_state(object), error);
}

static void provider_interface_init(gpointer iface, gpointer data)
{
	(void) data;
	((GInitableIface *) iface)->init = provider_initable_init;
}

GType sinty_net_register_provider(const char *name, const char *debug, const char *description)
{
	const GType type = g_type_register_static_simple(GST_TYPE_OBJECT, g_intern_static_string(name),
		sizeof(GstNetTimeProviderClass), provider_class_init,
		sizeof(GstNetTimeProvider), provider_init, 0);
	provider_offset = g_type_add_instance_private(type, sizeof(ProviderState));
	category = _gst_debug_category_new(debug, 0, description);
	const GInterfaceInfo iface = { .interface_init = provider_interface_init };
	g_type_add_interface_static(type, G_TYPE_INITABLE, &iface);
	return type;
}

GType gst_net_time_provider_get_type(void)
{
	static gsize type;
	if (g_once_init_enter(&type))
		g_once_init_leave(&type, sinty_net_define_provider());
	return type;
}

GstNetTimeProvider *sinty_net_construct_provider(GstClock *clock, const char *address, gint port)
{
	return g_initable_new(GST_TYPE_NET_TIME_PROVIDER, NULL, NULL,
			      "clock", clock, "address", address, "port", port, NULL);
}

static gpointer provider_thread(gpointer state)
{
	return sinty_net_provider_thread(state);
}

GThread *sinty_net_start_provider_thread(const char *name, ProviderState *state,
					ReceiveFailure *failure)
{
	return g_thread_try_new(name, provider_thread, state, &failure->value);
}

GInetAddress *sinty_net_any_provider_address(void)
{
	return g_inet_address_new_any(G_SOCKET_FAMILY_IPV4);
}

GSocket *sinty_net_open_provider_socket(GInetAddress *address, ReceiveFailure *failure)
{
	return g_socket_new(g_inet_address_get_family(address), G_SOCKET_TYPE_DATAGRAM,
			    G_SOCKET_PROTOCOL_UDP, &failure->value);
}

gboolean sinty_net_bind_provider_socket(GSocket *socket, GSocketAddress *address,
				       ReceiveFailure *failure)
{
	return g_socket_bind(socket, address, TRUE, &failure->value);
}

gint sinty_net_wait_provider_socket(GSocket *socket, GCancellable *cancel, ReceiveFailure *failure)
{
	if (g_socket_condition_wait(socket, G_IO_IN, cancel, &failure->value))
		return 1;
	return failure->value->code == G_IO_ERROR_CANCELLED ? -1 : 0;
}

gboolean sinty_net_make_provider_pollfd(GCancellable *cancel)
{
	GPollFD pollfd;
	return g_cancellable_make_pollfd(cancel, &pollfd);
}

gint sinty_net_provider_dscp(ProviderState *state)
{
	return g_atomic_int_get(&state->dscp);
}

gboolean sinty_net_provider_active(ProviderState *state)
{
	return g_atomic_int_get(&state->active);
}

void sinty_net_set_provider_dscp(ProviderState *state, gint dscp)
{
	g_atomic_int_set(&state->dscp, dscp);
}

void sinty_net_set_provider_active(ProviderState *state, gboolean active)
{
	g_atomic_int_set(&state->active, active);
}

void sinty_net_set_provider_clock(ProviderState *state, const GValue *value)
{
	gst_object_replace(&state->clock, g_value_get_object(value));
}

static GParamFlags property_flags(gboolean construct_only)
{
	return G_PARAM_STATIC_STRINGS | G_PARAM_READWRITE |
	       (construct_only ? G_PARAM_CONSTRUCT_ONLY : 0);
}

void sinty_net_provider_int_property(GObjectClass *klass, guint id, const char *name,
				     const char *nick, const char *description,
				     gint min, gint max, gint value, gboolean construct_only)
{
	g_object_class_install_property(klass, id,
		g_param_spec_int(name, nick, description, min, max, value, property_flags(construct_only)));
}

void sinty_net_provider_address_property(GObjectClass *klass, guint id, const char *name,
					 const char *description, const char *value)
{
	g_object_class_install_property(klass, id,
		g_param_spec_string(name, name, description, value, property_flags(TRUE)));
}

void sinty_net_provider_clock_property(GObjectClass *klass, guint id, const char *name,
				       const char *nick, const char *description)
{
	g_object_class_install_property(klass, id,
		g_param_spec_object(name, nick, description, GST_TYPE_CLOCK, property_flags(TRUE)));
}

void sinty_net_provider_active_property(GObjectClass *klass, guint id, const char *name,
					const char *nick, const char *description, gboolean value)
{
	g_object_class_install_property(klass, id,
		g_param_spec_boolean(name, nick, description, value, property_flags(FALSE)));
}

void sinty_net_provider_warn_property(GObject *object, guint id, GParamSpec *spec, gint line)
{
	g_log("GStreamer-Net", G_LOG_LEVEL_WARNING,
	      "%s:%d: invalid property id %u for \"%s\" of type '%s' in '%s'",
	      "../libs/gst/net/gstnettimeprovider.c", line,
	      id, spec->name, G_PARAM_SPEC_TYPE_NAME(spec), G_OBJECT_TYPE_NAME(object));
}

void sinty_net_provider_debug(GstNetTimeProvider *provider, gint line, const char *format,
			      const char *detail)
{
	gst_debug_log(category, GST_LEVEL_ERROR, "../libs/gst/net/gstnettimeprovider.c",
		      "gst_net_time_provider_start", line, (GObject *) provider, format, detail);
}

GError *sinty_net_provider_address_error(const char *address, const char *format)
{
	return g_error_new(G_IO_ERROR, G_IO_ERROR_FAILED, format, address);
}

const char *sinty_net_provider_error_detail(const GError *error)
{
	return error->message;
}

typedef struct {
	GSocketAddress *sender;
	GError *error;
} ProviderPacket;

GstNetTimePacket *sinty_net_provider_receive(GSocket *socket, ProviderPacket *receive)
{
	return gst_net_time_packet_receive(socket, &receive->sender, &receive->error);
}

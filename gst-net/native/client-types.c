#include <gst/net/gstnetclientclock.h>
#include <gio/gio.h>

#define DEFAULT_ADDRESS "127.0.0.1"
#define DEFAULT_PORT 5637
#define MIN_UPDATE (GST_SECOND / 20)
#define RTT_WINDOW 9

typedef struct {
	char *address;
	gint port;
	gboolean ntp;
	gint dscp;
} InternalConfig;

typedef struct {
	GstSystemClock parent;
	GThread *thread;
	GSocket *socket;
	GSocketAddress *destination;
	GCancellable *cancel;
	gboolean cancel_fd;
	gboolean corrupt;
	guint64 expiration;
	guint64 limit;
	guint64 average;
	guint64 interval;
	guint64 remote_poll;
	guint64 last_remote;
	guint skipped;
	guint64 rtts[RTT_WINDOW];
	gint missing;
	InternalConfig config;
	GList *busses;
} GstNetClientInternalClock;

typedef struct {
	GstSystemClockClass parent;
} GstNetClientInternalClockClass;

struct _GstNetClientClockPrivate {
	GstClock *internal;
	guint64 limit;
	guint64 interval;
	guint64 base;
	guint64 internal_base;
	char *address;
	gint port;
	gint dscp;
	GstBus *bus;
	gboolean ntp;
	gulong synced_id;
};

typedef struct {
	GstNetClientInternalClock *clock;
	GMutex *lock;
	gboolean *corrupt;
	guint64 *last_remote;
	guint64 *limit;
	guint64 *interval;
	guint64 *remote_poll;
	guint64 *rtts;
	gint *missing;
	guint64 *average;
	guint *skipped;
	GList **busses;
	guint64 *expiration;
	void (*reverted)(GstNetClientInternalClock *);
} ClientTiming;

typedef struct {
	GstNetClientInternalClock *clock;
	GSocket *socket;
	GSocketAddress *destination;
	GCancellable *cancel;
	const gboolean *ntp;
	const gint *dscp;
	guint64 *expiration;
	guint64 *interval;
	guint64 *remote_poll;
	void (*observe)(GstNetClientInternalClock *, guint64, guint64, guint64, guint64);
	void (*fatal)(GstNetClientInternalClock *, GError *);
} ClientWire;

typedef struct {
	GstNetClientInternalClock *clock;
	char **address;
	gint port;
	GSocketAddress **destination;
	GSocket **socket;
	GCancellable **cancel;
	gboolean *cancel_fd;
	GThread **thread;
	GList **busses;
	GThreadFunc worker;
	void (*report)(GstNetClientInternalClock *, gint, const char *);
} ClientLifecycle;

typedef struct {
	const char *address;
	gint port;
	gboolean corrupt;
} CacheClock;

typedef struct {
	guint64 limit;
	guint64 interval;
	gint dscp;
	GList *busses;
} CacheSettings;

typedef struct {
	const char *address;
	gint port;
	gboolean ntp;
	GstClock **internal;
	gulong *synced_id;
} CacheClient;

void sinty_net_observe_client(const ClientTiming *, guint64, guint64, guint64, guint64);
void sinty_net_run_client_wire(const ClientWire *);
void sinty_net_finish_client(const ClientLifecycle *);
void sinty_net_internal_client_init(InternalConfig *, const ClientTiming *);
void sinty_net_internal_client_set(InternalConfig *, GObject *, guint, const GValue *, GParamSpec *);
void sinty_net_internal_client_get(InternalConfig *, GObject *, guint, GValue *, GParamSpec *);
void sinty_net_internal_client_construct(const ClientLifecycle *, gboolean *);
void sinty_net_public_client_init(GstNetClientClockPrivate *);
void sinty_net_public_client_finish(GstNetClientClockPrivate *);
void sinty_net_public_client_set(GstNetClientClockPrivate *, GObject *, guint, const GValue *, GParamSpec *);
void sinty_net_public_client_get(GstNetClientClockPrivate *, GObject *, guint, GValue *, GParamSpec *);
GstClockTime sinty_net_public_client_time(const GstNetClientClockPrivate *);
void sinty_net_attach_client_cache(GstNetClientClock *, const CacheClient *);
void sinty_net_detach_client_cache(GstNetClientClock *, const CacheClient *);

static GstDebugCategory *category;
static const char file[] = "../libs/gst/net/gstnetclientclock.c";

G_DEFINE_TYPE_WITH_CODE(GstNetClientInternalClock, sinty_net_internal_clock,
			GST_TYPE_SYSTEM_CLOCK,
			category = _gst_debug_category_new("netclock", 0, "Network client clock"))
G_DEFINE_TYPE_WITH_CODE(GstNetClientClock, gst_net_client_clock, GST_TYPE_SYSTEM_CLOCK,
			G_ADD_PRIVATE(GstNetClientClock);
			(void) sinty_net_internal_clock_get_type())
G_DEFINE_TYPE(GstNtpClock, gst_ntp_clock, GST_TYPE_NET_CLIENT_CLOCK)

static void reverted_clock(GstNetClientInternalClock *clock)
{
	gst_debug_log(category, GST_LEVEL_ERROR, file,
		      "gst_net_client_internal_clock_observe_times", 650, G_OBJECT(clock),
		      "Remote clock time reverted, mark clock invalid");
}

static ClientTiming client_timing(GstNetClientInternalClock *clock)
{
	return (ClientTiming) {
		.clock = clock,
		.lock = GST_OBJECT_GET_LOCK(clock),
		.corrupt = &clock->corrupt,
		.last_remote = &clock->last_remote,
		.limit = &clock->limit,
		.interval = &clock->interval,
		.remote_poll = &clock->remote_poll,
		.rtts = clock->rtts,
		.missing = &clock->missing,
		.average = &clock->average,
		.skipped = &clock->skipped,
		.busses = &clock->busses,
		.expiration = &clock->expiration,
		.reverted = reverted_clock,
	};
}

static void wire_observe(GstNetClientInternalClock *clock, guint64 l1, guint64 r1,
			 guint64 r2, guint64 l2)
{
	const ClientTiming timing = client_timing(clock);
	sinty_net_observe_client(&timing, l1, r1, r2, l2);
}

static void wire_fatal(GstNetClientInternalClock *clock, GError *error)
{
	gst_debug_log(category, GST_LEVEL_ERROR, file, "gst_net_client_internal_clock_thread",
		      784, G_OBJECT(clock), "fatal receive error: %s", error->message);
}

static gpointer client_worker(gpointer data)
{
	GstNetClientInternalClock *clock = data;
	const ClientWire wire = {
		.clock = clock,
		.socket = clock->socket,
		.destination = clock->destination,
		.cancel = clock->cancel,
		.ntp = &clock->config.ntp,
		.dscp = &clock->config.dscp,
		.expiration = &clock->expiration,
		.interval = &clock->interval,
		.remote_poll = &clock->remote_poll,
		.observe = wire_observe,
		.fatal = wire_fatal,
	};
	sinty_net_run_client_wire(&wire);
	return NULL;
}

static void lifecycle_diagnostic(GstNetClientInternalClock *clock, gint line, const char *detail)
{
	const char *start = "gst_net_client_internal_clock_start";
	const char *finish = "gst_net_client_internal_clock_finalize";
	const char *format;
	switch (line) {
	case 926: format = "socket_new() failed: %s"; break;
	case 933: format = "bind failed: %s"; break;
	case 941: format = "get_local_address() failed: %s"; break;
	case 957: format = "could not create thread: %s"; break;
	case 949:
		gst_debug_log(category, GST_LEVEL_ERROR, file, start, line, G_OBJECT(clock),
			      "resolving '%s' failed: %s", clock->config.address, detail);
		return;
	case 258:
		gst_debug_log(category, GST_LEVEL_ERROR, file, finish, line, G_OBJECT(clock),
			      "Failed to close socket");
		return;
	case 263:
		g_log("GStreamer-Net", G_LOG_LEVEL_WARNING, "%s:%d:%s: runtime check failed: (%s)",
		      file, line, finish, "self->busses == NULL");
		return;
	default:
		g_assert_not_reached();
		return;
	}
	gst_debug_log(category, GST_LEVEL_ERROR, file, start, line, G_OBJECT(clock), format, detail);
}

static ClientLifecycle client_lifecycle(GstNetClientInternalClock *clock)
{
	return (ClientLifecycle) {
		.clock = clock,
		.address = &clock->config.address,
		.port = clock->config.port,
		.destination = &clock->destination,
		.socket = &clock->socket,
		.cancel = &clock->cancel,
		.cancel_fd = &clock->cancel_fd,
		.thread = &clock->thread,
		.busses = &clock->busses,
		.worker = client_worker,
		.report = lifecycle_diagnostic,
	};
}

static void internal_constructed(GObject *object)
{
	GstNetClientInternalClock *clock = (GstNetClientInternalClock *) object;
	G_OBJECT_CLASS(sinty_net_internal_clock_parent_class)->constructed(object);
	const ClientLifecycle lifecycle = client_lifecycle(clock);
	sinty_net_internal_client_construct(&lifecycle, &clock->corrupt);
}

static void internal_finalize(GObject *object)
{
	const ClientLifecycle lifecycle = client_lifecycle((GstNetClientInternalClock *) object);
	sinty_net_finish_client(&lifecycle);
	G_OBJECT_CLASS(sinty_net_internal_clock_parent_class)->finalize(object);
}

static void internal_set(GObject *object, guint id, const GValue *value, GParamSpec *spec)
{
	sinty_net_internal_client_set(&((GstNetClientInternalClock *) object)->config,
				      object, id, value, spec);
}

static void internal_get(GObject *object, guint id, GValue *value, GParamSpec *spec)
{
	sinty_net_internal_client_get(&((GstNetClientInternalClock *) object)->config,
				      object, id, value, spec);
}

static void endpoint_properties(GObjectClass *object, GParamFlags flags)
{
	g_object_class_install_property(object, 1, g_param_spec_string("address", "address",
		"The IP address of the machine providing a time server", DEFAULT_ADDRESS, flags));
	g_object_class_install_property(object, 2, g_param_spec_int("port", "port",
		"The port on which the remote server is listening", 0, 65535, DEFAULT_PORT, flags));
}

static void sinty_net_internal_clock_init(GstNetClientInternalClock *clock)
{
	GST_OBJECT_FLAG_SET(clock, GST_CLOCK_FLAG_NEEDS_STARTUP_SYNC);
	const ClientTiming timing = client_timing(clock);
	sinty_net_internal_client_init(&clock->config, &timing);
}

static void sinty_net_internal_clock_class_init(GstNetClientInternalClockClass *klass)
{
	GObjectClass *object = G_OBJECT_CLASS(klass);
	const GParamFlags flags = G_PARAM_READWRITE | G_PARAM_CONSTRUCT | G_PARAM_STATIC_STRINGS;
	object->constructed = internal_constructed;
	object->finalize = internal_finalize;
	object->set_property = internal_set;
	object->get_property = internal_get;
	endpoint_properties(object, flags);
	g_object_class_install_property(object, 8, g_param_spec_boolean("is-ntp", "Is NTP",
		"The clock is using the NTPv4 protocol", FALSE, flags));
}

static CacheClient cache_client(GstNetClientClockPrivate *state)
{
	return (CacheClient) {
		.address = state->address,
		.port = state->port,
		.ntp = state->ntp,
		.internal = &state->internal,
		.synced_id = &state->synced_id,
	};
}

void sinty_net_read_cache_clock(GstNetClientInternalClock *clock, CacheClock *result)
{
	*result = (CacheClock) {clock->config.address, clock->config.port, clock->corrupt};
}

void sinty_net_read_cache_member(GstNetClientClock *client, CacheSettings *result)
{
	GstNetClientClockPrivate *state = client->priv;
	GST_OBJECT_LOCK(client);
	*result = (CacheSettings) {
		state->limit, state->interval, state->dscp,
		state->bus ? gst_object_ref(state->bus) : NULL,
	};
	GST_OBJECT_UNLOCK(client);
}

void sinty_net_apply_cache_settings(GstNetClientInternalClock *clock, const CacheSettings *settings)
{
	GST_OBJECT_LOCK(clock);
	GList *previous = clock->busses;
	clock->busses = settings->busses;
	clock->limit = settings->limit;
	clock->interval = settings->interval;
	g_atomic_int_set(&clock->config.dscp, settings->dscp);
	GST_OBJECT_UNLOCK(clock);
	g_list_free_full(previous, gst_object_unref);
}

void sinty_net_clear_cache_busses(GstNetClientInternalClock *clock)
{
	GST_OBJECT_LOCK(clock);
	GList *previous = clock->busses;
	clock->busses = NULL;
	GST_OBJECT_UNLOCK(clock);
	g_list_free_full(previous, gst_object_unref);
}

gpointer sinty_net_allocate_internal_clock(const char *address, gint port, gboolean ntp)
{
	return gst_object_ref_sink(g_object_new(sinty_net_internal_clock_get_type(),
		"address", address, "port", port, "is-ntp", ntp, NULL));
}

static void client_constructed(GObject *object)
{
	GstNetClientClock *clock = GST_NET_CLIENT_CLOCK(object);
	G_OBJECT_CLASS(gst_net_client_clock_parent_class)->constructed(object);
	const CacheClient member = cache_client(clock->priv);
	sinty_net_attach_client_cache(clock, &member);
}

static void client_finalize(GObject *object)
{
	GstNetClientClock *clock = GST_NET_CLIENT_CLOCK(object);
	GstNetClientClockPrivate *state = clock->priv;
	const CacheClient member = cache_client(state);
	sinty_net_detach_client_cache(clock, &member);
	sinty_net_public_client_finish(state);
	G_OBJECT_CLASS(gst_net_client_clock_parent_class)->finalize(object);
}

static void client_set(GObject *object, guint id, const GValue *value, GParamSpec *spec)
{
	sinty_net_public_client_set(GST_NET_CLIENT_CLOCK(object)->priv, object, id, value, spec);
}

static void client_get(GObject *object, guint id, GValue *value, GParamSpec *spec)
{
	sinty_net_public_client_get(GST_NET_CLIENT_CLOCK(object)->priv, object, id, value, spec);
}

static GstClockTime client_internal_time(GstClock *clock)
{
	return sinty_net_public_client_time(((GstNetClientClock *) clock)->priv);
}

static void gst_net_client_clock_init(GstNetClientClock *clock)
{
	clock->priv = gst_net_client_clock_get_instance_private(clock);
	GST_OBJECT_FLAG_SET(clock, GST_CLOCK_FLAG_CAN_SET_MASTER | GST_CLOCK_FLAG_NEEDS_STARTUP_SYNC);
	sinty_net_public_client_init(clock->priv);
}

static void gst_net_client_clock_class_init(GstNetClientClockClass *klass)
{
	GObjectClass *object = G_OBJECT_CLASS(klass);
	const GParamFlags rw = G_PARAM_READWRITE | G_PARAM_STATIC_STRINGS;
	object->constructed = client_constructed;
	object->finalize = client_finalize;
	object->set_property = client_set;
	object->get_property = client_get;
	GST_CLOCK_CLASS(klass)->get_internal_time = client_internal_time;
	endpoint_properties(object, rw | G_PARAM_CONSTRUCT);
	g_object_class_install_property(object, 5, g_param_spec_object("bus", "bus",
		"A GstBus on which to send clock status information", GST_TYPE_BUS, rw));
	g_object_class_install_property(object, 3, g_param_spec_uint64("round-trip-limit", "round-trip limit",
		"Maximum tolerable round-trip interval for packets, in nanoseconds (0 = no limit)",
		0, GST_CLOCK_TIME_NONE, GST_SECOND, rw));
	g_object_class_install_property(object, 4,
		g_param_spec_uint64("minimum-update-interval", "minimum update interval",
		"Minimum polling interval for packets, in nanoseconds(0 = no limit)",
		0, GST_CLOCK_TIME_NONE, MIN_UPDATE, rw));
	g_object_class_install_property(object, 6, g_param_spec_uint64("base-time", "Base Time",
		"Initial time that is reported before synchronization", 0, GST_CLOCK_TIME_NONE, 0,
		rw | G_PARAM_CONSTRUCT_ONLY));
	g_object_class_install_property(object, 7, g_param_spec_object("internal-clock", "Internal Clock",
		"Internal clock that directly slaved to the remote clock", GST_TYPE_CLOCK,
		G_PARAM_READABLE | G_PARAM_STATIC_STRINGS));
	g_object_class_install_property(object, 9, g_param_spec_int("qos-dscp", "QoS diff srv code point",
		"Quality of Service, differentiated services code point (-1 default)", -1, 63, -1, rw));
}

static void gst_ntp_clock_init(GstNtpClock *clock)
{
	GST_NET_CLIENT_CLOCK(clock)->priv->ntp = TRUE;
}

static void gst_ntp_clock_class_init(GstNtpClockClass *klass)
{
	(void) klass;
}

#include <gst/gst.h>
#include <gio/gio.h>

typedef struct {
	GError *value;
} ReceiveFailure;

GError **sinty_net_client_error_slot(ReceiveFailure *failure)
{
	return &failure->value;
}

gint sinty_net_wait_client_socket(GSocket *socket, gint64 micros, GCancellable *cancel,
				     ReceiveFailure *failure)
{
	if (g_socket_condition_timed_wait(socket, G_IO_IN, micros, cancel, &failure->value))
		return 1;
	if (failure->value->code == G_IO_ERROR_CANCELLED)
		return -1;
	return failure->value->code == G_IO_ERROR_TIMED_OUT ? 0 : -2;
}

gint sinty_net_client_atomic(const gint *value)
{
	return g_atomic_int_get(value);
}

typedef struct {
	guint64 internal;
	guint64 external;
	guint64 numerator;
	guint64 denominator;
} ClientCalibration;

typedef struct {
	gboolean synchronised;
	guint64 rtt;
	guint64 average;
	guint64 local;
	guint64 remote;
	gint64 discontinuity;
	guint64 minimum;
	guint64 maximum;
	gint64 minimum_error;
	gint64 maximum_error;
	guint64 sent;
	guint64 received;
	double score;
	guint64 timeout;
	ClientCalibration calibration;
	gint64 offset;
} ClientStats;

void sinty_net_get_client_calibration(GstClock *clock, ClientCalibration *value)
{
	gst_clock_get_calibration(clock, &value->internal, &value->external,
				  &value->numerator, &value->denominator);
}

gboolean sinty_net_client_observation(GstClock *clock, guint64 local, guint64 remote,
				      ClientStats *stats, ClientCalibration *value)
{
	return gst_clock_add_observation_unapplied(clock, local, remote, &stats->score, &value->internal,
						    &value->external, &value->numerator,
						    &value->denominator);
}

guint64 sinty_net_truncate_client_timeout(double timeout)
{
	return (guint64) timeout;
}

void sinty_net_publish_client_stats(GstObject *clock, GList *busses, const ClientStats *stats)
{
	const ClientCalibration *calibration = &stats->calibration;
	GstStructure *structure = gst_structure_new("gst-netclock-statistics",
		"synchronised", G_TYPE_BOOLEAN, stats->synchronised,
		"rtt", G_TYPE_UINT64, stats->rtt, "rtt-average", G_TYPE_UINT64, stats->average,
		"local", G_TYPE_UINT64, stats->local, "remote", G_TYPE_UINT64, stats->remote,
		"discontinuity", G_TYPE_INT64, stats->discontinuity,
		"remote-min-estimate", G_TYPE_UINT64, stats->minimum,
		"remote-max-estimate", G_TYPE_UINT64, stats->maximum,
		"remote-min-error", G_TYPE_INT64, stats->minimum_error,
		"remote-max-error", G_TYPE_INT64, stats->maximum_error,
		"request-send", G_TYPE_UINT64, stats->sent,
		"request-receive", G_TYPE_UINT64, stats->received,
		"r-squared", G_TYPE_DOUBLE, stats->score, "timeout", G_TYPE_UINT64, stats->timeout,
		"internal-time", G_TYPE_UINT64, calibration->internal,
		"external-time", G_TYPE_UINT64, calibration->external,
		"rate-num", G_TYPE_UINT64, calibration->numerator,
		"rate-den", G_TYPE_UINT64, calibration->denominator,
		"rate", G_TYPE_DOUBLE, (double) calibration->numerator / (double) calibration->denominator,
		"local-clock-offset", G_TYPE_INT64, stats->offset, NULL);
	GstMessage *message = gst_message_new_element(clock, structure);
	for (GList *bus = busses; bus; bus = bus->next)
		gst_bus_post(bus->data, gst_message_ref(message));
	gst_message_unref(message);
}

GList *sinty_net_resolve_client_address(GResolver *resolver, const char *address,
				      ReceiveFailure *failure)
{
	return g_resolver_lookup_by_name(resolver, address, NULL, &failure->value);
}

gpointer sinty_net_first_client_address(const GList *addresses)
{
	return addresses->data;
}

GInetAddress *sinty_net_any_client_address(GSocket *socket)
{
	return g_inet_address_new_any(g_socket_get_family(socket));
}

GThread *sinty_net_launch_client(const char *name, GThreadFunc worker, gpointer clock,
				ReceiveFailure *failure)
{
	return g_thread_try_new(name, worker, clock, &failure->value);
}

typedef struct {
	GstClock *clock;
	GList *members;
	GstClockID removal;
} ClientCache;

static GList *client_caches;
static GMutex client_cache_mutex;

GList **sinty_net_client_caches(void)
{
	return &client_caches;
}

GMutex *sinty_net_client_cache_mutex(void)
{
	return &client_cache_mutex;
}

GMutex *sinty_net_client_object_mutex(GstObject *object)
{
	return GST_OBJECT_GET_LOCK(object);
}

ClientCache *sinty_net_new_client_cache(void)
{
	return g_new0(ClientCache, 1);
}

void sinty_net_free_client_cache(ClientCache *cache)
{
	g_free(cache);
}

ClientCache *sinty_net_client_cache_entry(const GList *node)
{
	return node->data;
}

gpointer sinty_net_client_list_data(const GList *node)
{
	return node->data;
}

GList *sinty_net_client_list_next(const GList *node)
{
	return node->next;
}

GList *sinty_net_prepend_client_cache(GList *list, ClientCache *cache)
{
	return g_list_prepend(list, cache);
}

GList *sinty_net_remove_client_cache(GList *list, ClientCache *cache)
{
	return g_list_remove(list, cache);
}

void sinty_net_expire_client_cache(GstClockID id);

static gboolean client_cache_elapsed(GstClock *clock, GstClockTime time,
				     GstClockID id, gpointer data)
{
	(void) clock;
	(void) time;
	(void) data;
	sinty_net_expire_client_cache(id);
	return TRUE;
}

GstClockReturn sinty_net_schedule_client_cache(GstClockID id)
{
	return gst_clock_id_wait_async(id, client_cache_elapsed, NULL, NULL);
}

static void client_sync_changed(GstClock *clock, gboolean synced, GstClock *client)
{
	(void) clock;
	gst_clock_set_synced(client, synced);
}

gulong sinty_net_connect_client_sync(GstClock *clock, GstClock *client)
{
	return g_signal_connect(clock, "synced", G_CALLBACK(client_sync_changed), client);
}

void sinty_net_mark_cached_clock(GstClock *clock)
{
	GST_OBJECT_FLAG_SET(clock, GST_OBJECT_FLAG_MAY_BE_LEAKED);
}

GstClock *sinty_net_new_client_object(GType type, const char *name, const char *address,
				    gint port, GstClockTime base)
{
	GstClock *clock = g_object_new(type, "name", name, "address", address,
				      "port", port, "base-time", base, NULL);
	gst_object_ref_sink(clock);
	return clock;
}

void sinty_net_client_warn_property(GObject *owner, guint id, GParamSpec *spec, gint line)
{
	g_log("GStreamer-Net", G_LOG_LEVEL_WARNING, "%s:%d: invalid property id %u for \"%s\" of type '%s' in '%s'",
		  "../libs/gst/net/gstnetclientclock.c", line, id, spec->name,
		  G_PARAM_SPEC_TYPE_NAME(spec), G_OBJECT_TYPE_NAME(owner));
}

void sinty_net_client_assertion(const char *function, const char *expression)
{
	g_return_if_fail_warning("GStreamer-Net", function, expression);
}

void sinty_net_client_set_atomic(gint *slot, gint value)
{
	g_atomic_int_set(slot, value);
}

void sinty_net_client_warn_start(GstObject *clock)
{
	g_log("GStreamer-Net", G_LOG_LEVEL_WARNING, "failed to start clock '%s'", GST_OBJECT_NAME(clock));
}

gboolean sinty_net_client_get_mode(gint *slot)
{
	return g_atomic_int_get(slot);
}

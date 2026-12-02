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

gint sinty_net_client_dscp(const gint *dscp)
{
	return g_atomic_int_get(dscp);
}

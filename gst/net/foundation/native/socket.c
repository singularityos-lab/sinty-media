#include <gst/net/gstnettimepacket.h>

GstNetTimePacket *sinty_net_allocate_packet(void)
{
	return g_new0(GstNetTimePacket, 1);
}

gboolean sinty_net_would_block(const GError *error)
{
	return error->code == G_IO_ERROR_WOULD_BLOCK;
}

void sinty_net_short_packet(GError **error, gssize size, gsize expected)
{
	g_set_error(error, G_IO_ERROR, G_IO_ERROR_INVALID_DATA,
		    "short time packet (%d < %d)", (int) size, (int) expected);
}

void sinty_net_ntp_version_error(GError **error, GQuark domain, gint version)
{
	g_set_error(error, domain, 0, "Invalid NTP version %d", version);
}

void sinty_net_ntp_kiss_error(GError **error, GQuark domain, gint kind, const char *code)
{
	const char *format = kind == 1 ? "Kiss-o'-Death denied '%s'" :
			     kind == 2 ? "Kiss-o'-Death '%s'" : "Kiss-o'-Death unknown '%s'";
	g_set_error(error, domain, kind, format, code);
}

void sinty_net_free_bytes(guint8 *data)
{
	g_free(data);
}

typedef struct {
	GError *value;
} ReceiveFailure;

gssize sinty_net_socket_receive(GSocket *socket, GSocketAddress **source, guint8 *data,
			       gsize size, ReceiveFailure *failure)
{
	return g_socket_receive_from(socket, source, (char *) data, size, NULL, &failure->value);
}

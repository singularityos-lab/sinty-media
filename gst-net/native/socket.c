#include <gst/net/gstnettimepacket.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <string.h>

GstNetTimePacket *sinty_net_allocate_packet(void)
{
	return g_new0(GstNetTimePacket, 1);
}

G_STATIC_ASSERT(sizeof(GstNetTimePacket) == GST_NET_TIME_PACKET_SIZE);

void sinty_net_translate_time_packet(GstNetTimePacket *dest, const GstNetTimePacket *source,
				     gboolean little_endian);

GstNetTimePacket *gst_net_time_packet_new(const guint8 *buffer)
{
	GstNetTimePacket *packet = g_new(GstNetTimePacket, 1);
	if (buffer)
		memcpy(packet, buffer, sizeof(*packet));
	sinty_net_translate_time_packet(packet, buffer ? packet : NULL,
					 G_BYTE_ORDER == G_LITTLE_ENDIAN);
	return packet;
}

void gst_net_time_packet_free(GstNetTimePacket *packet)
{
	g_free(packet);
}

guint8 *gst_net_time_packet_serialize(const GstNetTimePacket *packet)
{
	GstNetTimePacket *buffer = g_new(GstNetTimePacket, 1);
	sinty_net_translate_time_packet(buffer, packet, G_BYTE_ORDER == G_LITTLE_ENDIAN);
	return (guint8 *) buffer;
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

gboolean sinty_net_socket_is_ipv6(GSocket *socket)
{
	return g_socket_get_family(socket) == G_SOCKET_FAMILY_IPV6;
}

int sinty_net_set_ipv4_tos(int fd, int tos)
{
	return setsockopt(fd, IPPROTO_IP, IP_TOS, &tos, sizeof(tos));
}

int sinty_net_set_ipv6_class(int fd, int tos)
{
	return setsockopt(fd, IPPROTO_IPV6, IPV6_TCLASS, &tos, sizeof(tos));
}

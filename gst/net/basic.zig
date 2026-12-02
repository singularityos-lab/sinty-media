const std = @import("std");
const c = @import("../c.zig").c;

comptime {
    @import("../abi.zig").check(@This());
}

pub const DOMAIN = "GStreamer-Net";

pub fn that(ok: bool, comptime func: []const u8, comptime expr: []const u8) bool {
    if (!ok) c.g_log(DOMAIN, c.G_LOG_LEVEL_CRITICAL, "%s: assertion '%s' failed", @as([*c]const u8, func ++ ""), @as([*c]const u8, expr ++ ""));
    return ok;
}

pub const NONE: u64 = std.math.maxInt(u64);
pub const SECOND: u64 = 1_000_000_000;

const Packet = c.GstNetTimePacket;
pub const NTP_SIZE = 48;

pub extern fn gst_net_time_packet_new([*c]const u8) [*c]Packet;
pub extern fn gst_net_time_packet_free([*c]Packet) void;
pub extern fn gst_net_time_packet_copy([*c]const Packet) [*c]Packet;
pub extern fn gst_net_time_packet_serialize([*c]const Packet) [*c]u8;
pub extern fn gst_net_time_packet_receive(?*c.GSocket, [*c]?*c.GSocketAddress, [*c][*c]c.GError) [*c]Packet;
pub extern fn gst_net_time_packet_send([*c]const Packet, ?*c.GSocket, ?*c.GSocketAddress, [*c][*c]c.GError) c.gboolean;

extern fn sinty_net_receive_bytes(?*c.GSocket, [*c]?*c.GSocketAddress, [*c][*c]c.GError, [*]u8, usize) isize;
extern fn sinty_net_send_bytes(?*c.GSocket, ?*c.GSocketAddress, [*c]u8, usize, [*c][*c]c.GError) c.gboolean;

pub fn receive(sock: ?*c.GSocket, src: [*c]?*c.GSocketAddress, err: [*c][*c]c.GError, buf: []u8) isize {
    return sinty_net_receive_bytes(sock, src, err, buf.ptr, buf.len);
}

pub fn sendTo(sock: ?*c.GSocket, dest: ?*c.GSocketAddress, data: [*c]u8, size: usize, err: [*c][*c]c.GError) bool {
    return sinty_net_send_bytes(sock, dest, data, size, err) != 0;
}

pub extern fn gst_net_utils_set_socket_tos(?*c.GSocket, c.gint) c.gboolean;

pub const Ntp = extern struct {
    origin: u64 = 0,
    receive: u64 = 0,
    transmit: u64 = 0,
    poll: u64 = 0,
};

pub const NTP_WRONG_VERSION = 0;
pub const NTP_KOD_DENY = 1;
pub const NTP_KOD_RATE = 2;
pub const NTP_KOD_UNKNOWN = 3;

extern fn sinty_net_ntp_quark() c.GQuark;
extern fn sinty_net_parse_ntp([*]const u8, [*c][*c]c.GError, *Ntp) c.gboolean;
extern fn sinty_net_serialize_ntp(*const Ntp) [*c]u8;

pub fn ntpQuark() c.GQuark {
    return sinty_net_ntp_quark();
}

pub fn ntpParse(b: [*]const u8, err: [*c][*c]c.GError) ?Ntp {
    var packet: Ntp = undefined;
    if (sinty_net_parse_ntp(b, err, &packet) == 0) return null;
    return packet;
}

pub fn ntpSerialize(p: Ntp) [*c]u8 {
    return sinty_net_serialize_ntp(&p);
}

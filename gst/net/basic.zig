const std = @import("std");
const c = @import("../c.zig").c;
const gtype = @import("../gtype.zig");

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

var addr_api: gtype.Once = .{};
var ctl_api: gtype.Once = .{};
var packet_once: gtype.Once = .{};
var addr_info: ?*const c.GstMetaInfo = null;
var ctl_info: ?*const c.GstMetaInfo = null;
var info_lock: gtype.Lock = .{};

fn isBuffer(b: anytype) bool {
    if (b == null) return false;
    const m: *c.GstMiniObject = @ptrCast(@alignCast(b));
    return m.type == c.gst_buffer_get_type();
}

fn addrInit(m: [*c]c.GstMeta, _: c.gpointer, _: [*c]c.GstBuffer) callconv(.c) c.gboolean {
    const n: *c.GstNetAddressMeta = @ptrCast(@alignCast(m));
    n.addr = null;
    return 1;
}

fn addrTransform(dst: [*c]c.GstBuffer, m: [*c]c.GstMeta, _: [*c]c.GstBuffer, _: c.GQuark, _: c.gpointer) callconv(.c) c.gboolean {
    const n: *c.GstNetAddressMeta = @ptrCast(@alignCast(m));
    return @intFromBool(gst_buffer_add_net_address_meta(dst, n.addr) != null);
}

fn addrFree(m: [*c]c.GstMeta, _: [*c]c.GstBuffer) callconv(.c) void {
    const n: *c.GstNetAddressMeta = @ptrCast(@alignCast(m));
    if (n.addr != null) c.g_object_unref(n.addr);
    n.addr = null;
}

pub export fn gst_net_address_meta_api_get_type() c.GType {
    return addr_api.get(struct {
        var tags = [_][*c]const u8{ "origin", null };
        fn f() c.GType {
            return c.gst_meta_api_type_register("GstNetAddressMetaAPI", @ptrCast(&tags));
        }
    }.f);
}

pub export fn gst_net_address_meta_get_info() [*c]const c.GstMetaInfo {
    info_lock.lock();
    defer info_lock.unlock();
    if (addr_info == null) addr_info = c.gst_meta_register(gst_net_address_meta_api_get_type(), "GstNetAddressMeta", @sizeOf(c.GstNetAddressMeta), addrInit, addrFree, addrTransform);
    return addr_info;
}

pub export fn gst_buffer_add_net_address_meta(b: [*c]c.GstBuffer, addr: ?*c.GSocketAddress) [*c]c.GstNetAddressMeta {
    if (!that(isBuffer(b), "gst_buffer_add_net_address_meta", "GST_IS_BUFFER (buffer)")) return null;
    if (!that(gtype.instanceOf(addr, c.g_socket_address_get_type()), "gst_buffer_add_net_address_meta", "G_IS_SOCKET_ADDRESS (addr)")) return null;
    const m: [*c]c.GstNetAddressMeta = @ptrCast(@alignCast(c.gst_buffer_add_meta(b, gst_net_address_meta_get_info(), null)));
    m.*.addr = @ptrCast(@alignCast(c.g_object_ref(addr)));
    return m;
}

pub export fn gst_buffer_get_net_address_meta(b: [*c]c.GstBuffer) [*c]c.GstNetAddressMeta {
    return @ptrCast(@alignCast(c.gst_buffer_get_meta(b, gst_net_address_meta_api_get_type())));
}

fn ctlInit(m: [*c]c.GstMeta, _: c.gpointer, _: [*c]c.GstBuffer) callconv(.c) c.gboolean {
    const n: *c.GstNetControlMessageMeta = @ptrCast(@alignCast(m));
    n.message = null;
    return 1;
}

fn ctlTransform(dst: [*c]c.GstBuffer, m: [*c]c.GstMeta, _: [*c]c.GstBuffer, _: c.GQuark, _: c.gpointer) callconv(.c) c.gboolean {
    const n: *c.GstNetControlMessageMeta = @ptrCast(@alignCast(m));
    return @intFromBool(gst_buffer_add_net_control_message_meta(dst, n.message) != null);
}

fn ctlFree(m: [*c]c.GstMeta, _: [*c]c.GstBuffer) callconv(.c) void {
    const n: *c.GstNetControlMessageMeta = @ptrCast(@alignCast(m));
    if (n.message != null) c.g_object_unref(n.message);
    n.message = null;
}

pub export fn gst_net_control_message_meta_api_get_type() c.GType {
    return ctl_api.get(struct {
        var tags = [_][*c]const u8{ "origin", null };
        fn f() c.GType {
            return c.gst_meta_api_type_register("GstNetControlMessageMetaAPI", @ptrCast(&tags));
        }
    }.f);
}

pub export fn gst_net_control_message_meta_get_info() [*c]const c.GstMetaInfo {
    info_lock.lock();
    defer info_lock.unlock();
    if (ctl_info == null) ctl_info = c.gst_meta_register(gst_net_control_message_meta_api_get_type(), "GstNetControlMessageMeta", @sizeOf(c.GstNetControlMessageMeta), ctlInit, ctlFree, ctlTransform);
    return ctl_info;
}

pub export fn gst_buffer_add_net_control_message_meta(b: [*c]c.GstBuffer, msg: ?*c.GSocketControlMessage) [*c]c.GstNetControlMessageMeta {
    if (!that(isBuffer(b), "gst_buffer_add_net_control_message_meta", "GST_IS_BUFFER (buffer)")) return null;
    if (!that(gtype.instanceOf(msg, c.g_socket_control_message_get_type()), "gst_buffer_add_net_control_message_meta", "G_IS_SOCKET_CONTROL_MESSAGE (message)")) return null;
    const m: [*c]c.GstNetControlMessageMeta = @ptrCast(@alignCast(c.gst_buffer_add_meta(b, gst_net_control_message_meta_get_info(), null)));
    m.*.message = @ptrCast(@alignCast(c.g_object_ref(msg)));
    return m;
}

fn copyBoxed(p: c.gconstpointer) callconv(.c) c.gpointer {
    return gst_net_time_packet_copy(@ptrCast(@alignCast(p)));
}

fn freeBoxed(p: c.gpointer) callconv(.c) void {
    gst_net_time_packet_free(@ptrCast(@alignCast(p)));
}

pub export fn gst_net_time_packet_get_type() c.GType {
    return packet_once.get(struct {
        fn f() c.GType {
            return gtype.boxed(c.g_intern_static_string("GstNetTimePacket"), copyBoxed, freeBoxed);
        }
    }.f);
}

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

pub export fn gst_net_utils_set_socket_tos(sock: ?*c.GSocket, dscp: c.gint) c.gboolean {
    var ret: c.gboolean = 0;
    const fd = c.g_socket_get_fd(sock);
    var tos: c_int = (dscp & 0x3f) << 2;
    if (c.setsockopt(fd, c.IPPROTO_IP, c.IP_TOS, &tos, @sizeOf(c_int)) >= 0) ret = 1;
    if (c.g_socket_get_family(sock) == c.G_SOCKET_FAMILY_IPV6) {
        if (c.setsockopt(fd, c.IPPROTO_IPV6, c.IPV6_TCLASS, &tos, @sizeOf(c_int)) >= 0) ret = 1;
    }
    return ret;
}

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

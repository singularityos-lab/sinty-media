const std = @import("std");
const c = @import("../c.zig").c;
const gtype = @import("../gtype.zig");
const basic = @import("basic.zig");

comptime {
    @import("../abi.zig").check(@This());
}

const NONE = basic.NONE;
const SECOND = basic.SECOND;
const FILE = "../libs/gst/net/gstnetclientclock.c";
const DEFAULT_ADDRESS = "127.0.0.1";
const DEFAULT_PORT = 5637;
const MIN_UPDATE = SECOND / 20;
const WINDOW = 9;

const Internal = extern struct {
    clock: c.GstSystemClock,
    thread: ?*c.GThread,
    socket: ?*c.GSocket,
    servaddr: ?*c.GSocketAddress,
    cancel: ?*c.GCancellable,
    made_cancel_fd: c.gboolean,
    marked_corrupted: c.gboolean,
    timeout_expiration: u64,
    roundtrip_limit: u64,
    rtt_avg: u64,
    minimum_update_interval: u64,
    last_remote_poll_interval: u64,
    last_remote_time: u64,
    skipped_updates: c.guint,
    last_rtts: [WINDOW]u64,
    last_rtts_missing: c.gint,
    address: [*c]u8,
    port: c.gint,
    is_ntp: c.gboolean,
    qos_dscp: c.gint,
    busses: [*c]c.GList,
};

const InternalClass = extern struct {
    parent: c.GstSystemClockClass,
};

const Client = c.GstNetClientClock;

const Priv = extern struct {
    internal_clock: [*c]c.GstClock,
    roundtrip_limit: u64,
    minimum_update_interval: u64,
    base_time: u64,
    internal_base_time: u64,
    address: [*c]u8,
    port: c.gint,
    qos_dscp: c.gint,
    bus: [*c]c.GstBus,
    is_ntp: c.gboolean,
    synced_id: c.gulong,
};

var internal_once: gtype.Once = .{};
var client_once: gtype.Once = .{};
var ntp_once: gtype.Once = .{};
var internal_parent: ?*c.GObjectClass = null;
var client_parent: ?*c.GObjectClass = null;
var client_offset: c.gint = 0;
var cat: ?*c.GstDebugCategory = null;

fn obj(p: anytype) *c.GstObject {
    return @ptrCast(@alignCast(p));
}

fn lock(p: anytype) void {
    c.g_mutex_lock(&obj(p).lock);
}

fn unlock(p: anytype) void {
    c.g_mutex_unlock(&obj(p).lock);
}

fn clk(p: anytype) [*c]c.GstClock {
    return @ptrCast(@alignCast(p));
}

fn warnInvalid(o: [*c]c.GObject, id: c.guint, spec: [*c]c.GParamSpec, line: c_int) void {
    c.g_log(basic.DOMAIN, c.G_LOG_LEVEL_WARNING, "%s:%d: invalid %s id %u for \"%s\" of type '%s' in '%s'", FILE, line, "property", id, spec.*.name, c.g_type_name(spec.*.g_type_instance.g_class.*.g_type), c.g_type_name(o.*.g_type_instance.g_class.*.g_type));
}

fn logErr(o: anytype, comptime func: [:0]const u8, line: c_int, comptime fmt: [:0]const u8, args: anytype) void {
    @call(.auto, c.gst_debug_log, .{ cat, @as(c.GstDebugLevel, c.GST_LEVEL_ERROR), FILE, func.ptr, line, @as([*c]c.GObject, @ptrCast(@alignCast(o))), fmt.ptr } ++ args);
}

fn internalInit(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    const s: *Internal = @ptrCast(@alignCast(inst));
    obj(s).flags |= c.GST_CLOCK_FLAG_NEEDS_STARTUP_SYNC;
    s.port = DEFAULT_PORT;
    s.address = c.g_strdup(DEFAULT_ADDRESS);
    s.is_ntp = 0;
    s.qos_dscp = -1;
    _ = c.gst_clock_set_timeout(clk(s), SECOND);
    s.thread = null;
    s.servaddr = null;
    s.rtt_avg = NONE;
    s.roundtrip_limit = SECOND;
    s.minimum_update_interval = MIN_UPDATE;
    s.last_remote_poll_interval = NONE;
    s.skipped_updates = 0;
    s.last_rtts_missing = WINDOW;
    s.marked_corrupted = 0;
}

fn internalFinalize(o: [*c]c.GObject) callconv(.c) void {
    const s: *Internal = @ptrCast(@alignCast(o));
    const lifecycle = clientLifecycle(s);
    sinty_net_finish_client(&lifecycle);
    internal_parent.?.finalize.?(o);
}

fn internalSet(o: [*c]c.GObject, id: c.guint, v: [*c]const c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const s: *Internal = @ptrCast(@alignCast(o));
    switch (id) {
        1 => {
            lock(s);
            c.g_free(s.address);
            s.address = c.g_value_dup_string(v);
            if (s.address == null) s.address = c.g_strdup(DEFAULT_ADDRESS);
            unlock(s);
        },
        2 => {
            lock(s);
            s.port = c.g_value_get_int(v);
            unlock(s);
        },
        8 => {
            lock(s);
            @atomicStore(c.gboolean, &s.is_ntp, c.g_value_get_boolean(v), .seq_cst);
            unlock(s);
        },
        else => warnInvalid(o, id, spec, 295),
    }
}

fn internalGet(o: [*c]c.GObject, id: c.guint, v: [*c]c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const s: *Internal = @ptrCast(@alignCast(o));
    switch (id) {
        1 => {
            lock(s);
            c.g_value_set_string(v, s.address);
            unlock(s);
        },
        2 => c.g_value_set_int(v, s.port),
        8 => c.g_value_set_boolean(v, @atomicLoad(c.gboolean, &s.is_ntp, .seq_cst)),
        else => warnInvalid(o, id, spec, 319),
    }
}

fn internalConstructed(o: [*c]c.GObject) callconv(.c) void {
    const s: *Internal = @ptrCast(@alignCast(o));
    internal_parent.?.constructed.?(o);
    const lifecycle = clientLifecycle(s);
    if (sinty_net_start_client(&lifecycle) == 0) {
        c.g_log(basic.DOMAIN, c.G_LOG_LEVEL_WARNING, "failed to start clock '%s'", obj(s).name);
        s.marked_corrupted = 1;
    }
}

const ClientTiming = extern struct {
    clock: *Internal,
    lock: *c.GMutex,
    corrupt: *c.gboolean,
    last_remote: *u64,
    limit: *u64,
    min_interval: *u64,
    remote_poll: *u64,
    rtts: *u64,
    missing: *c.gint,
    average: *u64,
    skipped: *c.guint,
    busses: *[*c]c.GList,
    expiration: *u64,
    reverted: *const fn (*Internal) callconv(.c) void,
};

extern fn sinty_net_observe_client(*const ClientTiming, u64, u64, u64, u64) void;

fn revertedClock(s: *Internal) callconv(.c) void {
    logErr(s, "gst_net_client_internal_clock_observe_times", 650, "Remote clock time reverted, mark clock invalid", .{});
}

const ClientWire = extern struct {
    clock: *Internal,
    socket: ?*c.GSocket,
    destination: ?*c.GSocketAddress,
    cancel: ?*c.GCancellable,
    ntp: *const c.gboolean,
    dscp: *const c.gint,
    expiration: *u64,
    min_interval: *u64,
    remote_poll: *u64,
    observe: *const fn (*Internal, u64, u64, u64, u64) callconv(.c) void,
    fatal: *const fn (*Internal, [*c]c.GError) callconv(.c) void,
};

extern fn sinty_net_run_client_wire(*const ClientWire) void;

fn wireObserve(s: *Internal, l1: u64, r1: u64, r2: u64, l2: u64) callconv(.c) void {
    const timing: ClientTiming = .{
        .clock = s,
        .lock = &obj(s).lock,
        .corrupt = &s.marked_corrupted,
        .last_remote = &s.last_remote_time,
        .limit = &s.roundtrip_limit,
        .min_interval = &s.minimum_update_interval,
        .remote_poll = &s.last_remote_poll_interval,
        .rtts = &s.last_rtts[0],
        .missing = &s.last_rtts_missing,
        .average = &s.rtt_avg,
        .skipped = &s.skipped_updates,
        .busses = &s.busses,
        .expiration = &s.timeout_expiration,
        .reverted = revertedClock,
    };
    sinty_net_observe_client(&timing, l1, r1, r2, l2);
}

fn wireFatal(s: *Internal, err: [*c]c.GError) callconv(.c) void {
    logErr(s, "gst_net_client_internal_clock_thread", 784, "fatal receive error: %s", .{err.*.message});
}

fn internalThread(data: c.gpointer) callconv(.c) c.gpointer {
    const s: *Internal = @ptrCast(@alignCast(data));
    const wire: ClientWire = .{
        .clock = s,
        .socket = s.socket,
        .destination = s.servaddr,
        .cancel = s.cancel,
        .ntp = &s.is_ntp,
        .dscp = &s.qos_dscp,
        .expiration = &s.timeout_expiration,
        .min_interval = &s.minimum_update_interval,
        .remote_poll = &s.last_remote_poll_interval,
        .observe = wireObserve,
        .fatal = wireFatal,
    };
    sinty_net_run_client_wire(&wire);
    return null;
}

const ClientLifecycle = extern struct {
    clock: *Internal,
    address: *[*c]u8,
    port: c.gint,
    destination: *?*c.GSocketAddress,
    socket: *?*c.GSocket,
    cancel: *?*c.GCancellable,
    cancel_fd: *c.gboolean,
    thread: *?*c.GThread,
    busses: *[*c]c.GList,
    worker: *const fn (c.gpointer) callconv(.c) c.gpointer,
    report: *const fn (*Internal, c.gint, [*c]const u8) callconv(.c) void,
};

extern fn sinty_net_start_client(*const ClientLifecycle) c.gboolean;
extern fn sinty_net_finish_client(*const ClientLifecycle) void;

fn clientLifecycle(s: *Internal) ClientLifecycle {
    return .{
        .clock = s,
        .address = &s.address,
        .port = s.port,
        .destination = &s.servaddr,
        .socket = &s.socket,
        .cancel = &s.cancel,
        .cancel_fd = &s.made_cancel_fd,
        .thread = &s.thread,
        .busses = &s.busses,
        .worker = internalThread,
        .report = lifecycleDiagnostic,
    };
}

fn lifecycleDiagnostic(s: *Internal, line: c.gint, detail: [*c]const u8) callconv(.c) void {
    const start = "gst_net_client_internal_clock_start";
    switch (line) {
        926 => logErr(s, start, 926, "socket_new() failed: %s", .{detail}),
        933 => logErr(s, start, 933, "bind failed: %s", .{detail}),
        941 => logErr(s, start, 941, "get_local_address() failed: %s", .{detail}),
        949 => logErr(s, start, 949, "resolving '%s' failed: %s", .{ s.address, detail }),
        957 => logErr(s, start, 957, "could not create thread: %s", .{detail}),
        258 => logErr(s, "gst_net_client_internal_clock_finalize", 258, "Failed to close socket", .{}),
        263 => c.g_log(basic.DOMAIN, c.G_LOG_LEVEL_WARNING, "%s:%d:%s: runtime check failed: (%s)", FILE, line, "gst_net_client_internal_clock_finalize", "self->busses == NULL"),
        else => unreachable,
    }
}

fn internalClassInit(k: c.gpointer, _: c.gpointer) callconv(.c) void {
    internal_parent = @ptrCast(@alignCast(c.g_type_class_peek_parent(k)));
    const gc: *c.GObjectClass = @ptrCast(@alignCast(k));
    gc.finalize = internalFinalize;
    gc.get_property = internalGet;
    gc.set_property = internalSet;
    gc.constructed = internalConstructed;
    const f = c.G_PARAM_READWRITE | c.G_PARAM_CONSTRUCT | c.G_PARAM_STATIC_STRINGS;
    c.g_object_class_install_property(gc, 1, c.g_param_spec_string("address", "address", "The IP address of the machine providing a time server", DEFAULT_ADDRESS, f));
    c.g_object_class_install_property(gc, 2, c.g_param_spec_int("port", "port", "The port on which the remote server is listening", 0, 65535, DEFAULT_PORT, f));
    c.g_object_class_install_property(gc, 8, c.g_param_spec_boolean("is-ntp", "Is NTP", "The clock is using the NTPv4 protocol", 0, f));
}

fn internalType() c.GType {
    return internal_once.get(struct {
        fn f() c.GType {
            const t = gtype.object(c.gst_system_clock_get_type, "GstNetClientInternalClock", InternalClass, Internal, internalClassInit, internalInit, 0);
            cat = c._gst_debug_category_new("netclock", 0, "Network client clock");
            return t;
        }
    }.f);
}

fn priv(s: anytype) *Priv {
    const p: [*]u8 = @ptrCast(s);
    return @ptrCast(@alignCast(p + @as(usize, @bitCast(@as(isize, client_offset)))));
}

fn clientInit(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    const s: *Client = @ptrCast(@alignCast(inst));
    s.priv = @ptrCast(priv(s));
    const p = priv(s);
    obj(s).flags |= c.GST_CLOCK_FLAG_CAN_SET_MASTER | c.GST_CLOCK_FLAG_NEEDS_STARTUP_SYNC;
    p.port = DEFAULT_PORT;
    p.address = c.g_strdup(DEFAULT_ADDRESS);
    p.qos_dscp = -1;
    p.roundtrip_limit = SECOND;
    p.minimum_update_interval = MIN_UPDATE;
    const sys = c.gst_system_clock_obtain();
    p.base_time = 0;
    p.internal_base_time = c.gst_clock_get_time(sys);
    c.gst_object_unref(sys);
}

const CacheClock = extern struct {
    address: [*c]const u8,
    port: c.gint,
    corrupt: c.gboolean,
};

const CacheSettings = extern struct {
    limit: u64,
    interval: u64,
    dscp: c.gint,
    busses: c.gpointer,
};

const CacheClient = extern struct {
    address: [*c]const u8,
    port: c.gint,
    ntp: c.gboolean,
    internal: *[*c]c.GstClock,
    synced_id: *c.gulong,
};

extern fn sinty_net_attach_client_cache(*Client, *const CacheClient) void;
extern fn sinty_net_detach_client_cache(*Client, *const CacheClient) void;
extern fn sinty_net_refresh_client_cache([*c]c.GstClock) void;

fn cacheClient(p: *Priv) CacheClient {
    return .{
        .address = p.address,
        .port = p.port,
        .ntp = p.is_ntp,
        .internal = &p.internal_clock,
        .synced_id = &p.synced_id,
    };
}

export fn sinty_net_read_cache_clock(clock: *Internal, result: *CacheClock) void {
    result.* = .{ .address = clock.address, .port = clock.port, .corrupt = clock.marked_corrupted };
}

export fn sinty_net_read_cache_member(client: *Client, result: *CacheSettings) void {
    const p = priv(client);
    lock(client);
    defer unlock(client);
    result.* = .{
        .limit = p.roundtrip_limit,
        .interval = p.minimum_update_interval,
        .dscp = p.qos_dscp,
        .busses = if (p.bus != null) c.gst_object_ref(p.bus) else null,
    };
}

export fn sinty_net_apply_cache_settings(clock: *Internal, settings: *const CacheSettings) void {
    lock(clock);
    const previous = clock.busses;
    clock.busses = @ptrCast(@alignCast(settings.busses));
    clock.roundtrip_limit = settings.limit;
    clock.minimum_update_interval = settings.interval;
    @atomicStore(c.gint, &clock.qos_dscp, settings.dscp, .seq_cst);
    unlock(clock);
    c.g_list_free_full(previous, c.gst_object_unref);
}

export fn sinty_net_clear_cache_busses(clock: *Internal) void {
    lock(clock);
    const previous = clock.busses;
    clock.busses = null;
    unlock(clock);
    c.g_list_free_full(previous, c.gst_object_unref);
}

export fn sinty_net_allocate_internal_clock(address: [*c]const u8, port: c.gint, ntp: c.gboolean) c.gpointer {
    const clock = c.g_object_new(internalType(), "address", address, "port", port, "is-ntp", ntp, @as(?*anyopaque, null));
    return c.gst_object_ref_sink(clock);
}

fn clientFinalize(o: [*c]c.GObject) callconv(.c) void {
    const s: *Client = @ptrCast(@alignCast(o));
    const p = priv(s);
    const member = cacheClient(p);
    sinty_net_detach_client_cache(s, &member);
    c.g_free(p.address);
    p.address = null;
    if (p.bus != null) c.gst_object_unref(p.bus);
    p.bus = null;
    client_parent.?.finalize.?(o);
}

fn clientSet(o: [*c]c.GObject, id: c.guint, v: [*c]const c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const s: *Client = @ptrCast(@alignCast(o));
    const p = priv(s);
    var update = false;
    switch (id) {
        1 => {
            lock(s);
            c.g_free(p.address);
            p.address = c.g_value_dup_string(v);
            if (p.address == null) p.address = c.g_strdup(DEFAULT_ADDRESS);
            unlock(s);
        },
        2 => {
            lock(s);
            p.port = c.g_value_get_int(v);
            unlock(s);
        },
        3 => {
            lock(s);
            p.roundtrip_limit = c.g_value_get_uint64(v);
            unlock(s);
            update = true;
        },
        4 => {
            lock(s);
            p.minimum_update_interval = c.g_value_get_uint64(v);
            unlock(s);
            update = true;
        },
        5 => {
            lock(s);
            if (p.bus != null) c.gst_object_unref(p.bus);
            p.bus = @ptrCast(@alignCast(c.g_value_dup_object(v)));
            unlock(s);
            update = true;
        },
        6 => {
            p.base_time = c.g_value_get_uint64(v);
            const sys = c.gst_system_clock_obtain();
            p.internal_base_time = c.gst_clock_get_time(sys);
            c.gst_object_unref(sys);
        },
        9 => {
            lock(s);
            p.qos_dscp = c.g_value_get_int(v);
            unlock(s);
            update = true;
        },
        else => warnInvalid(o, id, spec, 1295),
    }
    if (update) sinty_net_refresh_client_cache(p.internal_clock);
}

fn clientGet(o: [*c]c.GObject, id: c.guint, v: [*c]c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const s: *Client = @ptrCast(@alignCast(o));
    const p = priv(s);
    switch (id) {
        1 => {
            lock(s);
            c.g_value_set_string(v, p.address);
            unlock(s);
        },
        2 => c.g_value_set_int(v, p.port),
        3 => {
            lock(s);
            c.g_value_set_uint64(v, p.roundtrip_limit);
            unlock(s);
        },
        4 => {
            lock(s);
            c.g_value_set_uint64(v, p.minimum_update_interval);
            unlock(s);
        },
        5 => {
            lock(s);
            c.g_value_set_object(v, p.bus);
            unlock(s);
        },
        6 => c.g_value_set_uint64(v, p.base_time),
        7 => c.g_value_set_object(v, p.internal_clock),
        9 => {
            lock(s);
            c.g_value_set_int(v, p.qos_dscp);
            unlock(s);
        },
        else => warnInvalid(o, id, spec, 1356),
    }
}

fn clientConstructed(o: [*c]c.GObject) callconv(.c) void {
    const s: *Client = @ptrCast(@alignCast(o));
    const p = priv(s);
    client_parent.?.constructed.?(o);
    const member = cacheClient(p);
    sinty_net_attach_client_cache(s, &member);
}

fn clientInternalTime(k: [*c]c.GstClock) callconv(.c) c.GstClockTime {
    const p = priv(k);
    if (p.internal_clock == null) return p.base_time;
    if (c.gst_clock_is_synced(p.internal_clock) == 0) {
        const now = c.gst_clock_get_internal_time(p.internal_clock);
        return c.gst_clock_adjust_with_calibration(p.internal_clock, now, p.internal_base_time, p.base_time, 1, 1);
    }
    return c.gst_clock_get_time(p.internal_clock);
}

fn clientClassInit(k: c.gpointer, _: c.gpointer) callconv(.c) void {
    client_parent = @ptrCast(@alignCast(c.g_type_class_peek_parent(k)));
    c.g_type_class_adjust_private_offset(k, &client_offset);
    const gc: *c.GObjectClass = @ptrCast(@alignCast(k));
    gc.finalize = clientFinalize;
    gc.get_property = clientGet;
    gc.set_property = clientSet;
    gc.constructed = clientConstructed;
    const ss = c.G_PARAM_STATIC_STRINGS;
    const ctor = c.G_PARAM_READWRITE | c.G_PARAM_CONSTRUCT | ss;
    const rw = c.G_PARAM_READWRITE | ss;
    c.g_object_class_install_property(gc, 1, c.g_param_spec_string("address", "address", "The IP address of the machine providing a time server", DEFAULT_ADDRESS, ctor));
    c.g_object_class_install_property(gc, 2, c.g_param_spec_int("port", "port", "The port on which the remote server is listening", 0, 65535, DEFAULT_PORT, ctor));
    c.g_object_class_install_property(gc, 5, c.g_param_spec_object("bus", "bus", "A GstBus on which to send clock status information", c.gst_bus_get_type(), rw));
    c.g_object_class_install_property(gc, 3, c.g_param_spec_uint64("round-trip-limit", "round-trip limit", "Maximum tolerable round-trip interval for packets, in nanoseconds (0 = no limit)", 0, NONE, SECOND, rw));
    c.g_object_class_install_property(gc, 4, c.g_param_spec_uint64("minimum-update-interval", "minimum update interval", "Minimum polling interval for packets, in nanoseconds(0 = no limit)", 0, NONE, MIN_UPDATE, rw));
    c.g_object_class_install_property(gc, 6, c.g_param_spec_uint64("base-time", "Base Time", "Initial time that is reported before synchronization", 0, NONE, 0, c.G_PARAM_READWRITE | c.G_PARAM_CONSTRUCT_ONLY | ss));
    c.g_object_class_install_property(gc, 7, c.g_param_spec_object("internal-clock", "Internal Clock", "Internal clock that directly slaved to the remote clock", c.gst_clock_get_type(), c.G_PARAM_READABLE | ss));
    c.g_object_class_install_property(gc, 9, c.g_param_spec_int("qos-dscp", "QoS diff srv code point", "Quality of Service, differentiated services code point (-1 default)", -1, 63, -1, rw));
    const cc: *c.GstClockClass = @ptrCast(@alignCast(k));
    cc.get_internal_time = clientInternalTime;
}

pub export fn gst_net_client_clock_get_type() c.GType {
    return client_once.get(struct {
        fn f() c.GType {
            const t = gtype.object(c.gst_system_clock_get_type, "GstNetClientClock", c.GstNetClientClockClass, Client, clientClassInit, clientInit, 0);
            client_offset = c.g_type_add_instance_private(t, @sizeOf(Priv));
            _ = internalType();
            return t;
        }
    }.f);
}

fn checkNew(comptime F: []const u8, addr: [*c]const u8, port: c.gint, base: u64) bool {
    if (!basic.that(addr != null, F, "remote_address != NULL")) return false;
    if (!basic.that(port > 0, F, "remote_port > 0")) return false;
    if (!basic.that(port <= 65535, F, "remote_port <= G_MAXUINT16")) return false;
    return basic.that(base != NONE, F, "base_time != GST_CLOCK_TIME_NONE");
}

pub export fn gst_net_client_clock_new(name: [*c]const u8, addr: [*c]const u8, port: c.gint, base: c.GstClockTime) [*c]c.GstClock {
    if (!checkNew("gst_net_client_clock_new", addr, port, base)) return null;
    const r = c.g_object_new(gst_net_client_clock_get_type(), "name", name, "address", addr, "port", port, "base-time", base, @as(?*anyopaque, null));
    _ = c.gst_object_ref_sink(r);
    return @ptrCast(@alignCast(r));
}

fn ntpInit(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    priv(inst).is_ntp = 1;
}

fn ntpClassInit(_: c.gpointer, _: c.gpointer) callconv(.c) void {}

pub export fn gst_ntp_clock_get_type() c.GType {
    return ntp_once.get(struct {
        fn f() c.GType {
            return gtype.object(gst_net_client_clock_get_type, "GstNtpClock", c.GstNtpClockClass, c.GstNtpClock, ntpClassInit, ntpInit, 0);
        }
    }.f);
}

pub export fn gst_ntp_clock_new(name: [*c]const u8, addr: [*c]const u8, port: c.gint, base: c.GstClockTime) [*c]c.GstClock {
    if (!checkNew("gst_ntp_clock_new", addr, port, base)) return null;
    const r = c.g_object_new(gst_ntp_clock_get_type(), "name", name, "address", addr, "port", port, "base-time", base, @as(?*anyopaque, null));
    _ = c.gst_object_ref_sink(r);
    return @ptrCast(@alignCast(r));
}

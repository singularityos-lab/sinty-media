const std = @import("std");
const c = @import("../c.zig").c;
const gtype = @import("../gtype.zig");
const check = @import("check.zig");

comptime {
    @import("../abi.zig").check(@This());
}

const Source = c.GstControlSource;
const Timed = c.GstTimedValueControlSource;
const NONE: u64 = std.math.maxInt(u64);
const NAN = std.math.nan(f64);

var timed_parent: ?*c.GObjectClass = null;
var lfo_parent: ?*c.GObjectClass = null;
var interp_offset: c.gint = 0;
var trigger_offset: c.gint = 0;
var lfo_offset: c.gint = 0;

const VALUE_CHANGED = 0;
const VALUE_ADDED = 1;
const VALUE_REMOVED = 2;
var signals: [3]c.guint = .{ 0, 0, 0 };

const Series = extern struct {
    sequence: ?*c.GSequence,
    count: usize,
    cache: *c.gboolean,
};

const TimedStore = extern struct {
    object: *Timed,
    lock: *c.GMutex,
    sequence: *?*c.GSequence,
    count: *c.gint,
    cache: *c.gboolean,
    changed: c.guint,
    added: c.guint,
    removed: c.guint,
};

extern fn sinty_controller_set_point(*const TimedStore, u64, f64) void;
extern fn sinty_controller_set_list(*const TimedStore, [*c]const c.GSList) c.gboolean;
extern fn sinty_controller_unset_point(*const TimedStore, u64) c.gboolean;
extern fn sinty_controller_clear_locked(*const TimedStore) void;
extern fn sinty_controller_clear_points(*const TimedStore) void;
extern fn sinty_controller_get_all(*const TimedStore) [*c]c.GList;
extern fn sinty_controller_list_points(*const TimedStore, [*c]c.gsize) [*c]c.GstTimedValue;
extern fn sinty_controller_find_point(?*c.GSequence, u64) ?*c.GSequenceIter;
extern fn sinty_controller_interpolate_sample(*const Series, c.gint, u64, [*c]f64) c.gboolean;
extern fn sinty_controller_interpolate_array(*const Series, c.gint, u64, u64, c.guint, [*c]f64, f64) c.gboolean;
extern fn sinty_controller_trigger_sample(?*c.GSequence, i64, u64, [*c]f64, f64) c.gboolean;
extern fn sinty_controller_trigger_array(?*c.GSequence, i64, u64, u64, c.guint, [*c]f64, f64) c.gboolean;
extern fn sinty_controller_lfo_sample(c.gint, *Lfo, *c.GMutex, *const LfoPriv, u64, [*c]f64) c.gboolean;
extern fn sinty_controller_lfo_array(c.gint, *Lfo, *c.GMutex, *const LfoPriv, u64, u64, c.guint, [*c]f64) c.gboolean;

extern fn gst_interpolation_mode_get_type() c.GType;
extern fn gst_lfo_waveform_get_type() c.GType;
extern fn gst_timed_value_control_source_get_type() c.GType;
extern fn sinty_controller_install_interpolation_properties(*c.GObjectClass, c.GType) void;
extern fn sinty_controller_install_trigger_properties(*c.GObjectClass) void;
extern fn sinty_controller_install_lfo_properties(*c.GObjectClass, c.GType) void;

fn isTimed(p: anytype) bool {
    return gtype.instanceOf(p, gst_timed_value_control_source_get_type());
}

fn src(s: *Timed) *Source {
    return @ptrCast(s);
}

fn timedStore(s: *Timed) TimedStore {
    return .{
        .object = s,
        .lock = &s.lock,
        .sequence = &s.values,
        .count = &s.nvalues,
        .cache = &s.valid_cache,
        .changed = signals[VALUE_CHANGED],
        .added = signals[VALUE_ADDED],
        .removed = signals[VALUE_REMOVED],
    };
}

fn reset(s: *Timed) void {
    src(s).get_value = null;
    src(s).get_value_array = null;
    const store = timedStore(s);
    sinty_controller_clear_locked(&store);
}

pub export fn gst_timed_value_control_source_find_control_point_iter(s: [*c]Timed, ts: c.GstClockTime) ?*c.GSequenceIter {
    return sinty_controller_find_point(s.*.values, ts);
}

pub export fn gst_timed_value_control_source_set(s: [*c]Timed, ts: c.GstClockTime, value: c.gdouble) c.gboolean {
    if (!check.that(isTimed(s), "gst_timed_value_control_source_set", "GST_IS_TIMED_VALUE_CONTROL_SOURCE (self)")) return 0;
    if (!check.that(ts != NONE, "gst_timed_value_control_source_set", "GST_CLOCK_TIME_IS_VALID (timestamp)")) return 0;
    const store = timedStore(s);
    sinty_controller_set_point(&store, ts, value);
    return 1;
}

pub export fn gst_timed_value_control_source_set_from_list(s: [*c]Timed, list: [*c]const c.GSList) c.gboolean {
    if (!check.that(isTimed(s), "gst_timed_value_control_source_set_from_list", "GST_IS_TIMED_VALUE_CONTROL_SOURCE (self)")) return 0;
    const store = timedStore(s);
    return sinty_controller_set_list(&store, list);
}

pub export fn gst_timed_value_control_source_unset(s: [*c]Timed, ts: c.GstClockTime) c.gboolean {
    if (!check.that(isTimed(s), "gst_timed_value_control_source_unset", "GST_IS_TIMED_VALUE_CONTROL_SOURCE (self)")) return 0;
    if (!check.that(ts != NONE, "gst_timed_value_control_source_unset", "GST_CLOCK_TIME_IS_VALID (timestamp)")) return 0;
    const store = timedStore(s);
    return sinty_controller_unset_point(&store, ts);
}

pub export fn gst_timed_value_control_source_unset_all(s: [*c]Timed) void {
    if (!check.that(isTimed(s), "gst_timed_value_control_source_unset_all", "GST_IS_TIMED_VALUE_CONTROL_SOURCE (self)")) return;
    const store = timedStore(s);
    sinty_controller_clear_points(&store);
}

pub export fn gst_timed_value_control_source_get_all(s: [*c]Timed) [*c]c.GList {
    if (!check.that(isTimed(s), "gst_timed_value_control_source_get_all", "GST_IS_TIMED_VALUE_CONTROL_SOURCE (self)")) return null;
    const store = timedStore(s);
    return sinty_controller_get_all(&store);
}

pub export fn gst_timed_value_control_source_list_control_points(s: [*c]Timed, n: [*c]c.gsize) [*c]c.GstTimedValue {
    if (!check.that(isTimed(s), "gst_timed_value_control_source_list_control_points", "GST_IS_TIMED_VALUE_CONTROL_SOURCE (self)")) return null;
    if (!check.that(n != null, "gst_timed_value_control_source_list_control_points", "n_control_points != NULL")) return null;
    const store = timedStore(s);
    return sinty_controller_list_points(&store, n);
}

pub export fn gst_timed_value_control_source_get_count(s: [*c]Timed) c.gint {
    if (!check.that(isTimed(s), "gst_timed_value_control_source_get_count", "GST_IS_TIMED_VALUE_CONTROL_SOURCE (self)")) return 0;
    return s.*.nvalues;
}

pub export fn gst_timed_value_control_invalidate_cache(s: [*c]Timed) void {
    if (!check.that(isTimed(s), "gst_timed_value_control_invalidate_cache", "GST_IS_TIMED_VALUE_CONTROL_SOURCE (self)")) return;
    s.*.valid_cache = 0;
}

pub export fn sinty_controller_timed_instance_init(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    const s: *Timed = @ptrCast(@alignCast(inst));
    c.g_mutex_init(&s.lock);
}

fn timedFinalize(o: [*c]c.GObject) callconv(.c) void {
    const s: *Timed = @ptrCast(@alignCast(o));
    c.g_mutex_lock(&s.lock);
    reset(s);
    c.g_mutex_unlock(&s.lock);
    c.g_mutex_clear(&s.lock);
    timed_parent.?.finalize.?(o);
}

extern fn sinty_controller_register_timed_signals(c.GType, *[3]c.guint) void;

pub export fn sinty_controller_timed_class_init(k: c.gpointer, _: c.gpointer) callconv(.c) void {
    timed_parent = @ptrCast(@alignCast(c.g_type_class_peek_parent(k)));
    const gc: *c.GObjectClass = @ptrCast(@alignCast(k));
    const t = @as(*c.GTypeClass, @ptrCast(@alignCast(k))).g_type;
    sinty_controller_register_timed_signals(t, &signals);
    gc.finalize = timedFinalize;
}

const Mode = enum { none, linear, cubic, mono };

fn series(s: *Timed) Series {
    return .{ .sequence = s.values, .count = @intCast(s.nvalues), .cache = &s.valid_cache };
}

fn Interp(comptime mode: Mode) type {
    return struct {
        fn get(cs: [*c]Source, ts: c.GstClockTime, value: [*c]c.gdouble) callconv(.c) c.gboolean {
            const s: *Timed = @ptrCast(cs);
            c.g_mutex_lock(&s.lock);
            defer c.g_mutex_unlock(&s.lock);
            const state = series(s);
            return sinty_controller_interpolate_sample(&state, @intFromEnum(mode), ts, value);
        }

        fn array(cs: [*c]Source, ts: c.GstClockTime, interval: c.GstClockTime, n: c.guint, values: [*c]c.gdouble) callconv(.c) c.gboolean {
            const s: *Timed = @ptrCast(cs);
            c.g_mutex_lock(&s.lock);
            defer c.g_mutex_unlock(&s.lock);
            const state = series(s);
            return sinty_controller_interpolate_array(&state, @intFromEnum(mode), ts, interval, n, values, NAN);
        }
    };
}

const InterpPriv = extern struct { mode: c.GstInterpolationMode };

fn interpPriv(s: anytype) *InterpPriv {
    const p: [*]u8 = @ptrCast(s);
    return @ptrCast(@alignCast(p + @as(usize, @bitCast(@as(isize, interp_offset)))));
}

const SourceCallbacks = extern struct {
    sample: c.GstControlSourceGetValue,
    array: c.GstControlSourceGetValueArray,
};

comptime {
    if (@offsetOf(Source, "get_value_array") - @offsetOf(Source, "get_value") !=
        @offsetOf(SourceCallbacks, "array")) @compileError("Unexpected control source callback layout");
}

const InterpolationSetup = extern struct {
    object: *Timed,
    lock: *c.GMutex,
    mode: *c.GstInterpolationMode,
    callbacks: *SourceCallbacks,
};

const interpolation_callbacks = [_]SourceCallbacks{
    .{ .sample = Interp(.none).get, .array = Interp(.none).array },
    .{ .sample = Interp(.linear).get, .array = Interp(.linear).array },
    .{ .sample = Interp(.cubic).get, .array = Interp(.cubic).array },
    .{ .sample = Interp(.mono).get, .array = Interp(.mono).array },
};

extern fn sinty_controller_configure_interpolation(*const InterpolationSetup, [*]const SourceCallbacks, c.gint) void;

fn setMode(s: *c.GstInterpolationControlSource, mode: c.gint) void {
    const t: *Timed = @ptrCast(s);
    const setup: InterpolationSetup = .{
        .object = t,
        .lock = &t.lock,
        .mode = &interpPriv(s).mode,
        .callbacks = @ptrCast(&src(t).get_value),
    };
    sinty_controller_configure_interpolation(&setup, &interpolation_callbacks, mode);
}

pub export fn sinty_controller_interp_instance_init(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    const s: *c.GstInterpolationControlSource = @ptrCast(@alignCast(inst));
    s.priv = @ptrCast(interpPriv(s));
    setMode(s, c.GST_INTERPOLATION_MODE_NONE);
}

fn interpSet(o: [*c]c.GObject, id: c.guint, v: [*c]const c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const s: *c.GstInterpolationControlSource = @ptrCast(@alignCast(o));
    if (id == 1) {
        setMode(s, c.g_value_get_enum(v));
    } else check.warnInvalid(o, id, spec, "../libs/gst/controller/gstinterpolationcontrolsource.c", 706);
}

fn interpGet(o: [*c]c.GObject, id: c.guint, v: [*c]c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const s: *c.GstInterpolationControlSource = @ptrCast(@alignCast(o));
    if (id == 1) {
        c.g_value_set_enum(v, @intCast(interpPriv(s).mode));
    } else check.warnInvalid(o, id, spec, "../libs/gst/controller/gstinterpolationcontrolsource.c", 723);
}

pub export fn sinty_controller_interp_class_init(k: c.gpointer, _: c.gpointer) callconv(.c) void {
    c.g_type_class_adjust_private_offset(k, &interp_offset);
    const gc: *c.GObjectClass = @ptrCast(@alignCast(k));
    gc.set_property = interpSet;
    gc.get_property = interpGet;
    sinty_controller_install_interpolation_properties(gc, gst_interpolation_mode_get_type());
}

const TriggerPriv = extern struct { tolerance: i64 };

fn triggerPriv(s: anytype) *TriggerPriv {
    const p: [*]u8 = @ptrCast(s);
    return @ptrCast(@alignCast(p + @as(usize, @bitCast(@as(isize, trigger_offset)))));
}

fn triggerGet(cs: [*c]Source, ts: c.GstClockTime, value: [*c]c.gdouble) callconv(.c) c.gboolean {
    const s: *Timed = @ptrCast(cs);
    c.g_mutex_lock(&s.lock);
    defer c.g_mutex_unlock(&s.lock);
    return sinty_controller_trigger_sample(s.values, triggerPriv(s).tolerance, ts, value, NAN);
}

fn triggerArray(cs: [*c]Source, ts: c.GstClockTime, interval: c.GstClockTime, n: c.guint, values: [*c]c.gdouble) callconv(.c) c.gboolean {
    const s: *Timed = @ptrCast(cs);
    c.g_mutex_lock(&s.lock);
    defer c.g_mutex_unlock(&s.lock);
    return sinty_controller_trigger_array(s.values, triggerPriv(s).tolerance, ts, interval, n, values, NAN);
}

pub export fn sinty_controller_trigger_instance_init(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    const s: *c.GstTriggerControlSource = @ptrCast(@alignCast(inst));
    s.priv = @ptrCast(triggerPriv(s));
    const cs: *Source = @ptrCast(@alignCast(inst));
    cs.get_value = triggerGet;
    cs.get_value_array = triggerArray;
}

extern fn sinty_controller_configure_trigger(*c.GMutex, *i64, i64) void;

fn triggerSet(o: [*c]c.GObject, id: c.guint, v: [*c]const c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const t: *Timed = @ptrCast(@alignCast(o));
    if (id == 1) {
        sinty_controller_configure_trigger(&t.lock, &triggerPriv(o).tolerance, c.g_value_get_int64(v));
    } else check.warnInvalid(o, id, spec, "../libs/gst/controller/gsttriggercontrolsource.c", 229);
}

fn triggerGetProp(o: [*c]c.GObject, id: c.guint, v: [*c]c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    if (id == 1) {
        c.g_value_set_int64(v, triggerPriv(o).tolerance);
    } else check.warnInvalid(o, id, spec, "../libs/gst/controller/gsttriggercontrolsource.c", 245);
}

pub export fn sinty_controller_trigger_class_init(k: c.gpointer, _: c.gpointer) callconv(.c) void {
    c.g_type_class_adjust_private_offset(k, &trigger_offset);
    const gc: *c.GObjectClass = @ptrCast(@alignCast(k));
    gc.set_property = triggerSet;
    gc.get_property = triggerGetProp;
    sinty_controller_install_trigger_properties(gc);
}

const LfoPriv = extern struct {
    waveform: c.GstLFOWaveform,
    frequency: f64,
    period: u64,
    timeshift: u64,
    amplitude: f64,
    offset: f64,
};

const SourcePrivateLayout = extern struct {
    offset: ?*c.gint,
    size: usize,
};

const source_private_layouts = [_]SourcePrivateLayout{
    .{ .offset = null, .size = 0 },
    .{ .offset = &interp_offset, .size = @sizeOf(InterpPriv) },
    .{ .offset = &trigger_offset, .size = @sizeOf(TriggerPriv) },
    .{ .offset = &lfo_offset, .size = @sizeOf(LfoPriv) },
};

pub export fn sinty_controller_source_private_layout(index: c.guint) *const SourcePrivateLayout {
    return &source_private_layouts[index];
}

comptime {
    std.debug.assert(@offsetOf(LfoPriv, "frequency") == 8);
    std.debug.assert(@offsetOf(LfoPriv, "period") == 16);
    std.debug.assert(@offsetOf(LfoPriv, "timeshift") == 24);
    std.debug.assert(@offsetOf(LfoPriv, "amplitude") == 32);
    std.debug.assert(@offsetOf(LfoPriv, "offset") == 40);
    std.debug.assert(@sizeOf(LfoPriv) == 48);
}

const Lfo = c.GstLFOControlSource;

fn lfoPriv(s: anytype) *LfoPriv {
    const p: [*]u8 = @ptrCast(s);
    return @ptrCast(@alignCast(p + @as(usize, @bitCast(@as(isize, lfo_offset)))));
}

const Wave = enum { sine, square, saw, rsaw, triangle };

fn Osc(comptime w: Wave) type {
    return struct {
        fn get(cs: [*c]Source, ts: c.GstClockTime, value: [*c]c.gdouble) callconv(.c) c.gboolean {
            const s: *Lfo = @ptrCast(@alignCast(cs));
            return sinty_controller_lfo_sample(@intFromEnum(w), s, &s.lock, lfoPriv(s), ts, value);
        }

        fn array(cs: [*c]Source, ts: c.GstClockTime, interval: c.GstClockTime, n: c.guint, values: [*c]c.gdouble) callconv(.c) c.gboolean {
            const s: *Lfo = @ptrCast(@alignCast(cs));
            return sinty_controller_lfo_array(@intFromEnum(w), s, &s.lock, lfoPriv(s), ts, interval, n, values);
        }
    };
}

const lfo_callbacks = [_]SourceCallbacks{
    .{ .sample = Osc(.sine).get, .array = Osc(.sine).array },
    .{ .sample = Osc(.square).get, .array = Osc(.square).array },
    .{ .sample = Osc(.saw).get, .array = Osc(.saw).array },
    .{ .sample = Osc(.rsaw).get, .array = Osc(.rsaw).array },
    .{ .sample = Osc(.triangle).get, .array = Osc(.triangle).array },
};

const LfoSetup = extern struct {
    waveform: *c.GstLFOWaveform,
    frequency: *f64,
    period: *u64,
    shift: *u64,
    amplitude: *f64,
    offset: *f64,
    lock: *c.GMutex,
    callbacks: *SourceCallbacks,
};

extern fn sinty_controller_initialize_lfo(*const LfoSetup, [*]const SourceCallbacks) void;
extern fn sinty_controller_set_lfo_wave(*const LfoSetup, [*]const SourceCallbacks, [*c]const c.GValue) void;
extern fn sinty_controller_set_lfo_frequency(*c.GMutex, *f64, *u64, [*c]const c.GValue) void;
extern fn sinty_controller_set_lfo_shift(*c.GMutex, *u64, [*c]const c.GValue) void;
extern fn sinty_controller_set_lfo_double(*c.GMutex, *f64, [*c]const c.GValue) void;
extern fn sinty_controller_get_lfo_property(*const LfoPriv, c.guint, [*c]c.GValue) c.gboolean;

fn lfoSetup(s: *Lfo) LfoSetup {
    const cs: *Source = @ptrCast(s);
    const priv = lfoPriv(s);
    return .{
        .waveform = &priv.waveform,
        .frequency = &priv.frequency,
        .period = &priv.period,
        .shift = &priv.timeshift,
        .amplitude = &priv.amplitude,
        .offset = &priv.offset,
        .lock = &s.lock,
        .callbacks = @ptrCast(&cs.get_value),
    };
}

pub export fn sinty_controller_lfo_instance_init(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    const s: *Lfo = @ptrCast(@alignCast(inst));
    s.priv = @ptrCast(lfoPriv(s));
    const setup = lfoSetup(s);
    sinty_controller_initialize_lfo(&setup, &lfo_callbacks);
}

fn lfoFinalize(o: [*c]c.GObject) callconv(.c) void {
    const s: *Lfo = @ptrCast(@alignCast(o));
    const cs: *Source = @ptrCast(s);
    cs.get_value = null;
    cs.get_value_array = null;
    c.g_mutex_clear(&s.lock);
    lfo_parent.?.finalize.?(o);
}

const LFO_FILE = "../libs/gst/controller/gstlfocontrolsource.c";

fn lfoSet(o: [*c]c.GObject, id: c.guint, v: [*c]const c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const s: *Lfo = @ptrCast(@alignCast(o));
    const priv = lfoPriv(s);
    switch (id) {
        1 => {
            const setup = lfoSetup(s);
            sinty_controller_set_lfo_wave(&setup, &lfo_callbacks, v);
        },
        2 => sinty_controller_set_lfo_frequency(&s.lock, &priv.frequency, &priv.period, v),
        3 => sinty_controller_set_lfo_shift(&s.lock, &priv.timeshift, v),
        4 => sinty_controller_set_lfo_double(&s.lock, &priv.amplitude, v),
        5 => sinty_controller_set_lfo_double(&s.lock, &priv.offset, v),
        else => check.warnInvalid(o, id, spec, LFO_FILE, 496),
    }
}

fn lfoGet(o: [*c]c.GObject, id: c.guint, v: [*c]c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    if (sinty_controller_get_lfo_property(lfoPriv(o), id, v) == 0)
        check.warnInvalid(o, id, spec, LFO_FILE, 524);
}

pub export fn sinty_controller_lfo_class_init(k: c.gpointer, _: c.gpointer) callconv(.c) void {
    lfo_parent = @ptrCast(@alignCast(c.g_type_class_peek_parent(k)));
    c.g_type_class_adjust_private_offset(k, &lfo_offset);
    const gc: *c.GObjectClass = @ptrCast(@alignCast(k));
    gc.finalize = lfoFinalize;
    gc.set_property = lfoSet;
    gc.get_property = lfoGet;
    sinty_controller_install_lfo_properties(gc, gst_lfo_waveform_get_type());
}

const std = @import("std");
const c = @import("../c.zig").c;
const gtype = @import("../gtype.zig");
const check = @import("check.zig");

comptime {
    @import("../abi.zig").check(@This());
}

const Binding = c.GstControlBinding;
const Direct = c.GstDirectControlBinding;
const Argb = c.GstARGBControlBinding;
const Proxy = c.GstProxyControlBinding;
const Source = c.GstControlSource;
const NONE: u64 = std.math.maxInt(u64);

var direct_once: gtype.Once = .{};
var argb_once: gtype.Once = .{};
var proxy_once: gtype.Once = .{};
var direct_parent: ?*c.GObjectClass = null;
var argb_parent: ?*c.GObjectClass = null;
var proxy_parent: ?*c.GObjectClass = null;

fn isDirect(p: anytype) bool {
    return gtype.instanceOf(p, gst_direct_control_binding_get_type());
}

fn isArgb(p: anytype) bool {
    return gtype.instanceOf(p, gst_argb_control_binding_get_type());
}

fn bind(p: anytype) *Binding {
    return @ptrCast(@alignCast(p));
}

extern fn sinty_controller_binding_integer(c.gint, c.gint, f64, f64, f64) u64;
extern fn sinty_controller_binding_float(c.gint, f64, f64, f64) f32;
extern fn sinty_controller_binding_double(f64, f64, f64) f64;
extern fn sinty_controller_binding_boolean(f64) c.gboolean;
extern fn sinty_controller_binding_enum_index(f64, c.guint) c.gint;

fn Conv(comptime T: type, comptime Spec: type, comptime set: anytype) type {
    return struct {
        fn convert(sample: f64, lower: f64, upper: f64, comptime absolute: bool) T {
            if (T == f64) return if (absolute) sample else sinty_controller_binding_double(sample, lower, upper);
            if (T == f32) return sinty_controller_binding_float(@intFromBool(absolute), sample, lower, upper);
            const info = @typeInfo(T).int;
            const kind: c.gint = (if (info.bits == 32) @as(c.gint, 0) else 2) +
                @as(c.gint, @intFromBool(info.signedness == .unsigned));
            const bits = sinty_controller_binding_integer(kind, @intFromBool(absolute), sample, lower, upper);
            return @bitCast(@as(std.meta.Int(.unsigned, info.bits), @truncate(bits)));
        }

        fn scaled(self: *Direct, sample: f64) T {
            const ps: *Spec = @ptrCast(@alignCast(bind(self).pspec));
            return convert(sample, toF(ps.minimum), toF(ps.maximum), false);
        }

        fn gvalue(self: [*c]Direct, s: f64, d: [*c]c.GValue) callconv(.c) void {
            set(d, scaled(self, s));
        }

        fn value(self: [*c]Direct, s: f64, d: c.gpointer) callconv(.c) void {
            const p: *align(1) T = @ptrCast(d);
            p.* = scaled(self, s);
        }

        fn absGvalue(_: [*c]Direct, s: f64, d: [*c]c.GValue) callconv(.c) void {
            set(d, convert(s, 0, 0, true));
        }

        fn absValue(_: [*c]Direct, s: f64, d: c.gpointer) callconv(.c) void {
            const p: *align(1) T = @ptrCast(d);
            p.* = convert(s, 0, 0, true);
        }
    };
}

fn toF(x: anytype) f64 {
    return switch (@typeInfo(@TypeOf(x))) {
        .float => @floatCast(x),
        else => @floatFromInt(x),
    };
}

fn boolG(_: [*c]Direct, s: f64, d: [*c]c.GValue) callconv(.c) void {
    c.g_value_set_boolean(d, sinty_controller_binding_boolean(s));
}

fn boolV(_: [*c]Direct, s: f64, d: c.gpointer) callconv(.c) void {
    const p: *align(1) c.gboolean = @ptrCast(d);
    p.* = sinty_controller_binding_boolean(s);
}

fn enumIndex(self: [*c]Direct, s: f64) c.gint {
    const ps: *c.GParamSpecEnum = @ptrCast(@alignCast(bind(self).pspec));
    const e = ps.enum_class;
    const i = sinty_controller_binding_enum_index(s, e.*.n_values);
    return e.*.values[@intCast(i)].value;
}

fn enumG(self: [*c]Direct, s: f64, d: [*c]c.GValue) callconv(.c) void {
    c.g_value_set_enum(d, enumIndex(self, s));
}

fn enumV(self: [*c]Direct, s: f64, d: c.gpointer) callconv(.c) void {
    const p: *align(1) c.gint = @ptrCast(d);
    p.* = enumIndex(self, s);
}

const ValueConverters = extern struct {
    write: c.GstDirectControlBindingConvertValue,
    box: c.GstDirectControlBindingConvertGValue,
};

comptime {
    if (@offsetOf(Direct, "convert_g_value") - @offsetOf(Direct, "convert_value") !=
        @offsetOf(ValueConverters, "box")) @compileError("Unexpected value converter layout");
}

const PropertyConverters = extern struct {
    value_type: c.GType,
    size: c.gint,
    relative: ValueConverters,
    absolute: ValueConverters,
};

fn propertyConverters(typ: c.GType, size: c.gint, comptime C: type) PropertyConverters {
    return .{
        .value_type = typ,
        .size = size,
        .relative = .{ .write = C.value, .box = C.gvalue },
        .absolute = .{ .write = C.absValue, .box = C.absGvalue },
    };
}

fn fixedConverters(typ: c.GType, size: c.gint, pair: ValueConverters) PropertyConverters {
    return .{ .value_type = typ, .size = size, .relative = pair, .absolute = pair };
}

const converters = [_]PropertyConverters{
    propertyConverters(c.G_TYPE_INT, 4, Conv(c.gint, c.GParamSpecInt, c.g_value_set_int)),
    propertyConverters(c.G_TYPE_UINT, 4, Conv(c.guint, c.GParamSpecUInt, c.g_value_set_uint)),
    propertyConverters(c.G_TYPE_LONG, 8, Conv(c.glong, c.GParamSpecLong, c.g_value_set_long)),
    propertyConverters(c.G_TYPE_ULONG, 8, Conv(c.gulong, c.GParamSpecULong, c.g_value_set_ulong)),
    propertyConverters(c.G_TYPE_INT64, 8, Conv(c.gint64, c.GParamSpecInt64, c.g_value_set_int64)),
    propertyConverters(c.G_TYPE_UINT64, 8, Conv(c.guint64, c.GParamSpecUInt64, c.g_value_set_uint64)),
    propertyConverters(c.G_TYPE_FLOAT, 4, Conv(f32, c.GParamSpecFloat, c.g_value_set_float)),
    propertyConverters(c.G_TYPE_DOUBLE, 8, Conv(f64, c.GParamSpecDouble, c.g_value_set_double)),
    fixedConverters(c.G_TYPE_BOOLEAN, @sizeOf(c.gboolean), .{ .write = boolV, .box = boolG }),
    fixedConverters(c.G_TYPE_ENUM, @sizeOf(c.gint), .{ .write = enumV, .box = enumG }),
};

const ConverterSetup = extern struct {
    spec: *[*c]c.GParamSpec,
    value_type: c.GType,
    current: *c.GValue,
    size: *c.gint,
    absolute: c.gboolean,
    callbacks: *ValueConverters,
};

extern fn sinty_controller_configure_direct_value(*const ConverterSetup, [*]const PropertyConverters, usize) void;
extern fn sinty_controller_configure_argb_value(*[*c]c.GParamSpec, c.GType, *c.GValue, c.GType) void;

fn directConstructor(t: c.GType, n: c.guint, params: [*c]c.GObjectConstructParam) callconv(.c) [*c]c.GObject {
    const o = direct_parent.?.constructor.?(t, n, params);
    const self: *Direct = @ptrCast(@alignCast(o));
    const b = bind(self);
    const setup: ConverterSetup = .{
        .spec = &b.pspec,
        .value_type = if (b.pspec != null) b.pspec.*.value_type else 0,
        .current = &self.cur_value,
        .size = &self.byte_size,
        .absolute = self.ABI.abi.want_absolute,
        .callbacks = @ptrCast(&self.convert_value),
    };
    sinty_controller_configure_direct_value(&setup, &converters, converters.len);
    return o;
}

const DIRECT_FILE = "../libs/gst/controller/gstdirectcontrolbinding.c";

const DirectProperties = extern struct {
    source: *[*c]Source,
    absolute: *c.gboolean,
};

extern fn sinty_controller_set_direct_property(*const DirectProperties, c.guint, [*c]const c.GValue) c.gboolean;
extern fn sinty_controller_get_direct_property(*const DirectProperties, c.guint, [*c]c.GValue) c.gboolean;
extern fn sinty_controller_dispose_direct_source(*[*c]Source) void;
extern fn sinty_controller_finalize_binding_value(*c.GValue, c.gboolean) void;

fn directProperties(o: [*c]c.GObject) DirectProperties {
    const self: *Direct = @ptrCast(@alignCast(o));
    return .{ .source = &self.cs, .absolute = &self.ABI.abi.want_absolute };
}

fn directSet(o: [*c]c.GObject, id: c.guint, v: [*c]const c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const props = directProperties(o);
    if (sinty_controller_set_direct_property(&props, id, v) == 0) check.warnInvalid(o, id, spec, DIRECT_FILE, 316);
}

fn directGet(o: [*c]c.GObject, id: c.guint, v: [*c]c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const props = directProperties(o);
    if (sinty_controller_get_direct_property(&props, id, v) == 0) check.warnInvalid(o, id, spec, DIRECT_FILE, 335);
}

fn directDispose(o: [*c]c.GObject) callconv(.c) void {
    const self: *Direct = @ptrCast(@alignCast(o));
    sinty_controller_dispose_direct_source(&self.cs);
    direct_parent.?.dispose.?(o);
}

fn directFinalize(o: [*c]c.GObject) callconv(.c) void {
    const self: *Direct = @ptrCast(@alignCast(o));
    sinty_controller_finalize_binding_value(&self.cur_value, 1);
    direct_parent.?.finalize.?(o);
}

const DirectState = extern struct {
    self: *Direct,
    source: [*c]Source,
    property: [*c]const u8,
    value_type: c.GType,
    current: *c.GValue,
    last: *f64,
    size: usize,
    box: *const fn ([*c]Direct, f64, [*c]c.GValue) callconv(.c) void,
    write: *const fn ([*c]Direct, f64, c.gpointer) callconv(.c) void,
};

extern fn sinty_controller_direct_sync(*const DirectState, [*c]c.GstObject, u64, u64) c.gboolean;
extern fn sinty_controller_direct_value(*const DirectState, u64) [*c]c.GValue;
extern fn sinty_controller_direct_array(*const DirectState, u64, u64, c.guint, c.gpointer) c.gboolean;
extern fn sinty_controller_direct_values(*const DirectState, u64, u64, c.guint, [*c]c.GValue) c.gboolean;

fn directState(self: *Direct) DirectState {
    const binding = bind(self);
    return .{
        .self = self,
        .source = self.cs,
        .property = binding.name,
        .value_type = binding.pspec.*.value_type,
        .current = &self.cur_value,
        .last = &self.last_value,
        .size = @intCast(self.byte_size),
        .box = self.convert_g_value.?,
        .write = self.convert_value.?,
    };
}

fn directSync(b: [*c]Binding, object: [*c]c.GstObject, ts: c.GstClockTime, last: c.GstClockTime) callconv(.c) c.gboolean {
    const self: *Direct = @ptrCast(@alignCast(b));
    if (!check.that(isDirect(b), "gst_direct_control_binding_sync_values", "GST_IS_DIRECT_CONTROL_BINDING (self)")) return 0;
    if (!check.that(b.*.pspec != null, "gst_direct_control_binding_sync_values", "GST_CONTROL_BINDING_PSPEC (self)")) return 0;
    const state = directState(self);
    return sinty_controller_direct_sync(&state, object, ts, last);
}

fn directValue(b: [*c]Binding, ts: c.GstClockTime) callconv(.c) [*c]c.GValue {
    const self: *Direct = @ptrCast(@alignCast(b));
    if (!check.that(isDirect(b), "gst_direct_control_binding_get_value", "GST_IS_DIRECT_CONTROL_BINDING (self)")) return null;
    if (!check.that(ts != NONE, "gst_direct_control_binding_get_value", "GST_CLOCK_TIME_IS_VALID (timestamp)")) return null;
    if (!check.that(b.*.pspec != null, "gst_direct_control_binding_get_value", "GST_CONTROL_BINDING_PSPEC (self)")) return null;
    const state = directState(self);
    return sinty_controller_direct_value(&state, ts);
}

fn directArray(b: [*c]Binding, ts: c.GstClockTime, interval: c.GstClockTime, n: c.guint, out: c.gpointer) callconv(.c) c.gboolean {
    const self: *Direct = @ptrCast(@alignCast(b));
    const F = "gst_direct_control_binding_get_value_array";
    if (!check.that(isDirect(b), F, "GST_IS_DIRECT_CONTROL_BINDING (self)")) return 0;
    if (!check.that(ts != NONE, F, "GST_CLOCK_TIME_IS_VALID (timestamp)")) return 0;
    if (!check.that(interval != NONE, F, "GST_CLOCK_TIME_IS_VALID (interval)")) return 0;
    if (!check.that(out != null, F, "values")) return 0;
    if (!check.that(b.*.pspec != null, F, "GST_CONTROL_BINDING_PSPEC (self)")) return 0;
    const state = directState(self);
    return sinty_controller_direct_array(&state, ts, interval, n, out);
}

fn directGArray(b: [*c]Binding, ts: c.GstClockTime, interval: c.GstClockTime, n: c.guint, values: [*c]c.GValue) callconv(.c) c.gboolean {
    const self: *Direct = @ptrCast(@alignCast(b));
    const F = "gst_direct_control_binding_get_g_value_array";
    if (!check.that(isDirect(b), F, "GST_IS_DIRECT_CONTROL_BINDING (self)")) return 0;
    if (!check.that(ts != NONE, F, "GST_CLOCK_TIME_IS_VALID (timestamp)")) return 0;
    if (!check.that(interval != NONE, F, "GST_CLOCK_TIME_IS_VALID (interval)")) return 0;
    if (!check.that(values != null, F, "values")) return 0;
    if (!check.that(b.*.pspec != null, F, "GST_CONTROL_BINDING_PSPEC (self)")) return 0;
    const state = directState(self);
    return sinty_controller_direct_values(&state, ts, interval, n, values);
}

fn directInit(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    const self: *Direct = @ptrCast(@alignCast(inst));
    self.last_value = std.math.floatMax(f64);
}

extern fn sinty_controller_install_direct_properties(*c.GObjectClass, c.GType) void;
extern fn sinty_controller_install_argb_properties(*c.GObjectClass, c.GType) void;

fn directClassInit(k: c.gpointer, _: c.gpointer) callconv(.c) void {
    direct_parent = @ptrCast(@alignCast(c.g_type_class_peek_parent(k)));
    const gc: *c.GObjectClass = @ptrCast(@alignCast(k));
    gc.constructor = directConstructor;
    gc.set_property = directSet;
    gc.get_property = directGet;
    gc.dispose = directDispose;
    gc.finalize = directFinalize;
    const bc: *c.GstControlBindingClass = @ptrCast(@alignCast(k));
    bc.sync_values = directSync;
    bc.get_value = directValue;
    bc.get_value_array = directArray;
    bc.get_g_value_array = directGArray;
    sinty_controller_install_direct_properties(gc, c.gst_control_source_get_type());
}

pub export fn gst_direct_control_binding_get_type() c.GType {
    return direct_once.get(struct {
        fn f() c.GType {
            const t = gtype.object(c.gst_control_binding_get_type, "GstDirectControlBinding", c.GstDirectControlBindingClass, Direct, directClassInit, directInit, 0);
            _ = c._gst_debug_category_new("gstdirectcontrolbinding", 0, "dynamic parameter control source attachment");
            return t;
        }
    }.f);
}

fn argbConstructor(t: c.GType, n: c.guint, params: [*c]c.GObjectConstructParam) callconv(.c) [*c]c.GObject {
    const o = argb_parent.?.constructor.?(t, n, params);
    const self: *Argb = @ptrCast(@alignCast(o));
    const b = bind(self);
    const typ = if (b.pspec != null) b.pspec.*.value_type else 0;
    sinty_controller_configure_argb_value(&b.pspec, typ, &self.cur_value, c.G_TYPE_UINT);
    return o;
}

const ARGB_FILE = "../libs/gst/controller/gstargbcontrolbinding.c";

const ArgbProperties = extern struct {
    alpha: *[*c]Source,
    red: *[*c]Source,
    green: *[*c]Source,
    blue: *[*c]Source,
};

extern fn sinty_controller_set_argb_property(*const ArgbProperties, c.guint, [*c]const c.GValue) c.gboolean;
extern fn sinty_controller_get_argb_property(*const ArgbProperties, c.guint, [*c]c.GValue) c.gboolean;
extern fn sinty_controller_dispose_argb_sources(*const ArgbProperties) void;

fn argbProperties(o: [*c]c.GObject) ArgbProperties {
    const self: *Argb = @ptrCast(@alignCast(o));
    return .{ .alpha = &self.cs_a, .red = &self.cs_r, .green = &self.cs_g, .blue = &self.cs_b };
}

fn argbSet(o: [*c]c.GObject, id: c.guint, v: [*c]const c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const props = argbProperties(o);
    if (sinty_controller_set_argb_property(&props, id, v) == 0) check.warnInvalid(o, id, spec, ARGB_FILE, 187);
}

fn argbGet(o: [*c]c.GObject, id: c.guint, v: [*c]c.GValue, spec: [*c]c.GParamSpec) callconv(.c) void {
    const props = argbProperties(o);
    if (sinty_controller_get_argb_property(&props, id, v) == 0) check.warnInvalid(o, id, spec, ARGB_FILE, 212);
}

fn argbDispose(o: [*c]c.GObject) callconv(.c) void {
    const props = argbProperties(o);
    sinty_controller_dispose_argb_sources(&props);
    argb_parent.?.dispose.?(o);
}

fn argbFinalize(o: [*c]c.GObject) callconv(.c) void {
    const self: *Argb = @ptrCast(@alignCast(o));
    sinty_controller_finalize_binding_value(&self.cur_value, 0);
    argb_parent.?.finalize.?(o);
}

const ArgbState = extern struct {
    alpha: [*c]Source,
    red: [*c]Source,
    green: [*c]Source,
    blue: [*c]Source,
    property: [*c]const u8,
    current: *c.GValue,
    last: *u32,
};

extern fn sinty_controller_argb_sync(*const ArgbState, [*c]c.GstObject, u64, u64) c.gboolean;
extern fn sinty_controller_argb_value(*const ArgbState, u64) [*c]c.GValue;
extern fn sinty_controller_argb_array(*const ArgbState, u64, u64, c.guint, c.gpointer, c.gint) c.gboolean;

fn argbState(self: *Argb) ArgbState {
    return .{
        .alpha = self.cs_a,
        .red = self.cs_r,
        .green = self.cs_g,
        .blue = self.cs_b,
        .property = bind(self).name,
        .current = &self.cur_value,
        .last = &self.last_value,
    };
}

fn argbSync(b: [*c]Binding, object: [*c]c.GstObject, ts: c.GstClockTime, last: c.GstClockTime) callconv(.c) c.gboolean {
    const self: *Argb = @ptrCast(@alignCast(b));
    if (!check.that(isArgb(b), "gst_argb_control_binding_sync_values", "GST_IS_ARGB_CONTROL_BINDING (self)")) return 0;
    if (!check.that(b.*.pspec != null, "gst_argb_control_binding_sync_values", "GST_CONTROL_BINDING_PSPEC (self)")) return 0;
    const state = argbState(self);
    return sinty_controller_argb_sync(&state, object, ts, last);
}

fn argbValue(b: [*c]Binding, ts: c.GstClockTime) callconv(.c) [*c]c.GValue {
    const self: *Argb = @ptrCast(@alignCast(b));
    if (!check.that(isArgb(b), "gst_argb_control_binding_get_value", "GST_IS_ARGB_CONTROL_BINDING (self)")) return null;
    if (!check.that(ts != NONE, "gst_argb_control_binding_get_value", "GST_CLOCK_TIME_IS_VALID (timestamp)")) return null;
    if (!check.that(b.*.pspec != null, "gst_argb_control_binding_get_value", "GST_CONTROL_BINDING_PSPEC (self)")) return null;
    const state = argbState(self);
    return sinty_controller_argb_value(&state, ts);
}

fn argbArray(b: [*c]Binding, ts: c.GstClockTime, interval: c.GstClockTime, n: c.guint, out: c.gpointer) callconv(.c) c.gboolean {
    const self: *Argb = @ptrCast(@alignCast(b));
    const F = "gst_argb_control_binding_get_value_array";
    if (!check.that(isArgb(b), F, "GST_IS_ARGB_CONTROL_BINDING (self)")) return 0;
    if (!check.that(ts != NONE, F, "GST_CLOCK_TIME_IS_VALID (timestamp)")) return 0;
    if (!check.that(interval != NONE, F, "GST_CLOCK_TIME_IS_VALID (interval)")) return 0;
    if (!check.that(out != null, F, "values")) return 0;
    if (!check.that(b.*.pspec != null, F, "GST_CONTROL_BINDING_PSPEC (self)")) return 0;
    const state = argbState(self);
    return sinty_controller_argb_array(&state, ts, interval, n, out, 0);
}

fn argbGArray(b: [*c]Binding, ts: c.GstClockTime, interval: c.GstClockTime, n: c.guint, values: [*c]c.GValue) callconv(.c) c.gboolean {
    const self: *Argb = @ptrCast(@alignCast(b));
    const F = "gst_argb_control_binding_get_g_value_array";
    if (!check.that(isArgb(b), F, "GST_IS_ARGB_CONTROL_BINDING (self)")) return 0;
    if (!check.that(ts != NONE, F, "GST_CLOCK_TIME_IS_VALID (timestamp)")) return 0;
    if (!check.that(interval != NONE, F, "GST_CLOCK_TIME_IS_VALID (interval)")) return 0;
    if (!check.that(values != null, F, "values")) return 0;
    if (!check.that(b.*.pspec != null, F, "GST_CONTROL_BINDING_PSPEC (self)")) return 0;
    const state = argbState(self);
    return sinty_controller_argb_array(&state, ts, interval, n, @ptrCast(values), 1);
}

fn argbInit(_: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {}

fn argbClassInit(k: c.gpointer, _: c.gpointer) callconv(.c) void {
    argb_parent = @ptrCast(@alignCast(c.g_type_class_peek_parent(k)));
    const gc: *c.GObjectClass = @ptrCast(@alignCast(k));
    gc.constructor = argbConstructor;
    gc.set_property = argbSet;
    gc.get_property = argbGet;
    gc.dispose = argbDispose;
    gc.finalize = argbFinalize;
    const bc: *c.GstControlBindingClass = @ptrCast(@alignCast(k));
    bc.sync_values = argbSync;
    bc.get_value = argbValue;
    bc.get_value_array = argbArray;
    bc.get_g_value_array = argbGArray;
    sinty_controller_install_argb_properties(gc, c.gst_control_source_get_type());
}

pub export fn gst_argb_control_binding_get_type() c.GType {
    return argb_once.get(struct {
        fn f() c.GType {
            const t = gtype.object(c.gst_control_binding_get_type, "GstARGBControlBinding", c.GstARGBControlBindingClass, Argb, argbClassInit, argbInit, 0);
            _ = c._gst_debug_category_new("gstargbcontrolbinding", 0, "dynamic parameter control source attachment");
            return t;
        }
    }.f);
}

extern fn sinty_controller_proxy_sync(*c.GWeakRef, [*c]const u8, u64, u64) c.gboolean;
extern fn sinty_controller_proxy_value(*c.GWeakRef, [*c]const u8, u64) [*c]c.GValue;
extern fn sinty_controller_proxy_array(*c.GWeakRef, [*c]const u8, u64, u64, c.guint, c.gpointer, c.gint) c.gboolean;

fn proxySync(b: [*c]Binding, _: [*c]c.GstObject, ts: c.GstClockTime, last: c.GstClockTime) callconv(.c) c.gboolean {
    const self: *Proxy = @ptrCast(@alignCast(b));
    return sinty_controller_proxy_sync(&self.ref_object, self.property_name, ts, last);
}

fn proxyValue(b: [*c]Binding, ts: c.GstClockTime) callconv(.c) [*c]c.GValue {
    const self: *Proxy = @ptrCast(@alignCast(b));
    return sinty_controller_proxy_value(&self.ref_object, self.property_name, ts);
}

fn proxyArray(b: [*c]Binding, ts: c.GstClockTime, interval: c.GstClockTime, n: c.guint, values: c.gpointer) callconv(.c) c.gboolean {
    const self: *Proxy = @ptrCast(@alignCast(b));
    return sinty_controller_proxy_array(&self.ref_object, self.property_name, ts, interval, n, values, 0);
}

fn proxyGArray(b: [*c]Binding, ts: c.GstClockTime, interval: c.GstClockTime, n: c.guint, values: [*c]c.GValue) callconv(.c) c.gboolean {
    const self: *Proxy = @ptrCast(@alignCast(b));
    return sinty_controller_proxy_array(&self.ref_object, self.property_name, ts, interval, n, @ptrCast(values), 1);
}

extern fn sinty_controller_init_proxy_reference(*c.GWeakRef) void;
extern fn sinty_controller_finalize_proxy_reference(*c.GWeakRef, [*c]u8) void;

fn proxyInit(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    const self: *Proxy = @ptrCast(@alignCast(inst));
    sinty_controller_init_proxy_reference(&self.ref_object);
}

fn proxyFinalize(o: [*c]c.GObject) callconv(.c) void {
    const self: *Proxy = @ptrCast(@alignCast(o));
    sinty_controller_finalize_proxy_reference(&self.ref_object, self.property_name);
    proxy_parent.?.finalize.?(o);
}

fn proxyClassInit(k: c.gpointer, _: c.gpointer) callconv(.c) void {
    proxy_parent = @ptrCast(@alignCast(c.g_type_class_peek_parent(k)));
    const bc: *c.GstControlBindingClass = @ptrCast(@alignCast(k));
    bc.sync_values = proxySync;
    bc.get_value = proxyValue;
    bc.get_value_array = proxyArray;
    bc.get_g_value_array = proxyGArray;
    const gc: *c.GObjectClass = @ptrCast(@alignCast(k));
    gc.finalize = proxyFinalize;
}

pub export fn gst_proxy_control_binding_get_type() c.GType {
    return proxy_once.get(struct {
        fn f() c.GType {
            return gtype.object(c.gst_control_binding_get_type, "GstProxyControlBinding", c.GstProxyControlBindingClass, Proxy, proxyClassInit, proxyInit, 0);
        }
    }.f);
}

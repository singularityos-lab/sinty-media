const c = @import("../c.zig").c;
const kiss = @import("kiss.zig");

extern fn sinty_fft_window(
    s16: ?[*]i16,
    s32: ?[*]i32,
    f32s: ?[*]f32,
    f64s: ?[*]f64,
    len: c_uint,
    kind: c_uint,
) void;

const DOMAIN = "GStreamer-FFT";

fn that(ok: bool, comptime func: []const u8, comptime expr: []const u8) bool {
    if (!ok) c.g_log(DOMAIN, c.G_LOG_LEVEL_CRITICAL, "%s: assertion '%s' failed", @as([*c]const u8, func ++ ""), @as([*c]const u8, expr ++ ""));
    return ok;
}

fn Api(comptime T: type, comptime tag: []const u8, comptime assert_line: c_int) type {
    const K = kiss.Fft(T);
    return struct {
        const Self = struct {
            st: K.State,
            inverse: c.gboolean,
            len: c.gint,
        };

        fn new(len: c.gint, inverse: c.gboolean) callconv(.c) ?*anyopaque {
            if (!that(len > 0, "gst_fft_" ++ tag ++ "_new", "len > 0")) return null;
            if (!that(@rem(len, 2) == 0, "gst_fft_" ++ tag ++ "_new", "len % 2 == 0")) return null;
            const s: *Self = @ptrCast(@alignCast(c.g_malloc0(@sizeOf(Self))));
            K.init(&s.st, @intCast(len), inverse != 0);
            s.inverse = inverse;
            s.len = len;
            return s;
        }

        fn fft(self: ?*anyopaque, time: [*c]const T, freq: [*c]K.Cpx) callconv(.c) void {
            const fname = "gst_fft_" ++ tag ++ "_fft";
            if (!that(self != null, fname, "self")) return;
            const s: *Self = @ptrCast(@alignCast(self));
            if (!that(s.inverse == 0, fname, "!self->inverse")) return;
            if (!that(time != null, fname, "timedata")) return;
            if (!that(freq != null, fname, "freqdata")) return;
            K.forward(&s.st, time, freq);
        }

        fn inverseFft(self: ?*anyopaque, freq: [*c]const K.Cpx, time: [*c]T) callconv(.c) void {
            const fname = "gst_fft_" ++ tag ++ "_inverse_fft";
            if (!that(self != null, fname, "self")) return;
            const s: *Self = @ptrCast(@alignCast(self));
            if (!that(s.inverse != 0, fname, "self->inverse")) return;
            if (!that(time != null, fname, "timedata")) return;
            if (!that(freq != null, fname, "freqdata")) return;
            K.inverseFft(&s.st, freq, time);
        }

        fn free(self: ?*anyopaque) callconv(.c) void {
            if (self == null) return;
            const s: *Self = @ptrCast(@alignCast(self));
            K.deinit(&s.st);
            c.g_free(s);
        }

        fn window(self: ?*anyopaque, time: [*c]T, kind: c.GstFFTWindow) callconv(.c) void {
            const fname = "gst_fft_" ++ tag ++ "_window";
            if (!that(self != null, fname, "self")) return;
            if (!that(time != null, fname, "timedata")) return;
            const s: *Self = @ptrCast(@alignCast(self));
            if (kind > c.GST_FFT_WINDOW_BLACKMAN) {
                c.g_assertion_message_expr(DOMAIN, "../gst-libs/gst/fft/gstfft" ++ tag ++ ".c", assert_line, fname, null);
                return;
            }
            if (kind == c.GST_FFT_WINDOW_RECTANGULAR) return;
            const len: c_uint = @intCast(s.len);
            switch (T) {
                i16 => sinty_fft_window(time, null, null, null, len, kind),
                i32 => sinty_fft_window(null, time, null, null, len, kind),
                f32 => sinty_fft_window(null, null, time, null, len, kind),
                f64 => sinty_fft_window(null, null, null, time, len, kind),
                else => unreachable,
            }
        }

        comptime {
            @export(&new, .{ .name = "gst_fft_" ++ tag ++ "_new" });
            @export(&fft, .{ .name = "gst_fft_" ++ tag ++ "_fft" });
            @export(&inverseFft, .{ .name = "gst_fft_" ++ tag ++ "_inverse_fft" });
            @export(&free, .{ .name = "gst_fft_" ++ tag ++ "_free" });
            @export(&window, .{ .name = "gst_fft_" ++ tag ++ "_window" });
        }
    };
}

comptime {
    _ = Api(i16, "s16", 217);
    _ = Api(i32, "s32", 216);
    _ = Api(f32, "f32", 217);
    _ = Api(f64, "f64", 217);
}

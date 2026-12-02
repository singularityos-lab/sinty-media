const std = @import("std");
const c = @import("../c.zig").c;

pub const DOMAIN = "GStreamer-Net";

pub fn that(ok: bool, comptime func: []const u8, comptime expr: []const u8) bool {
    if (!ok) c.g_log(DOMAIN, c.G_LOG_LEVEL_CRITICAL, "%s: assertion '%s' failed", @as([*c]const u8, func ++ ""), @as([*c]const u8, expr ++ ""));
    return ok;
}

pub const NONE: u64 = std.math.maxInt(u64);
pub const SECOND: u64 = 1_000_000_000;

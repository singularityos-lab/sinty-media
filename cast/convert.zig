const std = @import("std");

pub fn bgrxToI420(src: [*]const u8, stride: usize, w: usize, h: usize, red_first: bool, invert: bool, y: []u8, u: []u8, v: []u8) void {
    const ri: usize = if (red_first) 0 else 2;
    const bi: usize = if (red_first) 2 else 0;
    for (0..h) |r| {
        const row = src + (if (invert) h - 1 - r else r) * stride;
        for (0..w) |col| {
            const p = row + col * 4;
            const R: i32 = p[ri];
            const G: i32 = p[1];
            const B: i32 = p[bi];
            y[r * w + col] = @intCast(((66 * R + 129 * G + 25 * B + 128) >> 8) + 16);
        }
    }
    const cw = (w + 1) / 2;
    const ch = (h + 1) / 2;
    for (0..ch) |r| {
        for (0..cw) |col| {
            var R: i32 = 0;
            var G: i32 = 0;
            var B: i32 = 0;
            var n: i32 = 0;
            for (0..2) |dy| for (0..2) |dx| {
                const yy = @min(r * 2 + dy, h - 1);
                const xx = @min(col * 2 + dx, w - 1);
                const p = src + (if (invert) h - 1 - yy else yy) * stride + xx * 4;
                R += p[ri];
                G += p[1];
                B += p[bi];
                n += 1;
            };
            R = @divTrunc(R, n);
            G = @divTrunc(G, n);
            B = @divTrunc(B, n);
            u[r * cw + col] = @intCast(((-38 * R - 74 * G + 112 * B + 128) >> 8) + 128);
            v[r * cw + col] = @intCast(((112 * R - 94 * G - 18 * B + 128) >> 8) + 128);
        }
    }
}

test "white and black" {
    const px = [_]u8{ 255, 255, 255, 0, 0, 0, 0, 0 };
    var y: [2]u8 = undefined;
    var u: [1]u8 = undefined;
    var v: [1]u8 = undefined;
    bgrxToI420(&px, 8, 2, 1, false, false, &y, &u, &v);
    try std.testing.expectEqual(@as(u8, 235), y[0]);
    try std.testing.expectEqual(@as(u8, 16), y[1]);
    try std.testing.expectEqual(@as(u8, 128), u[0]);
}

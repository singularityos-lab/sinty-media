const std = @import("std");
const h264 = @import("h264.zig");
const c = @cImport({
    @cInclude("vaenc.h");
    @cInclude("unistd.h");
});

fn writeAll(data: []const u8) void {
    var off: usize = 0;
    while (off < data.len) {
        const n = c.write(1, data.ptr + off, data.len - off);
        if (n <= 0) std.process.exit(1);
        off += @intCast(n);
    }
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const w: u32 = if (args.len > 1) try std.fmt.parseInt(u32, args[1], 10) else 800;
    const h: u32 = if (args.len > 2) try std.fmt.parseInt(u32, args[2], 10) else 480;
    const frames: u32 = if (args.len > 3) try std.fmt.parseInt(u32, args[3], 10) else 90;
    const alloc = std.heap.page_allocator;
    var why: [160]u8 = undefined;
    why[0] = 0;
    const enc = c.va_enc_open(w, h, 30, 30, &why, why.len) orelse {
        std.debug.print("no hardware encoder: {s}\n", .{std.mem.sliceTo(&why, 0)});
        std.process.exit(2);
    };
    defer c.va_enc_close(enc);
    std.debug.print("encoder: {s}\n", .{std.mem.span(c.va_enc_name(enc))});
    const cw = (w + 1) / 2;
    const ch = (h + 1) / 2;
    const y = try alloc.alloc(u8, @as(usize, w) * h);
    const u = try alloc.alloc(u8, @as(usize, cw) * ch);
    const v = try alloc.alloc(u8, @as(usize, cw) * ch);
    const out = try alloc.alloc(u8, c.va_enc_max_output(enc));
    var total: usize = 0;
    var keys: u32 = 0;
    var have_config = false;
    var f: u32 = 0;
    while (f < frames) : (f += 1) {
        for (0..h) |row| {
            for (0..w) |col| {
                const band: u32 = @intCast((col + f * 8) / 64);
                y[row * w + col] = @intCast((band * 40 + row / 4) & 0xff);
            }
        }
        @memset(u, @intCast((f * 3) & 0xff));
        @memset(v, 128);
        var idr: c_int = 0;
        const n = c.va_enc_frame(enc, y.ptr, w, u.ptr, v.ptr, cw, 0, out.ptr, out.len, &idr);
        if (n < 0) {
            std.debug.print("frame {d} failed\n", .{f});
            std.process.exit(3);
        }
        const coded = out[0..@intCast(n)];
        if (!have_config) {
            var cfg: [512]u8 = undefined;
            if (h264.parameterSets(coded, &cfg) == 0) {
                std.debug.print("no parameter sets in the first frame\n", .{});
                std.process.exit(4);
            }
            have_config = true;
        }
        if (idr != 0) keys += 1;
        total += coded.len;
        writeAll(coded);
    }
    std.debug.print("{d} frames, {d} key frames, {d} bytes, {d} kbit/s at 30 fps\n", .{ frames, keys, total, total * 8 * 30 / frames / 1000 });
}

const std = @import("std");
const h264 = @import("h264.zig");
const c = @cImport({
    @cInclude("vaenc.h");
    @cInclude("v4l2enc.h");
    @cInclude("linux/videodev2.h");
    @cInclude("unistd.h");
});

const Backend = enum { va, v4l2, @"v4l2-fwht" };

fn writeAll(data: []const u8) void {
    var off: usize = 0;
    while (off < data.len) {
        const n = c.write(1, data.ptr + off, data.len - off);
        if (n <= 0) std.process.exit(1);
        off += @intCast(n);
    }
}

fn usage() noreturn {
    std.debug.print("usage: sinty-cast-hwtest va|v4l2|v4l2-fwht [WIDTH HEIGHT FRAMES] > stream\n", .{});
    std.process.exit(64);
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len < 2) usage();
    const backend = std.meta.stringToEnum(Backend, args[1]) orelse usage();
    const w: u32 = if (args.len > 2) try std.fmt.parseInt(u32, args[2], 10) else 800;
    const h: u32 = if (args.len > 3) try std.fmt.parseInt(u32, args[3], 10) else 480;
    const frames: u32 = if (args.len > 4) try std.fmt.parseInt(u32, args[4], 10) else 90;
    const alloc = std.heap.page_allocator;
    var why: [160]u8 = undefined;
    why[0] = 0;
    var va: ?*c.struct_va_enc = null;
    var v4l2: ?*c.struct_v4l2_enc = null;
    switch (backend) {
        .va => va = c.va_enc_open(w, h, 30, 30, &why, why.len),
        .v4l2 => v4l2 = c.v4l2_enc_open(w, h, 30, 30, c.V4L2_PIX_FMT_H264, &why, why.len),
        .@"v4l2-fwht" => v4l2 = c.v4l2_enc_open(w, h, 30, 30, c.V4L2_PIX_FMT_FWHT, &why, why.len),
    }
    if (va == null and v4l2 == null) {
        std.debug.print("no hardware encoder: {s}\n", .{std.mem.sliceTo(&why, 0)});
        std.process.exit(2);
    }
    defer if (va) |e| c.va_enc_close(e);
    defer if (v4l2) |e| c.v4l2_enc_close(e);
    const name = if (va) |e| std.mem.span(c.va_enc_name(e)) else std.mem.span(c.v4l2_enc_name(v4l2.?));
    std.debug.print("encoder: {s}\n", .{name});
    const cw = (w + 1) / 2;
    const ch = (h + 1) / 2;
    const y = try alloc.alloc(u8, @as(usize, w) * h);
    const u = try alloc.alloc(u8, @as(usize, cw) * ch);
    const v = try alloc.alloc(u8, @as(usize, cw) * ch);
    const out = try alloc.alloc(u8, if (va) |e| c.va_enc_max_output(e) else c.v4l2_enc_max_output(v4l2.?));
    var total: usize = 0;
    var keys: u32 = 0;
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
        const n = if (va) |e|
            c.va_enc_frame(e, y.ptr, w, u.ptr, v.ptr, cw, 0, out.ptr, out.len, &idr)
        else
            c.v4l2_enc_frame(v4l2.?, y.ptr, w, u.ptr, v.ptr, cw, 0, out.ptr, out.len, &idr);
        if (n < 0) {
            std.debug.print("frame {d} failed\n", .{f});
            std.process.exit(3);
        }
        const coded = out[0..@intCast(n)];
        if (f == 0 and backend != .@"v4l2-fwht") {
            var cfg: [512]u8 = undefined;
            if (h264.parameterSets(coded, &cfg) == 0) {
                std.debug.print("no parameter sets in the first frame\n", .{});
                std.process.exit(4);
            }
        }
        if (idr != 0) keys += 1;
        total += coded.len;
        writeAll(coded);
    }
    std.debug.print("{d} frames, {d} key frames, {d} bytes, {d} kbit/s at 30 fps\n", .{ frames, keys, total, total * 8 * 30 / frames / 1000 });
}

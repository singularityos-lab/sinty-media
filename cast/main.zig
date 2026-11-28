const std = @import("std");
const h264 = @import("h264.zig");
const convert = @import("convert.zig");
const c = @cImport({
    @cUndef("_FORTIFY_SOURCE");
    @cDefine("_GNU_SOURCE", "1");
    @cInclude("wl.h");
    @cInclude("vaenc.h");
    @cInclude("v4l2enc.h");
    @cInclude("linux/videodev2.h");
});

const Mode = enum { auto, hardware, software };

const Hardware = union(enum) {
    va: *c.struct_va_enc,
    v4l2: *c.struct_v4l2_enc,

    fn open(w: u32, h: u32, fps: u32, gop: u32, why: []u8) ?Hardware {
        if (c.va_enc_open(w, h, fps, gop, why.ptr, why.len)) |e| return .{ .va = e };
        const first = std.mem.sliceTo(why, 0).len;
        if (first + 2 < why.len) {
            why[first] = ';';
            why[first + 1] = ' ';
        }
        const rest = why[@min(first + 2, why.len - 1)..];
        if (c.v4l2_enc_open(w, h, fps, gop, c.V4L2_PIX_FMT_H264, rest.ptr, rest.len)) |e| return .{ .v4l2 = e };
        return null;
    }

    fn name(self: Hardware) []const u8 {
        return switch (self) {
            .va => |e| std.mem.span(c.va_enc_name(e)),
            .v4l2 => |e| std.mem.span(c.v4l2_enc_name(e)),
        };
    }

    fn maxOutput(self: Hardware) usize {
        return switch (self) {
            .va => |e| c.va_enc_max_output(e),
            .v4l2 => |e| c.v4l2_enc_max_output(e),
        };
    }

    fn frame(self: Hardware, y: []const u8, ys: u32, u: []const u8, v: []const u8, cs: u32, key: bool, out: []u8, idr: *c_int) c_long {
        return switch (self) {
            .va => |e| c.va_enc_frame(e, y.ptr, ys, u.ptr, v.ptr, cs, @intFromBool(key), out.ptr, out.len, idr),
            .v4l2 => |e| c.v4l2_enc_frame(e, y.ptr, ys, u.ptr, v.ptr, cs, @intFromBool(key), out.ptr, out.len, idr),
        };
    }

    fn close(self: Hardware) void {
        switch (self) {
            .va => |e| c.va_enc_close(e),
            .v4l2 => |e| c.v4l2_enc_close(e),
        }
    }
};

const FLAG_KEY: u8 = 1;
const FLAG_CONFIG: u8 = 2;

const Output = struct {
    o: ?*c.wl_output,
    name: [64]u8 = undefined,
    name_len: usize = 0,
};

const Frame = struct {
    format: u32 = 0,
    w: u32 = 0,
    h: u32 = 0,
    stride: u32 = 0,
    have: bool = false,
    done: bool = false,
    ready: bool = false,
    failed: bool = false,
    invert: bool = false,
    sec: u64 = 0,
    nsec: u32 = 0,
};

var shm: ?*c.wl_shm = null;
var copy_mgr: ?*c.zwlr_screencopy_manager_v1 = null;
var copy_version: u32 = 0;
var outputs: [16]Output = undefined;
var n_outputs: usize = 0;

fn usable(fmt: u32) bool {
    return fmt == c.WL_SHM_FORMAT_XRGB8888 or fmt == c.WL_SHM_FORMAT_ARGB8888 or redFirst(fmt);
}

fn redFirst(fmt: u32) bool {
    return fmt == c.WL_SHM_FORMAT_XBGR8888 or fmt == c.WL_SHM_FORMAT_ABGR8888;
}

fn onOutput(data: ?*const anyopaque, _: ?*anyopaque, op: u32, _: [*c]const c.wl_message, args: [*c]c.wl_argument) callconv(.c) c_int {
    const o: *Output = @ptrCast(@alignCast(@constCast(data.?)));
    if (op == 4) {
        const s = std.mem.span(args[0].s);
        const n = @min(s.len, o.name.len);
        @memcpy(o.name[0..n], s[0..n]);
        o.name_len = n;
    }
    return 0;
}

fn onFrame(data: ?*const anyopaque, _: ?*anyopaque, op: u32, _: [*c]const c.wl_message, args: [*c]c.wl_argument) callconv(.c) c_int {
    const f: *Frame = @ptrCast(@alignCast(@constCast(data.?)));
    switch (op) {
        0 => {
            const fmt = args[0].u;
            if (!f.have or (!usable(f.format) and usable(fmt))) {
                f.format = fmt;
                f.w = args[1].u;
                f.h = args[2].u;
                f.stride = args[3].u;
                f.have = true;
            }
            if (copy_version < 3) f.done = true;
        },
        1 => f.invert = args[0].u & 1 != 0,
        2 => {
            f.sec = (@as(u64, args[0].u) << 32) | args[1].u;
            f.nsec = args[2].u;
            f.ready = true;
        },
        3 => f.failed = true,
        6 => f.done = true,
        else => {},
    }
    return 0;
}

fn onRegistry(_: ?*const anyopaque, target: ?*anyopaque, op: u32, _: [*c]const c.wl_message, args: [*c]c.wl_argument) callconv(.c) c_int {
    if (op != 0) return 0;
    const reg: ?*c.wl_registry = @ptrCast(target);
    const id = args[0].u;
    const name = std.mem.span(args[1].s);
    const ver = args[2].u;
    if (std.mem.eql(u8, name, std.mem.span(c.wl_shm_interface.name))) {
        shm = @ptrCast(c.wl_registry_bind(reg, id, &c.wl_shm_interface, 1));
    } else if (std.mem.eql(u8, name, std.mem.span(c.wl_output_interface.name)) and ver >= 4 and n_outputs < outputs.len) {
        const o = &outputs[n_outputs];
        o.* = .{ .o = @ptrCast(c.wl_registry_bind(reg, id, &c.wl_output_interface, 4)) };
        _ = c.wl_proxy_add_dispatcher(@ptrCast(o.o), onOutput, o, null);
        n_outputs += 1;
    } else if (std.mem.eql(u8, name, std.mem.span(c.zwlr_screencopy_manager_v1_interface.name))) {
        copy_version = @min(ver, 3);
        copy_mgr = @ptrCast(c.wl_registry_bind(reg, id, &c.zwlr_screencopy_manager_v1_interface, copy_version));
    }
    return 0;
}

fn die(comptime fmt: []const u8, args: anytype) noreturn {
    std.debug.print("sinty-cast: " ++ fmt ++ "\n", args);
    std.process.exit(1);
}

fn writeAll(data: []const u8) void {
    var off: usize = 0;
    while (off < data.len) {
        const n = c.write(1, data.ptr + off, data.len - off);
        if (n <= 0) std.process.exit(0);
        off += @intCast(n);
    }
}

fn emit(pts_us: u64, flags: u8, data: []const u8) void {
    var hdr: [13]u8 = undefined;
    std.mem.writeInt(u32, hdr[0..4], @intCast(data.len), .big);
    std.mem.writeInt(u64, hdr[4..12], pts_us, .big);
    hdr[12] = flags;
    writeAll(&hdr);
    writeAll(data);
}

fn monotonicUs() u64 {
    var ts: c.struct_timespec = undefined;
    _ = c.clock_gettime(c.CLOCK_MONOTONIC, &ts);
    return @as(u64, @intCast(ts.tv_sec)) * 1_000_000 + @as(u64, @intCast(ts.tv_nsec)) / 1000;
}

fn memfd(size: usize) c_int {
    const fd = c.memfd_create("sinty-cast", c.MFD_CLOEXEC);
    if (fd < 0) return fd;
    if (c.ftruncate(fd, @intCast(size)) != 0) {
        _ = c.close(fd);
        return -1;
    }
    return fd;
}

fn readCommands(force_key: *bool) void {
    var p = c.struct_pollfd{ .fd = 0, .events = c.POLLIN, .revents = 0 };
    while (c.poll(&p, 1, 0) > 0) {
        if (p.revents & (c.POLLHUP | c.POLLERR) != 0 and p.revents & c.POLLIN == 0) std.process.exit(0);
        var buf: [64]u8 = undefined;
        const n = c.read(0, &buf, buf.len);
        if (n <= 0) std.process.exit(0);
        for (buf[0..@intCast(n)]) |b| {
            if (b == 'k') force_key.* = true;
        }
    }
}

fn waitReady(display: *c.wl_display, f: *Frame, force_key: *bool) bool {
    while (!f.ready and !f.failed) {
        while (c.wl_display_prepare_read(display) != 0) _ = c.wl_display_dispatch_pending(display);
        _ = c.wl_display_flush(display);
        var fds = [2]c.struct_pollfd{
            .{ .fd = c.wl_display_get_fd(display), .events = c.POLLIN, .revents = 0 },
            .{ .fd = 0, .events = c.POLLIN, .revents = 0 },
        };
        _ = c.poll(&fds, 2, -1);
        if (fds[0].revents & c.POLLIN != 0) {
            if (c.wl_display_read_events(display) < 0) die("compositor connection lost", .{});
        } else c.wl_display_cancel_read(display);
        _ = c.wl_display_dispatch_pending(display);
        if (fds[1].revents != 0 and !f.ready) {
            const was = force_key.*;
            readCommands(force_key);
            if (force_key.* and !was) return false;
        }
    }
    return !f.failed;
}

pub fn main(init: std.process.Init) !void {
    const alloc = std.heap.page_allocator;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var want: []const u8 = "";
    var fps: u64 = 30;
    var gop: u32 = 120;
    var mode: Mode = .auto;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (i + 1 >= args.len) die("missing value for {s}", .{a});
        if (std.mem.eql(u8, a, "--output")) {
            want = args[i + 1];
        } else if (std.mem.eql(u8, a, "--fps")) {
            fps = try std.fmt.parseInt(u64, args[i + 1], 10);
        } else if (std.mem.eql(u8, a, "--gop")) {
            gop = try std.fmt.parseInt(u32, args[i + 1], 10);
        } else if (std.mem.eql(u8, a, "--encoder")) {
            mode = std.meta.stringToEnum(Mode, args[i + 1]) orelse die("encoder must be auto, hardware or software", .{});
        } else die("unknown option {s}", .{a});
        i += 1;
    }
    if (want.len == 0) die("usage: sinty-cast --output NAME [--fps N] [--gop N] [--encoder auto|hardware|software]", .{});
    if (fps == 0 or fps > 60) die("frame rate must be 1 to 60", .{});

    const display = c.wl_display_connect(null) orelse die("no Wayland display", .{});
    const reg = c.wl_display_get_registry(display);
    _ = c.wl_proxy_add_dispatcher(@ptrCast(reg), onRegistry, null, null);
    _ = c.wl_display_roundtrip(display);
    _ = c.wl_display_roundtrip(display);
    if (copy_mgr == null) die("the compositor offers no screen capture", .{});
    if (shm == null) die("the compositor offers no shared memory", .{});
    var target: ?*c.wl_output = null;
    for (outputs[0..n_outputs]) |*o| {
        if (std.mem.eql(u8, o.name[0..o.name_len], want)) target = o.o;
    }
    if (target == null) die("no output named {s}", .{want});

    var enc: ?h264.Encoder = null;
    var hw: ?Hardware = null;
    var pending_config = false;
    var y: []u8 = &.{};
    var u: []u8 = &.{};
    var v: []u8 = &.{};
    var out: []u8 = &.{};
    var buffer: ?*c.wl_buffer = null;
    var map: [*]u8 = undefined;
    var map_size: usize = 0;
    var cur = Frame{};
    var force_key = true;
    const interval = 1_000_000 / fps;
    var last: u64 = 0;
    const start = monotonicUs();

    while (true) {
        readCommands(&force_key);
        const now = monotonicUs();
        if (last != 0 and now - last < interval) {
            var p = c.struct_pollfd{ .fd = 0, .events = c.POLLIN, .revents = 0 };
            _ = c.poll(&p, 1, @intCast((interval - (now - last)) / 1000 + 1));
            continue;
        }
        var f = Frame{};
        const frame = c.zwlr_screencopy_manager_v1_capture_output(copy_mgr, 1, target);
        _ = c.wl_proxy_add_dispatcher(@ptrCast(frame), onFrame, &f, null);
        while (!f.done and !f.failed) {
            if (c.wl_display_dispatch(display) < 0) die("compositor connection lost", .{});
        }
        if (f.failed or !usable(f.format)) {
            c.zwlr_screencopy_frame_v1_destroy(frame);
            if (f.failed) die("capture of {s} failed", .{want});
            die("no usable pixel format", .{});
        }
        if (f.w != cur.w or f.h != cur.h or f.stride != cur.stride or f.format != cur.format) {
            if (buffer) |b| {
                c.wl_buffer_destroy(b);
                _ = c.munmap(map, map_size);
            }
            map_size = @as(usize, f.stride) * f.h;
            const fd = memfd(map_size);
            if (fd < 0) die("no memory for the capture buffer", .{});
            const p = c.mmap(null, map_size, c.PROT_READ | c.PROT_WRITE, c.MAP_SHARED, fd, 0);
            if (p == c.MAP_FAILED) die("cannot map the capture buffer", .{});
            map = @ptrCast(p);
            const pool = c.wl_shm_create_pool(shm, fd, @intCast(map_size));
            buffer = c.wl_shm_pool_create_buffer(pool, 0, @intCast(f.w), @intCast(f.h), @intCast(f.stride), f.format);
            c.wl_shm_pool_destroy(pool);
            _ = c.close(fd);
            if (enc) |*e| e.deinit(alloc);
            enc = null;
            if (hw) |e| e.close();
            hw = null;
            if (y.len != 0) {
                alloc.free(y);
                alloc.free(u);
                alloc.free(v);
                alloc.free(out);
            }
            const cw = (f.w + 1) / 2;
            const ch = (f.h + 1) / 2;
            y = try alloc.alloc(u8, @as(usize, f.w) * f.h);
            u = try alloc.alloc(u8, @as(usize, cw) * ch);
            v = try alloc.alloc(u8, @as(usize, cw) * ch);
            if (mode != .software) {
                var why: [320]u8 = undefined;
                why[0] = 0;
                hw = Hardware.open(f.w, f.h, @intCast(fps), gop, &why);
                if (hw == null) {
                    const reason = std.mem.sliceTo(&why, 0);
                    if (mode == .hardware) die("no hardware encoder: {s}", .{reason});
                    std.debug.print("sinty-cast: software encoding, {s}\n", .{reason});
                }
            }
            if (hw) |e| {
                out = try alloc.alloc(u8, e.maxOutput());
                pending_config = true;
                std.debug.print("sinty-cast: {s} {d}x{d} at {d} fps, hardware encoding on {s}\n", .{ want, f.w, f.h, fps, e.name() });
            } else {
                enc = try h264.Encoder.init(alloc, f.w, f.h, gop);
                out = try alloc.alloc(u8, enc.?.maxOutput());
                const hl = enc.?.headers(out);
                emit(0, FLAG_CONFIG, out[0..hl]);
                std.debug.print("sinty-cast: {s} {d}x{d} at {d} fps\n", .{ want, f.w, f.h, fps });
            }
            force_key = true;
        }
        cur = f;
        if (force_key or copy_version < 2) {
            c.zwlr_screencopy_frame_v1_copy(frame, buffer);
        } else {
            c.zwlr_screencopy_frame_v1_copy_with_damage(frame, buffer);
        }
        if (!waitReady(display, &f, &force_key)) {
            c.zwlr_screencopy_frame_v1_destroy(frame);
            continue;
        }
        c.zwlr_screencopy_frame_v1_destroy(frame);
        if (f.failed) die("capture of {s} failed", .{want});
        last = monotonicUs();
        convert.bgrxToI420(map, f.stride, f.w, f.h, redFirst(f.format), f.invert, y, u, v);
        const cw = (f.w + 1) / 2;
        if (hw) |e| {
            var idr: c_int = 0;
            const n = e.frame(y, f.w, u, v, cw, force_key, out, &idr);
            if (n >= 0) {
                force_key = false;
                const coded = out[0..@intCast(n)];
                if (pending_config) {
                    var cfg: [512]u8 = undefined;
                    const cl = h264.parameterSets(coded, &cfg);
                    if (cl == 0) die("the hardware encoder wrote no parameter sets", .{});
                    emit(0, FLAG_CONFIG, cfg[0..cl]);
                    pending_config = false;
                }
                emit(last - start, if (idr != 0) FLAG_KEY else 0, coded);
                continue;
            }
            if (mode == .hardware) die("the hardware encoder failed", .{});
            std.debug.print("sinty-cast: the hardware encoder failed, switching to software encoding\n", .{});
            e.close();
            hw = null;
            alloc.free(out);
            enc = try h264.Encoder.init(alloc, f.w, f.h, gop);
            out = try alloc.alloc(u8, enc.?.maxOutput());
            const hl = enc.?.headers(out);
            emit(0, FLAG_CONFIG, out[0..hl]);
            force_key = true;
        }
        const res = enc.?.encode(.{
            .y = .{ .data = y.ptr, .stride = f.w },
            .u = .{ .data = u.ptr, .stride = cw },
            .v = .{ .data = v.ptr, .stride = cw },
        }, force_key, out);
        force_key = false;
        if (res.len == 0) continue;
        emit(last - start, if (res.idr) FLAG_KEY else 0, out[0..res.len]);
    }
}

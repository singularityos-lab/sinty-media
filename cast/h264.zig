const std = @import("std");

pub const Bits = struct {
    buf: []u8,
    len: usize = 0,
    acc: u64 = 0,
    nacc: u6 = 0,

    pub fn put(self: *Bits, value: u32, count: u6) void {
        var n = count;
        while (n > 0) {
            n -= 1;
            self.acc = (self.acc << 1) | ((value >> @intCast(n)) & 1);
            self.nacc += 1;
            if (self.nacc == 8) {
                self.buf[self.len] = @intCast(self.acc & 0xff);
                self.len += 1;
                self.acc = 0;
                self.nacc = 0;
            }
        }
    }

    pub fn ue(self: *Bits, value: u32) void {
        const v: u64 = @as(u64, value) + 1;
        const bits: u6 = @intCast(64 - @clz(v));
        self.put(0, bits - 1);
        var n = bits;
        while (n > 0) {
            n -= 1;
            self.put(@intCast((v >> @intCast(n)) & 1), 1);
        }
    }

    pub fn se(self: *Bits, value: i32) void {
        if (value > 0) self.ue(@intCast(2 * value - 1)) else self.ue(@intCast(-2 * value));
    }

    pub fn aligned(self: *const Bits) bool {
        return self.nacc == 0;
    }

    pub fn alignZero(self: *Bits) void {
        while (self.nacc != 0) self.put(0, 1);
    }

    pub fn bytes(self: *Bits, data: []const u8) void {
        std.debug.assert(self.nacc == 0);
        @memcpy(self.buf[self.len..][0..data.len], data);
        self.len += data.len;
    }

    pub fn trailing(self: *Bits) void {
        self.put(1, 1);
        self.alignZero();
    }
};

pub fn emitNal(out: []u8, pos: *usize, header: u8, rbsp: []const u8) void {
    const start = [_]u8{ 0, 0, 0, 1, header };
    @memcpy(out[pos.*..][0..5], &start);
    pos.* += 5;
    var zeros: usize = 0;
    for (rbsp) |b| {
        if (zeros >= 2 and b <= 3) {
            out[pos.*] = 3;
            pos.* += 1;
            zeros = 0;
        }
        out[pos.*] = b;
        pos.* += 1;
        zeros = if (b == 0) zeros + 1 else 0;
    }
}

pub const Plane = struct {
    data: [*]const u8,
    stride: usize,
};

pub fn parameterSets(stream: []const u8, out: []u8) usize {
    var len: usize = 0;
    var i: usize = 0;
    var start: ?usize = null;
    while (i + 3 <= stream.len) {
        const sc3 = stream[i] == 0 and stream[i + 1] == 0 and stream[i + 2] == 1;
        if (!sc3) {
            i += 1;
            continue;
        }
        const begin = if (i > 0 and stream[i - 1] == 0) i - 1 else i;
        if (start) |s| len = keep(stream[s..begin], out, len);
        start = begin;
        i += 3;
    }
    if (start) |s| len = keep(stream[s..], out, len);
    return len;
}

fn keep(nal: []const u8, out: []u8, len: usize) usize {
    var hdr: usize = 0;
    while (hdr < nal.len and nal[hdr] == 0) hdr += 1;
    if (hdr + 1 >= nal.len) return len;
    const kind = nal[hdr + 1] & 0x1f;
    if (kind != 7 and kind != 8) return len;
    if (len + nal.len > out.len) return len;
    @memcpy(out[len .. len + nal.len], nal);
    return len + nal.len;
}

test "parameter sets are split from a coded frame" {
    const stream = [_]u8{ 0, 0, 0, 1, 0x09, 0xf0, 0, 0, 0, 1, 0x67, 1, 2, 0, 0, 1, 0x68, 3, 0, 0, 1, 0x65, 9, 9 };
    var out: [32]u8 = undefined;
    const n = parameterSets(&stream, &out);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0, 0, 0, 1, 0x67, 1, 2, 0, 0, 1, 0x68, 3 }, out[0..n]);
}

pub const Picture = struct {
    y: Plane,
    u: Plane,
    v: Plane,
};

pub const Encoder = struct {
    width: u32,
    height: u32,
    mbw: u32,
    mbh: u32,
    ref: []u8,
    rbsp: []u8,
    have_ref: bool = false,
    frame_num: u32 = 0,
    idr_id: u32 = 0,
    gop: u32,
    since_idr: u32 = 0,

    pub const MB_BYTES = 384;

    pub fn init(alloc: std.mem.Allocator, width: u32, height: u32, gop: u32) !Encoder {
        const mbw = (width + 15) / 16;
        const mbh = (height + 15) / 16;
        const mbs = mbw * mbh;
        return .{
            .width = width,
            .height = height,
            .mbw = mbw,
            .mbh = mbh,
            .ref = try alloc.alloc(u8, mbs * MB_BYTES),
            .rbsp = try alloc.alloc(u8, mbs * (MB_BYTES + 8) + 64),
            .gop = gop,
        };
    }

    pub fn deinit(self: *Encoder, alloc: std.mem.Allocator) void {
        alloc.free(self.ref);
        alloc.free(self.rbsp);
    }

    pub fn maxOutput(self: *const Encoder) usize {
        return (self.rbsp.len * 3) / 2 + 256;
    }

    fn sample(p: Plane, x: u32, y: u32, w: u32, h: u32) u8 {
        const cx = @min(x, w - 1);
        const cy = @min(y, h - 1);
        return p.data[cy * p.stride + cx];
    }

    fn gather(self: *const Encoder, pic: Picture, mbx: u32, mby: u32, out: *[MB_BYTES]u8) void {
        var i: usize = 0;
        var y: u32 = 0;
        while (y < 16) : (y += 1) {
            var x: u32 = 0;
            while (x < 16) : (x += 1) {
                out[i] = sample(pic.y, mbx * 16 + x, mby * 16 + y, self.width, self.height);
                i += 1;
            }
        }
        const cw = (self.width + 1) / 2;
        const ch = (self.height + 1) / 2;
        for ([_]Plane{ pic.u, pic.v }) |p| {
            y = 0;
            while (y < 8) : (y += 1) {
                var x: u32 = 0;
                while (x < 8) : (x += 1) {
                    out[i] = sample(p, mbx * 8 + x, mby * 8 + y, cw, ch);
                    i += 1;
                }
            }
        }
    }

    fn sps(self: *const Encoder, out: []u8, pos: *usize) void {
        var raw: [64]u8 = undefined;
        var b = Bits{ .buf = &raw };
        b.put(66, 8);
        b.put(0b11000000, 8);
        const mbs = self.mbw * self.mbh;
        const level: u32 = if (mbs <= 1620) 31 else if (mbs <= 3600) 32 else if (mbs <= 8192) 40 else 51;
        b.put(level, 8);
        b.ue(0);
        b.ue(0);
        b.ue(2);
        b.ue(1);
        b.put(0, 1);
        b.ue(self.mbw - 1);
        b.ue(self.mbh - 1);
        b.put(1, 1);
        b.put(1, 1);
        const crop_r = (self.mbw * 16 - self.width) / 2;
        const crop_b = (self.mbh * 16 - self.height) / 2;
        if (crop_r != 0 or crop_b != 0) {
            b.put(1, 1);
            b.ue(0);
            b.ue(crop_r);
            b.ue(0);
            b.ue(crop_b);
        } else b.put(0, 1);
        b.put(0, 1);
        b.trailing();
        emitNal(out, pos, 0x67, raw[0..b.len]);
    }

    fn pps(out: []u8, pos: *usize) void {
        var raw: [16]u8 = undefined;
        var b = Bits{ .buf = &raw };
        b.ue(0);
        b.ue(0);
        b.put(0, 1);
        b.put(0, 1);
        b.ue(0);
        b.ue(0);
        b.ue(0);
        b.put(0, 1);
        b.put(0, 2);
        b.se(0);
        b.se(0);
        b.se(0);
        b.put(1, 1);
        b.put(0, 1);
        b.put(0, 1);
        b.trailing();
        emitNal(out, pos, 0x68, raw[0..b.len]);
    }

    pub fn headers(self: *const Encoder, out: []u8) usize {
        var pos: usize = 0;
        self.sps(out, &pos);
        pps(out, &pos);
        return pos;
    }

    pub const Result = struct {
        len: usize,
        idr: bool,
        coded_mbs: u32,
    };

    pub fn encode(self: *Encoder, pic: Picture, force_idr: bool, out: []u8) Result {
        const idr = force_idr or !self.have_ref or self.since_idr >= self.gop;
        var pos: usize = 0;
        if (idr) pos = self.headers(out);
        var b = Bits{ .buf = self.rbsp };
        b.ue(0);
        b.ue(if (idr) 7 else 5);
        b.ue(0);
        if (idr) {
            self.frame_num = 0;
        }
        b.put(self.frame_num & 0xf, 4);
        if (idr) {
            b.ue(self.idr_id & 0xffff);
            self.idr_id +%= 1;
            b.put(0, 1);
            b.put(0, 1);
        } else {
            b.put(0, 1);
            b.put(0, 1);
            b.put(0, 1);
        }
        b.se(0);
        b.ue(1);
        var mb: [MB_BYTES]u8 = undefined;
        var skip: u32 = 0;
        var coded: u32 = 0;
        var mby: u32 = 0;
        while (mby < self.mbh) : (mby += 1) {
            var mbx: u32 = 0;
            while (mbx < self.mbw) : (mbx += 1) {
                self.gather(pic, mbx, mby, &mb);
                const at = (mby * self.mbw + mbx) * MB_BYTES;
                const prev = self.ref[at..][0..MB_BYTES];
                if (!idr and std.mem.eql(u8, prev, &mb)) {
                    skip += 1;
                    continue;
                }
                if (!idr) {
                    b.ue(skip);
                    skip = 0;
                    b.ue(30);
                } else b.ue(25);
                b.alignZero();
                b.bytes(&mb);
                @memcpy(prev, &mb);
                coded += 1;
            }
        }
        if (!idr and coded == 0) return .{ .len = 0, .idr = false, .coded_mbs = 0 };
        if (!idr and skip > 0) b.ue(skip);
        b.trailing();
        emitNal(out, &pos, if (idr) 0x65 else 0x41, b.buf[0..b.len]);
        self.have_ref = true;
        if (idr) self.since_idr = 1 else self.since_idr += 1;
        self.frame_num = (self.frame_num + 1) & 0xf;
        return .{ .len = pos, .idr = idr, .coded_mbs = coded };
    }
};

test "exp-golomb" {
    var raw: [8]u8 = undefined;
    var b = Bits{ .buf = &raw };
    b.ue(0);
    b.ue(1);
    b.ue(2);
    b.ue(3);
    b.put(0, 1);
    try std.testing.expectEqual(@as(u8, 0b10100110), raw[0]);
    try std.testing.expectEqual(@as(u6, 5), b.nacc);
}

test "unchanged pictures do not consume frame numbers" {
    const alloc = std.testing.allocator;
    var enc = try Encoder.init(alloc, 32, 32, 30);
    defer enc.deinit(alloc);
    var y = [_]u8{100} ** (32 * 32);
    var u = [_]u8{128} ** (16 * 16);
    var v = [_]u8{128} ** (16 * 16);
    const out = try alloc.alloc(u8, enc.maxOutput());
    defer alloc.free(out);
    const pic = Picture{ .y = .{ .data = &y, .stride = 32 }, .u = .{ .data = &u, .stride = 16 }, .v = .{ .data = &v, .stride = 16 } };
    try std.testing.expect(enc.encode(pic, false, out).idr);
    try std.testing.expectEqual(@as(u32, 1), enc.frame_num);
    try std.testing.expectEqual(@as(usize, 0), enc.encode(pic, false, out).len);
    try std.testing.expectEqual(@as(u32, 1), enc.frame_num);
    y[0] = 7;
    const res = enc.encode(pic, false, out);
    try std.testing.expect(res.len > 0 and !res.idr and res.coded_mbs == 1);
    try std.testing.expectEqual(@as(u32, 2), enc.frame_num);
}

test "emulation prevention" {
    var out: [16]u8 = undefined;
    var pos: usize = 0;
    emitNal(&out, &pos, 0x65, &[_]u8{ 0, 0, 1, 0, 0, 0 });
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0, 0, 0, 1, 0x65, 0, 0, 3, 1, 0, 0, 3, 0 }, out[0..pos]);
}

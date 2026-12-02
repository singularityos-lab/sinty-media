const std = @import("std");
const c = @import("../c.zig").c;

comptime {
    @import("../abi.zig").check(@This());
}

const N: ?*anyopaque = null;
const MAXINT = std.math.maxInt(c.gint);

fn setName(out: [*c][*c]u8, v: [*c]u8) void {
    if (out != null) out.* = v else c.g_free(v);
}

const layout = [_]struct { mask: u32, pos: c.GstAudioChannelPosition }{
    .{ .mask = 0x00001, .pos = c.GST_AUDIO_CHANNEL_POSITION_FRONT_LEFT },
    .{ .mask = 0x00002, .pos = c.GST_AUDIO_CHANNEL_POSITION_FRONT_RIGHT },
    .{ .mask = 0x00004, .pos = c.GST_AUDIO_CHANNEL_POSITION_FRONT_CENTER },
    .{ .mask = 0x00008, .pos = c.GST_AUDIO_CHANNEL_POSITION_LFE1 },
    .{ .mask = 0x00010, .pos = c.GST_AUDIO_CHANNEL_POSITION_REAR_LEFT },
    .{ .mask = 0x00020, .pos = c.GST_AUDIO_CHANNEL_POSITION_REAR_RIGHT },
    .{ .mask = 0x00040, .pos = c.GST_AUDIO_CHANNEL_POSITION_FRONT_LEFT_OF_CENTER },
    .{ .mask = 0x00080, .pos = c.GST_AUDIO_CHANNEL_POSITION_FRONT_RIGHT_OF_CENTER },
    .{ .mask = 0x00100, .pos = c.GST_AUDIO_CHANNEL_POSITION_REAR_CENTER },
    .{ .mask = 0x00200, .pos = c.GST_AUDIO_CHANNEL_POSITION_SIDE_LEFT },
    .{ .mask = 0x00400, .pos = c.GST_AUDIO_CHANNEL_POSITION_SIDE_RIGHT },
    .{ .mask = 0x00800, .pos = c.GST_AUDIO_CHANNEL_POSITION_TOP_CENTER },
    .{ .mask = 0x01000, .pos = c.GST_AUDIO_CHANNEL_POSITION_TOP_FRONT_LEFT },
    .{ .mask = 0x02000, .pos = c.GST_AUDIO_CHANNEL_POSITION_TOP_FRONT_CENTER },
    .{ .mask = 0x04000, .pos = c.GST_AUDIO_CHANNEL_POSITION_TOP_FRONT_RIGHT },
    .{ .mask = 0x08000, .pos = c.GST_AUDIO_CHANNEL_POSITION_TOP_REAR_LEFT },
    .{ .mask = 0x10000, .pos = c.GST_AUDIO_CHANNEL_POSITION_TOP_REAR_CENTER },
    .{ .mask = 0x20000, .pos = c.GST_AUDIO_CHANNEL_POSITION_TOP_REAR_RIGHT },
};

fn extMask(caps: [*c]c.GstCaps, n: c.gint, bits: u32, reorder: [*c]c.gint) bool {
    if (n < 1) return false;
    const cnt: usize = @intCast(n);
    const from: [*]c.GstAudioChannelPosition = @ptrCast(@alignCast(c.g_malloc(@sizeOf(c.GstAudioChannelPosition) * cnt)));
    const to: [*]c.GstAudioChannelPosition = @ptrCast(@alignCast(c.g_malloc(@sizeOf(c.GstAudioChannelPosition) * cnt)));
    defer c.g_free(from);
    defer c.g_free(to);
    var mask: u64 = 0;
    var p: usize = 0;
    for (layout) |l| {
        if (bits & l.mask == 0) continue;
        if (p >= cnt) {
            mask = 0;
            break;
        }
        mask |= @as(u64, 1) << @intCast(l.pos);
        from[p] = l.pos;
        p += 1;
    }
    if (mask > 0 and reorder != null) {
        while (p < cnt) : (p += 1) from[p] = c.GST_AUDIO_CHANNEL_POSITION_INVALID;
        @memcpy(to[0..cnt], from[0..cnt]);
        if (c.gst_audio_channel_positions_to_valid_order(to, n) == 0) return false;
        if (c.gst_audio_get_channel_reorder_map(n, from, to, reorder) == 0) return false;
    }
    c.gst_caps_set_simple(caps, "channel-mask", c.gst_bitmask_get_type(), mask, N);
    return true;
}

const default_reorder = [8][8]c.gint{
    .{ 0, 0, 0, 0, 0, 0, 0, 0 },
    .{ 0, 1, 0, 0, 0, 0, 0, 0 },
    .{ 0, 1, 2, 0, 0, 0, 0, 0 },
    .{ 0, 1, 2, 3, 0, 0, 0, 0 },
    .{ 0, 1, 3, 4, 2, 0, 0, 0 },
    .{ 0, 1, 4, 5, 2, 3, 0, 0 },
    .{ 0, 1, 4, 5, 2, 3, 6, 0 },
    .{ 0, 1, 4, 5, 2, 3, 6, 7 },
};

fn defaultMask(caps: [*c]c.GstCaps, n: c.gint, reorder: [*c]c.gint) void {
    if (n <= 1) return;
    const mask = c.gst_audio_channel_get_fallback_mask(n);
    if (reorder != null and n <= 8) {
        const k: usize = @intCast(n);
        @memcpy(reorder[0..k], default_reorder[k - 1][0..k]);
    }
    c.gst_caps_set_simple(caps, "channel-mask", c.gst_bitmask_get_type(), mask, N);
}

fn extDefaultMask(n: c.guint) u32 {
    var m: u32 = 0;
    switch (n) {
        11 => m = 0x00400 | 0x00200 | 0x00100 | 0x00080 | 0x00040 | 0x00020 | 0x00010 | 0x00008 | 0x00004 | 0x00002 | 0x00001,
        9 => m = 0x00100 | 0x00080 | 0x00040 | 0x00020 | 0x00010 | 0x00008 | 0x00004 | 0x00002 | 0x00001,
        8 => m = 0x00080 | 0x00040 | 0x00020 | 0x00010 | 0x00008 | 0x00004 | 0x00002 | 0x00001,
        6 => m = 0x00020 | 0x00010 | 0x00008 | 0x00004 | 0x00002 | 0x00001,
        4 => m = 0x00008 | 0x00004 | 0x00002 | 0x00001,
        3 => m = 0x00004 | 0x00002 | 0x00001,
        2 => m = 0x00002 | 0x00001,
        else => {},
    }
    return m;
}

fn roundUp8(v: c.gint) c.gint {
    return (v + 7) & ~@as(c.gint, 7);
}

fn intFormat(wd: c.gint) c.GstAudioFormat {
    return c.gst_audio_format_build_integer(@intFromBool(wd != 8), c.G_LITTLE_ENDIAN, wd, wd);
}

fn rawCaps(fmt: [*c]const u8, ch: c.gint) [*c]c.GstCaps {
    return c.gst_caps_new_simple("audio/x-raw", "format", c.G_TYPE_STRING, fmt, "layout", c.G_TYPE_STRING, "interleaved", "channels", c.G_TYPE_INT, ch, N);
}

fn fixLaw(strf: [*c]c.gst_riff_strf_auds) void {
    if (strf == null) return;
    const s = &strf[0];
    if (s.bits_per_sample != 8) {
        s.bits_per_sample = 8;
        s.blockalign = @truncate((@as(c.guint, s.bits_per_sample) * s.channels) / 8);
        s.av_bps = s.blockalign *% s.rate;
    }
    if (s.av_bps == 0 or s.blockalign == 0) {
        s.blockalign = @truncate((@as(c.guint, s.bits_per_sample) * s.channels) / 8);
        s.av_bps = s.blockalign *% s.rate;
    }
}

fn fixLawExt(strf: [*c]c.gst_riff_strf_auds) void {
    if (strf == null) return;
    const s = &strf[0];
    if (s.bits_per_sample != 8) {
        s.bits_per_sample = 8;
        s.av_bps = 8;
        s.blockalign = @truncate(s.av_bps *% s.channels);
    }
    if (s.av_bps == 0 or s.blockalign == 0) {
        s.av_bps = s.bits_per_sample;
        s.blockalign = @truncate(s.av_bps *% s.channels);
    }
}

fn adpcmRate(strf: [*c]c.gst_riff_strf_auds, header: c.guint, mul: c.gint, add: c.gint) void {
    if (strf == null) return;
    const s = &strf[0];
    s.av_bps = 0;
    if (s.channels != 0 and s.rate != 0 and s.blockalign != 0 and (s.blockalign / s.channels) >= header) {
        const spb: c.gint = (@as(c.gint, s.blockalign / s.channels) - @as(c.gint, @intCast(header))) * mul + add;
        s.av_bps = @truncate(c.gst_util_uint64_scale_int(s.rate, s.blockalign, spb));
    }
}


pub export fn gst_riff_create_audio_caps(codec: c_ushort, strh: [*c]c.gst_riff_strh, strf: [*c]c.gst_riff_strf_auds, strf_data: [*c]c.GstBuffer, strd_data: [*c]c.GstBuffer, name: [*c][*c]u8, reorder: [*c]c.gint) [*c]c.GstCaps {
    var block_align = false;
    var rate_chan = true;
    var caps: [*c]c.GstCaps = null;
    if (reorder != null) @memset(reorder[0..18], -1);
    switch (@as(c_int, codec)) {
        c.GST_RIFF_WAVE_FORMAT_PCM => {
            if (strf != null) {
                const s = &strf[0];
                const ba: c.gint = s.blockalign;
                const ch: c.gint = s.channels;
                var wd: c.gint = 0;
                if (ba > 4 * ch) {
                    wd = roundUp8(s.bits_per_sample);
                } else if (ba != 0) {
                    wd = @divTrunc(ba * 8, ch);
                } else wd = roundUp8(s.bits_per_sample);
                if (s.bits_per_sample > 32) s.bits_per_sample = @intCast(wd);
                const fmt = intFormat(wd);
                if (fmt == c.GST_AUDIO_FORMAT_UNKNOWN) return null;
                caps = rawCaps(c.gst_audio_format_to_string(fmt), ch);
                if (ch <= 8) defaultMask(caps, ch, reorder);
            } else caps = c.gst_caps_from_string("audio/x-raw, format = (string) { S8, U8, S16LE, U16LE, S24LE, U24LE, S32LE, U32LE }, layout = (string) interleaved");
            if (name != null and strf != null) name.* = c.g_strdup_printf("Uncompressed %d-bit PCM audio", @as(c_int, strf[0].bits_per_sample));
        },
        c.GST_RIFF_WAVE_FORMAT_ADPCM => {
            adpcmRate(strf, 7, 2, 2);
            caps = c.gst_caps_new_simple("audio/x-adpcm", "layout", c.G_TYPE_STRING, "microsoft", N);
            setName(name, c.g_strdup("ADPCM audio"));
            block_align = true;
        },
        c.GST_RIFF_WAVE_FORMAT_IEEE_FLOAT => {
            if (strf != null) {
                const ba: c.gint = strf[0].blockalign;
                const ch: c.gint = strf[0].channels;
                if (ba > 0 and ch > 0 and (ba == 8 * ch or ba == 4 * ch)) {
                    const wd = @divTrunc(ba * 8, ch);
                    caps = rawCaps(if (wd == 64) "F64LE" else "F32LE", ch);
                    if (ch <= 8) defaultMask(caps, ch, reorder);
                } else return null;
            } else caps = c.gst_caps_from_string("audio/x-raw, format = (string) { F32LE, F64LE }, layout = (string) interleaved");
            if (name != null and strf != null) name.* = c.g_strdup_printf("Uncompressed %d-bit IEEE float audio", @as(c_int, strf[0].bits_per_sample));
        },
        c.GST_RIFF_WAVE_FORMAT_ALAW => {
            fixLaw(strf);
            caps = c.gst_caps_new_empty_simple("audio/x-alaw");
            setName(name, c.g_strdup("A-law audio"));
        },
        c.GST_RIFF_WAVE_FORMAT_WMS => {
            caps = c.gst_caps_new_empty_simple("audio/x-wms");
            if (strf != null) {
                c.gst_caps_set_simple(caps, "bitrate", c.G_TYPE_INT, @as(c.gint, @bitCast(strf[0].av_bps *% 8)), "width", c.G_TYPE_INT, @as(c.gint, strf[0].bits_per_sample), "depth", c.G_TYPE_INT, @as(c.gint, strf[0].bits_per_sample), N);
            } else c.gst_caps_set_simple(caps, "bitrate", c.gst_int_range_get_type(), @as(c.gint, 0), @as(c.gint, MAXINT), N);
            setName(name, c.g_strdup("Windows Media Audio Speech"));
            block_align = true;
        },
        c.GST_RIFF_WAVE_FORMAT_MULAW => {
            fixLaw(strf);
            caps = c.gst_caps_new_empty_simple("audio/x-mulaw");
            setName(name, c.g_strdup("Mu-law audio"));
        },
        c.GST_RIFF_WAVE_FORMAT_DVI_ADPCM => {
            adpcmRate(strf, 4, 2, 1);
            caps = c.gst_caps_new_simple("audio/x-adpcm", "layout", c.G_TYPE_STRING, "dvi", N);
            setName(name, c.g_strdup("DVI ADPCM audio"));
            block_align = true;
        },
        c.GST_RIFF_WAVE_FORMAT_ADPCM_G722 => {
            caps = c.gst_caps_new_empty_simple("audio/G722");
            setName(name, c.g_strdup("G722 audio"));
        },
        c.GST_RIFF_WAVE_FORMAT_ITU_G726_ADPCM => {
            var bitrate: c.gint = 0;
            if (strf != null) {
                const s = &strf[0];
                if (s.av_bps == 2000 or s.av_bps == 3000 or s.av_bps == 4000 or s.av_bps == 5000) {
                    s.blockalign = @truncate(s.av_bps / 1000);
                    bitrate = @intCast(s.av_bps * 8);
                } else if (s.blockalign >= 2 and s.blockalign <= 5) bitrate = @as(c.gint, s.blockalign) * 8000;
            }
            caps = if (bitrate > 0) c.gst_caps_new_simple("audio/x-adpcm", "layout", c.G_TYPE_STRING, "g726", "bitrate", c.G_TYPE_INT, bitrate, N) else c.gst_caps_new_simple("audio/x-adpcm", "layout", c.G_TYPE_STRING, "g726", N);
            setName(name, c.g_strdup("G726 ADPCM audio"));
            block_align = true;
        },
        c.GST_RIFF_WAVE_FORMAT_DSP_TRUESPEECH => {
            caps = c.gst_caps_new_empty_simple("audio/x-truespeech");
            setName(name, c.g_strdup("DSP Group TrueSpeech"));
        },
        c.GST_RIFF_WAVE_FORMAT_GSM610, c.GST_RIFF_WAVE_FORMAT_MSN => {
            caps = c.gst_caps_new_empty_simple("audio/ms-gsm");
            setName(name, c.g_strdup("MS GSM audio"));
        },
        c.GST_RIFF_WAVE_FORMAT_MPEGL12 => {
            caps = c.gst_caps_new_simple("audio/mpeg", "mpegversion", c.G_TYPE_INT, @as(c.gint, 1), "layer", c.G_TYPE_INT, @as(c.gint, 2), N);
            setName(name, c.g_strdup("MPEG-1 layer 2"));
        },
        c.GST_RIFF_WAVE_FORMAT_MPEGL3 => {
            caps = c.gst_caps_new_simple("audio/mpeg", "mpegversion", c.G_TYPE_INT, @as(c.gint, 1), "layer", c.G_TYPE_INT, @as(c.gint, 3), N);
            setName(name, c.g_strdup("MPEG-1 layer 3"));
        },
        c.GST_RIFF_WAVE_FORMAT_AMR_NB => {
            caps = c.gst_caps_new_empty_simple("audio/AMR");
            setName(name, c.g_strdup("AMR Narrow Band (NB)"));
        },
        c.GST_RIFF_WAVE_FORMAT_AMR_WB => {
            caps = c.gst_caps_new_empty_simple("audio/AMR-WB");
            setName(name, c.g_strdup("AMR Wide Band (WB)"));
        },
        c.GST_RIFF_WAVE_FORMAT_VORBIS1, c.GST_RIFF_WAVE_FORMAT_VORBIS2, c.GST_RIFF_WAVE_FORMAT_VORBIS3, c.GST_RIFF_WAVE_FORMAT_VORBIS1PLUS, c.GST_RIFF_WAVE_FORMAT_VORBIS2PLUS, c.GST_RIFF_WAVE_FORMAT_VORBIS3PLUS => {
            caps = c.gst_caps_new_empty_simple("audio/x-vorbis");
            setName(name, c.g_strdup("Vorbis"));
        },
        c.GST_RIFF_WAVE_FORMAT_A52 => {
            caps = c.gst_caps_new_empty_simple("audio/x-ac3");
            setName(name, c.g_strdup("AC-3 audio"));
        },
        c.GST_RIFF_WAVE_FORMAT_DTS => {
            caps = c.gst_caps_new_empty_simple("audio/x-dts");
            setName(name, c.g_strdup("DTS audio"));
            rate_chan = false;
        },
        c.GST_RIFF_WAVE_FORMAT_AAC, c.GST_RIFF_WAVE_FORMAT_AAC_AC, c.GST_RIFF_WAVE_FORMAT_AAC_pm => {
            caps = c.gst_caps_new_simple("audio/mpeg", "mpegversion", c.G_TYPE_INT, @as(c.gint, 4), N);
            setName(name, c.g_strdup("MPEG-4 AAC audio"));
        },
        c.GST_RIFF_WAVE_FORMAT_WMAV1, c.GST_RIFF_WAVE_FORMAT_WMAV2, c.GST_RIFF_WAVE_FORMAT_WMAV3, c.GST_RIFF_WAVE_FORMAT_WMAV3_L => {
            const version: c.gint = @as(c.gint, codec) - c.GST_RIFF_WAVE_FORMAT_WMAV1 + 1;
            block_align = true;
            caps = c.gst_caps_new_simple("audio/x-wma", "wmaversion", c.G_TYPE_INT, version, N);
            setName(name, if (codec == c.GST_RIFF_WAVE_FORMAT_WMAV3_L) c.g_strdup("WMA Lossless") else c.g_strdup_printf("WMA Version %d", version + 6));
            if (strf != null) {
                c.gst_caps_set_simple(caps, "bitrate", c.G_TYPE_INT, @as(c.gint, @bitCast(strf[0].av_bps *% 8)), "depth", c.G_TYPE_INT, @as(c.gint, strf[0].bits_per_sample), N);
            } else c.gst_caps_set_simple(caps, "bitrate", c.gst_int_range_get_type(), @as(c.gint, 0), @as(c.gint, MAXINT), N);
        },
        c.GST_RIFF_WAVE_FORMAT_SONY_ATRAC3 => {
            caps = c.gst_caps_new_empty_simple("audio/x-vnd.sony.atrac3");
            setName(name, c.g_strdup("Sony ATRAC3"));
        },
        c.GST_RIFF_WAVE_FORMAT_SIREN => {
            caps = c.gst_caps_new_empty_simple("audio/x-siren");
            setName(name, c.g_strdup("Siren7"));
            rate_chan = false;
        },
        c.GST_RIFF_WAVE_FORMAT_ADPCM_IMA_DK4 => {
            caps = c.gst_caps_new_simple("audio/x-adpcm", "layout", c.G_TYPE_STRING, "dk4", N);
            setName(name, c.g_strdup("IMA/DK4 ADPCM"));
        },
        c.GST_RIFF_WAVE_FORMAT_ADPCM_IMA_DK3 => {
            caps = c.gst_caps_new_simple("audio/x-adpcm", "layout", c.G_TYPE_STRING, "dk3", N);
            setName(name, c.g_strdup("IMA/DK3 ADPCM"));
        },
        c.GST_RIFF_WAVE_FORMAT_ADPCM_IMA_WAV => {
            caps = c.gst_caps_new_simple("audio/x-adpcm", "layout", c.G_TYPE_STRING, "dvi", N);
            setName(name, c.g_strdup("IMA/WAV ADPCM"));
        },
        c.GST_RIFF_WAVE_FORMAT_EXTENSIBLE => {
            if (strf_data == null) return null;
            if (c.gst_buffer_get_size(strf_data) < 22) return null;
            var map: c.GstMapInfo = undefined;
            _ = c.gst_buffer_map(strf_data, &map, c.GST_MAP_READ);
            const d: [*]const u8 = map.data;
            var mask = std.mem.readInt(u32, d[2..6], .little);
            const g = [4]u32{ std.mem.readInt(u32, d[6..10], .little), std.mem.readInt(u32, d[10..14], .little), std.mem.readInt(u32, d[14..18], .little), std.mem.readInt(u32, d[18..22], .little) };
            c.gst_buffer_unmap(strf_data, &map);
            if (g[1] == 0x00100000 and g[2] == 0xaa000080 and g[3] == 0x719b3800) {
                if (g[0] == 1) {
                    if (strf != null and strf[0].blockalign != 0 and strf[0].channels != 0 and strf[0].rate != 0) {
                        const wd = @divTrunc(@as(c.gint, strf[0].blockalign) * 8, @as(c.gint, strf[0].channels));
                        caps = c.gst_caps_new_simple("audio/x-raw", "format", c.G_TYPE_STRING, c.gst_audio_format_to_string(intFormat(wd)), "layout", c.G_TYPE_STRING, "interleaved", "channels", c.G_TYPE_INT, @as(c.gint, strf[0].channels), "rate", c.G_TYPE_INT, @as(c.gint, @bitCast(strf[0].rate)), N);
                        if (name != null) name.* = c.g_strdup_printf("Uncompressed %d-bit PCM audio", @as(c_int, strf[0].bits_per_sample));
                    }
                } else if (g[0] == 3) {
                    if (strf != null and strf[0].blockalign != 0 and strf[0].channels != 0 and strf[0].rate != 0) {
                        const wd = @divTrunc(@as(c.gint, strf[0].blockalign) * 8, @as(c.gint, strf[0].channels));
                        caps = c.gst_caps_new_simple("audio/x-raw", "format", c.G_TYPE_STRING, @as([*:0]const u8, if (wd == 32) "F32LE" else "F64LE"), "layout", c.G_TYPE_STRING, "interleaved", "channels", c.G_TYPE_INT, @as(c.gint, strf[0].channels), "rate", c.G_TYPE_INT, @as(c.gint, @bitCast(strf[0].rate)), N);
                        if (name != null) name.* = c.g_strdup_printf("Uncompressed %d-bit IEEE float audio", @as(c_int, strf[0].bits_per_sample));
                    }
                } else if (g[0] == 6) {
                    fixLawExt(strf);
                    caps = c.gst_caps_new_empty_simple("audio/x-alaw");
                    setName(name, c.g_strdup("A-law audio"));
                } else if (g[0] == 7) {
                    fixLawExt(strf);
                    caps = c.gst_caps_new_empty_simple("audio/x-mulaw");
                    setName(name, c.g_strdup("Mu-law audio"));
                } else if (g[0] == 0x92) {
                    caps = c.gst_caps_new_empty_simple("audio/x-ac3");
                    setName(name, c.g_strdup("wavext AC-3 SPDIF audio"));
                } else if (g[0] & 0xffff == c.GST_RIFF_WAVE_FORMAT_EXTENSIBLE) {} else {
                    caps = gst_riff_create_audio_caps(@truncate(g[0]), strh, strf, strf_data, strd_data, name, reorder);
                    if (caps != null) {
                        if (name != null) {
                            const tmp = name.*;
                            name.* = c.g_strjoin("wavext ", tmp, @as([*c]const u8, null));
                            c.g_free(tmp);
                        }
                        return caps;
                    }
                }
            } else if (g[0] == 0x6ba47966 and g[1] == 0x41783f83 and g[2] == 0xf0006596 and g[3] == 0xe59262bf) {
                caps = c.gst_caps_new_empty_simple("application/x-ogg-avi");
                setName(name, c.g_strdup("Ogg-AVI"));
            }
            if (caps == null) return null;
            if (strf != null) {
                if (mask == 0 and strf[0].channels > 1) mask = extDefaultMask(strf[0].channels);
                if ((mask != 0 or strf[0].channels > 1) and !extMask(caps, strf[0].channels, mask, reorder)) {
                    c.gst_caps_unref(caps);
                    caps = null;
                }
                rate_chan = false;
            }
        },
        c.GST_RIFF_WAVE_FORMAT_VOXWARE_AC8, c.GST_RIFF_WAVE_FORMAT_VOXWARE_AC10, c.GST_RIFF_WAVE_FORMAT_VOXWARE_AC16, c.GST_RIFF_WAVE_FORMAT_VOXWARE_AC20, c.GST_RIFF_WAVE_FORMAT_VOXWARE_METAVOICE, c.GST_RIFF_WAVE_FORMAT_VOXWARE_METASOUND, c.GST_RIFF_WAVE_FORMAT_VOXWARE_RT29HW, c.GST_RIFF_WAVE_FORMAT_VOXWARE_VR12, c.GST_RIFF_WAVE_FORMAT_VOXWARE_VR18, c.GST_RIFF_WAVE_FORMAT_VOXWARE_TQ40, c.GST_RIFF_WAVE_FORMAT_VOXWARE_TQ60 => {
            caps = c.gst_caps_new_simple("audio/x-voxware", "voxwaretype", c.G_TYPE_INT, @as(c.gint, codec), N);
            setName(name, c.g_strdup("Voxware"));
        },
        else => return null,
    }
    if (strf != null) {
        if (rate_chan) c.gst_caps_set_simple(caps, "rate", c.G_TYPE_INT, @as(c.gint, @bitCast(strf[0].rate)), "channels", c.G_TYPE_INT, @as(c.gint, strf[0].channels), N);
        if (block_align) c.gst_caps_set_simple(caps, "block_align", c.G_TYPE_INT, @as(c.gint, strf[0].blockalign), N);
    } else if (block_align) c.gst_caps_set_simple(caps, "block_align", c.gst_int_range_get_type(), @as(c.gint, 1), @as(c.gint, MAXINT), N);
    if (strf_data != null or strd_data != null) c.gst_caps_set_simple(caps, "codec_data", c.gst_buffer_get_type(), if (strf_data != null) strf_data else strd_data, N);
    return caps;
}

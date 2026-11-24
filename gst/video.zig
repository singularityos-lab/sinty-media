comptime {
    _ = @import("video/enumtypes.zig");
    _ = @import("video/format.zig");
    _ = @import("video/tiled.zig");
    _ = @import("video/color.zig");
    _ = @import("video/chroma.zig");
    _ = @import("video/multiview.zig");
    _ = @import("video/info.zig");
    _ = @import("video/dma.zig");
    _ = @import("video/hdr.zig");
    _ = @import("video/misc.zig");
    _ = @import("video/timecode.zig");
    _ = @import("video/meta.zig");
    _ = @import("video/frame.zig");
    _ = @import("video/event.zig");
    _ = @import("video/pool.zig");
    _ = @import("video/codecutils.zig");
    _ = @import("video/resampler.zig");
    _ = @import("video/scaler.zig");
    _ = @import("video/dither.zig");
    _ = @import("video/converter.zig");
    _ = @import("video/blend.zig");
    _ = @import("video/overlay.zig");
    _ = @import("video/anc.zig");
    _ = @import("video/navigation.zig");
    _ = @import("video/interfaces.zig");
    _ = @import("video/sinkfilter.zig");
    _ = @import("video/convertframe.zig");
    _ = @import("video/dmabufpool.zig");
    _ = @import("video/vdecoder.zig");
    _ = @import("video/vencoder.zig");
    _ = @import("video/vaggregator.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

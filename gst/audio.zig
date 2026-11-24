comptime {
    _ = @import("audio/enumtypes.zig");
    _ = @import("audio/format.zig");
    _ = @import("audio/channels.zig");
    _ = @import("audio/info.zig");
    _ = @import("audio/clip.zig");
    _ = @import("audio/buffer.zig");
    _ = @import("audio/meta.zig");
    _ = @import("audio/volume.zig");
    _ = @import("audio/iec61937.zig");
    _ = @import("audio/dsd.zig");
    _ = @import("audio/streamalign.zig");
    _ = @import("audio/clock.zig");
    _ = @import("audio/quantize.zig");
    _ = @import("audio/channelmixer.zig");
    _ = @import("audio/resampler.zig");
    _ = @import("audio/converter.zig");
    _ = @import("audio/ringbuffer.zig");
    _ = @import("audio/basesink.zig");
    _ = @import("audio/sink.zig");
    _ = @import("audio/basesrc.zig");
    _ = @import("audio/src.zig");
    _ = @import("audio/filter.zig");
    _ = @import("audio/decoder.zig");
    _ = @import("audio/encoder.zig");
    _ = @import("audio/aggregator.zig");
    _ = @import("audio/cdsrc.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

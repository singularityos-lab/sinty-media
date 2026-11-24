comptime {
    _ = @import("base/bytereader.zig");
    _ = @import("base/bytewriter.zig");
    _ = @import("base/bitreader.zig");
    _ = @import("base/bitwriter.zig");
    _ = @import("base/queuearray.zig");
    _ = @import("base/flowcombiner.zig");
    _ = @import("base/adapter.zig");
    _ = @import("base/dataqueue.zig");
    _ = @import("base/typefindhelper.zig");
    _ = @import("base/basesrc.zig");
    _ = @import("base/pushsrc.zig");
    _ = @import("base/basesink.zig");
    _ = @import("base/basetransform.zig");
    _ = @import("base/aggregator.zig");
    _ = @import("base/collectpads.zig");
    _ = @import("base/baseparse.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

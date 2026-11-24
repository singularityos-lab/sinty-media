comptime {
    _ = @import("riff/read.zig");
    _ = @import("riff/media.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

comptime {
    _ = @import("controller/sources.zig");
    _ = @import("controller/bindings.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

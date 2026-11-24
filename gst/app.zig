comptime {
    _ = @import("app/enums.zig");
    _ = @import("app/appsrc.zig");
    _ = @import("app/appsink.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

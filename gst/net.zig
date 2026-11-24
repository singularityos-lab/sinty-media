comptime {
    _ = @import("net/basic.zig");
    _ = @import("net/provider.zig");
    _ = @import("net/client.zig");
    _ = @import("net/ptp.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

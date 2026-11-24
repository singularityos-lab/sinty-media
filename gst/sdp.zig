comptime {
    _ = @import("sdp/message.zig");
    _ = @import("sdp/caps.zig");
    _ = @import("sdp/mikey.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

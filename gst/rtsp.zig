comptime {
    _ = @import("rtsp/defs.zig");
    _ = @import("rtsp/enums.zig");
    _ = @import("rtsp/url.zig");
    _ = @import("rtsp/range.zig");
    _ = @import("rtsp/transport.zig");
    _ = @import("rtsp/message.zig");
    _ = @import("rtsp/extension.zig");
    _ = @import("rtsp/connection.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

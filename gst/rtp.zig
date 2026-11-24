comptime {
    _ = @import("rtp/buffer.zig");
    _ = @import("rtp/payloads.zig");
    _ = @import("rtp/meta.zig");
    _ = @import("rtp/rtcp.zig");
    _ = @import("rtp/enums.zig");
    _ = @import("rtp/hdrext.zig");
    _ = @import("rtp/basepayload.zig");
    _ = @import("rtp/basedepayload.zig");
    _ = @import("rtp/baseaudiopayload.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

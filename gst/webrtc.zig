comptime {
    _ = @import("webrtc/enums.zig");
    _ = @import("webrtc/error.zig");
    _ = @import("webrtc/sessiondescription.zig");
    _ = @import("webrtc/candidate.zig");
    _ = @import("webrtc/ice.zig");
    _ = @import("webrtc/icestream.zig");
    _ = @import("webrtc/icetransport.zig");
    _ = @import("webrtc/dtlstransport.zig");
    _ = @import("webrtc/datachannel.zig");
    _ = @import("webrtc/rtp.zig");
    _ = @import("webrtc/sctptransport.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

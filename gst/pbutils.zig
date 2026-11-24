comptime {
    _ = @import("pbutils/init.zig");
    _ = @import("pbutils/desc.zig");
    _ = @import("pbutils/missing.zig");
    _ = @import("pbutils/install.zig");
    _ = @import("pbutils/enums.zig");
    _ = @import("pbutils/codec.zig");
    _ = @import("pbutils/encprofile.zig");
    _ = @import("pbutils/enctarget.zig");
    _ = @import("pbutils/dtypes.zig");
    _ = @import("pbutils/discoverer.zig");
    _ = @import("pbutils/visualizer.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

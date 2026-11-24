comptime {
    _ = @import("allocators/fd.zig");
    _ = @import("allocators/dmabuf.zig");
    _ = @import("allocators/phys.zig");
    _ = @import("allocators/shm.zig");
    _ = @import("allocators/udmabuf.zig");
    _ = @import("allocators/drmdumb.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

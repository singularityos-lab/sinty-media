comptime {
    _ = @import("tag/enumtypes.zig");
    _ = @import("tag/tags.zig");
    _ = @import("tag/lang.zig");
    _ = @import("tag/licenses.zig");
    _ = @import("tag/id3.zig");
    _ = @import("tag/vorbis.zig");
    _ = @import("tag/id3v2.zig");
    _ = @import("tag/xmp.zig");
    _ = @import("tag/exif.zig");
    _ = @import("tag/xmpwriter.zig");
    _ = @import("tag/tagdemux.zig");
    _ = @import("tag/tagmux.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

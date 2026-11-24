const std = @import("std");
const cm = @import("common.zig");
const c = cm.c;
const build = @import("build_options");

fn pluginInit(p: ?*c.GstPlugin) callconv(.c) c.gboolean {
    const ok = c.gst_dynamic_type_register(p, c.gst_video_multiview_flagset_get_type()) != 0 and c.gst_meta_factory_register(p, c.gst_video_meta_get_info()) != 0 and c.gst_meta_factory_register(p, c.gst_audio_meta_get_info()) != 0;
    return @intFromBool(ok);
}

var desc = c.GstPluginDesc{
    .major_version = 1,
    .minor_version = 28,
    .name = "pbtypes",
    .description = "gst-plugins-base dynamic types",
    .plugin_init = pluginInit,
    .version = "1.28.2",
    .license = "LGPL",
    .source = "gst-plugins-base",
    .package = build.package ++ "",
    .origin = build.origin ++ "",
    .release_datetime = null,
    ._gst_reserved = std.mem.zeroes([4]c.gpointer),
};

pub export fn gst_plugin_pbtypes_get_desc() *const c.GstPluginDesc {
    return &desc;
}

pub export fn gst_plugin_pbtypes_register() void {
    _ = c.gst_plugin_register_static(desc.major_version, desc.minor_version, desc.name, desc.description, desc.plugin_init, desc.version, desc.license, desc.source, desc.package, desc.origin);
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };

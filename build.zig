const std = @import("std");

const Lib = struct {
    name: []const u8,
    root: ?[]const u8,
    system: []const []const u8,
    deps: []const []const u8,
    dest: ?[]const u8 = null,
};

const libs = [_]Lib{
    .{ .name = "gstreamer-1.0", .root = "gst/core.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gmodule-2.0" }, .deps = &.{} },
    .{ .name = "gstbase-1.0", .root = "gst/base.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0" }, .deps = &.{} },
    .{ .name = "gsttag-1.0", .root = "gst/tag.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "zlib" }, .deps = &.{} },
    .{ .name = "gstaudio-1.0", .root = "gst/audio.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-tag-1.0", "m" }, .deps = &.{} },
    .{ .name = "gstapp-1.0", .root = "gst/app.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0" }, .deps = &.{} },
    .{ .name = "gstcontroller-1.0", .root = null, .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "m" }, .deps = &.{} },
    .{ .name = "gstnet-1.0", .root = "gst/net.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gio-2.0", "gstreamer-1.0" }, .deps = &.{} },
    .{ .name = "gstriff-1.0", .root = null, .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-audio-1.0", "gstreamer-tag-1.0" }, .deps = &.{} },
    .{ .name = "gstrtp-1.0", .root = "gst/rtp.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0" }, .deps = &.{} },
    .{ .name = "gstsdp-1.0", .root = "gst/sdp.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gio-2.0", "gstreamer-1.0", "gstreamer-rtp-1.0", "gstreamer-pbutils-1.0" }, .deps = &.{} },
    .{ .name = "gstrtsp-1.0", .root = "gst/rtsp.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gio-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-sdp-1.0" }, .deps = &.{} },
    .{ .name = "gstwebrtc-1.0", .root = "gst/webrtc.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-sdp-1.0" }, .deps = &.{} },
    .{ .name = "gstfft-1.0", .root = "gst/fft.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "m" }, .deps = &.{} },
    .{ .name = "gstgl-1.0", .root = "gst/gl.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gmodule-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0", "gstreamer-allocators-1.0", "egl", "gl", "wayland-client", "wayland-cursor", "wayland-egl", "x11", "x11-xcb", "xcb", "gudev-1.0", "libdrm", "gbm" }, .deps = &.{} },
    .{ .name = "gstvideo-1.0", .root = "gst/video.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-allocators-1.0", "m" }, .deps = &.{} },
    .{ .name = "gstpbutils-1.0", .root = "gst/pbutils.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-tag-1.0", "gstreamer-audio-1.0", "gstreamer-video-1.0" }, .deps = &.{} },
};

const va_shims = [_][]const u8{ "gstreamer-1.0", "gstgl-1.0", "gstrtp-1.0", "gstvideo-1.0" };

fn gstIncludeDir(b: *std.Build) []const u8 {
    const dir = std.mem.trim(u8, b.run(&.{ "pkg-config", "--variable=includedir", "gstreamer-1.0" }), " \n");
    return b.pathJoin(&.{ dir, "gstreamer-1.0" });
}

fn pkgVar(b: *std.Build, name: []const u8, fallback: []const u8) []const u8 {
    return pkgVarOf(b, "gstreamer-1.0", name, fallback);
}

fn pkgVarOf(b: *std.Build, pkg: []const u8, name: []const u8, fallback: []const u8) []const u8 {
    var code: u8 = 0;
    const r = b.runAllowFail(&.{ "pkg-config", b.fmt("--variable={s}", .{name}), pkg }, &code, .ignore) catch return fallback;
    const v = std.mem.trim(u8, r, " \n");
    return if (v.len == 0) fallback else v;
}

fn gstModule(b: *std.Build, root: ?[]const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, system: []const []const u8) *std.Build.Module {
    const mod = b.createModule(.{
        .root_source_file = if (root) |source| b.path(source) else null,
        .target = target,
        .optimize = optimize,
        .pic = true,
        .link_libc = true,
    });
    mod.addIncludePath(.{ .cwd_relative = gstIncludeDir(b) });
    mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ pkgVar(b, "libdir", "/usr/lib"), "gstreamer-1.0", "include" }) });
    mod.addIncludePath(b.path("gst"));
    for ([_][]const u8{ "libdrm", "gudev-1.0", "opus", "ogg" }) |pc| {
        var code: u8 = 0;
        const out = b.runAllowFail(&.{ "pkg-config", "--cflags-only-I", pc }, &code, .ignore) catch continue;
        var it = std.mem.tokenizeAny(u8, out, " \n");
        while (it.next()) |flag| {
            if (std.mem.startsWith(u8, flag, "-I")) mod.addIncludePath(.{ .cwd_relative = flag[2..] });
        }
    }
    for (system) |s| mod.linkSystemLibrary(s, .{});
    return mod;
}

fn pkgIncludes(b: *std.Build, mod: *std.Build.Module, pc: []const u8) void {
    var code: u8 = 0;
    const out = b.runAllowFail(&.{ "pkg-config", "--cflags-only-I", pc }, &code, .ignore) catch return;
    var it = std.mem.tokenizeAny(u8, out, " \n");
    while (it.next()) |flag| {
        if (std.mem.startsWith(u8, flag, "-I")) mod.addIncludePath(.{ .cwd_relative = flag[2..] });
    }
}

fn relativeTo(base: []const u8, path: []const u8) []const u8 {
    if (std.mem.startsWith(u8, path, base) and path.len > base.len and path[base.len] == '/') return path[base.len + 1 ..];
    return std.mem.trimStart(u8, path, "/");
}

fn nativeTarget(b: *std.Build, run: *std.Build.Step.Run, target: std.Build.ResolvedTarget) void {
    if (!target.query.isNativeTriple()) {
        const triple = target.query.zigTriple(b.allocator) catch @panic("OOM");
        run.addArg(b.fmt("CC={s} cc -target {s}", .{ b.graph.zig_exe, triple }));
        run.setEnvironmentVariable("PKG_CONFIG_ALLOW_SYSTEM_LIBS", "1");
    }
}

fn cStringBytes(b: *std.Build, value: []const u8) []const u8 {
    const encoded = b.allocator.alloc(u8, value.len * 4) catch @panic("OOM");
    for (value, 0..) |byte, i| {
        encoded[i * 4 ..][0..4].* = .{ '\\', '0' + (byte >> 6), '0' + ((byte >> 3) & 7), '0' + (byte & 7) };
    }
    return encoded;
}

const media_wire_inputs = [_][]const u8{
    "media-wire/foundation.package", "media-wire/foundation.lock",
    "media-wire/src/packets.fn", "media-wire/src/requests.fn", "media-wire/src/sync.fn",
    "media-wire/src/unix.fn", "media-wire/src/wire.fn",
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const foundation = b.option([]const u8, "foundation", "Foundation self-hosted compiler") orelse "foundationc-selfhost";
    const test_step = b.step("test", "run tests");
    const media_step = b.step("media", "install the media libraries, plugins and service");
    b.getInstallStep().dependOn(media_step);

    const config = b.addOptions();
    const flat = b.option(bool, "flat-libdir", "install layout with /usr/lib and /usr/libexec, as on Sinty OS") orelse false;
    config.addOption([]const u8, "plugin_dir", b.option([]const u8, "plugin-dir", "system plugin directory") orelse if (flat) "/usr/lib/gstreamer-1.0" else pkgVar(b, "pluginsdir", "/usr/lib/gstreamer-1.0"));
    config.addOption([]const u8, "locale_dir", b.option([]const u8, "locale-dir", "gettext locale directory") orelse "/usr/share/locale");
    config.addOption([]const u8, "data_dir", b.option([]const u8, "data-dir", "system data directory") orelse "/usr/share");
    config.addOption([]const u8, "install_helper", b.option([]const u8, "install-helper", "plugin installation helper") orelse "/usr/libexec/gst-install-plugins-helper");
    config.addOption([]const u8, "scanner_dir", b.option([]const u8, "scanner-dir", "directory of gst-plugin-scanner") orelse if (flat) "/usr/libexec/gstreamer-1.0" else pkgVar(b, "pluginscannerdir", "/usr/libexec/gstreamer-1.0"));

    const prefix = if (flat) "/usr" else pkgVar(b, "prefix", "/usr");
    const libexec = if (flat) "/usr/libexec" else pkgVar(b, "libexecdir", "/usr/libexec");
    config.addOption([]const u8, "ptp_helper", b.option([]const u8, "ptp-helper", "installed gst-ptp-helper") orelse b.pathJoin(&.{ libexec, "gstreamer-1.0", "gst-ptp-helper" }));
    config.addOption([]const u8, "plugin_subdir", relativeTo(prefix, if (flat) "/usr/lib" else pkgVar(b, "libdir", "/usr/lib")));
    config.addOption([]const u8, "helper_subdir", relativeTo(prefix, libexec));

    const fft_path = "gst-fft";
    const fft_build = b.addSystemCommand(&.{ "make", "-C", fft_path });
    fft_build.addArg(b.fmt("FOUNDATION={s}", .{foundation}));
    fft_build.addArg(b.fmt("ZIG={s}", .{b.graph.zig_exe}));
    if (target.query.isNativeTriple())
        fft_build.addArg(b.fmt("CC={s} cc", .{b.graph.zig_exe}))
    else
        nativeTarget(b, fft_build, target);
    const fft_inputs = [_][]const u8{
        "Makefile", "foundation.package", "foundation.lock", "src/length.fn", "src/window.fn", "src/twiddle.fn", "src/work.fn", "src/f64.fn", "src/real-f64.fn", "src/half.fn",
    };
    for (fft_inputs) |file| fft_build.addFileInput(b.path(b.pathJoin(&.{ fft_path, file })));
    fft_build.addFileInput(b.path("tools/foundation-cc.sh"));
    fft_build.addFileInput(b.path("tools/foundation-ar.sh"));
    const fft_out = fft_build.addPrefixedOutputDirectoryArg("BUILD_DIR=", "fft");

    const riff_path = "gst-riff";
    const riff_build = b.addSystemCommand(&.{ "make", "-C", riff_path });
    riff_build.addArg(b.fmt("FOUNDATION={s}", .{foundation}));
    riff_build.addArg(b.fmt("ZIG={s}", .{b.graph.zig_exe}));
    if (target.query.isNativeTriple())
        riff_build.addArg(b.fmt("CC={s} cc", .{b.graph.zig_exe}))
    else
        nativeTarget(b, riff_build, target);
    const riff_inputs = [_][]const u8{
        "Makefile",                "foundation.package",      "foundation.lock",  "src/audio.fn",
        "src/audio-codecs.fn",     "src/audio-extensible.fn",  "src/audio-layout.fn", "src/audio-template.fn",
        "src/chunk.fn",            "src/common.fn",            "src/dv.fn",         "src/headers.fn",
        "src/info.fn",             "src/video.fn",             "src/video-codecs.fn",
    };
    for (riff_inputs) |file| riff_build.addFileInput(b.path(b.pathJoin(&.{ riff_path, file })));
    riff_build.addFileInput(b.path("tools/foundation-cc.sh"));
    riff_build.addFileInput(b.path("tools/foundation-ar.sh"));
    const riff_out = riff_build.addPrefixedOutputDirectoryArg("BUILD_DIR=", "riff");

    const controller_path = "gst-controller";
    const controller_build = b.addSystemCommand(&.{ "make", "-C", controller_path });
    controller_build.addArg(b.fmt("FOUNDATION={s}", .{foundation}));
    controller_build.addArg(b.fmt("ZIG={s}", .{b.graph.zig_exe}));
    if (target.query.isNativeTriple())
        controller_build.addArg(b.fmt("CC={s} cc", .{b.graph.zig_exe}))
    else
        nativeTarget(b, controller_build, target);
    const controller_inputs = [_][]const u8{
        "Makefile", "foundation.package", "foundation.lock",
        "src/argb.fn", "src/binding-api.fn", "src/binding-constructors.fn", "src/binding-properties.fn",
        "src/binding-types.fn", "src/binding-values.fn",
        "src/boxed-point.fn", "src/configure.fn", "src/constructors.fn",
        "src/conversion.fn", "src/direct.fn", "src/enums.fn", "src/lfo-properties.fn", "src/math.fn",
        "src/points.fn", "src/properties.fn", "src/proxy.fn", "src/sampling.fn",
        "src/signals.fn", "src/source-types.fn", "src/spline.fn", "src/timed-api.fn",
    };
    for (controller_inputs) |file|
        controller_build.addFileInput(b.path(b.pathJoin(&.{ controller_path, file })));
    controller_build.addFileInput(b.path("tools/foundation-cc.sh"));
    controller_build.addFileInput(b.path("tools/foundation-ar.sh"));
    const controller_out = controller_build.addPrefixedOutputDirectoryArg("BUILD_DIR=", "controller");

    const net_path = "gst-net";
    const net_build = b.addSystemCommand(&.{ "make", "-C", net_path });
    net_build.addArg(b.fmt("FOUNDATION={s}", .{foundation}));
    net_build.addArg(b.fmt("ZIG={s}", .{b.graph.zig_exe}));
    if (target.query.isNativeTriple())
        net_build.addArg(b.fmt("CC={s} cc", .{b.graph.zig_exe}))
    else
        nativeTarget(b, net_build, target);
    const net_inputs = [_][]const u8{
        "Makefile", "foundation.package", "foundation.lock",
        "src/client-cache.fn", "src/client-class.fn", "src/client-lifecycle.fn", "src/client-observation.fn", "src/client-wire.fn", "src/meta.fn", "src/ntp.fn", "src/packet.fn", "src/provider.fn", "src/qos.fn",
    };
    for (net_inputs) |file|
        net_build.addFileInput(b.path(b.pathJoin(&.{ net_path, file })));
    net_build.addFileInput(b.path("tools/foundation-cc.sh"));
    net_build.addFileInput(b.path("tools/foundation-ar.sh"));
    const net_out = net_build.addPrefixedOutputDirectoryArg("BUILD_DIR=", "net");

    for (libs) |l| {
        const root = gstModule(b, l.root, target, optimize, l.system);
        if (l.root != null) root.addOptions("config", config);
        if (target.result.cpu.arch == .aarch64) {
            for (va_shims) |name| {
                if (std.mem.eql(u8, name, l.name)) root.addCSourceFile(.{ .file = b.path(b.fmt("gst/va/{s}.c", .{name})) });
            }
        }
        const fft = std.mem.eql(u8, l.name, "gstfft-1.0");
        if (fft) {
            root.addObjectFile(fft_out.path(b, "lib/libsinty_fft.a"));
            root.addCSourceFile(.{ .file = b.path(fft_path ++ "/native/convert.c") });
        }
        const riff = std.mem.eql(u8, l.name, "gstriff-1.0");
        if (riff) {
            root.addObjectFile(riff_out.path(b, "lib/libsinty_riff.a"));
            root.addCSourceFile(.{ .file = b.path(riff_path ++ "/native/read.c") });
            root.addCSourceFile(.{ .file = b.path(riff_path ++ "/native/caps.c") });
        }
        const controller = std.mem.eql(u8, l.name, "gstcontroller-1.0");
        if (controller) {
            root.addObjectFile(controller_out.path(b, "lib/libsinty_controller.a"));
            root.addCSourceFile(.{ .file = b.path(controller_path ++ "/native/math.c") });
            root.addCSourceFile(.{ .file = b.path(controller_path ++ "/native/binding.c") });
            root.addCSourceFile(.{ .file = b.path(controller_path ++ "/native/binding-classes.c"), .flags = &.{"-fno-lto"} });
            root.addCSourceFile(.{ .file = b.path(controller_path ++ "/native/types.c") });
            root.addCSourceFile(.{ .file = b.path(controller_path ++ "/native/sources.c"), .flags = &.{"-fno-lto"} });
        }
        const net = std.mem.eql(u8, l.name, "gstnet-1.0");
        if (net) {
            root.addObjectFile(net_out.path(b, "lib/libsinty_net.a"));
            root.addCSourceFile(.{ .file = b.path(net_path ++ "/native/socket.c") });
            root.addCSourceFile(.{ .file = b.path(net_path ++ "/native/meta.c") });
            root.addCSourceFile(.{ .file = b.path(net_path ++ "/native/provider.c") });
            root.addCSourceFile(.{ .file = b.path(net_path ++ "/native/client.c") });
            root.addCSourceFile(.{ .file = b.path(net_path ++ "/native/client-types.c") });
        }
        const lib = b.addLibrary(.{
            .name = l.name,
            .linkage = .dynamic,
            .version = .{ .major = 0, .minor = 2802, .patch = 0 },
            .root_module = root,
            .use_llvm = true,
        });
        const inst = if (l.dest) |d|
            b.addInstallArtifact(lib, .{ .dest_dir = .{ .override = .{ .custom = d } } })
        else
            b.addInstallArtifact(lib, .{});
        media_step.dependOn(&inst.step);
        if (fft) {
            lib.lto = .thin;
            lib.setVersionScript(b.path(fft_path ++ "/native/exports.map"));
            b.step("fft", "build the GStreamer FFT library").dependOn(&inst.step);
        }
        if (riff) {
            lib.lto = .thin;
            lib.forceUndefinedSymbol("gst_riff_init");
            lib.setVersionScript(b.path(riff_path ++ "/native/exports.map"));
            b.step("riff", "build the GStreamer RIFF library").dependOn(&inst.step);
        }
        if (controller) {
            lib.lto = .thin;
            lib.setVersionScript(b.path(controller_path ++ "/native/exports.map"));
            b.step("controller", "build the GStreamer controller library").dependOn(&inst.step);
        }
        if (net) {
            lib.lto = .thin;
            lib.setVersionScript(b.path(net_path ++ "/native/exports.map"));
            b.step("net", "build the GStreamer net library").dependOn(&inst.step);
        }
        if (l.root == null) continue;
        const tm = gstModule(b, l.root, target, optimize, l.system);
        tm.addOptions("config", config);
        if (fft) {
            tm.addObjectFile(fft_out.path(b, "lib/libsinty_fft.a"));
            tm.addCSourceFile(.{ .file = b.path(fft_path ++ "/native/convert.c") });
        }
        if (net) {
            tm.addObjectFile(net_out.path(b, "lib/libsinty_net.a"));
            tm.addCSourceFile(.{ .file = b.path(net_path ++ "/native/socket.c") });
            tm.addCSourceFile(.{ .file = b.path(net_path ++ "/native/meta.c") });
            tm.addCSourceFile(.{ .file = b.path(net_path ++ "/native/provider.c") });
            tm.addCSourceFile(.{ .file = b.path(net_path ++ "/native/client.c") });
            tm.addCSourceFile(.{ .file = b.path(net_path ++ "/native/client-types.c") });
        }
        const t = b.addTest(.{ .root_module = tm, .use_llvm = true });
        if (fft or net) t.lto = .thin;
        test_step.dependOn(&b.addRunArtifact(t).step);
    }

    {
        const path = "gst-allocators";
        const run = b.addSystemCommand(&.{ "make", "-C", path });
        run.addArg(b.fmt("FOUNDATION={s}", .{foundation}));
        nativeTarget(b, run, target);
        const inputs = [_][]const u8{
            "Makefile",   "foundation.package", "foundation.lock", "src/fd.fn",      "src/dmabuf.fn",
            "src/drm.fn", "src/phys.fn",        "src/shared.fn",   "src/udmabuf.fn",
        };
        for (inputs) |file| run.addFileInput(b.path(b.pathJoin(&.{ path, file })));
        run.addFileInput(b.path("tools/foundation-cc.sh"));
        const out = run.addPrefixedOutputDirectoryArg("BUILD_DIR=", "allocators");
        const root = b.createModule(.{ .target = target, .optimize = optimize, .pic = true, .link_libc = true });
        root.addObjectFile(out.path(b, "lib/libsinty_allocators.a"));
        for ([_][]const u8{ "fd", "drm", "shared", "udmabuf" }) |source| {
            root.addCSourceFile(.{
                .file = b.path(b.fmt("{s}/native/{s}.c", .{ path, source })),
                .flags = &.{"-std=gnu11"},
            });
        }
        pkgIncludes(b, root, "libdrm");
        for ([_][]const u8{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "drm", "m" }) |system| {
            root.linkSystemLibrary(system, .{});
        }
        const allocator = b.addLibrary(.{
            .name = "gstallocators-1.0",
            .linkage = .dynamic,
            .version = .{ .major = 0, .minor = 2802, .patch = 0 },
            .root_module = root,
            .use_llvm = true,
        });
        allocator.setVersionScript(b.path(path ++ "/native/exports.map"));
        const inst = b.addInstallArtifact(allocator, .{});
        b.step("allocators", "build the GStreamer allocators library").dependOn(&inst.step);
        media_step.dependOn(&inst.step);
    }

    const vp9_mod = b.createModule(.{ .root_source_file = b.path("plugins/va/vp9.zig"), .target = target, .optimize = optimize });
    for ([_][]const u8{ "clip-vp9.webm", "clip-vp9-420.webm" }) |clip| vp9_mod.addAnonymousImport(clip, .{ .root_source_file = b.path(b.fmt("tests/data/{s}", .{clip})) });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = vp9_mod, .use_llvm = true })).step);
    const pod_mod = b.createModule(.{ .root_source_file = b.path("plugins/pipewire/pod.zig"), .target = target, .optimize = optimize });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = pod_mod, .use_llvm = true })).step);
    const dpb_mod = b.createModule(.{ .root_source_file = b.path("plugins/va/dpb.zig"), .target = target, .optimize = optimize });
    dpb_mod.addAnonymousImport("clip.h264", .{ .root_source_file = b.path("tests/data/clip.h264") });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = dpb_mod, .use_llvm = true })).step);

    const plugin_opts = b.addOptions();
    const plugin_package = b.option([]const u8, "plugin-package", "package name shown by plugins") orelse "sinty-media";
    plugin_opts.addOption([]const u8, "package", plugin_package);
    plugin_opts.addOption([]const u8, "gio_module_dir", if (flat) "/usr/lib/gio/modules" else pkgVarOf(b, "gio-2.0", "giomoduledir", "/usr/lib/gio/modules"));
    plugin_opts.addOption([]const u8, "gio_prefix", if (flat) "/usr" else pkgVarOf(b, "gio-2.0", "prefix", "/usr"));
    const plugin_origin = b.option([]const u8, "plugin-origin", "origin shown by plugins") orelse "https://sinty.dev";
    plugin_opts.addOption([]const u8, "origin", plugin_origin);
    const plugins = [_]struct { name: []const u8, root: []const u8, system: []const []const u8 }{
        .{ .name = "coretracers", .root = "plugins/coretracers.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0" } },
        .{ .name = "coreelements", .root = "plugins/coreelements.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0" } },
        .{ .name = "audioconvert", .root = "plugins/audioconvert.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0" } },
        .{ .name = "audioresample", .root = "plugins/audioresample.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0" } },
        .{ .name = "videotestsrc", .root = "plugins/videotestsrc.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0" } },
        .{ .name = "audiotestsrc", .root = "plugins/audiotestsrc.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0" } },
        .{ .name = "volume", .root = "plugins/volume.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0" } },
        .{ .name = "basedebug", .root = "plugins/basedebug.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0" } },
        .{ .name = "overlaycomposition", .root = "plugins/overlaycomposition.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0" } },
        .{ .name = "dsd", .root = "gst-dsd/Makefile", .system = &.{} },
        .{ .name = "audiorate", .root = "plugins/audiorate.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0" } },
        .{ .name = "videoconvertscale", .root = "plugins/videoconvertscale.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0" } },
        .{ .name = "pbtypes", .root = "plugins/pbtypes.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-video-1.0", "gstreamer-audio-1.0" } },
        .{ .name = "typefindfunctions", .root = "plugins/typefindfunctions.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-pbutils-1.0", "gstreamer-video-1.0", "gstreamer-audio-1.0" } },
        .{ .name = "playback", .root = "plugins/playback.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-pbutils-1.0", "gstreamer-video-1.0", "gstreamer-audio-1.0" } },
        .{ .name = "adder", .root = "plugins/adder.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0", "gstreamer-controller-1.0" } },
        .{ .name = "encoding", .root = "plugins/encoding.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-pbutils-1.0", "gstreamer-video-1.0" } },
        .{ .name = "subparse", .root = "plugins/subparse.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0" } },
        .{ .name = "audiomixer", .root = "plugins/audiomixer.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0" } },
        .{ .name = "rawparse", .root = "plugins/rawparse.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0", "gstreamer-video-1.0" } },
        .{ .name = "gio", .root = "plugins/gio.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gio-2.0", "gstreamer-1.0", "gstreamer-base-1.0" } },
        .{ .name = "compositor", .root = "plugins/compositor.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0" } },
        .{ .name = "videocrop", .root = "plugins/videocrop.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0" } },
        .{ .name = "pipewire", .root = "plugins/pipewire.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0", "gstreamer-audio-1.0", "libpipewire-0.3" } },
        .{ .name = "videorate", .root = "plugins/videorate.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0" } },
        .{ .name = "tcp", .root = "plugins/tcp.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gio-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-net-1.0" } },
        .{ .name = "ogg", .root = "plugins/ogg.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0", "gstreamer-tag-1.0", "gstreamer-pbutils-1.0", "gstreamer-riff-1.0", "ogg" } },
        .{ .name = "theora", .root = "plugins/theora.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0", "gstreamer-tag-1.0", "theoradec", "theoraenc", "ogg" } },
        .{ .name = "vorbis", .root = "plugins/vorbis.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0", "gstreamer-tag-1.0", "vorbis", "vorbisenc", "ogg" } },
        .{ .name = "opus", .root = "plugins/opus.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0", "gstreamer-tag-1.0", "gstreamer-pbutils-1.0", "opus" } },
        .{ .name = "opengl", .root = "plugins/opengl.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0", "gstreamer-gl-1.0", "gstreamer-allocators-1.0", "gstreamer-controller-1.0", "egl", "gl", "x11", "graphene-1.0", "libpng", "libjpeg", "m" } },
        .{ .name = "pango", .root = "plugins/pango.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0", "gstreamer-controller-1.0", "pangocairo", "pango", "cairo", "m" } },
        .{ .name = "cdparanoia", .root = "plugins/cdparanoia.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0", "cdda_interface", "cdda_paranoia" } },
        .{ .name = "libvisual", .root = "plugins/libvisual.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-audio-1.0", "gstreamer-video-1.0", "gstreamer-pbutils-1.0", "libvisual-0.4" } },
        .{ .name = "ximagesink", .root = "plugins/ximagesink.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0", "x11", "xext", "xi" } },
        .{ .name = "xvimagesink", .root = "plugins/xvimagesink.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0", "x11", "xext", "xi", "xv" } },
        .{ .name = "video4linux2", .root = "plugins/video4linux2.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0", "gudev-1.0" } },
        .{ .name = "sintymedia", .root = "sintymedia/Makefile", .system = &.{} },
        .{ .name = "va", .root = "plugins/va.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-video-1.0", "libva", "libva-drm" } },
        .{ .name = "app", .root = "plugins/app.zig", .system = &.{ "glib-2.0", "gobject-2.0", "gstreamer-1.0", "gstreamer-base-1.0", "gstreamer-app-1.0" } },
    };
    const plugin_step = b.step("plugins", "build the element plugins");
    media_step.dependOn(plugin_step);
    const only = b.option([]const u8, "plugins", "comma separated plugins to build, all when unset");
    for (plugins) |pl| {
        if (only) |list| {
            var wanted = false;
            var it = std.mem.tokenizeScalar(u8, list, ',');
            while (it.next()) |name| {
                if (std.mem.eql(u8, name, pl.name)) wanted = true;
            }
            if (!wanted) continue;
        }
        if (std.mem.eql(u8, pl.name, "sintymedia")) {
            const run = b.addSystemCommand(&.{ "make", "-C", "sintymedia" });
            run.addArg(b.fmt("FOUNDATION={s}", .{foundation}));
            nativeTarget(b, run, target);
            const config_header = b.addWriteFiles().add("sintymedia-config.h", b.fmt(
                "#define SINTY_PLUGIN_PACKAGE \"{s}\"\n#define SINTY_PLUGIN_ORIGIN \"{s}\"\n",
                .{ cStringBytes(b, plugin_package), cStringBytes(b, plugin_origin) },
            ));
            run.addPrefixedFileArg("CONFIG_HEADER=", config_header);
            const inputs = [_][]const u8{
                "sintymedia/Makefile", "tools/foundation-cc.sh",
                "sintymedia/foundation.package", "sintymedia/foundation.lock",
                "sintymedia/src/connections.fn", "sintymedia/src/errors.fn",
                "sintymedia/src/frames.fn", "sintymedia/src/handshake.fn",
                "sintymedia/src/source.fn", "sintymedia/src/stream.fn",
                "sintymedia/native/plugin.c", "sintymedia/native/state.c",
                "sintymedia/native/exports.map", "sinty-mediad/native/gst.c",
                "sinty-mediad/native/memory.c", "sinty-mediad/native/unix.c",
                "sinty-mediad/native/wire.c", "sinty-mediad/native/wire.h",
            };
            for (inputs) |file| run.addFileInput(b.path(file));
            for (media_wire_inputs) |file| run.addFileInput(b.path(file));
            const dir = run.addPrefixedOutputDirectoryArg("BUILD_DIR=", "sintymedia");
            const file = dir.path(b, "libgstsintymedia.so");
            const inst = b.addInstallFileWithDir(file, .{ .custom = "plugins" }, "libgstsintymedia.so");
            plugin_step.dependOn(&inst.step);
            continue;
        }
        if (std.mem.eql(u8, pl.name, "dsd")) {
            const run = b.addSystemCommand(&.{ "make", "-C", "gst-dsd" });
            run.addArg(b.fmt("FOUNDATION={s}", .{foundation}));
            nativeTarget(b, run, target);
            const config_header = b.addWriteFiles().add("dsd-config.h", b.fmt(
                "#define SINTY_PLUGIN_PACKAGE \"{s}\"\n#define SINTY_PLUGIN_ORIGIN \"{s}\"\n",
                .{ cStringBytes(b, plugin_package), cStringBytes(b, plugin_origin) },
            ));
            run.addPrefixedFileArg("CONFIG_HEADER=", config_header);
            for ([_][]const u8{
                "gst-dsd/Makefile", "gst-dsd/foundation.package",
                "gst-dsd/foundation.lock", "gst-dsd/src/caps.fn",
                "gst-dsd/src/buffer.fn", "gst-dsd/native/plugin.c",
                "gst-dsd/native/exports.map", "tools/foundation-cc.sh",
            }) |file| run.addFileInput(b.path(file));
            const dir = run.addPrefixedOutputDirectoryArg("BUILD_DIR=", "dsd");
            const inst = b.addInstallFileWithDir(dir.path(b, "libgstdsd.so"), .{ .custom = "plugins" }, "libgstdsd.so");
            plugin_step.dependOn(&inst.step);
            continue;
        }
        const m = gstModule(b, pl.root, target, optimize, pl.system);
        m.addOptions("build_options", plugin_opts);
        if (std.mem.eql(u8, pl.name, "pipewire")) m.addCSourceFile(.{ .file = b.path("plugins/pipewire/registry.c") });
        const lib = b.addLibrary(.{ .name = b.fmt("gst{s}", .{pl.name}), .linkage = .dynamic, .root_module = m, .use_llvm = true });
        const inst = b.addInstallArtifact(lib, .{ .dest_dir = .{ .override = .{ .custom = "plugins" } } });
        plugin_step.dependOn(&inst.step);
    }

    const c_mod = gstModule(b, "tests/diff/c.zig", target, optimize, &.{ "gobject-2.0", "glib-2.0" });
    const diff_step = b.step("diff", "build the differential tests");
    for ([_][]const u8{ "object", "buffer", "caps", "misc", "pool", "taglist", "toc", "streams", "event", "message", "query", "clock", "bus", "task", "pad", "element", "bin", "pipeline", "ghostpad", "registry", "parse", "uri", "extras", "helpers", "logging", "control", "dot", "real", "quarks" }) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{ "bytereader", "bytewriter", "bits", "baseutil", "adapter", "dataqueue", "typefind", "basesrc", "basesink", "basetransform", "aggregator", "collectpads", "baseparse" }) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstbase-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{ "tag", "id3v2", "xmp", "exif", "tagelems", "realtag" }) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-tag-1.0", "gstreamer-base-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0", "zlib" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{ "audio1", "audio2", "audio3", "audio4", "audio5" }) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-audio-1.0", "gstreamer-tag-1.0", "gstreamer-base-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{ "audio6", "audio7", "audio8", "audio9", "audio10", "audio11", "audio12" }) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-audio-1.0", "gstreamer-app-1.0", "gstreamer-tag-1.0", "gstreamer-base-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{ "video1", "video2", "video3", "video4", "video5", "video6", "video7", "video8", "video9", "video10", "video11", "video12", "video13", "video14", "video15", "video16" }) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-video-1.0", "gstreamer-allocators-1.0", "gstreamer-base-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{"net1"}) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-net-1.0", "gstreamer-1.0", "gio-2.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }
    {
        const m = b.createModule(.{ .root_source_file = b.path("tests/diff/ptphelper.zig"), .target = target, .optimize = optimize, .link_libc = true });
        const exe = b.addExecutable(.{ .name = "diff-ptphelper", .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{"ct1"}) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-controller-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{"fft1"}) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-fft-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{ "gl1", "gl2", "gl3", "gl4", "pg1", "cv1" }) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-gl-1.0", "gstreamer-video-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{ "xi1", "md1", "v4l1", "cam1" }) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-gl-1.0", "gstreamer-video-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0", "x11" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{"alloc1"}) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-allocators-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{ "pbutils1", "pbutils2", "pbutils3", "pbutils4", "pbutils5", "pbutils6" }) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-pbutils-1.0", "gstreamer-video-1.0", "gstreamer-audio-1.0", "gstreamer-tag-1.0", "gstreamer-base-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{"video17"}) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-video-1.0", "gstreamer-app-1.0", "gstreamer-base-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{"app"}) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-app-1.0", "gstreamer-base-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    {
        const run = b.addSystemCommand(&.{ "make", "-C", "sinty-mediad" });
        run.addArg(b.fmt("FOUNDATION={s}", .{foundation}));
        nativeTarget(b, run, target);
        const inputs = [_][]const u8{
            "sinty-mediad/Makefile", "tools/foundation-cc.sh",
            "sinty-mediad/foundation.package", "sinty-mediad/foundation.lock",
            "sinty-mediad/native/gst.c", "sinty-mediad/native/memory.c",
            "sinty-mediad/native/unix.c", "sinty-mediad/native/wire.c",
            "sinty-mediad/native/wire.h", "sinty-mediad/src/bus.fn",
            "sinty-mediad/src/dispatch.fn", "sinty-mediad/src/held.fn",
            "sinty-mediad/src/lifecycle.fn", "sinty-mediad/src/main.fn",
            "sinty-mediad/src/pipelines.fn", "sinty-mediad/src/player.fn",
            "sinty-mediad/src/samples.fn", "sinty-mediad/src/sessions.fn",
            "sinty-mediad/src/slots.fn", "sinty-mediad/src/workers.fn",
        };
        for (inputs) |file| run.addFileInput(b.path(file));
        for (media_wire_inputs) |file| run.addFileInput(b.path(file));
        const dir = run.addPrefixedOutputDirectoryArg("BUILD_DIR=", "mediad");
        const inst = b.addInstallBinFile(dir.path(b, "bin/sinty-mediad"), "sinty-mediad");
        b.step("mediad", "build the session media service").dependOn(&inst.step);
        media_step.dependOn(&inst.step);
    }

    {
        const cast_files = [_][]const u8{
            "sinty-cast/Makefile",                      "tools/foundation-cc.sh",                   "sinty-cast/wl.h",                      "sinty-cast/wayland.c",
            "sinty-cast/vaenc.h",                       "sinty-cast/vaenc.c",                             "sinty-cast/v4l2enc.h",                 "sinty-cast/v4l2enc.c",
            "sinty-cast/src/capture.fn",                    "sinty-cast/src/hardware.fn",                         "sinty-cast/src/native_memory.fn",          "sinty-cast/src/options.fn",
            "sinty-cast/src/main.fn",                       "sinty-cast/hwtest.fn",                           "sinty-cast/src/stream.fn",                 "sinty-cast/audio.c",
            "sinty-cast/foundation.package", "sinty-cast/foundation.lock",          "sinty-cast/src/annexb.fn",  "sinty-cast/src/bits.fn",
            "sinty-cast/src/convert.fn",     "sinty-cast/src/encoder.fn",           "sinty-cast/src/headers.fn", "sinty-cast/src/transport.fn",
            "sinty-cast/src/wayland.fn",     "protocols/wlr-screencopy-unstable-v1.xml",
        };
        const release = switch (optimize) {
            .Debug => "-O0 -g",
            .ReleaseSafe, .ReleaseFast => "-O2",
            .ReleaseSmall => "-Os",
        };
        const targets = [_]struct { step: []const u8, name: []const u8, description: []const u8 }{
            .{ .step = "cast", .name = "sinty-cast", .description = "build the output capture encoder" },
            .{ .step = "cast-audio", .name = "sinty-cast-audio", .description = "build the audio endpoint for projections" },
            .{ .step = "cast-hwtest", .name = "sinty-cast-hwtest", .description = "check the hardware H.264 encoder" },
        };
        for (targets) |artifact| {
            const build_cast = b.addSystemCommand(&.{ "make", "-C", "sinty-cast", artifact.step });
            build_cast.addArg(b.fmt("FOUNDATION={s}", .{foundation}));
            build_cast.addArg(b.fmt("CFLAGS={s}", .{release}));
            nativeTarget(b, build_cast, target);
            const dir = build_cast.addPrefixedOutputDirectoryArg("BUILD_DIR=", artifact.step);
            for (cast_files) |file| build_cast.addFileInput(b.path(file));
            const exe = b.addInstallBinFile(dir.path(b, b.fmt("bin/{s}", .{artifact.name})), artifact.name);
            b.step(artifact.step, artifact.description).dependOn(&exe.step);
            if (!std.mem.eql(u8, artifact.step, "cast-hwtest")) b.getInstallStep().dependOn(&exe.step);
        }
        const test_cast = b.addSystemCommand(&.{ "make", "-C", "sinty-cast", "test" });
        test_cast.addArg(b.fmt("FOUNDATION={s}", .{foundation}));
        _ = test_cast.addPrefixedOutputDirectoryArg("BUILD_DIR=", "cast-test");
        for (cast_files) |file| test_cast.addFileInput(b.path(file));
        test_cast.addFileInput(b.path("sinty-cast/tests/cast.fn"));
        b.step("cast-test", "test the output capture encoder").dependOn(&test_cast.step);
    }

    {
        const m = gstModule(b, "tools/pbdesc.zig", target, optimize, &.{ "gstreamer-pbutils-1.0", "gstreamer-tag-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = "pbdesc", .root_module = m, .use_llvm = true });
        b.step("pbdesc", "build the codec description table extractor").dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    {
        const m = gstModule(b, "tools/vformats.zig", target, optimize, &.{ "gstreamer-video-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = "vformats", .root_module = m, .use_llvm = true });
        b.step("vformats", "build the video format table extractor").dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    {
        const m = gstModule(b, "tools/mkaudio.zig", target, optimize, &.{ "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = "mkaudio", .root_module = m, .use_llvm = true });
        b.step("mkaudio", "build the audio sample generator").dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    {
        const m = gstModule(b, "tools/tagdata.zig", target, optimize, &.{ "gstreamer-tag-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = "tagdata", .root_module = m, .use_llvm = true });
        b.step("tagdata", "build the tag table extractor").dependOn(&b.addInstallArtifact(exe, .{}).step);
    }
    {
        const run = b.addSystemCommand(&.{ "make", "-C", "sinty-mediad", "playfeed" });
        run.addArg(b.fmt("FOUNDATION={s}", .{foundation}));
        nativeTarget(b, run, target);
        const inputs = [_][]const u8{
            "sinty-mediad/Makefile", "playfeed/src/main.fn",
            "playfeed/native/playfeed.c", "tools/foundation-cc.sh",
            "playfeed/foundation.package", "playfeed/foundation.lock",
            "sinty-mediad/native/memory.c", "sinty-mediad/native/unix.c",
            "sinty-mediad/native/wire.c", "sinty-mediad/native/wire.h",
        };
        for (inputs) |file| run.addFileInput(b.path(file));
        for (media_wire_inputs) |file| run.addFileInput(b.path(file));
        const dir = run.addPrefixedOutputDirectoryArg("BUILD_DIR=", "playfeed");
        const inst = b.addInstallBinFile(dir.path(b, "bin/playfeed"), "playfeed");
        b.step("playfeed", "build the media service player client").dependOn(&inst.step);
    }
    {
        const m = gstModule(b, "tools/gen.zig", target, optimize, &.{ "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const exe = b.addExecutable(.{ .name = "gen", .root_module = m, .use_llvm = true });
        b.step("gen", "build the table generator").dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    const inspect_mod = gstModule(b, "tests/diff/inspect.zig", target, optimize, &.{ "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
    inspect_mod.addImport("c", c_mod);
    for ([_][]const u8{ "core1", "core2", "base1", "base2", "base3", "base4", "base5", "base6", "vb1", "tf1", "pb1", "pb2", "pb3", "pb4", "pb5", "pb6", "pb7", "pb8", "pb9", "pb10", "pb11", "gio1", "raw1", "mix1", "sub1", "enc1", "add1", "tcp1", "vr1", "co1", "op1", "og1", "pk1", "vo1", "th1", "tr1", "riff1", "sdp1", "rtp1", "rtsp1" }) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-pbutils-1.0", "gstreamer-video-1.0", "gstreamer-audio-1.0", "gstreamer-riff-1.0", "gstreamer-sdp-1.0", "gstreamer-rtp-1.0", "gstreamer-rtsp-1.0", "gstreamer-tag-1.0", "gstreamer-controller-1.0", "gstreamer-base-1.0", "gstreamer-1.0", "gio-2.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        m.addImport("inspect", inspect_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{"webrtc1"}) |name| {
        const m = gstModule(b, b.fmt("tests/diff/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-webrtc-1.0", "gstreamer-sdp-1.0", "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        m.addImport("inspect", inspect_mod);
        const exe = b.addExecutable(.{ .name = b.fmt("diff-{s}", .{name}), .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    for ([_][]const u8{ "sintytest", "sintyfail", "sintycrash", "notaplugin", "sintyparse" }) |name| {
        const m = gstModule(b, b.fmt("tests/plugins/{s}.zig", .{name}), target, optimize, &.{ "gstreamer-1.0", "gobject-2.0", "glib-2.0" });
        m.addImport("c", c_mod);
        const lib = b.addLibrary(.{ .name = b.fmt("gst{s}", .{name}), .linkage = .dynamic, .root_module = m, .use_llvm = true });
        diff_step.dependOn(&b.addInstallArtifact(lib, .{ .dest_dir = .{ .override = .{ .custom = "testplugins" } } }).step);
    }

    {
        const m = b.createModule(.{ .root_source_file = b.path("tests/diff/web1.zig"), .target = target, .optimize = optimize, .link_libc = true });
        m.addIncludePath(b.path("tests/diff"));
        m.linkSystemLibrary("webkitgtk-6.0", .{});
        m.linkSystemLibrary("gtk4", .{});
        const exe = b.addExecutable(.{ .name = "diff-web1", .root_module = m, .use_llvm = true });
        b.step("web", "build the WebKit media test").dependOn(&b.addInstallArtifact(exe, .{}).step);
    }

    const gate = b.addExecutable(.{
        .name = "abi-gate",
        .root_module = b.createModule(.{ .root_source_file = b.path("abi/gate.zig"), .target = target, .optimize = optimize }),
    });
    const run_gate = b.addRunArtifact(gate);
    run_gate.addFileArg(b.path("abi/required.txt"));
    run_gate.addArg(b.getInstallPath(.lib, ""));
    if (b.args) |a| run_gate.addArgs(a);
    run_gate.step.dependOn(b.getInstallStep());
    b.step("gate", "compare exported symbols with the required GStreamer ABI").dependOn(&run_gate.step);
}

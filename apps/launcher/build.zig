const std = @import("std");
const Translator = @import("translate_c").Translator;

/// The launcher is a Windows client by definition, so every module and build
/// step below assumes `windows-gnu`. There is deliberately no `-Dtarget` knob:
/// execution is the host's business (native on Windows, `binfmt_misc` or
/// `zig build -fwine` elsewhere). `-Darch` selects the PE architecture:
/// `x86_64` (the default) or `x86` for 32-bit Windows.
const Arch = enum {
    x86_64,
    x86,

    fn cpuArch(self: Arch) std.Target.Cpu.Arch {
        return switch (self) {
            .x86_64 => .x86_64,
            .x86 => .x86,
        };
    }

    fn windowsTargetQuery(self: Arch) std.Target.Query {
        return .{
            .cpu_arch = self.cpuArch(),
            .os_tag = .windows,
            .abi = .gnu,
        };
    }
};

var LIB_MOD: ?*std.Build.Module = null;
var CLAY_MOD: ?*std.Build.Module = null;
var GUI_MOD: ?*std.Build.Module = null;
var LIB_TEST_STEP: *std.Build.Step = undefined;
var CLAY_TEST_STEP: *std.Build.Step = undefined;
var REALMLIST_TEST_STEP: *std.Build.Step = undefined;
var MPQ_TEST_STEP: *std.Build.Step = undefined;
var PATCHER_TEST_STEP: *std.Build.Step = undefined;

pub fn build(b: *std.Build) !void {
    const arch_name = b.option(
        []const u8,
        "arch",
        "Windows PE architecture: x86_64 (default) or x86 (32-bit)",
    ) orelse "x86_64";
    const arch = std.meta.stringToEnum(Arch, arch_name) orelse {
        std.debug.panic("unsupported -Darch={s} (expected x86_64 or x86)", .{arch_name});
    };
    const target = b.resolveTargetQuery(arch.windowsTargetQuery());
    const optimize = b.standardOptimizeOption(.{});

    // GUI subsystem by default: a launcher should not flash a console at
    // players. The console is a debugging aid, opted into per invocation
    // (`-Dconsole-window=true`), never implied by the host or build mode.
    const console_window = b.option(
        bool,
        "console-window",
        "Build with the console subsystem (debug aid; default: off)",
    ) orelse false;

    // The backend the launcher talks to for patches and news. It is baked into
    // the executable: a plain local build points at the development server,
    // while the CI/release workflows pass the production host. Keeping the
    // default local means a release can only reach production by explicitly
    // asking for it in the workflow.
    const backend = b.option(
        []const u8,
        "backend",
        "Launcher backend host[:port] (default: 127.0.0.1:5815)",
    ) orelse "127.0.0.1:5815";

    try addLib(b, target, optimize);
    try addClay(b, target, optimize);
    try addGui(b, target, optimize);
    try addLauncher(b, target, optimize, console_window, backend);
    try addRealmlistTests(b, optimize);
    try addLauncherLogicTests(b, optimize);

    const all_test = b.step("test", "Run all tests");
    all_test.dependOn(LIB_TEST_STEP);
    all_test.dependOn(CLAY_TEST_STEP);
    all_test.dependOn(REALMLIST_TEST_STEP);
    all_test.dependOn(MPQ_TEST_STEP);
    all_test.dependOn(PATCHER_TEST_STEP);
}

/// Declares the shared `lib` module: the raw Win32 translation.
fn addLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) !void {
    const mod = b.createModule(.{
        .root_source_file = b.path("src/lib/root.zig"),
        .target = target,
        .optimize = optimize,
        // windows.h needs the MinGW-w64 headers and the C runtime Zig bundles
        // for `-windows-gnu`.
        .link_libc = true,
    });

    // `@cImport` was removed in Zig 0.17; windows.h is translated by the
    // official translate-c package instead and imported as the `c` module.
    // The translator itself runs on the host (it is a build tool), so it is
    // built for the host while emitting bindings for the windows target. It is
    // built in Debug on purpose: ReleaseSafe spends ~2min compiling its C
    // parser (aro) to save a second or two of translation, and the generated
    // bindings do not depend on how the tool itself was optimized.
    const translate_c = b.dependency("translate_c", .{
        .target = b.resolveTargetQuery(.{}),
        .optimize = .Debug,
    });
    const win32_c: Translator = .init(translate_c, .{
        .name = "win32_c",
        .c_source_file = b.addWriteFiles().add("win32_c.h",
            // Skip the kitchen sink: lean headers + no min/max macros, the two
            // defines every sane translation unit sets before including
            // windows.h. MinGW's fortified string inlines (wcscat/wcscpy)
            // translate into local declarations that Zig rejects in
            // ReleaseSafe ("unused local constant"); they are unused here and
            // Zig has its own safety checks, so fortify stays off in every
            // optimize mode.
            \\#define WIN32_LEAN_AND_MEAN 1
            \\#define NOMINMAX 1
            \\#define _FORTIFY_SOURCE 0
            \\#include <windows.h>
            \\#include <commctrl.h>
            \\
        ),
        .target = target,
        .optimize = optimize,
    });
    mod.addImport("c", win32_c.mod);
    LIB_MOD = mod;

    const tst = b.addTest(.{ .root_module = mod });
    const run = b.addRunArtifact(tst);
    // forwards `zig build <step> -- <args>` at make time (zig 0.17)
    run.addPassthruArgs();
    LIB_TEST_STEP = b.step("lib-test", "Run lib tests");
    LIB_TEST_STEP.dependOn(&run.step);
}

/// Declares the `clay` module: the ported layout engine.
fn addClay(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) !void {
    const mod = b.createModule(.{
        .root_source_file = b.path("src/clay/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    CLAY_MOD = mod;

    // Layout is pure computation with no libc or Win32 dependency, so the tests
    // build for the host and run directly instead of through wine.
    const host_mod = b.createModule(.{
        .root_source_file = b.path("src/clay/root.zig"),
        .target = b.resolveTargetQuery(.{}),
        .optimize = optimize,
    });
    const tst = b.addTest(.{ .root_module = host_mod });
    const run = b.addRunArtifact(tst);
    // forwards `zig build <step> -- <args>` at make time (zig 0.17)
    run.addPassthruArgs();
    CLAY_TEST_STEP = b.step("clay-test", "Run the clay layout tests (native)");
    CLAY_TEST_STEP.dependOn(&run.step);
}

/// Realmlist parsing and file selection are plain `std`, so their tests build
/// for the host and run natively instead of through wine.
fn addRealmlistTests(
    b: *std.Build,
    optimize: std.builtin.OptimizeMode,
) !void {
    const mod = b.createModule(.{
        .root_source_file = b.path("src/launcher/realmlist.zig"),
        .target = b.resolveTargetQuery(.{}),
        .optimize = optimize,
    });

    const tst = b.addTest(.{ .root_module = mod });
    const run = b.addRunArtifact(tst);
    // forwards `zig build <step> -- <args>` at make time (zig 0.17)
    run.addPassthruArgs();
    REALMLIST_TEST_STEP = b.step("realmlist-test", "Run the realmlist tests (native)");
    REALMLIST_TEST_STEP.dependOn(&run.step);
}

/// The MPQ manifest reader and the patch-file state machine are plain `std`,
/// so they run natively like the realmlist tests.
fn addLauncherLogicTests(
    b: *std.Build,
    optimize: std.builtin.OptimizeMode,
) !void {
    const host = b.resolveTargetQuery(.{});

    const mpq_mod = b.createModule(.{
        .root_source_file = b.path("src/launcher/mpq.zig"),
        .target = host,
        .optimize = optimize,
    });
    const mpq_tests = b.addTest(.{ .root_module = mpq_mod });
    const mpq_run = b.addRunArtifact(mpq_tests);
    mpq_run.addPassthruArgs();
    MPQ_TEST_STEP = b.step("mpq-test", "Run the patch MPQ reader tests (native)");
    MPQ_TEST_STEP.dependOn(&mpq_run.step);

    const patcher_mod = b.createModule(.{
        .root_source_file = b.path("src/launcher/patcher.zig"),
        .target = host,
        .optimize = optimize,
    });
    const patcher_tests = b.addTest(.{ .root_module = patcher_mod });
    const patcher_run = b.addRunArtifact(patcher_tests);
    patcher_run.addPassthruArgs();
    PATCHER_TEST_STEP = b.step("patcher-test", "Run the patch-file state tests (native)");
    PATCHER_TEST_STEP.dependOn(&patcher_run.step);
}

/// Declares the `gui` module: the launcher's scoped Win32 GUI layer.
fn addGui(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) !void {
    const lib_mod = LIB_MOD orelse return error.MissingModule;
    const clay_mod = CLAY_MOD orelse return error.MissingModule;

    const mod = b.createModule(.{
        .root_source_file = b.path("src/gui/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{
            .{ .name = "lib", .module = lib_mod },
            .{ .name = "clay", .module = clay_mod },
        },
    });
    // Fonts and brushes are GDI; Zig's windows-gnu link line does not include
    // gdi32 by default (unlike user32/kernel32).
    mod.linkSystemLibrary("gdi32", .{ .use_pkg_config = .no });
    // The progress bar is part of the common controls library.
    mod.linkSystemLibrary("comctl32", .{ .use_pkg_config = .no });
    GUI_MOD = mod;
}

/// Declares the `launcher` executable on top of the `lib` and `gui` modules.
fn addLauncher(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    console_window: bool,
    backend: []const u8,
) !void {
    const lib_mod = LIB_MOD orelse return error.MissingModule;
    const gui_mod = GUI_MOD orelse return error.MissingModule;
    const zio = b.dependency("zio", .{ .target = target, .optimize = optimize });

    const options = b.addOptions();
    options.addOption([]const u8, "backend", backend);

    const mod = b.createModule(.{
        .root_source_file = b.path("src/launcher/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{
            .{ .name = "lib", .module = lib_mod },
            .{ .name = "gui", .module = gui_mod },
            .{ .name = "zio", .module = zio.module("zio") },
        },
    });
    mod.addOptions("build_options", options);
    // The application icon lives in the PE resource table (launcher.rc), so
    // Explorer and shortcuts show it too, not just the window.
    mod.addWin32ResourceFile(.{ .file = b.path("launcher.rc") });

    const exe = b.addExecutable(.{
        .name = "launcher",
        .root_module = mod,
    });
    exe.subsystem = if (console_window) .console else .windows;

    const install = b.addInstallArtifact(exe, .{});
    b.getInstallStep().dependOn(&install.step); // plain `zig build`
    const build_step = b.step("launcher", "Build launcher.exe");
    build_step.dependOn(&install.step);

    const run = b.addRunArtifact(exe);
    run.step.dependOn(&install.step);
    // forwards `zig build <step> -- <args>` at make time (zig 0.17)
    run.addPassthruArgs();
    // The artifact is a foreign (PE) binary for a non-Windows host: let Zig
    // deal with it. `zig build run-launcher -fwine` runs it through wine
    // (found on PATH, WINEDEBUG silenced), otherwise a host binfmt handler can
    // execute it directly. Nothing wine-specific is wired into the build graph.
    const run_step = b.step("run-launcher", "Run launcher.exe (foreign binary: -fwine or host binfmt)");
    run_step.dependOn(&run.step);
}

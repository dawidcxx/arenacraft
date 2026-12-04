const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize: std.builtin.OptimizeMode = .ReleaseSafe;
    const archives = b.createModule(.{
        .root_source_file = b.path("src/lib/archives.zig"),
        .target = target,
        .optimize = optimize,
        .link_libcpp = true,
    });
    const tree = b.createModule(.{
        .root_source_file = b.path("src/util/tree.zig"),
        .target = target,
        .optimize = optimize,
    });
    archives.addImport("tree", tree);
    const dbc = b.createModule(.{
        .root_source_file = b.path("src/lib/dbc.zig"),
        .target = target,
        .optimize = optimize,
    });
    dbc.addCSourceFile(.{ .file = b.path("src/lib/dbc_regex.c") });
    dbc.linkSystemLibrary("libpcre2-8", .{});
    const assets = b.createModule(.{
        .root_source_file = b.path("src/lib/asset_tool.zig"),
        .target = target,
        .optimize = optimize,
    });
    const images = b.createModule(.{
        .root_source_file = b.path("src/lib/images.zig"),
        .target = target,
        .optimize = optimize,
    });
    const root = b.createModule(.{
        .root_source_file = b.path("src/cli/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "archives", .module = archives },
            .{ .name = "dbc", .module = dbc },
            .{ .name = "asset_tool", .module = assets },
        },
    });

    // StormLib is upstream C/C++; its MPQ header/attribute probing trips UBSan
    // on real retail archives. Keep the checks on our code, not the library.
    const storm = nativeLib(b, target, optimize, "storm", "src/lib/mpq.cpp", &storm_cpp, &.{
        "-std=c++11", "-fno-sanitize=undefined",
    });
    storm.root_module.addCMacro("__SYS_ZLIB", "1");
    storm.root_module.addCMacro("_7ZIP_ST", "1");
    storm.root_module.addCMacro("BZ_STRICT_ANSI", "1");
    storm.root_module.addCMacro("__STORMLIB_NO_STATIC_LINK__", "1");
    storm.root_module.addCSourceFiles(.{
        .root = b.dependency("storm", .{}).path("src"),
        .files = &storm_c,
        .flags = &.{"-std=gnu99"},
    });
    archives.linkLibrary(storm);

    // CascLib 3.0 does arithmetic on optional null paths and reads DWORDs
    // from packed manifest records. Limit these exceptions to upstream C++.
    const casc = nativeLib(b, target, optimize, "casc", "src/lib/casc.cpp", &casc_cpp, &.{
        "-std=c++11", "-fno-sanitize=pointer-overflow,alignment",
    });
    casc.root_module.addCMacro("CASC_USE_SYSTEM_ZLIB", "1");
    casc.root_module.addCMacro("CASCLIB_NO_AUTO_LINK_LIBRARY", "1");
    casc.root_module.addCMacro("CASCLIB_NODEBUG", "1");
    // CascPort.h permits overriding its null-pointer-based offsetof fallback.
    casc.root_module.addCMacro("FIELD_OFFSET(type,field)", "((LONG)__builtin_offsetof(type,field))");
    archives.linkLibrary(casc);

    const exe = b.addExecutable(.{ .name = "resources-tool", .root_module = root });
    b.installArtifact(exe);

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run-resources-tool", "Run the resources tool").dependOn(&run.step);
    const test_step = b.step("test", "Run resources-tool tests");
    const integration = b.createModule(.{
        .root_source_file = b.path("src/test/integration.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "archives", .module = archives },
            .{ .name = "dbc", .module = dbc },
            .{ .name = "asset_tool", .module = assets },
        },
    });
    const test_options = b.addOptions();
    test_options.addOptionPath("exe", exe.getEmittedBin());
    integration.addOptions("test_options", test_options);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = integration })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = root })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = images })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tree })).step);
}

fn nativeLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    name: []const u8,
    adapter: []const u8,
    sources: []const []const u8,
    flags: []const []const u8,
) *std.Build.Step.Compile {
    const src = b.dependency(name, .{}).path("src");
    const mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libcpp = true });
    mod.addIncludePath(src);
    mod.linkSystemLibrary("zlib", .{});
    mod.addCSourceFiles(.{ .root = src, .files = sources, .flags = flags });
    mod.addCSourceFile(.{ .file = b.path(adapter), .flags = &.{"-std=c++17"} });
    return b.addLibrary(.{ .name = name, .root_module = mod, .linkage = .static });
}

// Both libraries use Bob Jenkins' lookup3. Compile it once, and use the
// flake's zlib for both rather than linking two incompatible bundled copies.
const storm_c = [_][]const u8{
    "jenkins/lookup3.c", "LibTomCrypt.c",      "LibTomMath.c",     "LibTomMathDesc.c",
    "lzma/C/LzFind.c",   "lzma/C/LzmaDec.c",   "lzma/C/LzmaEnc.c", "pklib/explode.c",
    "pklib/implode.c",   "bzip2/blocksort.c",  "bzip2/bzlib.c",    "bzip2/compress.c",
    "bzip2/crctable.c",  "bzip2/decompress.c", "bzip2/huffman.c",  "bzip2/randtable.c",
};

const storm_cpp = [_][]const u8{
    "adpcm/adpcm.cpp",        "huffman/huff.cpp",     "sparse/sparse.cpp",   "FileStream.cpp",
    "SBaseCommon.cpp",        "SBaseDumpData.cpp",    "SBaseFileTable.cpp",  "SBaseSubTypes.cpp",
    "SCompression.cpp",       "SFileAddFile.cpp",     "SFileAttributes.cpp", "SFileCompactArchive.cpp",
    "SFileCreateArchive.cpp", "SFileExtractFile.cpp", "SFileFindFile.cpp",   "SFileGetFileInfo.cpp",
    "SFileListFile.cpp",      "SFileOpenArchive.cpp", "SFileOpenFileEx.cpp", "SFilePatchArchives.cpp",
    "SFileReadFile.cpp",      "SFileVerify.cpp",      "SMemUtf8.cpp",
};

const casc_cpp = [_][]const u8{
    "common/Common.cpp",        "common/Directory.cpp",  "common/Csv.cpp",        "common/FileStream.cpp",
    "common/FileTree.cpp",      "common/ListFile.cpp",   "common/Mime.cpp",       "common/RootHandler.cpp",
    "common/Sockets.cpp",       "hashes/md5.cpp",        "hashes/sha1.cpp",       "overwatch/apm.cpp",
    "overwatch/cmf.cpp",        "overwatch/aes.cpp",     "CascDecompress.cpp",    "CascDecrypt.cpp",
    "CascDumpData.cpp",         "CascFiles.cpp",         "CascFindFile.cpp",      "CascIndexFiles.cpp",
    "CascOpenFile.cpp",         "CascOpenStorage.cpp",   "CascReadFile.cpp",      "CascRootFile_Diablo3.cpp",
    "CascRootFile_Install.cpp", "CascRootFile_MNDX.cpp", "CascRootFile_TVFS.cpp", "CascRootFile_OW.cpp",
    "CascRootFile_Text.cpp",    "CascRootFile_WoW.cpp",
};

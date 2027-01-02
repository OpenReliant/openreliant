//! The Nintendo Switch's build: `zig build switch -Dswitch=<devkitA64's bin folder>` installs
//! `switch/game.o`, the game's Zig code, and `switch/libgame-c.a`, its C and C++ code.
//! `scripts/switch/build.sh` links them with SDL, the driver and the system's libraries.
//!
//! Zig has no C library for the Switch, so devkitA64's gcc compiles the C code, from the same
//! files and with the same options as on the other systems, which the build's modules list.

const std = @import("std");
const Build = std.Build;
const Module = Build.Module;

const machine = [_][]const u8{ "-march=armv8-a+crc+crypto", "-mtune=cortex-a57", "-mtp=soft", "-fPIE" };

pub fn add(b: *Build, game: *Module, target: Build.ResolvedTarget, optimize: std.lang.Optimize, devkita64: []const u8) void {
    var c: Compiler = .{
        .b = b,
        .devkita64 = devkita64,
        .archive = b.addSystemCommand(&.{ b.pathJoin(&.{ devkita64, "aarch64-none-elf-ar" }), "rcs" }),
    };
    const archive = c.archive.addOutputFileArg2("libgame-c.a", .{});

    const horizon = b.createModule(.{ .optimize = .fast });
    horizon.addCSourceFile(.{ .file = b.path("src/switch/horizon.c") });
    horizon.addIncludePath(b.graph.cwdRelativePath(b.pathJoin(&.{ devkita64, "../../libnx/include" })));
    horizon.addCMacro("__SWITCH__", "1");
    c.module(horizon);
    c.module(game);

    const root = b.createModule(.{
        .root_source_file = b.path("src/switch/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
        .imports = &.{.{ .name = "game", .module = game }},
    });
    const object = b.addObject(.{ .name = "game", .root_module = root, .use_llvm = true });

    const step = b.step("switch", "Build the Switch's objects");
    step.dependOn(&b.addInstallFile(object.getEmittedBin(), "switch/game.o").step);
    step.dependOn(&b.addInstallFile(archive, "switch/libgame-c.a").step);
    b.step("switch-object", "Build the game's Zig code for the Switch").dependOn(&b.addInstallFile(object.getEmittedBin(), "switch/game.o").step);
    for (c.zig_modules.keys()) |module| module.resolved_target = target;
}

const Compiler = struct {
    b: *Build,
    devkita64: []const u8,
    archive: *Build.Step.Run,
    zig_modules: std.array_hash_map.Auto(*Module, void) = .empty,
    count: usize = 0,

    /// Compiles the C code of `module`, of the modules it imports and of the libraries they link,
    /// each once, and leaves the modules without it.
    fn module(c: *Compiler, from: *Module) void {
        const b = c.b;
        if ((c.zig_modules.getOrPut(b.allocator, from) catch @panic("out of memory")).found_existing) return;
        for (from.import_table.values()) |imported| c.module(imported);
        for (from.link_objects.items) |object| switch (object) {
            .other_step => |library| if (!skipped(library.name)) c.module(library.root_module),
            .c_source_file => |source| c.file(from, source.file, source.file.getDisplayName(), source.flags),
            .c_source_files => |sources| for (sources.files) |name| {
                c.file(from, sources.root.path(b, name), name, sources.flags);
            },
            else => {},
        };
        from.link_objects.clearRetainingCapacity();
        from.include_dirs.clearRetainingCapacity();
    }

    /// SDL is built on its own, and the installer, which the Switch leaves out, is what unpacks
    /// archives.
    fn skipped(name: []const u8) bool {
        return std.mem.eql(u8, name, "SDL3") or std.mem.eql(u8, name, "archive");
    }

    fn file(c: *Compiler, from: *Module, source: Build.LazyPath, name: []const u8, flags: []const []const u8) void {
        const b = c.b;
        const cpp = !std.mem.endsWith(u8, name, ".c");
        const run = b.addSystemCommand(&.{b.pathJoin(&.{ c.devkita64, if (cpp) "aarch64-none-elf-g++" else "aarch64-none-elf-gcc" })});
        run.setName(b.fmt("compile {s} for the Switch", .{name}));
        run.addArgs(&machine);
        run.addArgs(&.{ "-ffunction-sections", "-fdata-sections", "-w", "-D_GNU_SOURCE", switch (from.optimize orelse .debug) {
            .small => "-Os",
            .fast, .safe => "-O3",
            .debug => "-O1",
        } });
        for (flags) |flag| {
            if (std.mem.eql(u8, flag, "-ffile-reproducible") or std.mem.startsWith(u8, flag, "-fno-sanitize")) continue;
            // newlib hides what isn't in the C standard from the strict modes.
            run.addArg(if (std.mem.cutPrefix(u8, flag, "-std=c")) |standard| b.fmt("-std=gnu{s}", .{standard}) else flag);
        }
        // The driver brings its own C11 threads, whose result codes differ from those in newlib's
        // `threads.h`, so OpenAL takes a success for a failure. It uses pthreads without them.
        run.addArg("-D__STDC_NO_THREADS__");
        run.addArgs(from.c_macros.items);
        for (from.include_dirs.items) |dir| switch (dir) {
            .path => |path| run.addDirectoryArg2(path, .{ .prefix = "-I" }),
            .path_system, .path_after => |path| run.addDirectoryArg2(path, .{ .prefix = "-isystem" }),
            .other_step => |library| if (!skipped(library.name)) run.addDirectoryArg2(library.getEmittedIncludeTree(), .{ .prefix = "-I" }),
            .config_header_step => |header| run.addDirectoryArg2(header.getOutputDir(), .{ .prefix = "-I" }),
            else => {},
        };
        run.addArg("-MMD");
        run.addArg("-MF");
        _ = run.addDepFileOutputArg2("out.d", .{});
        run.addArg("-c");
        run.addFileArg2(source, .{});
        run.addArg("-o");
        c.archive.addFileArg2(run.addOutputFileArg2(b.fmt("{d}-{s}.o", .{ c.count, std.fs.path.stem(name) }), .{}), .{});
        c.count += 1;
    }
};

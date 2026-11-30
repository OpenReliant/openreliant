//! `openreliant`: the engine, on SDL3 in place of Win32 and DirectX. It has no data of its own: it
//! runs in the directory of an installed copy of StarLancer, or in the one given, and reads
//! `resource.hog` and the texture cache from it as the game does. `openreliant install` installs
//! the game's files from its discs; see `install.zig`.
//!
//! It plays a mission, which pauses into the game's menu as each attempt ends, to be flown again:
//! by default mission 0, OpenReliant's own sandbox (`mission0.mission.luau`), which it carries, or
//! the game's mission `--mission` names. It draws through Surrender's pipeline and its Direct3D
//! driver with the GPU, from the camera's views, which the game's camera keys pick and steer. Added
//! for OpenReliant: the test keys (`test_keys.zig`), and Alt and Enter, which switch to the full
//! screen and back. Escape opens the game's pause menu, whose LEAVE MISSION
//! quits.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const openreliant = @import("openreliant");
const platform = @import("platform");
const scripting = @import("scripting");
const stats = openreliant.stats;
const tcache = openreliant.tcache;
const tga = openreliant.tga;
const dte = openreliant.dte;
const spr = openreliant.spr;
const engine = openreliant.engine;
const math = engine.surrender.math;
const srapi = engine.surrender.surrenderlib.srapi;
const srcore = engine.surrender.surrenderlib.srcore;
const srtexture = engine.surrender.surrenderlib.srtexture;
const srd3d = engine.surrender.srd3d;
const game = engine.game;
const save = game.gameflow.save;
const camera = game.camera;
const network_enabled = @import("network_options").enabled;
const NetworkPilot = @import("network/graphical.zig");
const Directory = @import("network/directory.zig");
const LanBrowser = @import("network/lan.zig").Browser;
const CoopSave = @import("network/coop_save.zig");
// The program's own files are `pub`, so that the test block at the end runs their tests.
pub const debug_command = @import("debug.zig");
pub const help = @import("help.zig");
pub const hooks_command = @import("hooks.zig");
pub const icon = @import("icon.zig");
pub const install = @import("install.zig");
pub const joysticks = @import("joysticks.zig");
pub const log_file = @import("log_file.zig");
pub const mission0 = @import("mission0.zig");
pub const missions = @import("missions.zig");
pub const mode_records = @import("mode_records.zig");
pub const Movies = @import("movies.zig").Movies;
pub const presenting = @import("presenter.zig");
const Presenter = presenting.Presenter;
pub const ModShaders = @import("mod_shaders.zig").ModShaders;
pub const whole_shaders = @import("whole_shaders.zig");
const WholeShaders = whole_shaders.Loaded;
pub const Rooms = @import("rooms.zig").Driver;
const RoomsEnd = @import("rooms.zig").End;
pub const test_keys = @import("test_keys.zig");
pub const updates = @import("updates.zig");
pub const ScriptConsole = @import("console.zig").Driver;
pub const ScriptFrames = @import("script_frames.zig").ScriptFrames;
pub const GameScripts = @import("game_scripts.zig").GameScripts;
const version = @import("version");
pub const options_page = @import("options.zig");
const Options = options_page.Options;
pub const settings_module = @import("settings.zig");

/// Writes `text` to standard output, for a command that only says something: 0, its exit status.
fn say(io: Io, text: []const u8) !u8 {
    var buffer: [4096]u8 = undefined;
    var stdout: Io.File.Writer = .initStreaming(.stdout(), io, &buffer);
    try stdout.interface.writeAll(text);
    try stdout.interface.flush();
    return 0;
}

/// The log goes to the terminal and the log file (`logLine`), and a memory fault is caught in every
/// build, so that the log file says what it was (`debug.handleSegfault`).
pub const std_options: std.Options = .{
    .logFn = logLine,
    .enable_segfault_handler = std.debug.have_segfault_handling_support,
};

/// Writes each message of the log to the terminal and the log file (`log_file.zig`), and the
/// scripts' messages to the scripting console too (`scripting.console.log`).
fn logLine(comptime level: std.log.Level, comptime scope: @EnumLiteral(), comptime format: []const u8, args: anytype) void {
    const filled = log_file.logLine(level, scope, format, args);
    if (scope == .scripts) scripting.console.log(level, format, args);
    if (filled) {
        std.log.warn(log_file.full_message, .{});
        scripting.console.log(.warn, log_file.full_message, .{});
    }
}

/// What the standard library's handler of a memory fault runs, in place of its own.
pub const debug = struct {
    /// Writes a memory fault, such as a segmentation fault in one of the C libraries, to the log
    /// file, then to the terminal as the standard library does.
    pub fn handleSegfault(address: ?usize, name: []const u8, context: ?std.debug.CpuContextPtr) noreturn {
        log_file.fault(address, name, context);
        std.debug.defaultHandleSegfault(address, name, context);
    }
};

pub const panic = std.debug.FullPanic(panicked);

/// Writes a crash to the log file, then to the terminal as the standard library does.
fn panicked(message: []const u8, first: ?usize) noreturn {
    @branchHint(.cold);
    log_file.crash(message, first orelse @returnAddress());
    std.debug.defaultPanic(message, first);
}

/// How much memory the computer has free for another of the mods' pictures
/// (`srtexture.Table.memory`): what the system says is free now (`platform.memory.available`),
/// less what the rest of the computer keeps, halved, since while a picture loads the game holds
/// one copy and the device another. Nothing is set aside ahead: the mods' pictures take what there
/// is, and a picture is drawn smaller only where it wouldn't fit.
const TextureMemory = struct {
    io: std.Io,
    gpa: std.mem.Allocator,

    /// The memory left to the system and the other programs, which a game that took it would
    /// push into swap.
    const kept_free = 1024 * 1024 * 1024;
    /// The copies of a picture in memory while it loads: the game's and the device's.
    const copies = 2;

    fn free(context: *anyopaque) ?u64 {
        const asking: *const TextureMemory = @ptrCast(@alignCast(context));
        const available = platform.memory.available(asking.io, asking.gpa) orelse return null;
        return (available -| kept_free) / copies;
    }

    fn memory(asking: *TextureMemory) engine.surrender.surrenderlib.srtexture.Memory {
        return .{ .context = asking, .free = free };
    }
};

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len > 1 and std.mem.eql(u8, args[1], "install")) return install.main(init.io, arena, args[2..]);
    if (args.len > 1 and std.mem.eql(u8, args[1], "joysticks")) return joysticks.main(init.io, arena, args[2..]);
    if (args.len > 1 and std.mem.eql(u8, args[1], "missions")) return missions.main(init.io, arena, args[2..]);
    if (args.len > 1 and std.mem.eql(u8, args[1], "hooks")) return hooks_command.main(init.io, args[2..]);
    if (args.len > 1 and std.mem.eql(u8, args[1], "debug")) return debug_command.main(init.io, init.gpa, args[2..]);
    const headless = args.len > 1 and std.mem.eql(u8, args[1], "--headless");
    if (headless or (args.len > 1 and std.mem.eql(u8, args[1], "session"))) {
        if ((args.len == 2 and !headless) or (args.len == 3 and
            (std.mem.eql(u8, args[2], "--help") or std.mem.eql(u8, args[2], "-h"))))
        {
            return say(init.io, if (headless) options_page.headless_help else options_page.session_help);
        }
        if (!@import("network_options").enabled) {
            std.debug.print("This developer build has no multiplayer transport. Build it with scripts/build_transport.py.\n", .{});
            return 2;
        }
        if (headless) {
            @import("network/dedicated.zig").run(init.io, init.gpa, args[2..]) catch |err| {
                std.debug.print("headless: {s}\n", .{@errorName(err)});
                return 1;
            };
            return 0;
        }
        return @import("network/session.zig").run(init.io, init.gpa, args[2..]) catch |err| {
            std.debug.print("session: {s}\n", .{@errorName(err)});
            return 1;
        };
    }
    const io = init.io;
    const asked = switch (Options.parse(args[1..], .{})) {
        .play => |options| options,
        .help => return say(io, options_page.help_page),
        .version => return say(io, "openreliant " ++ version.string ++ "\n"),
        .wrong => |problem| {
            std.debug.print("openreliant: {f}\nRun 'openreliant --help' to see the options.\n", .{problem});
            return 2;
        },
    };
    const game_path = try install.gameFolder(io, arena, asked.directory);
    const directory = switch (try install.openGame(io, .cwd(), game_path)) {
        .game => |opened| opened,
        .no_folder => return missingGameFiles(game_path, null, asked.directory == null),
        .missing => |name| return missingGameFiles(game_path, name, asked.directory == null),
    };
    defer directory.close(io);
    log_file.open(io, directory, version.string);
    defer log_file.close(io);
    platform.logs.route();
    // The game's settings file, which `load_key_config` reads the input settings from and the pause
    // menu's screens write to. If it's missing, every setting keeps its default.
    var settings_file: engine.profile.File = .{ .arena = arena, .profile = .read(io, arena, directory) };
    // OpenReliant's own options: those the settings file keeps, then the command line's. A
    // screenshot leaves the file's out, so that it comes out the same for everyone.
    var kept: Options = .{};
    if (asked.screenshot == null) settings_module.read(settings_file.profile, &kept);
    const options = switch (Options.parse(args[1..], kept)) {
        .play => |options| options,
        // Read the same way again, the command line asks for nothing else.
        .help, .version, .wrong => asked,
    };
    run(io, init.gpa, arena, options, game_path, directory, &settings_file) catch |err| switch (err) {
        error.MissingMission => return 1,
        else => return err,
    };
    return 0;
}

/// Opens the controller the game should use, unless it is already open, and loads the input
/// settings and bindings, which depend on the controller. The original does this once at startup in
/// `input_init` and `load_key_config`; OpenReliant also does it whenever a controller is connected
/// or disconnected. `platform.joystick.choose` selects the controller, and the rest of
/// `JoyConfig`'s setup (`platform.joystick.Setup`) configures a joystick's throttle and twist axes.
fn connectController(arena: Allocator, devices: *engine.input.Devices, controller: *?platform.joystick.Controller, settings_file: engine.profile.Profile) void {
    const joystick = platform.joystick;
    const setup: joystick.Setup = .read(settings_file);
    const found = joystick.attached(arena) catch &.{};
    const chosen = joystick.choose(found, setup.preference);
    if (found.len > 0 and joystick.unmatched(found, setup.preference)) {
        std.log.warn("no attached controller's name contains '{s}' (Joystick in {s}), so the game uses {s}", .{ setup.preference.?, engine.profile.settings_name, chosen.?.name });
    }
    if (controller.*) |*open| {
        if (chosen != null and chosen.?.id == open.id() and devices.joystick.device != null) return;
        devices.joystick.close();
        open.close();
        controller.* = null;
    }
    if (chosen) |which| {
        controller.* = joystick.Controller.open(which, setup) catch null;
        if (controller.*) |*open| devices.joystick.open(open.device(), game.interface.deadZone(settings_file));
    }
    game.interface.loadKeyConfig(devices, settings_file);
}

/// Says that `directory` holds no installed copy of the game, and what the engine needs; exit
/// status 1. Where no folder was named (`searched`), it says where OpenReliant looked
/// (`install.findGame`).
fn missingGameFiles(directory: []const u8, file: ?[]const u8, searched: bool) u8 {
    if (searched) {
        std.debug.print("openreliant: the game isn't in the current directory, in a directory in it, or beside openreliant.\n", .{});
    } else if (file) |name| {
        std.debug.print("openreliant: {s} is missing from {s}.\n", .{ name, directory });
    } else {
        std.debug.print("openreliant: there is no directory {s}.\n", .{directory});
    }
    std.debug.print(
        \\OpenReliant is an engine only: it plays the files of a legally obtained copy of
        \\StarLancer. Name the directory the game is installed in:
        \\
        \\    openreliant <game-directory>
        \\
        \\or install it in a directory beside openreliant, where it is found without a name.
        \\To install the game's files from your StarLancer discs:
        \\
        \\    openreliant install {s}
        \\
    , .{install.suggested_folder});
    return 1;
}

/// The window's size in points as it opens. OpenReliant's: the original took the display mode
/// `[Device]` names.
const initial_size = [2]u32{ 1280, 720 };

/// How often the mods' storage that changed is written to the game folder, at most, so that a
/// script that changes it every frame doesn't write a file every frame.
const storage_interval = 2 * std.time.ns_per_s;

/// The voices `WinMain` asks `sound_init` for (`0x004A9421`).
const sound_voices = 10;

comptime {
    // The platform counts the game's ticks.
    std.debug.assert(platform.window.tick_nanoseconds * game.main.ticks_per_second == std.time.ns_per_s);
}

/// Reads one of the game's files in the game folder `directory` into `arena`, with a mod's file of
/// the same name taking priority (`game.bigfile.Mods.readLoose`).
fn readGameFile(io: Io, arena: Allocator, directory: Io.Dir, mods: *const game.bigfile.Mods, name: []const u8) ![]u8 {
    return try mods.readLoose(io, arena, directory, name, .limited(engine.files.max_file_size)) orelse error.FileNotFound;
}

/// Reads the strings of the module `name` in the game folder `directory`, as `language_init` does
/// (`game.language.Language.load`): the Russian release's own module of that name where the
/// folder has one, and the game's otherwise (`game.language.names`).
///
/// The strings are in the page the module's own text needs, raised to the one the mods' text
/// files need (`texts`), and the text of the files of `kind` is laid over them.
fn readStrings(
    io: Io,
    arena: Allocator,
    directory: Io.Dir,
    mods: *const game.bigfile.Mods,
    comptime name: []const u8,
    texts: game.language.text_files.Files,
    kind: game.bigfile.mods.Text,
) !Strings {
    const local, const plain = game.language.names(name);
    const bytes = readGameFile(io, arena, directory, mods, local) catch try readGameFile(io, arena, directory, mods, plain);
    const module: openreliant.pe.Image = try .parse(bytes);
    const page = game.language.Page.of(module).with(texts.page());
    const read: game.language.Language = try .loadIn(arena, module, page);
    const strings = try arena.dupe([]const u8, read.strings);
    try texts.apply(arena, kind, page, strings);
    return .{ .strings = strings, .page = page };
}

/// A module's strings with the mods' text laid over them, and the page they are in.
const Strings = struct {
    strings: [][]const u8,
    page: game.language.Page,
};

/// Reads the records of the stats table `table` from its file in the game folder `directory`, as
/// its loader does (`stats_load_ships` and the others).
fn readStats(io: Io, arena: Allocator, directory: Io.Dir, mods: *const game.bigfile.Mods, comptime table: stats.Table) ![]align(1) const stats.Table.Record(table) {
    const file = try stats.File.parse(table, try readGameFile(io, arena, directory, mods, table.fileName()));
    return @field(file, @tagName(table));
}

/// Plays from the game's folder `directory`, at `game_path`, with its settings file
/// `settings_file`, which the pause menu's screens write to.
fn run(io: Io, gpa: Allocator, arena: Allocator, options: Options, game_path: []const u8, directory: Io.Dir, settings_file: *engine.profile.File) !void {
    // Settings changed since the last save are written however the game ends. This matters when
    // the window is closed in the rooms, the briefing or a movie: their loops return from `run`
    // without reaching the main loop's save.
    defer settings_file.save(io, directory);
    // The editor link, which a mission editor or a script debugger connects to (`--editor-link`),
    // open from the start, so that an editor waiting for the game is there before the first
    // mission's script starts.
    var editor_link: EditorLink = undefined;
    const editor: ?*game.mission.editor.Session = if (options.editor_link) linked: {
        editor_link.open(gpa, io, options.editor_link_port) catch |err| {
            std.log.warn("the editor link can't listen at port {d}, so it's off: {s}", .{ options.editor_link_port, @errorName(err) });
            break :linked null;
        };
        break :linked &editor_link.session;
    } else null;
    defer if (editor != null) editor_link.close();
    // The check for a newer release of OpenReliant, in the background, which the log and the main
    // menu tell of (`updates.zig`). A screenshot never checks.
    var update_check: updates.Check = .{ .settings_file = settings_file };
    if (options.update_check and options.screenshot == null) update_check.start();
    defer update_check.close();
    // OpenReliant's mods, whose files take priority over the game's files wherever they are; none
    // with `--no-mods`. The mods screen sets which are on and the order they load in, for a
    // screenshot too, and `--mods` sets them for the run alone.
    const mods_order: game.bigfile.mods.Order = .{ .profile = settings_file.profile };
    var chosen_names: [options_page.max_chosen_mods][]const u8 = undefined;
    const chosen_mods = options.chosenMods(&chosen_names);
    var mods: game.bigfile.Mods = if (!options.mods)
        .none
    else if (chosen_mods.len > 0)
        try .openChosen(arena, io, directory, version.semantic, mods_order, chosen_mods, .cwd())
    else
        try .openOrdered(arena, io, directory, version.semantic, mods_order);
    defer mods.close(arena);
    // The ship types, guns, missiles and pilots the mods add, each numbered from where the game's
    // end.
    try game.additions.read(arena, mods.list);
    const asked_ship: ?game.create.TypeIndex = if (options.ship) |named| shipNamed(named) orelse {
        std.log.err("--ship takes a ship type's number or name, such as 0 or predator, not '{s}'", .{named});
        return error.UnknownShip;
    } else null;
    // What `WinMain` opens at start-up, and the texture cache `renderer_start` opens.
    var resources: game.bigfile.Hog = try .open(arena, io, directory, game.bigfile.resource_name);
    defer resources.close(arena);
    resources.mods = &mods;
    const cache_bytes = try readGameFile(io, arena, directory, &mods, tcache.hardware_name);
    const cache: tcache.Cache = try .parse(arena, cache_bytes);
    const palette = try tga.palette(try resources.readFile(arena, "palette.tga"));
    // What `WinMain` reads from `[Device]`: the options' cockpit setting, the brightness, which
    // the renderer starts with, whether the transitions play, and the renderer's details, which a
    // screenshot takes at their highest, so that it comes out the same for everyone.
    var device_settings: game.winmain.Device = .read(settings_file.profile);
    if (options.screenshot != null) device_settings.details = .{};
    const details = device_settings.details;
    // What the game's models are built with: the light maps, and the lights as `--original` has
    // them or as OpenReliant's.
    const models: game.srofiles.Settings = .{ .light_maps = details.light_maps, .real_lights = options.real_lights };
    // The textures, with the mods' pictures replacing the cache's images. They're allocated in
    // `gpa`, since reading a large picture allocates a lot of temporary memory, and each is fitted
    // to the texture detail.
    var textures: srtexture.Table = .init(gpa, cache, palette);
    defer textures.deinit();
    textures.files = mods.pictures();
    textures.largest = details.texture.largest();
    // The strings `language_init` reads from `language.dll` at startup, with the names the mods
    // give what they add after them. They come first, since the type records and the faces below
    // take those names by their string numbers.
    // The mods' text files, which translate the strings and can take the game to another page.
    const texts: game.language.text_files.Files = try .read(arena, mods.list);
    const language_strings = try readStrings(io, arena, directory, &mods, game.language.file_name, texts, .strings);
    // The game's text is in the page its strings are in, as Windows gives a program the system's.
    game.language.page = language_strings.page;
    // What the mods' text files say is said in the speech lines, which the display shows.
    game.language.text_files.subtitles = try texts.subtitles(arena, language_strings.page);
    // With the outline fonts, a letter the bitmap fonts weren't drawn with takes the room of its
    // plain letter. The bitmap fonts drawn themselves keep each byte's own glyph.
    game.language.glyph_stand_ins = if (options.outline_fonts) language_strings.page.standIns() else null;
    if (language_strings.page != .western) std.log.info("the game's strings are in the {t} code page", .{language_strings.page});
    const language_text = try game.additions.addNames(arena, language_strings.strings);
    // The records: the ship stats `stats_load_ships` reads, the words the game keeps in its
    // executable for each ship type, the gun stats `stats_load_guns` reads, the missile stats
    // `stats_load_missiles` reads, the pilots, their faces, the strings, and the ITAC's strings
    // from `itaclang.dll` (without it the ITAC shows no text). The mods' load scripts can change
    // them before the game uses them.
    var records: scripting.Records = try .init(arena, .{
        .ships = try game.additions.ships.records(stats.Ship, arena, try readStats(io, arena, directory, &mods, .ships), 0),
        .ship_types = try game.create.typeRecords(arena),
        .guns = try game.additions.guns.records(stats.Gun, arena, try readStats(io, arena, directory, &mods, .guns), 1),
        .missiles = try game.additions.missiles.records(stats.Missile, arena, try readStats(io, arena, directory, &mods, .missiles), 0),
        .pilots = try game.additions.pilots.records(stats.Pilot, arena, try readStats(io, arena, directory, &mods, .pilots), 0),
        .faces = try game.pilots.faceRecords(arena),
        .text = language_text,
        .itac_text = if (readStrings(io, arena, directory, &mods, game.itac.strings_name, texts, .itac)) |read| read.strings else |err| blank: {
            std.log.warn("can't read {s}: {s}", .{ game.itac.strings_name, @errorName(err) });
            break :blank &.{};
        },
    });
    // The mods' storage: the sections each mod keeps across every game (read at start-up and
    // written back as they change) and with each saved game. Every script can reach it, the game's
    // files and the game's folder.
    var storage: scripting.storage.Storage = .{ .gpa = gpa, .folder = .{ .io = io, .dir = directory } };
    defer storage.deinit();
    defer storage.flush();
    try storage.readGlobal(mods.list);
    // The pages of options that the mods' load and menu scripts declare at start-up. Their values
    // are kept in the storage.
    var option_pages: scripting.options.Registry = .init(gpa, &storage);
    defer option_pages.deinit();
    // The game modes the mods' load and menu scripts register at start-up, which GAME MODES lists.
    var game_modes: scripting.game_modes.Registry = .init(gpa, &storage);
    defer game_modes.deinit();
    const shared: scripting.runtime.Shared = .{ .storage = &storage, .files = resources, .game = .{ .io = io, .dir = directory }, .option_pages = &option_pages, .bindings_file = settings_file, .modes = &game_modes };
    try scripting.load.run(gpa, io, mods.list, &records, version.string, shared);
    // The campaign flies its missions in the order the load scripts leave (`records.campaign`), with
    // the settings they leave for each (`records.missions`) and their game's variables
    // (`records.game_variables`), the KILLBOARD holds the pilots they leave (`records.killboard`),
    // the CD player plays the tracks they leave (`records.cd_player`), the rooms lead through
    // the views they leave (`records.room_views`), and the loadout lets a ship carry as many of each
    // missile as they allow (`records.missiles`).
    game.gameflow.install(records.campaign);
    game.gameflow.installMissions(records.missions);
    game.gameflow.installVariables(records.game_variables);
    game.itac.killboard.install(records.killboard);
    game.interface.cd_player.install(records.cd_player);
    game.interface.rooms.install(&records.room_views);
    engine.interface.loadout.tables.installLoadouts(records.missile_loadouts);
    // The mods' player and menu scripts: menu scripts from here until OpenReliant quits, player
    // scripts while a game runs (`GameScripts`).
    const presentation = try scripting.Presentation.start(gpa, io, mods.list, &records, version.string, shared);
    defer if (presentation) |shown| shown.stop();
    option_pages.close();
    game_modes.close();
    // The records a game mode's script changes for its missions alone, which go back as each ends.
    var own_records: scripting.game_modes.ModeRecords = .init(gpa, io, mods.list, &records, version.string, shared);
    defer own_records.deinit();
    const strings = records.language(.text);
    const itac_strings = records.language(.itac_text);

    const window_mode: platform.window.Window.Mode = if (options.screenshot != null)
        .capture
    else if (options.fullscreen)
        .fullscreen
    else
        .windowed;
    var window: platform.window.Window = try .open("OpenReliant", initial_size[0], initial_size[1], window_mode);
    defer window.close();
    window.setIcon(&icon.pngs);
    // The compiled shaders of the mods, kept in the game folder, and their replacements for
    // OpenReliant's shaders, chosen as OpenReliant starts while MOD EFFECTS is on.
    const shader_cache: platform.shader_cache.Cache = .{ .io = io, .root = directory };
    const whole: WholeShaders = if (options.mod_effects) try whole_shaders.load(arena, shader_cache, mods.list) else .{ .template = .builtin() };
    // The GPU the driver draws with, and the driver.
    const gpu = try arena.create(platform.gpu.Gpu);
    gpu.* = try .init(gpa, &window, options.settings, &whole.replacements);
    defer gpu.deinit();
    var driver: srd3d.srd3d.Driver = try .init(arena, gpu.interface());
    defer driver.deinit();
    // The GPU keeps its own copy of the textures, and takes the mods' pictures compressed, which
    // the texture cache keeps between runs.
    textures.release_held = true;
    // The mods' pictures take the memory the computer has free, and are drawn smaller where one
    // wouldn't fit, so that a player with many high-resolution mods never runs out of memory. An
    // integrated GPU's video memory is the computer's own.
    var texture_memory: TextureMemory = .{ .io = io, .gpa = gpa };
    textures.memory = texture_memory.memory();
    if (platform.memory.available(io, gpa)) |available| {
        std.log.scoped(.textures).info("{d} MB of memory is free as the game starts", .{available / (1024 * 1024)});
    }
    var texture_store: platform.texture_cache.Store = undefined;
    if (options.texture_compression) {
        texture_store = .{ .io = io, .root = directory, .takes = gpu.compressed };
        textures.compressor = texture_store.compressor();
    }
    // The mods' shaders: the player scripts register them, and the GPU draws them while MOD
    // EFFECTS is on. `stop` removes them before the GPU is destroyed.
    var mod_shaders: ModShaders = .{
        .gpa = gpa,
        .gpu = gpu,
        .cache = shader_cache,
        .presentation = presentation,
        .textures = &textures,
        .template = whole.template,
    };
    mod_shaders.start();
    defer mod_shaders.stop();
    gpu.mod_effects = options.mod_effects;
    var pacer: platform.window.Pacer = .{};
    // How the frames are paced, which the settings screen changes as the game plays.
    var pacing = options.pacing();

    var context: srapi.Context = .{
        .projection = (camera.Camera{}).projection(.cockpit, initial_size[0], initial_size[1], options.field_of_view),
        .detail = game.main.detailDivisor(details.graphic),
        .finer = options.detail_reach.finer(),
    };
    var devices: engine.input.Devices = .{};
    if (presentation) |shown| devices.mod_actions = &shown.runtime.input_actions;
    // As `WinMain` starts, the keys named as the keyboard's layout names them (`key_names_rename`,
    // `0x004A8F82`).
    platform.keyboard.nameKeys(&devices.key_names);
    // `default.txt`, the bindings `key_config_defaults` starts from, or a mod's replacement for it;
    // without it, the executable's built-in bindings.
    devices.defaults_file = if (readGameFile(io, arena, directory, &mods, game.interface.defaults_name)) |text| .{ .text = text } else |err| none: {
        std.log.warn("can't read {s}: {s}", .{ game.interface.defaults_name, @errorName(err) });
        break :none null;
    };
    // The game frames' own devices, and what the main thread hands them of its own each pass.
    var game_devices: engine.input.Devices = .{};
    var reading: engine.input.Reading = .{};
    // The characters typed into the window, which its procedure queues (`WM_CHAR`).
    var typed: game.winmain.Typed = .{};
    // Sound: Miles's calls, played by OpenAL Soft or OpenReliant's own mixer through SDL3's audio,
    // with the voices `WinMain` asks `sound_init` for, the volumes of `[Sound]`, and the 3D
    // provider it opens; silent where there is no device, or with `--no-sound`.
    const output: ?*platform.audio.Output = if (options.sound) |chosen| platform.audio.Output.create(gpa, chosen) catch |err| none: {
        std.log.warn("playing without sound: {s}", .{@errorName(err)});
        break :none null;
    } else null;
    defer if (output) |open| open.destroy();
    // FFmpeg's decoders, for the movies, the crew's lines, and mods' recordings that aren't WAVE
    // files.
    var decoders: platform.video.Decoders = .init();
    const sound = try arena.create(game.hog_snd.Sound);
    sound.init(if (output) |open| open.driver() else null, sound_voices, .{ .gpa = gpa, .io = io, .dir = directory, .recordings = .{ .mods = &mods, .codec = decoders.codec() } });
    defer sound.shutdown();
    sound.volumes = .read(settings_file.profile);
    context.brightness = device_settings.brightness;
    // What draws the frames outside the game's loop: the movies', and the loading screens'.
    var presenter: Presenter = .{ .window = &window, .gpu = gpu, .driver = &driver, .context = &context };
    defer presenter.close(gpa);
    // Whether what moves is drawn between the game's ticks, and how far the views the player flies
    // in see, which the settings screen changes as the game plays.
    var smooth_motion = options.smooth_motion;
    var field_of_view = options.field_of_view;
    // OpenReliant's own options as the settings screen shows and changes them.
    var own: settings_module.Own = .{
        .settings_file = settings_file,
        .output = output,
        .sound = options.sound,
        .pacing = &pacing,
        .display = .{ .window = &window, .presenter = &presenter },
        .graphics = settings_module.graphicsOf(options, details),
        .smooth_motion = &smooth_motion,
        .mod_effects = &gpu.mod_effects,
        .field_of_view = &field_of_view,
        .update_check = options.update_check,
    };
    // The screenshots the 0 key saves in flight and O in the briefing, in the game's folder.
    var screenshots: game.xtrabits.screenshot.Screenshots = .{ .io = io, .directory = directory };
    defer screenshots.finish();
    // The discs' archives, which a full install keeps in the game's folder (`cd_hog_open`), and
    // the hangar's movie played last (`hangar_movie_last`, `0x005D6C8C`).
    var disc: game.interface.disc.Disc = .{ .gpa = gpa, .io = io, .directory = directory, .mods = &mods };
    defer disc.close();
    var hangar: game.xtrabits.movie.Hangar = .{};
    var coop_hangar: game.xtrabits.movie.Hangar = .{};
    // The movies play in a loop of their own, decoded by FFmpeg behind the stand-in for Bink. When
    // the renderer first starts, before its loading screens, `renderer_load` plays the intro; a
    // mission named with `--mission`, or a screenshot run, starts without it.
    var movies: Movies = .{
        .gpa = gpa,
        .codec = decoders.codec(),
        .sound = if (output) |open| open.driver() else null,
        .presenter = &presenter,
        .devices = &devices,
        .pacer = &pacer,
        .pacing = &pacing,
        .size = options.movie_size,
        .look = options.movie_look,
        .transitions = device_settings.transitions,
        .disc = &disc,
        .typed = &typed,
    };
    if (options.intro and options.mission == null and options.screenshot == null) {
        for (game.xtrabits.movie.intro) |name| _ = try movies.play(name, .cleared) orelse return;
    }
    // The outline fonts that draw the interface text at the window's resolution, through FreeType:
    // the built-in Newtown, and fonts from mods that replace the bitmap fonts. Only the bitmap
    // fonts are used with `--bitmap-fonts`, or if FreeType doesn't start.
    var free_type: ?platform.fonts.FreeType = if (options.outline_fonts) platform.fonts.FreeType.init() catch null else null;
    defer if (free_type) |*library| library.deinit();
    var outlines: game.hud.outline.Outlines = .init(gpa, if (free_type) |*library| library.rasterizer() else null, &mods);
    // Newtown has the Western page's letters alone, so a game in another page, such as the Russian
    // release, draws with the font OpenReliant carries for that page.
    outlines.carried = .of(game.language.page);
    defer outlines.deinit();
    // Script font faces must close before the rasterizer, and images before the device.
    defer if (presentation) |shown| shown.assets.deinit(gpa);
    // The loading screen the renderer's start shows as the game loads, and each mission's start
    // after it: the picture alone, then with LOADING before each part of the game it loads.
    var loading: Loading = .{
        .resources = try .open(gpa, resources, &outlines),
        .archive = &resources,
        .presenter = &presenter,
        .strings = &strings,
        .splash = options.loading_splash,
    };
    defer loading.close();
    try loading.show(game.xtrabits.loading.startup_first);
    try loading.show(game.xtrabits.loading.startup_step);
    var rand: engine.random.Random = .{};
    // The random numbers of what is only drawn: the camera's shake, the display's flicker, the
    // lights and the missiles' trails. Apart from the game's, so that how often the screen is drawn,
    // and whether it is, leaves the game's numbers as they are.
    var drawn_random: engine.random.Random = .{};
    // The random numbers of the effects the game frames set off (`gameobj.World.effects_random`),
    // apart from the game's for the same reason, and apart from drawing's, so that drawing can run
    // beside the game frames.
    var effects_random: engine.random.Random = .{};
    const space = try game.backdrop.Backdrop.create(arena, &textures, try game.matmanager.readPixels(arena, resources, game.backdrop.star_map_name, .original), &rand, context.projection.near, options.sun);
    // The sun's textures that the backdrop drew again go up to the GPU with the next loading frame,
    // not in the frame that first shows the sun: the texture table doesn't hold them, so a
    // mission's loading doesn't send them up (`Play.start`).
    for (space.redrawnTextures()) |*made| gpu.sendAhead(&made.image);
    const sky = try game.nebula.Sky.create(arena, &textures, try game.matmanager.readPixels(arena, resources, game.nebula.dome_image_name, .original));
    try sky.select(&textures, game.nebula.default_nebula, &space.lights);
    // What the mission's script asks of its space: the nebula it shows, and the effects it turns
    // on.
    var environment: game.environfx.Environment = .{};

    try loading.show(game.xtrabits.loading.startup_step);
    // The engine glows every ship's thrusters burn, built once and shared by them all.
    const glows: game.environfx.Glows = try .create(arena, &textures);
    // The muzzle flashes' flares, built with the shots' looks (`guns_init`).
    const flashes: game.guns.flash.Looks = try .create(arena, &textures, options.flashes);
    // The radar's backing, which the cockpit's view draws under the radar.
    const backing = try game.main.RadarBacking.create(arena, &textures);
    // The display's shapes, whose global palette the ships' schematics are drawn with too.
    const shapes = try spr.Sprite.parse(try resources.readFile(arena, game.hud.hardware_shapes));
    const global_palette = game.hud.globalPalette(shapes);
    // The ship types' stats, loaded from the records with the objects' below, their models, loaded
    // as the objects need them, and the cockpit a mission's start loads for the player's ship.
    const tables = try arena.create(game.create.Stats);
    tables.* = .initial;
    tables.addTypes();
    var cockpit: game.main.cockpit.Cockpit = .init(gpa);
    defer cockpit.deinit();
    var types: game.create.library.TypeCache = .{
        .gpa = gpa,
        .resources = &resources,
        .textures = &textures,
        .models = models,
        .looks = .{ .light_sprites = try .load(&textures), .glows = &glows, .flashes = &flashes },
        .global_palette = global_palette,
        .display_shapes = shapes,
    };
    defer types.deinit();
    // The ship types a network game draws, whose models carry the cloak's meshes, as a multiplayer
    // mission's do (`TypeCache.multiplayer`).
    var network_types = types;
    network_types.multiplayer = true;
    defer network_types.deinit();
    // What the game lets go of while a drawn frame may still read it, kept until the next drawn
    // frame begins: the objects' extras, the radio film, the break-up pieces, the ion cannons'
    // and the gates' records, the worm and the warp projection. It goes last, after them all.
    var retired: game.main.retired.Retired = .{ .gpa = gpa };
    defer retired.deinit();
    // The objects, every slot standing in until a mission's start makes them, with every gun's,
    // missile's and pilot's figures, loaded from the records with the ship types'; the loadout's
    // ship, where one is chosen.
    const objects = try game.create.Objects.create(gpa, &rand);
    defer objects.destroy();
    objects.retired = &retired;
    objects.gun_stats.addTypes();
    objects.missile_stats.addTypes();
    mode_records.loadTables(tables, objects, &records);
    if (asked_ship) |chosen| objects.loadout_ships[objects.player] = @fromBackingInt(chosen);
    // What the shots are drawn with, built once (`guns_init`); the Turret Flak's shell is loaded as
    // each mission starts.
    objects.bullets.looks = try game.guns.Looks.create(arena, &textures);
    objects.bullets.shot_lights = options.shot_lights;
    own.shot_lights = &objects.bullets.shot_lights;
    var player: engine.input.Player = .{};
    // The camera's shake from hits, which the game keeps (`gameobj.World.shake`).
    var hit_shake: f32 = 0;
    // The joystick or gamepad the game uses, opened as `input_init` opens a joystick, and again
    // whenever a controller is connected or disconnected.
    try platform.joystick.init(.game);
    defer platform.joystick.deinit();
    _ = platform.joystick.addMappings(try std.Io.Dir.path.joinZ(arena, &.{ game_path, platform.joystick.mappings_name }));
    var controller: ?platform.joystick.Controller = null;
    defer if (controller) |*open| open.close();
    // A screenshot reads no controls, so that it comes out the same whatever is plugged in.
    if (options.screenshot == null) connectController(arena, &devices, &controller, settings_file.profile);

    try loading.show(game.xtrabits.loading.startup_step);
    // The radio's lines, from the game's speech archive, said through the sound's speech sample,
    // and the films of the speakers' faces.
    var radio: game.radio.Radio = .open(gpa, io, directory, &mods);
    defer radio.deinit();
    radio.movie.retired = &retired;
    radio.style = options.speech;
    radio.recordings.codec = decoders.codec();
    sound.missile_sound = options.missile_sound;
    // `bank_stdsmp`, which the positional sounds of a frame play from, Betty's warnings, and
    // `smp3d.fat`, which the 3D sounds play from, each with the sounds mods give in place of its
    // own.
    const stdsmp = game.hog_snd.BankFile.read(arena, &resources, "stdsmp.fat", decoders.codec()) orelse return error.NoSoundBank;
    const betty = game.hog_snd.BankFile.read(arena, &resources, "betty.fat", decoders.codec()) orelse return error.NoSoundBank;
    const smp3d = game.hog_snd.BankFile.read(arena, &resources, game.sound3d.bank_name, decoders.codec()) orelse return error.NoSoundBank;
    sound.stdsmp = stdsmp.bank;
    sound.betty = betty.bank;
    sound.open3D(smp3d.bank, smp3d.modded);

    // The camera. The game keeps the options' cockpit setting with the view, which starts in the
    // cockpit mode the setting picks, as a mission's start does. Until a frame is drawn, the game
    // sees from where the camera starts.
    var view: camera.Camera = .{};
    player.viewing.cockpit_setting = options.cockpit orelse device_settings.view;
    player.viewing.cockpit_mode = player.viewing.cockpit_setting.mode();
    player.viewing.seen_from = view.place;
    // The game's video settings, which the settings screen's video changes.
    const video_settings: game.interface.settings.Video = .{ .viewing = &player.viewing, .surrender = &context, .gamma = gpu.interface().setsGamma(), .transitions = &movies.transitions };
    // The mission's clocks, which `mission_run` zeroes before it loops.
    var clock: game.main.Clock = .{};
    // Lines of speech that nobody hears, as with `--no-sound`, are timed by the game's clock.
    sound.clock = &clock;
    clock.start(platform.window.ticks());
    movies.timer = .{ .clock = &clock, .sound = sound };
    const hearing: game.hog_snd.Hearing = .{ .sound = sound, .camera = &view.place, .clock = &clock };
    // What the game frames ask of the sound, which plays it after them, heard from where the
    // camera stands.
    var sound_commands: game.hog_snd.commands.Commands = .{ .gpa = gpa };
    defer sound_commands.deinit(sound);
    var online_sounds: game.hog_snd.commands.Commands = .{ .gpa = gpa };
    defer online_sounds.deinit(sound);
    var network_voices_paused = false;
    try loading.show(game.xtrabits.loading.startup_step);
    // What the explosions leave for the frames after them, and the particles they send out.
    var explosions: game.explode.Explosions = try .init(gpa, try .load(&textures));
    defer explosions.deinit();
    explosions.pieces.retired = &retired;
    explosions.settings.detail = details.graphic;
    explosions.settings.debris_lights = options.debris_lights;
    explosions.settings.bit_pool = options.bit_pool;
    explosions.settings.fireballs = options.fireballs;
    explosions.settings.uber = options.uber;
    var particles: game.particles.Pool = try .load(gpa, &textures, .standard, .{ .distant = options.distant });
    defer particles.deinit();
    // The damaged ships' smoke, from pools of its own.
    var smoke: game.main.smoke.Pools = try .load(gpa, &textures, .{ .distant = options.distant, .variety = options.smoke });
    defer smoke.deinit();
    var gun_particles: game.guns.effects.Pools = try .load(gpa, &textures, .{ .distant = options.distant });
    defer gun_particles.deinit();
    var shockwaves: game.shockwave.Shockwaves = try .create(gpa, &textures, options.rings);
    defer shockwaves.deinit(gpa);
    var pickup_rings: game.deathmatch.pickup_rings.Rings = .{ .textures = &textures };
    defer pickup_rings.deinit();
    var trails: game.missiles.trail.Trails = .init(gpa, try .load(&textures));
    defer trails.deinit();
    // The rays, the tractors and the Rippers' beams, and what drawing keeps of each.
    var rays: game.erayfx.Rays = try .init(gpa, &textures);
    defer rays.deinit();
    var rays_drawing: game.erayfx.Drawing = .{ .gpa = gpa };
    defer rays_drawing.deinit();
    var tractors: game.tractor.Tractors = try .init(gpa, &textures);
    defer tractors.deinit();
    tractors.look.glow = options.beam_glow;
    var tractors_drawing: game.tractor.Drawing = .{ .gpa = gpa };
    defer tractors_drawing.deinit();
    var rippers: game.airipper.Rippers = try .init(gpa, &textures);
    defer rippers.deinit();
    var rippers_drawing: game.airipper.Drawing = .{ .gpa = gpa };
    defer rippers_drawing.deinit();
    var jump_effects: game.jump.effect.Effects = undefined;
    try jump_effects.init(gpa, &textures);
    defer jump_effects.deinit();
    jump_effects.lighting = options.jump_light;
    if (rippers.look) |*look| look.glow = options.beam_glow;
    var atmospheres: game.create.atmosphere.Atmospheres = try .init(gpa, &textures);
    defer atmospheres.deinit();
    atmospheres.style = options.atmospheres;
    if (presentation) |shown| atmospheres.surfaces = shown.surfaceNames();
    const extra_images: game.create.extra.Images = try .load(&textures);
    var flash: game.main.flash.Flash = .{};
    // The countermeasures' model, read once for the whole run, as `decoys_init` reads it.
    var effects_models: game.create.library.MountCache = .{ .gpa = arena, .resources = &resources, .textures = &textures, .models = models };
    var countermeasures: game.cloak.Countermeasures = .init(gpa, effects_models.mounts());
    defer countermeasures.reset();
    const lock_rings: *game.main.lock.Rings = try .create(gpa, &textures);
    defer lock_rings.destroy(gpa);
    const escort_marker: *game.create.escort.Marker = try .create(gpa);
    defer escort_marker.destroy(gpa);
    const chase_objects: *game.hud.chase.Chase = try .create(gpa, &textures);
    defer chase_objects.destroy(gpa);
    var sparks: game.sparks.Sparks = try .create(gpa, &textures);
    defer sparks.deinit();
    // The bubbles' meshes, which drawing keeps, and the capital ships' shields, which the game keeps.
    var shields: game.shield.Shields = try .create(gpa, &textures, explosions.settings.detail, options.shields);
    defer shields.deinit(gpa);
    var capital_shields: game.shield.Capital = .{};
    environment.ice_field = try .create(arena, &textures, explosions.settings.detail, options.ice_field, &rand);
    environment.flashes = try .create(arena, &textures, options.bombard, &rand, 0);
    var gates: game.wgate.Gates = try .init(gpa, &textures, explosions.settings.detail, options.gates);
    defer gates.deinit();
    gates.retired = &retired;
    var ion_cannons: game.aiioncan.Cannons = try .init(gpa, &textures);
    defer ion_cannons.deinit();
    ion_cannons.retired = &retired;
    // The force feedback's effects, and what plays them on the player's controller.
    const forces_library = engine.input.force.load(io, arena, directory, &mods);
    var force_feedback: engine.input.force.Forces = .{ .library = &forces_library, .settings = options.forces };
    // The copy of the game each drawn frame draws: the objects, placed for smooth motion, and the
    // game's records drawing reads.
    var drawn: game.main.Drawn = try .init(gpa);
    defer drawn.deinit();
    // What drawing hands the game, which the game takes up before it next runs.
    var handed: game.main.Handed = .{ .camera = &view };
    // The display's state that the game keeps (`hud.cpp`'s globals), which drawing reads a copy of.
    var game_display: game.hud.State = .{};
    // What the game frames ask of drawing, which each drawn frame takes up.
    var cues: game.main.cues.Cues = .{ .gpa = gpa };
    defer cues.deinit();
    // What the objects run in.
    var world: game.gameobj.World = .from(.{ .forces = &force_feedback, .objects = objects, .player = &player, .clock = &clock, .shake = &hit_shake, .random = &rand, .effects_random = &effects_random, .difficulty = options.difficulty orelse .medium, .hangar_beacons = options.hangar_beacons, .touchdown = options.touchdown, .arrival_sound = options.arrival_sound, .light_maps = details.light_maps, .sounds = &sound_commands, .explosions = &explosions, .particles = &particles, .smoke = &smoke, .gun_particles = &gun_particles, .shockwaves = &shockwaves, .cues = &cues, .countermeasures = &countermeasures, .sparks = &sparks, .capital_shields = &capital_shields, .rays = &rays, .tractors = &tractors, .rippers = &rippers, .jump_effects = &jump_effects, .extras = &extra_images, .flash = &flash, .spawn = game.gameobj.World.Spawn{ .tables = tables, .types = types.types() }, .environment = &environment, .radio = &radio, .gates = &gates, .ion_cannons = &ion_cannons }, &.{
        // A single-player game keeps the campaign's rules and simulates everything itself.
        .damage_rules,     .presentation_only, .arena_options,    .spin_outs,
        // What a host sends its pilots, which nobody listens for here.
        .music_output,     .hit_feedback,      .gun_effects,      .arena_wrecks,
        .tag_bomb_notices, .shadow_notices,    .vampires_notices, .beacon_notices,
        .uber_kills,
        // Set below, once they exist.
              .launch_steam,      .display,          .mission,
        .events,           .variables,
    });

    world.launch_steam = options.launch_steam;

    // The pause menu, which stands in the display's place while the game is paused.
    var pause_menu: game.hudoptions.PauseMenu = .{};
    defer pause_menu.close();
    // The head-up display: what it draws with, and what draws it over the finished scene.
    var display: Display = .{
        .resources = try .load(gpa, resources, shapes, &outlines),
        .edge_line = options.edge_line,
        .gpa = gpa,
        .device = undefined,
        .screen = .{ 0, 0 },
        .ui_scale = options.ui_scale,
        .drawn = &drawn,
        .handed = &handed,
        .view = &view,
        .film = .init(gpa),
        .random = &drawn_random,
        .strings = &strings,
        .pause_menu = &pause_menu,
        .devices = &devices,
        .settings = .{
            .file = settings_file,
            .sound = sound,
            .video = video_settings,
            .own = own.interface(),
        },
    };
    defer display.resources.deinit(gpa);
    defer display.film.deinit();
    own.ui_scale = &display.ui_scale;
    world.display = &game_display;
    // A switch of view picks the subtarget's parts out in red or puts them back, and is refused
    // while the player's ship rides the worm between gates (`camera_set_view`).
    view.subtarget = .{ .shown = &game_display.subtarget, .all = objects };
    // The parts picked out go back before the objects go, which lets their copies go: the next
    // mission's start puts them back, and quitting in a mission or after one leaves none.
    defer {
        game_display.subtarget.clear(objects);
        game_display.subtarget.letGo(objects.gpa);
    }

    // The mods' global scripts, which run while a game runs: from the front end's start of a game,
    // or `--mission`'s, to the main menu or the end. They stop after the mission's end below.
    var game_scripts: GameScripts = .{ .gpa = gpa, .io = io, .mods = mods.list, .records = &records, .objects = objects, .presentation = presentation, .shared = shared };
    display.presentation = presentation;
    // The display's font as the player and menu scripts write in it over the display and the pause
    // menu: in one colour, as the menus' fonts are, so that its text takes the colour a script
    // gives.
    var script_font: ?game.hud.FontFile = if (presentation != null) game.hud.FontFile.read(gpa, resources, game.hud.Resources.font_name, &outlines) else null;
    defer if (script_font) |*font| font.deinit(gpa);
    var script_small: ?game.hud.FontFile = if (presentation != null) game.hud.FontFile.read(gpa, resources, game.hud.small_menu_font, &outlines) else null;
    defer if (script_small) |*font| font.deinit(gpa);
    var script_large: ?game.hud.FontFile = if (presentation != null) game.hud.FontFile.read(gpa, resources, game.hud.large_menu_font, &outlines) else null;
    defer if (script_large) |*font| font.deinit(gpa);
    // The player and menu scripts' frames, in the main loop, the rooms and the movies.
    var script_frames: ?ScriptFrames = if (presentation) |shown| .{ .gpa = gpa, .presentation = shown, .devices = &devices, .sound = sound, .rasterizer = outlines.rasterizer } else null;
    if (script_frames) |*frames| {
        frames.fonts.set(.hud, if (script_font) |*font| &font.font else null);
        frames.fonts.set(.menu_small, if (script_small) |*font| &font.font else null);
        frames.fonts.set(.menu_large, if (script_large) |*font| &font.font else null);
        frames.presented_at = platform.window.nanoseconds();
        movies.scripts = frames;
        loading.scripts = frames;
    }
    defer game_scripts.deinit();
    // The scripting console, in the developer mode where a mod has scripts, which F11 brings up
    // over the front end or the mission.
    var console = if (options.developer_mode) ScriptConsole.init(gpa, mods.list) else null;
    defer if (console) |*shown| shown.deinit();
    display.console = if (console) |*shown| shown else null;
    if (script_frames) |*frames| frames.console = display.console;
    // The front end, where the game opens unless `--mission` names a mission, with the pilot it
    // sets, who flies every mission; and the pilot's profile, whose call sign the pilot takes as
    // the game starts (`campaign_new`).
    var network_pilot: NetworkPilot = .{};
    defer if (network_enabled) network_pilot.stop(presentation);
    var directory_browser: Directory = .{};
    defer directory_browser.close();
    var lan_browser: LanBrowser = .{};
    defer lan_browser.close();
    const directory_servers = settings_file.profile.value("OpenReliant", "DirectoryServers") orelse Directory.default_origin;
    var was_connection = false;
    var next_directory_refresh: u64 = 0;
    var front: engine.genilib.interf.Interface = .{
        .pilot = .{ .difficulty = options.difficulty orelse .easy },
        .connection = .{ .host_available = network_enabled, .discovery_available = network_enabled and directory_servers.len != 0, .protocol = @import("network/wire.zig").revision },
    };
    defer front.deinit();
    var pilot_profile: game.gameflow.ProfileFile = .{
        .io = io,
        .dir = directory,
        .default_name = strings.string(@backingInt(game.interface.pilot_roster.String.player)) orelse "",
    };
    pilot_profile.open(&front.pilot.call_sign);
    var coop_saving: CoopSave = .init(front.pilot);
    // The mission `--mission` names, read once from the game's files, or for mission 0, where the
    // game has none, from the copy `openreliant` carries, and started; it starts again as each
    // attempt ends. Without it, the front end picks the mission.
    var play: Play = .{
        .gpa = gpa,
        .number = options.mission orelse mission0.number,
        .file_number = options.mission orelse mission0.number,
        .file = if (options.mission) |number| try missionFile(io, arena, directory, &resources, number, false) else "",
        .clock = &clock,
        .tables = tables,
        .types = &types,
        .cockpit = &cockpit,
        .display = &game_display,
        .loading = &loading,
        .objects = objects,
        .player = &player,
        .pilot = &front.pilot,
        .pilot_profile = &pilot_profile,
        .presentation = presentation,
        .handed = &handed,
        .radio = &radio,
        .hearing = hearing,
        .sounds = &sound_commands,
        .seed = options.fixedSeed(),
        .editor = editor,
        .io = io,
    };
    defer play.end();
    const asked_parts = try partsNamed(arena, play.number, play.file, if (options.mission != null) options.parts() else &.{});
    const watched = if (options.mission == null) null else options.watch;
    var watch: Watch = .{
        .slot = if (watched) |name| try shipToWatch(play.number, play.file, name) else null,
        .from = options.watch_from,
    };
    if (options.mission != null) {
        try game_scripts.start();
        try play.start(.{ .world = world, .devices = &game_devices });
    }
    // What the front end draws with, and where the game is between it and the missions.
    var front_resources: ?engine.genilib.interf.Resources = null;
    defer if (front_resources) |*open| open.close();
    var flow: Flow = .{
        .in_front_end = options.mission == null,
        .scripts = &game_scripts,
        .modes = &game_modes,
        .mode_state = .{ .own = &own_records, .tables = tables, .objects = objects },
    };
    // The campaign's saved loadout, which `campaign_new` starts in the Predator, and which the
    // saved games keep.
    var saved_loadout: engine.interface.loadout.Saved = .{};
    const saving: Saving = .{
        .gpa = gpa,
        .folder = .{ .io = io, .dir = directory, .extra = game_scripts.extra() },
        .scripts = &game_scripts,
        .player = &player,
        .tier = &objects.campaign_tier,
        .pilot = &front.pilot,
        .saved = &saved_loadout,
        .wingmen = &objects.wingmen,
        .pilot_profile = &pilot_profile,
        .strings = &strings,
    };
    // The list of call signs, which `WinMain` reads and writes straight back (`0x004A919B`).
    if (flow.in_front_end) {
        front.pilot_roster.list = game.winmain.loadCallSigns(settings_file.profile, pilot_profile.default_name);
        try game.winmain.saveCallSigns(&front.pilot_roster.list, settings_file);
    }
    var front_ticks = platform.window.ticks();
    // When the mods' storage was last written (`storage_interval`).
    var storage_written_at = platform.window.nanoseconds();
    // The file's name of the mission the scripts reload in.
    var reload_file: [game.winmain.mission_path_size]u8 = undefined;
    // What the front end's screens run and are entered with, its window and the time since its
    // last pass given each pass.
    var front_context: engine.genilib.interf.Context = .{
        .devices = &devices,
        .strings = strings,
        .typed = &typed,
        .window = .{ 0, 0 },
        .elapsed = 0,
        .sound = sound,
        .bank = stdsmp.bank,
        .settings = settings_file,
        .pilot_profile = &pilot_profile,
        .own = own.interface(),
        .video = video_settings,
        .saves = .{ .gpa = gpa, .folder = saving.folder, .game = saving.gameOf(&flow.loading), .strings = &strings, .local_time = localDate },
        .coop_saves = if (network_enabled) .{ .gpa = gpa, .folder = .{ .io = io, .dir = directory }, .game = coop_saving.saveGame(), .strings = &strings, .local_time = localDate } else null,
        // The mods screen, which stays shut with `--no-mods`, and with `--mods`, so that it can't
        // save the chosen mods as the list in the settings file.
        .mods = if (options.mods and chosen_mods.len == 0) .{ .loaded = &mods, .gpa = gpa, .io = io, .game = directory, .version = version.semantic, .pages = option_pages.pages() } else null,
        .modes = game_modes.shown.items,
        // The menu scripts' screens that stand in for the front end's own.
        .scripted = if (presentation) |shown| shown.scripted() else null,
        .release = update_check.release(),
    };
    // The Reliant's rooms and the briefing, which run in loops of their own, with what they read,
    // play and draw with: made as the front end's resources open.
    var rooms: ?Rooms = null;
    // A piece of music asked for, played as a mission's script plays one (`cmd_PlayMusic`).
    if (options.music) |name| game.executor.playPiece(sound, name, game.executor.music_forever, .now);
    // A screenshot waits for the chase view to settle, then runs its ticks, one a frame, at least
    // until the second frame, which draws the sun by how much of it the first found showing.
    var frames_left: ?usize = null;
    if (options.screenshot != null) {
        const subject = camera.Subject.of(&objects.slots[objects.player]);
        for (0..settling_frames) |_| view.frame(.{ .object = subject, .player = subject, .ticks = 1, .viewing = &player.viewing, .shake = hit_shake });
        frames_left = options.screenshot_ticks;
    }

    var scene: srcore.Scene = .{};
    defer scene.deinit(arena);
    // What a frame needs until it is drawn, kept from frame to frame.
    var frame_arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer frame_arena.deinit();

    // The window's activation, which a screenshot doesn't wait on.
    var app: game.winmain.App = .{};
    // What `game_pause` pauses the game with, and resumes it.
    const pausing: game.main.Pausing = .{
        .gpa = gpa,
        .clock = &clock,
        .sound = sound,
        .menu = &pause_menu,
        .archive = resources,
        .outlines = &outlines,
        .world = &world,
    };
    // Whether the system's pointer shows over the window, and whether the window holds the mouse.
    var mouse_held = false;
    // As `WinMain` opens the front end, the splash leads into the main menu (`0x004AB6A0`).
    if (flow.in_front_end and options.screenshot == null) {
        _ = try movies.play(game.xtrabits.movie.splash_to_menu, .over_screen) orelse return;
    }
    var player_launch: PlayerLaunch = .{ .under_way = options.mission != null };
    // The game frames on a thread of their own, at the game's own pace beside drawing
    // (`GameThread`), but for a screenshot, which takes one tick a frame so that every run settles
    // alike. Each pass of the main thread holds the game's records until it draws.
    var game_thread: game.main.game_thread.GameThread = .{
        .io = io,
        .now = platform.window.nanoseconds,
        .tick = platform.window.tick_nanoseconds,
        .clock = &clock,
        .devices = &game_devices,
        .reading = &reading,
        .world = &world,
        .riders = options.riders,
        .loaded = &play.loaded,
    };
    var game_running: ?Io.Future(void) = if (options.screenshot == null) io.concurrent(game.main.game_thread.GameThread.run, .{&game_thread}) catch null else null;
    defer if (game_running) |*running| game_thread.stop(running);
    while (true) {
        // From here until drawing begins, the main thread holds the game's records and the game
        // frames wait. They run on afterwards only if this pass lets them (`GameThread.free`). What
        // the game let go of while the last drawn frame could still read it goes now, and so do the
        // pixels of the textures that frame sent up to the GPU. The game frames add textures as they
        // load models.
        game_thread.hold();
        var holding = true;
        defer if (holding) game_thread.unlock();
        retired.release();
        textures.releaseHeld();
        // The atlases the outline fonts outgrew last frame, which that frame may have drawn, go now,
        // before this frame lays out any text, and each font keeps the sizes this frame draws.
        outlines.startFrame();
        if (platform.window.nanoseconds() -| storage_written_at >= storage_interval) {
            storage.flush();
            storage_written_at = platform.window.nanoseconds();
        }
        if (movies.controllers_changed) {
            movies.controllers_changed = false;
            if (options.screenshot == null) connectController(arena, &devices, &controller, settings_file.profile);
        }
        // The wheel's notches no screen took last pass are let go.
        _ = devices.mouse.notches();
        while (window.poll()) |event| switch (event) {
            .quit => return,
            .key => |key| if (options.screenshot == null) {
                if (key.paste and flow.in_front_end and front.screen == .connection and front.connection.host_choice == null and front.connection.ship_picker == null and !front.connection.busy and !(if (console) |*shown| shown.isUp() else false)) {
                    var buffer: [engine.game.interface.Connection.max_target]u8 = undefined;
                    if (platform.window.clipboard(&buffer)) |text| {
                        front.connection.address.set(text);
                        front.connection.editing = true;
                    }
                }
                devices.keyboard.down[@backingInt(key.scan)] = key.down;
                if (script_frames) |*frames| frames.key(key.scan, key.down);
            },
            .typed => |character| if (options.screenshot == null) typed.push(game.language.fromUnicode(character)),
            .controllers => if (options.screenshot == null) connectController(arena, &devices, &controller, settings_file.profile),
            // **Improvement:** the keys named again as the layout changes, where the game names
            // them once, as it starts.
            .keymap => platform.keyboard.nameKeys(&devices.key_names),
            .active => |active| app.active = active or frames_left != null,
            .pointer => |pointer| if (options.screenshot == null) {
                devices.mouse.at = pointer.at;
                // The movement counts only while the window holds the mouse, as DirectInput's
                // exclusive mouse moves only for the game.
                if (mouse_held) devices.mouse.motion = @as(@Vector(2, f32), devices.mouse.motion) + @as(@Vector(2, f32), pointer.moved);
            },
            .button => |button| if (options.screenshot == null) switch (button.which) {
                .left => devices.mouse.buttons.left = button.down,
                .right => devices.mouse.buttons.right = button.down,
            },
            .wheel => |turned| if (options.screenshot == null) {
                devices.mouse.wheel += turned;
            },
        };
        // What drawing handed the game since the game last ran becomes the game's before anything
        // else reads or changes it: the switches of view, from the mods' scripts and `--watch`,
        // where the camera stood and what the player aimed at as the last frame was drawn
        // (`Handed`), and the events the player and menu scripts sent to the global scripts.
        // Drawing is done with the copies of the subtarget's parts that the frame showed.
        handed.takeUp(world);
        if (presentation) |shown| shown.sendEvents();
        game_display.subtarget.letGo(objects.gpa);
        // The editor link: an editor connecting or going, and its messages.
        if (editor) |session| {
            session.poll();
            app.editor_linked = session.link.present();
        }
        update_check.poll();
        // While the window is inactive, the sound is paused, as the message pump pauses it, and a
        // mission loaded too; but not behind an editor.
        try game.winmain.followActivation(&app, pausing, play.loaded != null);
        if (output) |open| open.update();
        const size = presenter.size();
        // The scripting console, which takes the keys while it's up, and runs the lines an editor
        // sends. The scripts reload when it asks, and when a folder mod's script or shader is
        // saved.
        if (console) |*shown| {
            devices.keyboard.read();
            const mission = !flow.in_front_end and play.loaded != null;
            var reloading = shown.watch.changed(io, mods.list, platform.window.nanoseconds());
            if (shown.isUp()) {
                if (try shown.frame(&devices, &typed, size, game_scripts.reachable())) |asked| switch (asked) {
                    .close => try shown.takeAway(pausing),
                    .reload => reloading = true,
                };
            } else if (ScriptConsole.asked(&devices.keyboard)) try shown.bringUp(pausing, mission, &typed);
            if (editor) |session| {
                if (try shown.runLines(session.console_lines.items, game_scripts.reachable())) reloading = true;
                session.clearConsoleLines();
            }
            if (reloading) try game_scripts.reload(if (mission) .{
                .orders = .{ .world = world, .devices = &game_devices },
                .mission = game.main.scriptMission(&reload_file, objects, play.number, play.file_number),
                .seed = game.main.scriptSeed(world.random, play.number),
            } else null);
        } else if (editor) |session| if (session.console_lines.items.len > 0) {
            std.log.warn("ignoring the editor's console line: the console needs --developer-mode and a mod with scripts", .{});
            session.clearConsoleLines();
        };
        const console_up = if (console) |*shown| shown.isUp() else false;

        world.mission = if (play.loaded) |loaded| &loaded.bound else null;
        world.events = if (play.loaded) |loaded| &loaded.events else null;
        world.variables = if (play.loaded) |loaded| &loaded.script.variables else null;
        // The front end's frame while it is shown, as `interface_run` runs its screens, which the
        // keyboard is read for each pass; the mission it picks starts at once, with its clocks
        // zeroed as `mission_run` zeroes them.
        if (flow.in_front_end) {
            if (front_resources == null) {
                front_resources = try .open(gpa, resources, &outlines);
                front_resources.?.itac_strings = itac_strings;
                front_resources.?.original_look = options.original;
                rooms = .{
                    .movies = &movies,
                    .sound = sound,
                    .clock = &clock,
                    .resources = &resources,
                    .front = &front_resources.?,
                    .outlines = &outlines,
                    .strings = &strings,
                    .speech = options.speech,
                    .lines = if (radio.archive) |*archive| archive else null,
                    .screenshots = &screenshots,
                    .cache = cache,
                    .details = details,
                    .models = models,
                    .loadout_look = options.loadout_look,
                    .texture_compressor = textures.compressor,
                    .release_textures = textures.release_held,
                    .texture_memory = textures.memory,
                    .saved = &saved_loadout,
                    .stats = tables,
                    .missile_stats = &objects.missile_stats,
                    .tier = &objects.campaign_tier,
                    .pilot = &front.pilot,
                    .pilot_profile = &pilot_profile,
                    .player = &player,
                    .campaign_flown = &flow.campaign,
                    .wingmen = &objects.wingmen,
                    .itac_strings = &itac_strings,
                    .saves = saving.folder,
                    .local_time = localDate,
                    .settings_file = settings_file,
                    .own = own.interface(),
                    .video = video_settings,
                    .console = if (console) |*shown| .{ .shown = shown, .scripts = &game_scripts } else null,
                };
            }
            front_context.resources = &front_resources.?;
            const ticks = platform.window.ticks();
            const elapsed = std.math.cast(i32, ticks -| front_ticks) orelse std.math.maxInt(i32);
            front_ticks = ticks;
            if (network_enabled and network_pilot.flying()) devices.read() else devices.keyboard.read();
            if (!network_pilot.flying()) sound.updateMusic();
            front_context.window = size;
            front_context.elapsed = elapsed;
            if (network_enabled) {
                const browsing = front.screen == .connection and front.connection.lobby == null and front.connection.debrief == null;
                // The LAN list needs only the network; the Internet list needs a directory.
                const searchable = front.connection.source == .lan or directory_servers.len != 0;
                if (browsing and !was_connection and searchable) {
                    front.connection.refresh_requested = true;
                    // A departing pilot may reach the menu before the host publishes the new count.
                    next_directory_refresh = ticks + 200;
                } else if (browsing and ticks >= next_directory_refresh and searchable) {
                    front.connection.refresh_requested = true;
                    next_directory_refresh = ticks + 1500;
                }
                was_connection = browsing;
                if (front.connection.refresh_requested) {
                    front.connection.refresh_requested = false;
                    switch (front.connection.source) {
                        .internet => if (directory_servers.len != 0) directory_browser.refresh(directory_servers),
                        .lan => lan_browser.refresh(),
                    }
                }
                directory_browser.poll(&front.connection);
                lan_browser.poll(&front.connection);
            }
            // While the console is up, it takes the pass.
            if (network_enabled) network_pilot.update(io, &front, .{
                .devices = &devices,
                .typed = &typed,
                .window = size,
                .scale = display.ui_scale,
                .standings_scale = display.placements.get(.standings).scale,
                .menu_art = &display.resources.art,
            }, presentation, strings, &display.resources.font, app.active and !console_up);
            if (network_enabled) if (network_pilot.client) |*client| if (client.takeMovie()) |tick| {
                const mission = client.latest.?.mission.?.number;
                var service: NetworkPilot.Briefing = .{ .pilot = &network_pilot, .io = io };
                movies.service = .{ .context = &service, .tick = NetworkPilot.Briefing.service };
                defer movies.service = null;
                if (try movies.fostersLastStand(mission, &clock, sound, &online_sounds.line)) {
                    client.finishMovie(tick) catch {
                        service.failed = true;
                    };
                } else if (!service.failed) return;
                if (service.failed) network_pilot.returnToBrowser(&front.connection, presentation, .{ .english = "Connection lost during movie" });
                continue;
            };
            if (network_enabled) if (network_pilot.takeCampaignResult()) |result| {
                if (network_pilot.client) |*client| if (client.latest) |*finished_view| if (finished_view.campaign_checkpoint) |checkpoint| {
                    const earned = finished_view.ships[client.joined.?.slot].?.kills;
                    if (coop_saving.record(result, earned, checkpoint)) |record| {
                        pilot_profile.profile.keep(record);
                        pilot_profile.save();
                    }
                };
                if (front.connection.debrief) |*debrief| {
                    debrief.overall_kills = coop_saving.player.kills.count;
                    debrief.rank = coop_saving.player.rank;
                    debrief.tier = coop_saving.tier;
                    debrief.can_save = true;
                    debrief.setNarrative(strings, itac_strings);
                }
                var service: NetworkPilot.Briefing = .{ .pilot = &network_pilot, .io = io };
                const shared_debrief = network_pilot.client != null;
                if (shared_debrief) movies.service = .{ .context = &service, .tick = NetworkPilot.Briefing.service };
                defer movies.service = null;
                var summary: game.gameflow.Campaign = .begin();
                if (network_pilot.client) |*client| {
                    if (client.latest) |*snapshot| if (snapshot.campaign_checkpoint) |checkpoint| {
                        game.gameflow.save.applyVariables(&summary.variables, checkpoint.vars);
                    };
                }
                summary.variables.mission_success = result.rating;
                summary.mission = game.gameflow.nextMission(result.number);
                if (summary.record(result.number)) |record| record.* = .{ .rating = result.rating, .kills = result.kills };
                // WinMain (0x004A8B10) plays the co-op return movie after a rescue too.
                if (if (shared_debrief) game.winmain.landsAfter(result.ending, result.number, result.second_part) else result.landed) {
                    if (game.xtrabits.landing.landing(result.number, result.second_part, result.ending, &summary.variables)) |landed| {
                        if (!try movies.land(landed, &resources, sound) and !service.failed) return;
                    }
                }
                if (shared_debrief and !service.failed) {
                    const ending = game.winmain.cooperativeEndingFilm(result.number, result.ending, result.rating, result.reliant_alive, result.transferred());
                    if (!try movies.playChosen(ending) and !service.failed) return;
                    if (result.finale() and !service.failed) {
                        const played = if (try rooms.?.endBriefing())
                            try movies.storyEnd(game.xtrabits.ending.movies(&summary.variables)) and try rooms.?.credits()
                        else
                            false;
                        if (!played and !service.failed) return;
                        if (!service.failed) network_pilot.finishCampaign(io, &front.connection) catch {
                            service.failed = true;
                        };
                    }
                }
                if (service.failed) {
                    network_pilot.returnToBrowser(&front.connection, presentation, .{ .english = "Connection lost during debrief" });
                } else if (!shared_debrief) {
                    _ = try rooms.?.modeItac(&summary) orelse return;
                }
                continue;
            };
            if (network_enabled) if (network_pilot.upcomingBriefing()) |number| {
                if (front.screen == .saved_games) {
                    front.saved_games.cancel(front_context.coop_saves.?);
                    front.screen = .connection;
                }
                coop_saving.begin(number, &pilot_profile.profile);
                network_pilot.coop_kept_kills = coop_saving.player.kept_kills;
                network_pilot.coop_rank = coop_saving.player.rank;
                var service: NetworkPilot.Briefing = .{ .pilot = &network_pilot, .io = io };
                const briefed = briefed: {
                    movies.service = .{ .context = &service, .tick = NetworkPilot.Briefing.service };
                    defer movies.service = null;
                    const choice = try rooms.?.cooperativeBriefing(number) orelse break :briefed null;
                    if (choice == .fly and !service.failed) {
                        // WinMain (0x004A8B10) plays the carrier's rotating hangar clip after loadout.
                        if (network_pilot.client.?.campaign_floor == 0) coop_hangar = .{};
                        waitBeforeLaunch(&clock, sound);
                        if (!try movies.launch(&coop_hangar, number)) break :briefed null;
                        sound.closeMusic();
                    }
                    break :briefed choice;
                };
                if (service.failed) {
                    network_pilot.returnToBrowser(&front.connection, presentation, .{ .english = "Connection lost during briefing" });
                    continue;
                }
                const result = briefed orelse return;
                switch (result) {
                    .fly => |flown| {
                        if (flown.result) |fit| coop_saving.keepLoadout(fit);
                        network_pilot.finishBriefing(flown.result) catch
                            network_pilot.returnToBrowser(&front.connection, presentation, .{ .english = "Could not submit the co-op loadout" });
                    },
                    .main_menu, .simulator => network_pilot.leave(&front.connection, presentation),
                }
                continue;
            };
            const in_arena = network_enabled and network_pilot.flying();
            const front_outcome = if (console_up or in_arena) null else front.frame(front_context);
            // The movie a menu script asked for (`ui.play_movie`).
            if (presentation) |shown| if (shown.takeMovie()) |name| {
                _ = try movies.play(name, .cleared) orelse return;
            };
            // What the player set on the mods screen goes to the mod's menu scripts.
            while (option_pages.takeChange()) |change| {
                if (presentation) |shown| shown.optionChanged(change.mod, change.key, change.value);
            }
            if (front_outcome) |outcome| {
                const through = &rooms.?;
                switch (outcome) {
                    .fly, .campaign, .loaded => try game_scripts.start(),
                    // The scripts start knowing the mode and its mission (`core.game_mode`).
                    .game_mode => |mode| {
                        game_modes.start(mode);
                        flow.mode_campaign = .begin();
                        flow.mode_state.begin();
                        through.mode_saved = .unchosen;
                        try game_scripts.start();
                    },
                    .quit, .briefing, .mode_mission, .mode_left, .join_server, .host_lan, .leave_session, .launch_session, .new_coop_campaign, .loaded_coop_campaign, .lobby_ready, .remove_lobby_pilot, .debrief_choice, .choose_ship, .choose_team, .team_play, .arena_option, .open_to, .copy_invite, .send_chat => {},
                }
                flow.next = switch (outcome) {
                    .host_lan => |kind| {
                        if (network_enabled) {
                            coop_saving = .init(front.pilot);
                            pilot_profile.saveWith(front.pilot.call_sign.slice());
                            network_pilot.hostLan(io, gpa, directory, &front.connection, &front.pilot.call_sign, kind, directory_servers);
                            // A co-op lobby starts on the pilot's own difficulty.
                            if (front.connection.lobby) |*lobby| lobby.difficulty = front.pilot.difficulty;
                        }
                        continue;
                    },
                    .leave_session => {
                        if (network_enabled) network_pilot.leave(&front.connection, presentation);
                        continue;
                    },
                    .launch_session => {
                        if (network_enabled) network_pilot.launch(&front.connection);
                        continue;
                    },
                    .new_coop_campaign, .loaded_coop_campaign => {
                        if (network_enabled) if (network_pilot.hosted) |hosted| {
                            const loaded = outcome == .loaded_coop_campaign;
                            if (!loaded) coop_saving = .init(front.pilot);
                            coop_saving.pilot = front.pilot;
                            if (hosted.host.selectCampaign(&coop_saving.campaign, &coop_saving.wingmen, coop_saving.rescues)) {
                                front.connection.lobby.?.mission = coop_saving.campaign.mission;
                                front.connection.lobby.?.loaded_campaign = loaded;
                            }
                        };
                        continue;
                    },
                    .debrief_choice => |choice| {
                        if (network_enabled) if (network_pilot.client) |*client| client.chooseDebrief(choice);
                        continue;
                    },
                    .lobby_ready => |ready| {
                        if (network_enabled) if (network_pilot.client) |*client| client.setLobbyReady(ready);
                        continue;
                    },
                    .remove_lobby_pilot => |pilot| {
                        if (network_enabled) if (network_pilot.hosted) |hosted| hosted.host.removeLobbyPilot(pilot);
                        continue;
                    },
                    .send_chat => |line| {
                        if (network_enabled) network_pilot.sendLobbyChat(line);
                        continue;
                    },
                    .choose_team => |team| {
                        if (network_enabled) if (network_pilot.client) |*client| client.selectTeam(team);
                        continue;
                    },
                    .arena_option => |setting| {
                        if (network_enabled) if (network_pilot.hosted) |hosted| hosted.host.toggleArenaOption(setting);
                        continue;
                    },
                    .team_play => |enabled| {
                        if (network_enabled) if (network_pilot.hosted) |hosted| hosted.host.setArenaTeams(enabled);
                        continue;
                    },
                    .open_to => |reach| {
                        if (network_enabled) network_pilot.openTo(reach);
                        continue;
                    },
                    .copy_invite => {
                        if (network_enabled) if (network_pilot.invite()) |text| {
                            platform.window.setClipboard(text) catch |err| std.log.warn("the invite could not be copied: {t}", .{err});
                            network_pilot.inviteCopied(io);
                        };
                        continue;
                    },
                    .choose_ship => |ship| {
                        if (network_enabled) network_pilot.chooseShip(ship, &front.connection);
                        continue;
                    },
                    .join_server => |target| {
                        if (network_enabled) {
                            coop_saving = .init(front.pilot);
                            pilot_profile.saveWith(front.pilot.call_sign.slice());
                            network_pilot.start(io, target, &front.connection, &front.pilot.call_sign);
                        } else front.connection.message = .{ .english = "Multiplayer is unavailable in this build" };
                        continue;
                    },
                    .quit => return,
                    .fly => |flight| fly: {
                        flow.campaign = null;
                        break :fly .{ .flight = flight };
                    },
                    // A game mode's first mission, which the main menu flies as it flies INSTANT
                    // ACTION's, after the mode's briefing where it has one, the next following as
                    // each ends (`missionEnded`).
                    .game_mode => {
                        flow.campaign = null;
                        front.brief();
                        continue;
                    },
                    // With the mode's own records, which go back as the mission ends, after its
                    // briefing in the game's briefing room where it has one.
                    .mode_mission => mode: {
                        const current = game_modes.current().?;
                        try flow.mode_state.apply(current);
                        var flight = modeFlight(&game_modes);
                        if (current.briefing_room) |carrier| {
                            const entry = game_modes.mission().?;
                            const room: game.interface.briefing.Own = .{ .carrier = carrier, .walk_in = current.walk_in, .movie = entry.hologram, .last_word = entry.last_word };
                            switch (try through.modeBriefing(flight.mission, room, current.loadout_ships) orelse return) {
                                // The loadout's ship and racks, unless the mode gives the ship.
                                .fly => |flown| if (flown.result) |result| if (flight.ship == null) {
                                    flight.ship = result.ship;
                                    flight.racks = result.racks;
                                },
                                .main_menu, .simulator => {
                                    flow.mode_state.restore();
                                    flow.toFrontEnd(&front);
                                    continue;
                                },
                            }
                        }
                        break :mode .{ .flight = flight };
                    },
                    // The player left the mode from its briefing, for the screen the front end
                    // shows.
                    .mode_left => {
                        flow.scripts.stop();
                        game_modes.running = null;
                        continue;
                    },
                    // START GAME: `WinMain` takes a new campaign into the Reliant's rooms, whose
                    // briefing room's door leads to the briefing, and the mission.
                    .campaign => |mission| fly: {
                        flow.campaign = .begin();
                        flow.campaign.?.mission = mission;
                        saving.gameOf(&flow.campaign.?).clearPilot();
                        pilot_profile.open(&front.pilot.call_sign);
                        objects.mission25_second_part = false;
                        const flight = briefedFlight(try through.campaign(mission) orelse return, objects, asked_ship) orelse {
                            flow.toFrontEnd(&front);
                            continue;
                        };
                        break :fly .{ .flight = flight };
                    },
                    // LOAD GAME: `WinMain` takes a game loaded as START GAME's, into the rooms before
                    // its mission (`0x004AA1AB` on).
                    .loaded => fly: {
                        flow.campaign = flow.loading;
                        flow.loading = .begin();
                        objects.mission25_second_part = false;
                        const flight = briefedFlight(try through.campaign(flow.campaign.?.mission) orelse return, objects, asked_ship) orelse {
                            flow.toFrontEnd(&front);
                            continue;
                        };
                        break :fly .{ .flight = flight };
                    },
                    // The developers' briefing from its loadout on, after which the front end
                    // starts again at its main menu.
                    .briefing => |mission| {
                        if (!try through.loadoutBriefing(mission)) return;
                        front.back();
                        continue;
                    },
                };
            }
        }
        // The flight the front end chose, or the campaign goes on to.
        if (flow.next) |launch| {
            flow.next = null;
            const flight = launch.flight;
            flow.flown = flight;
            play.number = flight.mission;
            play.file_number = flight.file orelse flight.mission;
            play.objectives = flight.objectives orelse game.gameflow.campaignObjectives(flight.mission);
            play.wing = flight.wing;
            play.file = missionFile(io, arena, directory, &resources, play.file_number, objects.mission25_second_part) catch |err| switch (err) {
                error.MissingMission => {
                    flow.toFrontEnd(&front);
                    continue;
                },
                else => |other| return other,
            };
            // The flight's ship, else the one `--ship` names, else the mission's ship; and the
            // simulator it runs in; and the campaign whose variables each attempt starts from.
            objects.loadout_ships[objects.player] = if (flight.ship orelse asked_ship) |ship| @fromBackingInt(ship) else null;
            objects.loadout_racks[objects.player] = flight.racks;
            objects.simulator = flight.simulator;
            // The simulator pod's missions run on the campaign's variables too, as the game's are
            // the campaign's, but `WinMain` keeps no restart point for them.
            play.campaign = if (flow.campaign) |*going| going else null;
            if (flight.byWinMain()) if (flow.campaign) |*going| {
                flow.restart_point = try saving.restartPoint(going);
            };
            // The pilot the front end has set flies it: the radio says the pilot's own lines in
            // the pilot's voice, and hits land by the game's difficulty.
            player.female = front.pilot.female;
            world.difficulty = front.pilot.difficulty;
            // `WinMain` fades the music out over a second, then plays the hangar's movie before
            // the mission's loading, and the landing after it.
            play.winmain_flight = flight.byWinMain();
            if (play.winmain_flight and launch.hangar) {
                waitBeforeLaunch(&clock, sound);
                if (!try movies.launch(&hangar, flight.mission)) return;
            }
            sound.closeMusic();
            clock.start(platform.window.ticks());
            try play.start(.{ .world = world, .devices = &game_devices });
            flow.in_front_end = false;
            flow.from_front_end = true;
        }
        // The movie a screen of the front end plays as it leads to another.
        if (front.movie) |name| {
            front.movie = null;
            _ = try movies.play(name, .over_screen) orelse return;
        }
        // Take text while a front-end field or the flight chat line is open.
        window.takeText(console_up or (flow.in_front_end and (front.takesText() or (network_enabled and network_pilot.takesText()))));
        const orders: game.aigeneric.Context = .{ .world = world, .devices = &game_devices };
        const slot = &objects.slots[objects.player];
        // Whether the drawn frame's view frame runs this pass, with the step the launch is at.
        var viewed: ?PlayerLaunch.Step = null;
        if (!flow.in_front_end) {
            // The game frames run on the game thread at their own pace. A screenshot, the launch
            // `--skip-launch` skips, a mission an editor links to and a paused game run them here
            // instead, in step with the drawn frames.
            const skipping = options.skip_launch and player_launch.under_way;
            game_thread.free = game_running != null and frames_left == null and editor == null and !skipping and !clock.paused;
            // While the communications window is open the keys 1 to 8 are its menu's.
            devices.keyboard.numbers_taken = game_display.commsOpen();
            // The presses the game frames took count as taken on the main thread too, once they
            // have run. They free their latches only as they step, so while they don't run, paused
            // or held by the editor, the main thread frees the presses it took up from them itself,
            // as the keys come up. First those of the frames the game thread ran since the last pass.
            const done = game_thread.takeDone();
            if (done.ran) devices.takePresses(&game_devices);
            // A mission the game thread ended ends in this pass. Otherwise the main thread hands over
            // what it read of its devices, which the game frames take up before each tick.
            const ended: game.main.FrameEnd = if (done.over) .over else if (game_thread.free) free: {
                devices.handOver(&reading);
                break :free .played;
            } else stepped: {
                // The timer's ticks since the last pass, then a game tick for each, as `mission_run`
                // paces them: the simulation steps on every fourth, reading the devices as it goes,
                // and runs the objects' updates. A screenshot takes one tick a frame so that the
                // camera settles the same way on every run. While the editor pauses the mission, the
                // timer's ticks pass unrun.
                const now = platform.window.nanoseconds();
                const editor_paused = if (play.loaded) |loaded| loaded.script.editor.paused else false;
                if (editor_paused) {
                    clock.skipTo(now / platform.window.tick_nanoseconds);
                } else if (skipping) {
                    clock.advanceBy(now / platform.window.tick_nanoseconds, PlayerLaunch.skip_ticks);
                } else if (frames_left != null) clock.advanceBy(now / platform.window.tick_nanoseconds, 1) else clock.advanceToFine(now, platform.window.tick_nanoseconds);
                if (!clock.paused) devices.handOver(&reading);
                // A game frame for each tick: the tick, then `mission_frame`'s game work at it. That
                // runs every object's orders, which fly the ships and read the player's controls, and
                // frames every object between its last two places, as far into the step as the tick
                // is. They run on a thread of their own, which this one waits for.
                const frames_from = clock.frame_start;
                const played = game.main.runGameFrames(io, &clock, &game_devices, &reading, world, options.riders, play.loaded);
                if (clock.frame_start != frames_from) devices.takePresses(&game_devices);
                break :stepped played;
            };
            // What the game frames asked of the sound plays now, in the order they asked, before a
            // pause holds the sound still.
            play.playSounds();
            // Then the drawn frame, over the ticks since the last one.
            clock.drawBegin();
            // `mission_frame` looks for Escape and F1 before its work, and pausing into the menu
            // leaves the work out.
            _ = try game.main.pauseKeys(pausing, &devices);
            if (clock.paused) {
                game.main.pausedFrame(&devices, hearing, world);
            } else {
                // The force feedback plays while the controller rumbles and its setting lets it.
                force_feedback.allow(devices.joystick.rumbles, devices.settings.force_feedback);
                // The mission over, once the camera has watched the player's end or the pilot's pickup,
                // once the player's ship has landed, or once its script ends it, the game settles how
                // it ended and goes on from it (`missionEnded`): the campaign to its next mission or
                // the restart screen, INSTANT ACTION back to the main menu, and the simulator pod's
                // missions back to the pod.
                // One `--mission` named pauses into the menu over the last frame, where RESTART, and
                // CONTINUE with nothing left to continue, fly it again; a screenshot, or a game told
                // not to (`--no-pause-menu`), starts it again straight away.
                if (ended == .over) {
                    game.main.missionRunEnd(world.player, objects.mission_number);
                    if (flow.from_front_end) {
                        if (!try missionEnded(&flow, &front, &play, &rooms.?, objects, world.player, saving, asked_ship, sound, &movies, &resources)) return;
                        continue;
                    } else if (endsInPauseMenu(options, frames_left)) {
                        play.over = true;
                        try game.main.pause(pausing, true);
                    } else {
                        // Starting the mission again lets go of the one that ended, which the world
                        // and the orders were pointed at as this pass began, so the rest of the pass
                        // is left out. The next pass points them at the new mission.
                        try play.again(orders);
                        continue;
                    }
                }
                // While the editor leaves the mission's frame out, its controls and its launch
                // wait too, as `mission_frame` returns before them (`0x0049288E`).
                if (ended != .left_out) {
                    if (test_keys.active(play.number)) {
                        // A change of ship starts the mission again, which leaves the rest of the
                        // pass out likewise.
                        const changed = for (test_keys.ship_keys) |step| {
                            if (devices.keyboard.pressed(@backingInt(step[0]), .none, true)) {
                                try play.changeShip(orders, step[1]);
                                break true;
                            }
                        } else false;
                        if (changed) continue;
                        if (devices.keyboard.pressed(@backingInt(test_keys.wing_key), .none, true)) test_keys.bringWing(orders);
                    }

                    // Foster's last stand, once the script has asked for it, which the game plays
                    // as its targeting keys end: here, after the game frames that read them.
                    if (game_display.fosters_last_stand) {
                        if (!try movies.fostersLastStand(play.number, &clock, sound, &sound_commands.line)) return;
                        game_display.fosters_last_stand = false;
                    }
                    const launch_step = player_launch.step(slot, clock.mission_ticks);
                    switch (launch_step) {
                        // The skipped frame isn't drawn, but the display still is, unseen, from the
                        // copy of the game, so that what drawing keeps from one frame to the next,
                        // such as the flashes' counts and blind fire's aim, moves on as it would.
                        .under_way => if (options.skip_launch) {
                            display.device = srd3d.device.unseen;
                            display.screen = size;
                            display.drawing.takeUp(&game_display);
                            _ = try drawn.take(world, .of(&clock, smooth_motion, options.riders));
                            game_display.subtarget.hold();
                            try display.drawDisplay();
                            continue;
                        },
                        .ended => if (play.loaded) |loaded| for (asked_parts) |part| loaded.runPart(orders, part),
                        .over => {},
                    }
                    viewed = launch_step;
                }
            }
        }
        // The camera takes up what the game frames changed of what it shows before the objects are
        // copied: a switch of view picks the subtarget's parts out of them, or puts them back. The
        // display takes up what they started for it, before the scripts and the frame read it.
        view.notice(&player.viewing);
        const network_frame = blk: {
            if (!network_enabled or !flow.in_front_end) break :blk null;
            loading.hud = &display.resources;
            break :blk network_pilot.frame(gpa, objects, tables, network_types.types(), .{ .io = io, .directory = directory, .archive = &resources }, strings, presentation, .{ .context = &loading, .showFn = networkLoadingShow }, .{
                .textures = &textures,
                .images = explosions.images,
                .ordnance_models = .{ .mounts = effects_models.mounts(), .glows = &glows },
                .trails = trails.images,
                .audio = if (output != null) .{ .commands = &online_sounds, .sound = sound } else null,
                .explosions = explosions.settings,
                .particles = particles.settings,
                .smoke = .{ .distant = options.distant, .variety = options.smoke },
                .forces = &force_feedback,
                .cockpit = &cockpit,
                .archive = &resources,
                .models = types.models,
            }) catch |err| frame: {
                std.log.warn("could not display the multiplayer arena: {s}", .{@errorName(err)});
                network_pilot.returnToBrowser(&front.connection, presentation, .{ .english = "Could not load the multiplayer arena" });
                break :frame null;
            };
        };
        const network_pause_voices = network_frame != null and (network_pilot.sharedPaused() or network_pilot.session_lost != null);
        if (network_voices_paused != network_pause_voices) {
            network_voices_paused = network_pause_voices;
            game.main.pauseFlightVoices(sound, network_voices_paused);
            // The ordinary shared pause leaves music playing but holds the radio sample.
            // game_pause stops speech at 0x00491E82 and resumes it at 0x00491F41.
            online_sounds.line.pause(sound, network_voices_paused);
        }
        const changed_world = display.multiplayer != (network_frame != null);
        if (changed_world) {
            if (display.multiplayer) {
                display.drawing.warnOfLock(sound, false, false);
            }
            display.drawing = .{};
        }
        if (changed_world or network_frame != null) {
            const mission_nebula = if (network_frame != null) network_pilot.flight.?.environment.requested else environment.requested;
            const changed_nebula = sky.nebula != mission_nebula;
            if (changed_nebula) sky.select(&textures, mission_nebula, &space.lights) catch |err| {
                std.log.warn("could not select the mission's nebula: {s}", .{@errorName(err)});
            };
            if (network_frame) |flight| {
                if (changed_world or changed_nebula) space.place(sky, flight.objects, flight.objects.count);
            }
        }
        display.multiplayer = network_frame != null;
        display.standings_first = if (display.multiplayer) network_pilot.standings_first else null;
        display.chat_line = if (display.multiplayer and network_pilot.chat.target != null) network_pilot.chat.line.slice() else null;
        display.network_pause = if (network_frame != null) paused: {
            const shown = network_pilot.menuView(strings) orelse break :paused null;
            const front_art = &front_resources.?;
            break :paused .{
                .view = shown,
                .state = &network_pilot.pause_menu,
                .fonts = .{ .large = &front_art.large.font, .small = &front_art.small.font },
                .paging_art = if (shown == .match) front_art.pagingArt() else null,
            };
        } else null;
        display.drawn = network_frame orelse &drawn;
        display.drawing.takeUp(if (network_frame) |flight| &flight.display else &game_display);
        // The frame draws a copy of the game: of the objects, which with smooth motion has what
        // moves as far on as the clock has run past the tick, where the camera follows it, and of
        // the records drawing reads. Until drawing is done with the frame, the subtarget keeps the
        // copies of its parts that the copy may show. Where the game frames run on the game
        // thread, the clock has run on past their last tick as the copy is taken.
        if (game_thread.free) clock.pastTickAt(platform.window.nanoseconds(), platform.window.tick_nanoseconds);
        const drawn_objects: ?*game.create.Objects = if (flow.in_front_end) null else try drawn.take(world, .of(&clock, smooth_motion, options.riders));
        const drawn_world = if (drawn_objects != null) drawn.world(world) else world;
        if (drawn_objects) |copy| {
            game_display.subtarget.hold();
            // Drawing takes up what the game frames asked of it since the last drawn frame.
            cues.takeUp(.{ .objects = copy, .trails = &trails, .atmospheres = &atmospheres, .escort_marker = escort_marker, .flashes = environment.flashes, .sky = sky, .space = space, .textures = &textures, .cockpit = if (cockpit.shown) |*shown| &shown.model else null });
        }
        if (viewed) |launch_step| {
            game.main.viewFrame(.{
                .world = drawn_world,
                .devices = &devices,
                .camera = &view,
                .cockpit = if (cockpit.shown) |*shown| shown else null,
                .random = &drawn_random,
                .smooth_motion = smooth_motion,
                .trails = &trails,
                .hearing = hearing,
            });
            if (launch_step != .under_way) watch.frame(drawn_world, &view);
        }

        // The player and menu scripts' frame, before anything is drawn, with what each of their
        // layers is drawn on.
        if (script_frames) |*frames| {
            const shown = frames.presentation;
            var host = frames.host(size, network_frame != null or (!flow.in_front_end and !drawn.clock.paused));
            if (flow.in_front_end and network_frame == null) {
                const fonts = &front_resources.?;
                frames.show(&host, .ui, &fonts.small.font, game.interface.canvas.scaleFor(size), if (fonts.shapes) |*art| art else null, null);
            } else {
                const layer: scripting.drawing.Which = if (pause_menu.isOpen() or display.network_pause != null) .ui else .hud;
                if (script_font) |*file| frames.show(&host, layer, &file.font, display.ui_scale.of(size), &display.resources.art, display.resources.scripts_ball);
                if (network_frame == null) {
                    host.camera = .{ .camera = &view, .viewing = &drawn.player.viewing, .bounds = .of(drawn_world), .now = drawn.clock.viewTime(), .player = drawn.objects.player };
                    host.scene = hearing.scene(drawn_world);
                }
                const flight = display.drawn;
                host.flight = .{
                    .hud = &flight.display,
                    .drawing = &display.drawing,
                    .player = &flight.player,
                    .play = flight.clock.play,
                    .variables = if (network_frame != null) null else drawn_world.variables,
                    .last_view = flight.player.viewing.last,
                    .strings = display.strings,
                    .multiplayer = display.multiplayer,
                    .speaker = if (flight.radio) |*on_air| on_air.speakingShip(&flight.display.windows, flight.objects) else null,
                    .speaker_name = if (flight.radio) |*on_air| on_air.shownName() else null,
                    .radio_subtitle = if (flight.radio) |*on_air| if (on_air.subtitle(flight.clock.frame_start)) |said| said.text else null else null,
                };
            }
            if (shown.runtime.registries.selected_screen != null and host.views.get(.ui) == null) host.views.set(.ui, host.views.get(.hud));
            // In a game, the scripts read the objects as the frame draws them.
            const game_objects = shown.runtime.objects;
            if (game_objects != null) shown.runtime.objects = drawn_objects orelse game_objects;
            shown.frame(host);
            shown.runtime.objects = game_objects;
            // The copy is drawn with the surface functions the player scripts gave its objects.
            if (network_frame) |flight| shown.dressObjects(flight.objects) else if (drawn_objects) |copy| shown.dressObjects(copy);
            display.placements = shown.instrumentPlacements();
            display.parts = shown.partPlacements();
            if (host.camera != null) if (drawn_objects) |copy| {
                copy.slots[copy.player].object.flags.hidden = drawn.player.viewing.inside(copy, copy.player);
            };
        }

        // Drawing reads only its copies, so while the game plays, the game frames run on beside it.
        // The player scripts' frame comes before this, since they share the mods' storage with the
        // game's scripts. While the game is paused, which leaves the game frames nothing to run, the
        // main thread holds the game's records through the frame, for the pause menu that acts on
        // the game (`pause_menu.outcome`).
        if (!clock.paused) {
            holding = false;
            game_thread.unlock();
        }
        _ = frame_arena.reset(.retain_capacity);
        if (flow.in_front_end) {
            // The screen a transition's movie or a mission's end has just led to entered before
            // its first frame is drawn, as each of the game's screens enters before its loop.
            front.enterShown(front_context);
            var shown: FrontEndDisplay = .{ .front = &front, .resources = &front_resources.?, .target = gpu.interface(), .window = size, .strings = &strings, .settings = .{ .devices = &devices, .sound = sound, .video = video_settings }, .presentation = presentation, .console = if (console) |*up| up else null };
            if (network_frame) |flight| {
                const viewing = &flight.player.viewing;
                const online = network_pilot.flight.?;
                const place = network_pilot.cameraPlace(flight, if (cockpit.shown) |*pit| pit else null);
                viewing.seen_from = place;
                // The cockpit hangs from the camera as it does in a mission's frame, placed
                // where the camera frame put it, and the ship sat in is not drawn.
                if (cockpit.shown) |*pit| if (online.camera.cockpit_place) |placed| game.main.cockpit.place(&pit.model, place, placed);
                if (online.audio != null) {
                    sound.runTimer(&clock, platform.window.ticks());
                    const music = if (network_pilot.client) |*client| client.music.take() else &.{};
                    online.playAudio(place, music, clock.game_ticks, network_voices_paused);
                }
                context.camera = .{ .position = place.position, .orientation = place.orientation };
                const projection_camera: camera.Camera = .{ .bars = if (online.director) |director| director.bars else 0 };
                context.projection = projection_camera.projection(viewing.view, size[0], size[1], field_of_view);
                display.device = gpu.interface();
                display.screen = size;
                display.sight = .{ .place = place, .projection = context.projection };
                display.cockpit_mode = viewing.cockpit_mode;
                const projectiles = if (online.projectiles) |*visuals| visuals else null;
                try game.main.drawFrame(arena, frame_arena.allocator(), &scene, &context, .{
                    .objects = flight.objects,
                    .portals = &flight.portals,
                    .shown = .of(&flight.player),
                    .space = space,
                    .sky = sky,
                    .environment = &online.environment,
                    .view = viewing.view,
                    .last_view = viewing.last,
                    .cockpit_mode = viewing.cockpit_mode,
                    .cockpit = if (cockpit.shown) |*pit| &pit.model else null,
                    .seat = if (flight.objects.slots[flight.objects.player].object.flags.hidden) flight.objects.player else null,
                    .chase = chase_objects,
                    .display = &display.drawing,
                    .overlay = display.overlay(),
                    .sparks = if (flight.effects.sparks) |*effects| effects else null,
                    .explosions = if (flight.effects.explosions) |*effects| effects else null,
                    .particles = if (flight.effects.particles) |*pool| pool else null,
                    .smoke = if (flight.effects.smoke) |*pools| pools else null,
                    .rays = if (flight.effects.rays) |*effects| effects else null,
                    .rays_drawing = &online.rays_drawing,
                    .ion_cannons = if (flight.effects.ion_cannons) |*effects| effects else null,
                    .tractors = if (flight.effects.tractors) |*effects| effects else null,
                    .tractors_drawing = &tractors_drawing,
                    .jump_effects = if (flight.effects.jump_effects) |*effects| effects else null,
                    .shockwaves = if (flight.effects.shockwaves) |*rings| rings else null,
                    .flash = if (flight.effects.flash) |*screen_flash| screen_flash else null,
                    .respawns = &online.respawns,
                    .wall = if (online.wall_mesh) |*mesh| .{ .flashes = &online.wall, .mesh = mesh } else null,
                    .shields = &shields,
                    .trails = if (projectiles) |visuals| &visuals.trails else null,
                    .countermeasures = if (projectiles) |visuals| &visuals.decoys else null,
                    .lock = &flight.objects.player_states[flight.objects.player].weapons.lock,
                    .lock_rings = lock_rings,
                    .pickup_rings = &pickup_rings,
                    .attachments = .{ .camera = place.position, .frame_start = flight.clock.frame_start, .random = &drawn_random },
                }, driver.interface());
            } else {
                scene.clear();
                try srcore.render(frame_arena.allocator(), &context, &scene, driver.interface(), shown.overlay());
            }
        } else {
            const copy = drawn_objects.?;
            // The game takes where this frame is drawn from as input, for the effects that depend
            // on the camera, as it next runs (`camera.Viewing.seen_from`, `Handed`).
            handed.seen_from = view.place;
            context.camera = .{ .position = view.place.position, .orientation = view.place.orientation };
            context.projection = view.projection(drawn.player.viewing.view, size[0], size[1], field_of_view);
            // The cockpit's model hangs from the camera, and the radar's backing stands on the radar.
            if (cockpit.shown) |*shown| if (view.cockpit_place) |placed| game.main.cockpit.place(&shown.model, view.place, placed);
            backing.place(context.projection, view.place, display.ui_scale.of(size), display.placements.get(.radar));
            display.device = gpu.interface();
            display.screen = size;
            display.sight = .{ .place = view.place, .projection = context.projection };
            display.cockpit_mode = drawn.player.viewing.cockpit_mode;
            try game.main.drawFrame(arena, frame_arena.allocator(), &scene, &context, .{
                .objects = copy,
                .portals = &drawn.portals,
                .seat = if (copy.slots[copy.player].object.flags.hidden) copy.player else null,
                .shown = .of(&drawn.player),
                .space = space,
                .sky = sky,
                .environment = drawn_world.environment,
                .gates = drawn_world.gates,
                .view = drawn.player.viewing.view,
                .cockpit_mode = drawn.player.viewing.cockpit_mode,
                .jumping_in = drawn.player.jumping_in,
                .last_view = drawn.player.viewing.last,
                .cut = view.cut,
                .overlay = display.overlay(),
                .cockpit = if (cockpit.shown) |*shown| &shown.model else null,
                // The paused frame hides the radar's backing, whose radar the menu stands in place of,
                // as does a mod's display that stands in for the radar.
                .backing = if (drawn.clock.paused or display.placements.get(.radar).hidden) null else backing,
                .kills_shown = devices.active(.display_kills, false),
                .particles = drawn_world.particles,
                .smoke = drawn_world.smoke,
                .gun_particles = drawn_world.gun_particles,
                .sparks = drawn_world.sparks,
                .ahead = game.objects.pastTick(&drawn.clock, smooth_motion),
                .explosions = drawn_world.explosions,
                .shockwaves = drawn_world.shockwaves,
                .pickup_rings = if (drawn_world.damage_rules == .arena) &pickup_rings else null,
                .trails = &trails,
                .countermeasures = drawn_world.countermeasures,
                .lock = &drawn.objects.player_states[drawn.objects.player].weapons.lock,
                .lock_rings = lock_rings,
                .chase = chase_objects,
                .display = &display.drawing,
                .shields = &shields,
                .capital_shields = drawn_world.capital_shields,
                .rays = drawn_world.rays,
                .rays_drawing = &rays_drawing,
                .ion_cannons = drawn_world.ion_cannons,
                .tractors = drawn_world.tractors,
                .tractors_drawing = &tractors_drawing,
                .rippers = drawn_world.rippers,
                .rippers_drawing = &rippers_drawing,
                .jump_effects = drawn_world.jump_effects,
                .atmospheres = &atmospheres,
                .escort_marker = escort_marker,
                .flash = drawn_world.flash,
                .interference = &display.drawing.interference,
                .ticks = @intCast(drawn.clock.drawnTicks()),
                .paused = drawn.clock.paused,
                .attachments = .{
                    .camera = view.place.position,
                    .frame_start = drawn.clock.frame_start,
                    .random = &drawn_random,
                },
            }, driver.interface());
            // `mission_frame` ends with the 0 key, which saves the frame just drawn.
            if (!drawn.clock.paused and game.main.screenshotAsked(&devices.keyboard)) presenter.saveScreenshot(gpa, &screenshots);
            view.cut = false;
            // What the menu's choice ends the pause in, as `mission_paused_frame` acts on it: the
            // mission starts again for RESTART, and for CONTINUE once it is over, and LEAVE MISSION
            // leaves it, for the front end where the mission came from it.
            if (pause_menu.outcome()) |outcome| {
                try game.main.pause(pausing, false);
                switch (outcome) {
                    .continue_mission => if (play.over) try play.again(orders),
                    // `WinMain` loads the campaign's restart point (`0x004AA480`), and restarts
                    // mission 25 from its first part, which it reads again (`0x004AA47A`).
                    .restart => {
                        if (flow.flown.byWinMain()) if (flow.campaign) |*campaign| {
                            // The mission ends before the mods' scripts go back to the restart
                            // point, so that they don't hear it end.
                            play.end();
                            try saving.restart(campaign, if (flow.restart_point) |*point| point else null);
                        };
                        if (objects.mission25_second_part) {
                            objects.mission25_second_part = false;
                            flow.next = .{ .flight = flow.flown, .hangar = false };
                            continue;
                        }
                        try play.again(orders);
                    },
                    .leave_mission => {
                        if (!flow.from_front_end) return;
                        player.ending = .left;
                        if (!try missionEnded(&flow, &front, &play, &rooms.?, objects, world.player, saving, asked_ship, sound, &movies, &resources)) return;
                        continue;
                    },
                }
            }
        }
        // The menus draw their own pointer over the window, in place of the system's, which also
        // hides in full screen and once it rests over the window.
        const menu_pointer = (flow.in_front_end and !network_pilot.flying()) or pause_menu.isOpen() or display.network_pause != null;
        window.showPointer(menu_pointer);
        // Steering by the mouse, the window holds it in flight, as the game holds DirectInput's
        // mouse while it is in the foreground.
        const hold = devices.controlMode() == .mouse and !menu_pointer and app.active and options.screenshot == null;
        if (hold != mouse_held) {
            mouse_held = hold;
            // Where the system won't hold it, the mouse steers by the pointer's movement over the
            // window, and the failure is logged.
            window.holdMouse(hold) catch {};
        }
        // What the menu's screens saved goes to the file.
        settings_file.save(io, directory);
        if (frames_left) |*left| {
            left.* -= 1;
            if (left.* == 0) {
                const frame = try presenter.capture(frame_arena.allocator());
                return writeScreenshot(io, frame_arena.allocator(), options.screenshot.?, frame.rgba, frame.size);
            }
        }
        if (pacing.rate(window)) |rate| pacer.wait(rate);
    }
}

/// The ship type `--ship` names: by its number, one the game has a model for or a mod adds; or
/// by its name, one of the game's (`predator`) or a mod's (`teapot:teapot`). Null for none.
fn shipNamed(text: []const u8) ?game.create.TypeIndex {
    const object_type: game.gameobj.Type = if (std.fmt.parseInt(u16, text, 0)) |number|
        @fromBackingInt(number)
    else |_|
        game.gameobj.Type.fromScriptName(text) orelse return null;
    if (object_type.added() == null) {
        const number = object_type.number();
        if (number >= game.create.models.ship_types.len or game.create.models.ship_types[number].model == null) return null;
    }
    return @intCast(object_type.number());
}

test shipNamed {
    // The Predator by its number or its name; a number without a model, and a name no type has.
    try std.testing.expectEqual(0, shipNamed("0"));
    try std.testing.expectEqual(0, shipNamed("predator"));
    try std.testing.expectEqual(null, shipNamed("999"));
    try std.testing.expectEqual(null, shipNamed("viper:viper"));
}

/// The view a ship that does not launch is shown in at first: view 0, as a launch ends in, in
/// `mode`. The chase mode sits a fixed distance behind, which the camera keeps per ship type, so a
/// ship whose own radius is larger than that distance would not fit in it, as the ships `--ship`
/// and the test keys give the player that the game never does. Those are shown in the external
/// view, which orbits at a distance worked out from the ship's own size.
fn startingView(slot: *const game.create.Slot, mode: camera.CockpitMode) camera.View {
    if (mode != .chase) return .cockpit;
    const behind = camera.Chase.offset(slot.object.type).distance;
    return if (slot.object.radius > behind) .external else .cockpit;
}

/// Frames the chase view takes to settle, at a tick a frame.
const settling_frames = 200;

fn writeScreenshot(io: Io, gpa: Allocator, path: []const u8, rgba: []const u8, size: [2]u32) !void {
    if (std.Io.Dir.path.dirname(path)) |dir| try Io.Dir.cwd().createDirPath(io, dir);
    const file = try Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    var buffer: [64 * 1024]u8 = undefined;
    var writer = file.writer(io, &buffer);
    try openreliant.png.writeRgba(gpa, &writer.interface, size[0], size[1], rgba);
    try writer.interface.flush();
}

/// Whether a mission `--mission` names ends in the pause menu, which stands in for the debriefing:
/// unless the game flies it again at once (`--no-pause-menu`), or takes a screenshot, which reads
/// no controls and counts its frames down (`frames_left`). A mission the front end starts ends back
/// in the front end.
fn endsInPauseMenu(options: Options, frames_left: ?usize) bool {
    return options.mission != null and options.pause_menu and frames_left == null;
}

/// The player's launch at the start of a `--mission`, which `--skip-launch` plays through without
/// drawing it, each frame running `skip_ticks` ticks as at 60 frames a second and the display's
/// frame unseen (`device.unseen`), and after which the parts `--part` names run (`partsNamed`). It
/// is under way from the mission's start until the player's ship has been under its Launch order
/// and no longer is; or, for a mission whose player doesn't launch, until `give_up_ticks` pass
/// without the launch starting.
const PlayerLaunch = struct {
    under_way: bool,
    launched: bool = false,

    const skip_ticks = 2;
    const give_up_ticks = 600;

    const Step = enum { under_way, ended, over };

    /// Where the launch is at `ticks` into the mission, with the player's ship in `slot`: still
    /// under way, ended on this frame, or over since an earlier one.
    fn step(launch: *PlayerLaunch, slot: *const game.create.Slot, ticks: i32) Step {
        if (!launch.under_way) return .over;
        const launching = if (slot.current()) |entry| entry.order == .launch else false;
        if (launching) launch.launched = true;
        if (launch.launched and !launching or !launch.launched and ticks >= give_up_ticks) {
            launch.under_way = false;
            return .ended;
        }
        return .under_way;
    }
};

test PlayerLaunch {
    var mission: game.gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const ship = try mission.add(.of(.predator), @splat(0));
    const slot = mission.slot(ship);
    // Before the launch starts, and while it runs, it is under way.
    var launch: PlayerLaunch = .{ .under_way = true };
    try std.testing.expectEqual(.under_way, launch.step(slot, 10));
    try std.testing.expect(try game.aigeneric.push(mission.orders(), ship, .launch, .none));
    try std.testing.expectEqual(.under_way, launch.step(slot, 20));
    // Once the ship is out of its Launch order, it ends, and stays over.
    try std.testing.expect(try game.aigeneric.push(mission.orders(), ship, .player_control, .none));
    try std.testing.expectEqual(.ended, launch.step(slot, 30));
    try std.testing.expectEqual(.over, launch.step(slot, 40));
    // A mission whose player never launches ends it once the wait runs out.
    var waiting: PlayerLaunch = .{ .under_way = true };
    try std.testing.expectEqual(.ended, waiting.step(mission.slot(try mission.add(.of(.predator), @splat(0))), PlayerLaunch.give_up_ticks));
    // Outside a `--mission`, there is none to watch.
    var none: PlayerLaunch = .{ .under_way = false };
    try std.testing.expectEqual(.over, none.step(slot, 0));
}

/// `--watch`: once the player's launch is over and the ship is there, the camera watches it
/// (`camera.View.watch`) from `from`, in the ship's own axes, in multiples of its radius, and moves
/// with it. The view is locked, so the player's keys leave it, and it lasts, so the mission goes
/// on however long it watches (`camera.Viewing.lasting`). The mission's script can still take the
/// camera, as for a cutscene, and then keeps it.
const Watch = struct {
    /// The ship's slot.
    slot: ?u16,
    from: [3]f32,
    /// Whether the camera has been set on the ship.
    started: bool = false,

    /// Places `view` by the ship, where it is one of the objects of `world`, the drawn frame's
    /// (`game.main.Drawn.world`), and is there, after the camera's own frame. The first time, it
    /// switches the drawn frame's copy of the view, and asks the game to switch its own
    /// (`camera.Camera.ask`), which the camera then cuts to as it next frames.
    fn frame(watch: *Watch, world: game.gameobj.World, view: *camera.Camera) void {
        const all = world.objects;
        const viewing = &world.player.viewing;
        const index = watch.slot orelse return;
        if (index >= all.slots.len) return;
        const slot = &all.slots[index];
        if (!slot.object.created or slot.object.flags.stand_in) return;
        if (!watch.started) {
            const asked: camera.Request = .{ .view = .watch, .object = index, .lock = true, .force = true, .now = world.clock.viewTime(), .lasting = true, .cut_at_once = false };
            if (!view.ask(viewing, asked, .of(world))) return;
            watch.started = true;
        } else if (viewing.view != .watch or viewing.objectIn(all) != index) {
            watch.slot = null;
            return;
        }
        const seen: camera.Subject = .of(slot);
        const from: math.Vector = .{ watch.from[0], watch.from[1], watch.from[2] };
        view.place = camera.lookingAt(seen.place().point(from * @as(math.Vector, @splat(seen.radius))), seen.position);
    }
};

test Watch {
    var mission: game.gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    var view: camera.Camera = .{};
    const world = mission.world();
    const game_view = &mission.player.viewing;
    // The drawn frame's world, with its copy of the player's record and so of the view.
    var drawn_player = mission.player;
    var shown = world;
    shown.player = &drawn_player;
    const viewing = &drawn_player.viewing;
    // A ship not made yet is waited for.
    var watch: Watch = .{ .slot = 3, .from = .{ 0, 0, 2 } };
    watch.frame(shown, &view);
    try std.testing.expect(!watch.started);
    // Once it is there, the camera watches it from twice its radius ahead, and moves with it.
    const ship = try mission.add(.of(.predator), .{ 100, 0, 0 });
    watch.slot = ship;
    const slot = mission.slot(ship);
    slot.drawn = .{ .position = .{ 100, 0, 0 }, .orientation = math.identity };
    slot.object.radius = 10;
    watch.frame(shown, &view);
    try std.testing.expectEqual(camera.View.watch, viewing.view);
    try std.testing.expectEqual(ship, viewing.objectIn(mission.objects).?);
    try std.testing.expect(viewing.locked and viewing.lasting);
    try std.testing.expectEqual(math.Vector{ 100, 0, 20 }, view.place.position);
    // The game's view switches as the game next runs, and the camera cuts to it as it frames.
    try std.testing.expect(game_view.view != .watch);
    camera.takeUp(world, &view);
    try std.testing.expectEqual(camera.View.watch, game_view.view);
    try std.testing.expect(game_view.locked and game_view.lasting);
    try std.testing.expect(!view.cut);
    view.notice(game_view);
    try std.testing.expect(view.cut);
    drawn_player = mission.player;
    slot.drawn.position = .{ 100, 0, 50 };
    watch.frame(shown, &view);
    try std.testing.expectEqual(math.Vector{ 100, 0, 70 }, view.place.position);
    // Once the script takes the camera, it keeps it.
    try std.testing.expect(camera.switchView(world, .director, null, true, true));
    drawn_player = mission.player;
    watch.frame(shown, &view);
    try std.testing.expectEqual(null, watch.slot);
    try std.testing.expectEqual(camera.View.director, viewing.view);
}

/// The slot of the ship that `name` picks in `file`, mission `number`'s file
/// (`dte.Mission.findShip`), whose object the mission's ship at that place in the table takes; or
/// an error, said on the console, for a name that picks none or more than one ship.
fn shipToWatch(number: u16, file: []const u8, name: []const u8) !u16 {
    const mission: dte.Mission = try .parse(file);
    return switch (try mission.findShip(name)) {
        .one => |index| std.math.cast(u16, index) orelse error.UnknownShip,
        .none => {
            std.log.err("--watch: mission {d} has no ship '{s}'; sltool dte ships lists them", .{ number, name });
            return error.UnknownShip;
        },
        .several => {
            std.log.err("--watch: '{s}' is in the names of more than one ship; sltool dte ships lists them", .{name});
            return error.UnknownShip;
        },
    };
}

/// The script parts that `names` pick in `file`, the mission's file, in the same order
/// (`dte.Mission.findPart`); or an error, said on the console, for a name that picks none or more
/// than one part, or a part that takes arguments.
fn partsNamed(arena: Allocator, number: u16, file: []const u8, names: []const []const u8) ![]const dte.Part {
    if (names.len == 0) return &.{};
    const mission: dte.Mission = try .parse(file);
    const all = try mission.parts();
    const picked = try arena.alloc(dte.Part, names.len);
    for (picked, names) |*part, name| {
        part.* = switch (try mission.findPart(name)) {
            .one => |index| all[index],
            .none => {
                std.log.err("--part: mission {d} has no script part '{s}'; sltool dte parts lists them", .{ number, name });
                return error.UnknownPart;
            },
            .several => {
                std.log.err("--part: '{s}' is in the names of more than one script part; sltool dte parts lists them", .{name});
                return error.UnknownPart;
            },
        };
        if (part.arguments != 0) {
            std.log.err("--part: script part '{s}' takes arguments, which it can't be given", .{name});
            return error.UnknownPart;
        }
    }
    return picked;
}

test endsInPauseMenu {
    try std.testing.expect(endsInPauseMenu(try options_page.testing.parsed(&.{ "--mission", "1" }), null));
    try std.testing.expect(!endsInPauseMenu(try options_page.testing.parsed(&.{}), null));
    try std.testing.expect(!endsInPauseMenu(try options_page.testing.parsed(&.{ "--mission", "1", "--no-pause-menu" }), null));
    try std.testing.expect(!endsInPauseMenu(try options_page.testing.parsed(&.{ "--mission", "1" }), 2));
}

/// `WinMain`'s one-second wait before the hangar's movie (`game.winmain.launchFade`), with the
/// timer running from the start of the flight, so the music fades out during it. Like the game's,
/// the window waits without reading its messages, which the movie's loop then reads.
fn waitBeforeLaunch(clock: *game.main.Clock, sound: *game.hog_snd.Sound) void {
    const start = platform.window.nanoseconds();
    clock.start(platform.window.ticks());
    game.winmain.launchFade(sound, clock.game_ticks);
    var pacer: platform.window.Pacer = .{};
    while (platform.window.nanoseconds() - start < game.winmain.launch_wait) {
        pacer.wait(game.main.ticks_per_second);
        sound.runTimer(clock, platform.window.ticks());
    }
}

/// Where the game is between the front end and the missions, as `WinMain` goes from one to the
/// other: whether the front end is shown, and whether the mission flown was started from it; the
/// campaign it is flown in, none outside one; and the flight to start next, and the last started.
const Flow = struct {
    in_front_end: bool,
    /// The mods' global scripts, which stop as the game goes back to the main menu.
    scripts: *GameScripts,
    from_front_end: bool = false,
    campaign: ?game.gameflow.Campaign = null,
    /// The campaign the front end's LOAD GAME loads into, which then goes into the rooms as the
    /// campaign flown.
    loading: game.gameflow.Campaign = .begin(),
    next: ?Launch = null,
    flown: game.interface.main_menu.Flight = .{ .mission = 0 },
    /// The game as the last flight of the campaign began, which a replay puts back
    /// (`restartPoint`).
    restart_point: ?save.Save = null,
    /// The game modes the mods registered, and the one running while it does.
    modes: *scripting.game_modes.Registry,
    /// What the game mode keeps of its own for its missions: its records and its wingmen.
    mode_state: mode_records.ModeState,
    /// The game mode's own record of its missions, which its debriefings show, kept apart from
    /// the campaign's; set as each mode starts.
    mode_campaign: ?game.gameflow.Campaign = null,

    /// Back to the front end's main menu, out of the campaign or the game mode, which ends the
    /// game's scripts.
    fn toFrontEnd(flow: *Flow, front: *engine.genilib.interf.Interface) void {
        flow.scripts.stop();
        front.back();
        flow.intoFrontEnd();
        flow.campaign = null;
        flow.modes.running = null;
    }

    /// To the briefing of the game mode that runs, before its next mission (`modeFlight`). The
    /// game's scripts go on running.
    fn toBriefing(flow: *Flow, front: *engine.genilib.interf.Interface) void {
        front.brief();
        flow.intoFrontEnd();
    }

    /// To the ending of the game mode that runs, after its last mission, which leaves for the main
    /// menu. The game's scripts go on running until then.
    fn toEnding(flow: *Flow, front: *engine.genilib.interf.Interface) void {
        front.ending();
        flow.intoFrontEnd();
    }

    /// Back into the front end from a mission, at the screen the front end was set to.
    fn intoFrontEnd(flow: *Flow) void {
        flow.in_front_end = true;
        flow.from_front_end = false;
    }
};

/// The flight of the mission the game mode that runs is at, which the main menu flies, in the
/// mode's ship: from its file, as the number the mode flies it as, with the names it gives its
/// objectives and the pilots it seats in the player's wing.
fn modeFlight(modes: *const scripting.game_modes.Registry) game.interface.main_menu.Flight {
    const mode = modes.current().?;
    const entry = modes.mission().?;
    return .{
        .mission = entry.number,
        .file = entry.file,
        .objectives = if (entry.objectives) |*names| names else null,
        .wing = mode.wing_pilots orelse &.{},
        .ship = if (mode.ship) |chosen| @intCast(@backingInt(chosen)) else null,
        .flier = .main_menu,
    };
}

/// The local date and time of a moment, in nanoseconds from 1970 in UTC, as the system tells it,
/// which the saved games show the dates of their files by.
/// A seed from the real-time clock: its nanoseconds, so that two starts within a second differ.
///
/// **Improvement:** the game's `time(NULL)` counts whole seconds.
fn clockSeed(io: Io) u64 {
    return @truncate(@as(u96, @bitCast(Io.Clock.real.now(io).nanoseconds)));
}

fn localDate(since_1970: i96) ?game.interface.saved_games.Date {
    const time = platform.window.localTime(std.math.cast(i64, since_1970) orelse return null) orelse return null;
    return .{ .year = time.year, .month = time.month, .day = time.day, .hour = time.hour, .minute = time.minute, .day_of_week = time.day_of_week };
}

/// What the saved games save and load, and where: the game's folder, and where the driver keeps
/// the pilot, the campaign's tier and the loadout's saved choice; the pilot's profile, which each
/// mission's end writes too; and the strings the autosave's name is written with.
const Saving = struct {
    gpa: Allocator,
    folder: save.Folder,
    /// The mods' scripts, whose state goes with the restart point.
    scripts: *GameScripts,
    player: *engine.input.Player,
    tier: *u2,
    pilot: *game.interface.pilot_roster.Pilot,
    saved: *engine.interface.loadout.Saved,
    wingmen: *game.pilots.Wingmen,
    pilot_profile: *game.gameflow.ProfileFile,
    strings: *const game.language.Language,

    /// The game of `campaign`, as a save takes it and puts it back.
    fn gameOf(saving: Saving, campaign: *game.gameflow.Campaign) save.Game {
        return .{ .campaign = campaign, .player = saving.player, .tier = saving.tier, .pilot = saving.pilot, .saved = saving.saved, .wingmen = saving.wingmen };
    }

    /// `restart_save` (`0x00475D20`), as `WinMain` saves the game before each attempt at a mission
    /// of `campaign` (`0x004AA3FC`).
    ///
    /// **Improvement:** OpenReliant keeps the restart point in memory, where the game writes it to
    /// the saves folder as saved game 100, named restart, and reads it back.
    fn restartPoint(saving: Saving, campaign: *game.gameflow.Campaign) Allocator.Error!save.Save {
        try saving.scripts.keepRestartPoint();
        return saving.gameOf(campaign).capture(save.restart_name);
    }

    /// `restart_load` (`0x00475D30`) of `point` into `campaign`, as a replay or the pause menu's
    /// RESTART turns back to the mission. The mods' scripts go back to their state at that point
    /// too.
    fn restart(saving: Saving, campaign: *game.gameflow.Campaign, point: ?*const save.Save) Allocator.Error!void {
        const kept = point orelse return;
        save.restartLoad(saving.gameOf(campaign), kept);
        try saving.scripts.backToRestartPoint();
    }

    /// What `mission_end_record` writes as the campaign moves on: the autosave (`save.autosave`),
    /// then the pilot's profile, with the campaign copied into it (`gameflow.Profile.keep`).
    fn saveRecord(saving: Saving, campaign: *game.gameflow.Campaign) void {
        const prefix = saving.strings.string(save.autosave_string) orelse "";
        save.autosave(saving.gameOf(campaign), saving.folder, saving.gpa, prefix) catch |err|
            std.log.warn("the game can't be saved: {s}", .{@errorName(err)});
        saving.pilot_profile.profile.keep(saving.gameOf(campaign).campaignRecord());
        saving.pilot_profile.save();
    }
};

/// A flight to start, with the hangar's movie before it where `WinMain` flies it, but where the
/// mission is flown again from its launch, as the restart screen's REPLAY MISSION FROM LAUNCH and
/// RESTART fly it (`0x004AA3D9`).
const Launch = struct {
    flight: game.interface.main_menu.Flight,
    hangar: bool = true,
};

/// As a mission the front end or the campaign started ends, or is left: a mission of the simulator
/// pod's goes back into the pod (`Rooms.backFromSimulator`); the campaign goes on
/// (`campaignGoesOn`), to the flight it leads to or to the main menu; outside it, the mission is
/// let go, with the landing where it plays one, and the front end's main menu entered again. False
/// where the game quits meanwhile.
fn missionEnded(flow: *Flow, front: *engine.genilib.interf.Interface, play: *Play, rooms: *Rooms, all: *game.create.Objects, player: *engine.input.Player, saving: Saving, ship: ?game.create.TypeIndex, sound: *game.hog_snd.Sound, movies: *Movies, resources: *const game.bigfile.Hog) !bool {
    if (flow.flown.flier == .simulator_pod) {
        // The pod's mission leaves the game's variables, which are the campaign's, as it ended
        // them: the pod runs it on the game's own (`0x0044F6EF`).
        if (flow.campaign) |*campaign| if (play.loaded) |loaded| {
            campaign.variables = loaded.script.variables;
        };
        if (!try letGo(play, all, sound, null, movies, resources)) return false;
        const flight = briefedFlight(try rooms.backFromSimulator() orelse return false, all, ship) orelse {
            flow.toFrontEnd(front);
            return true;
        };
        flow.next = .{ .flight = flight };
        return true;
    }
    // A game mode goes on to the briefing of its next mission, to the restart screen after a
    // campaign's mission is lost or left, or to its ending once it is over
    // (`game_modes.Registry.goesOn`). A mission that goes on has its debriefing first where the
    // mode asks for one, while the mode's records still stand, since they give its text. Then the
    // records go back to what they were before the mode's script changed them.
    if (flow.modes.running) |running| {
        const mode = flow.modes.modes.items[running];
        const rating = if (play.loaded) |loaded| loaded.script.variables.mission_success else .failure;
        const kills = player.kills.mission;
        if (!try letGo(play, all, sound, null, movies, resources)) return false;
        const place = flow.modes.at;
        const next = flow.modes.goesOn(player.ending, rating);
        if (mode.debriefing and (next == .mission or next == .over)) {
            if (flow.mode_campaign == null) flow.mode_campaign = .begin();
            const record = &flow.mode_campaign.?;
            if (record.record(play.number)) |kept| kept.* = .{ .rating = rating, .kills = kills };
            record.mission = game.gameflow.nextMission(play.number);
            // REPLAY MISSION takes the mode back to the mission, from its briefing.
            const debriefed = try rooms.modeItac(record) orelse return false;
            if (debriefed == .replay) {
                flow.modes.replay(place);
                flow.mode_state.restore();
                flow.toBriefing(front);
                return true;
            }
        }
        flow.mode_state.restore();
        switch (next) {
            .mission => flow.toBriefing(front),
            .over => if (mode.ending != null) flow.toEnding(front) else flow.toFrontEnd(front),
            .left => flow.toFrontEnd(front),
            // Like the trial, no movie plays unless a script's hook chooses one. A replay from the
            // launch flies the ship and the missiles the loadout chose again.
            .restart => {
                if (!try movies.playChosen(game.winmain.lostMovie(all, player.ending, rating, play.number, null))) return false;
                switch (try rooms.restart(all) orelse return false) {
                    .replay_from_briefing => flow.toBriefing(front),
                    .replay_from_launch => {
                        try flow.mode_state.apply(flow.modes.current().?);
                        flow.next = .{ .flight = flow.flown, .hangar = false };
                    },
                    .main_menu => flow.toFrontEnd(front),
                }
            },
        }
        return true;
    }
    if (flow.campaign) |*campaign| {
        const point = if (flow.restart_point) |*kept| kept else null;
        switch (try campaignGoesOn(play, campaign, rooms, all, player, saving, flow.flown, point, ship, sound, movies, resources) orelse return false) {
            .fly => |launch| {
                flow.next = launch;
                return true;
            },
            .main_menu => {},
        }
    } else if (!try letGo(play, all, sound, play.landing(player.ending, all.mission25_second_part), movies, resources)) return false;
    flow.toFrontEnd(front);
    return true;
}

/// The mission let go as it ends: out of the simulator, and its sounds ended in the order the
/// original's `mission_end` (`0x004942B0`) ends them: the 2D sounds (`0x00494343`), the music
/// (`0x00494357`), the 3D sounds (`0x0049436B`), then the radio's line (`0x00494370`). The 3D
/// sounds include the player's engine and afterburner, which loop until they're ended. Then what
/// `play_landing_movie` plays, where `WinMain` plays it (`Play.landing`). False where the game
/// quits meanwhile.
fn letGo(play: *Play, all: *game.create.Objects, sound: *game.hog_snd.Sound, landing: ?game.xtrabits.landing.Landing, movies: *Movies, resources: *const game.bigfile.Hog) !bool {
    play.end();
    all.simulator = .{};
    sound.endAll();
    sound.closeMusic();
    sound.end3DAll();
    play.radio.stopSpeech(play.sounds);
    play.playSounds();
    if (landing) |what| return movies.land(what, resources, sound);
    return true;
}

/// The flight the rooms lead to as they `end`: a mission of the simulator pod's; or the mission
/// the briefing leads to, which a game loaded on the way may have changed, in the ship its loadout
/// chose and its racks, but where `--ship` names a `ship`, which is then fitted by its tier, and
/// the campaign's tier as the loadout raised it. Null where they led to the main menu.
fn briefedFlight(end: RoomsEnd, all: *game.create.Objects, ship: ?game.create.TypeIndex) ?game.interface.main_menu.Flight {
    const flown = switch (end) {
        .fly => |flown| flown,
        .simulator => |flight| return flight,
        .main_menu => return null,
    };
    const mission = flown.mission;
    const result = flown.result orelse return .{ .mission = mission };
    all.campaign_tier = result.tier;
    if (ship) |named| return .{ .mission = mission, .ship = named };
    return .{ .mission = mission, .ship = result.ship, .racks = result.racks };
}

/// What follows a mission of the campaign, as `WinMain` goes on after it (`campaignGoesOn`).
const CampaignNext = union(enum) {
    /// The mission its briefing leads to, mission 25's second part, or the mission again from its
    /// launch.
    fly: Launch,
    main_menu,

    /// Where a briefing leads as it `end`s (`briefedFlight`).
    fn briefed(end: RoomsEnd, all: *game.create.Objects, ship: ?game.create.TypeIndex) CampaignNext {
        const flight = briefedFlight(end, all, ship) orelse return .main_menu;
        return .{ .fly = .{ .flight = flight } };
    }
};

/// What `WinMain` does as a mission of the campaign ends (`game.winmain.afterMission`), the flight
/// that started it `flown` and the campaign as it began at `restart_point`: the mission let go, with
/// the landing where it plays one (`letGo`). The game's variables as the mission left them carry on
/// to the next mission and to mission 25's second part, but not to a replay, which starts from
/// those the mission began with. Then, as the mission ended: the medal's ceremony, the debriefing in
/// the ITAC (`0x004AA696`), and the rooms the campaign goes on through, or with the ITAC's REPLAY
/// MISSION the campaign put back as the mission began and its briefing again (`0x004AA2E0` on);
/// the movie of how it ended and the restart screen; the movie that ends the pilot's career; or
/// after the campaign's last mission, the story's end: the end briefing, the movies and the credits
/// (`game.xtrabits.ending`), then the main menu with the campaign back at its first mission. Null
/// where the game quits meanwhile.
///
/// **Fix:** after the pilot's execution in mission 25's second part, REPLAY MISSION FROM BRIEFING
/// replays the first part's briefing. The game flies the second part again at once, and leaves the
/// replay asked for, so that the next mission's briefing follows it without the rooms, from the
/// game's variables as the second part began.
fn campaignGoesOn(play: *Play, campaign: *game.gameflow.Campaign, rooms: *Rooms, all: *game.create.Objects, player: *engine.input.Player, saving: Saving, flown: game.interface.main_menu.Flight, restart_point: ?*const save.Save, ship: ?game.create.TypeIndex, sound: *game.hog_snd.Sound, movies: *Movies, resources: *const game.bigfile.Hog) !?CampaignNext {
    // The game's variables as the mission left them, copied: letting the mission go frees its script,
    // which holds them.
    const landing, const after, const variables = ended: {
        const loaded = play.loaded orelse return .main_menu;
        const held = &loaded.script.variables;
        const landing = play.landing(player.ending, all.mission25_second_part);
        const after = game.winmain.afterMission(campaign, player, held, play.number, &all.mission25_second_part, all.campaign_tier, &all.wingmen);
        break :ended .{ landing, after, held.* };
    };
    switch (after) {
        .goes_on, .second_part => campaign.variables = variables,
        .restart, .career_over, .story_end => {},
    }
    if (!try letGo(play, all, sound, landing, movies, resources)) return null;
    switch (after) {
        .goes_on => |record| {
            all.campaign_tier = record.tier;
            if (record.medal) |medal| {
                const ceremony = game.gameflow.ceremonyMovie(all, medal, play.number, game.xtrabits.movie.nameOf(medal.movie()));
                if (!try movies.playChosen(ceremony)) return null;
            }
            saving.saveRecord(campaign);
            switch (try rooms.itac(.after_mission, record.next) orelse return null) {
                .closed => return .briefed(try rooms.goOn(record.next) orelse return null, all, ship),
                .replay => {
                    try saving.restart(campaign, restart_point);
                    all.mission25_second_part = false;
                    return .briefed(try rooms.replayBriefing(play.number) orelse return null, all, ship);
                },
            }
        },
        .second_part => return .{ .fly = .{ .flight = flown } },
        .restart => |movie| {
            const lost = game.winmain.lostMovie(all, player.ending, variables.mission_success, play.number, if (movie) |name| game.xtrabits.movie.nameOf(name) else null);
            if (!try movies.playChosen(lost)) return null;
            switch (try rooms.restart(all) orelse return null) {
                // Each replay loads the restart point (`0x0043ECDB`, `0x0043ECEC`); from the briefing,
                // it starts from mission 25's first part (`0x004AA2EC`).
                .replay_from_briefing => {
                    try saving.restart(campaign, restart_point);
                    all.mission25_second_part = false;
                    return .briefed(try rooms.replayBriefing(play.number) orelse return null, all, ship);
                },
                .replay_from_launch => {
                    try saving.restart(campaign, restart_point);
                    return .{ .fly = .{ .flight = flown, .hangar = false } };
                },
                .main_menu => return .main_menu,
            }
        },
        .career_over => |movie| {
            const over = game.winmain.careerOverMovie(all, player.ending, variables.mission_success, play.number, game.xtrabits.movie.nameOf(movie));
            if (!try movies.playChosen(over)) return null;
            return .main_menu;
        },
        // The end briefing, the story's end and the credits, then the main menu with the campaign
        // back at its first mission (`0x004AA6F2` on).
        .story_end => {
            if (!try rooms.endBriefing()) return null;
            if (!try movies.storyEnd(game.xtrabits.ending.movies(&variables))) return null;
            if (!try rooms.credits()) return null;
            campaign.mission = game.gameflow.campaignOrder().first();
            return .main_menu;
        },
    }
}

/// What draws the front end over the cleared frame: its render hook (`sr + 0x88`), which
/// `srcore.render` reaches through the overlay it is handed.
const FrontEndDisplay = struct {
    front: *const engine.genilib.interf.Interface,
    resources: *engine.genilib.interf.Resources,
    target: srd3d.device.Device,
    window: [2]u32,
    strings: *const game.language.Language,
    /// What the settings screen shows the state of: the devices' settings and bindings, the
    /// sound's volumes, and the video.
    settings: game.interface.settings.Shown,
    /// The player and menu scripts, which draw over the screen.
    presentation: ?*scripting.Presentation,
    /// The scripting console, drawn over the screen while it's up.
    console: ?*ScriptConsole,

    fn overlay(shown: *FrontEndDisplay) srcore.Overlay {
        return .{ .context = shown, .draw = draw };
    }

    fn draw(context: *anyopaque) Allocator.Error!void {
        const shown: *FrontEndDisplay = @ptrCast(@alignCast(context));
        try shown.front.draw(shown.resources, shown.target, shown.window, shown.strings, shown.settings, version.string);
        if (shown.presentation) |scripts| try scripts.draw(.ui, shown.target, null);
        // The pointer, over what the scripts draw.
        try shown.front.drawPointer(shown.resources, shown.target, shown.window, shown.strings);
        if (shown.console) |console| try console.draw(shown.target, shown.window, shown.strings, .menus);
    }
};

/// The loading screen as the network pilot's join shows it: the frame the caller built with the
/// picture the screen's width picks where its own left it empty, as `loading_screen` has it
/// (`0x004AB40D`).
fn networkLoadingShow(context: *anyopaque, frame: game.xtrabits.loading.Frame) anyerror!void {
    const loading: *Loading = @ptrCast(@alignCast(context));
    var with_picture = frame;
    if (with_picture.picture.len == 0)
        with_picture.picture = game.xtrabits.loading.Splash.by_width.picture(loading.size()[0]);
    try loading.show(with_picture);
}

/// The loading screens as the driver shows them (`game.xtrabits.loading`): each frame drawn over an
/// empty scene at once and put on the window, the system's events gathered for the loop meanwhile
/// (`message_pump`).
const Loading = struct {
    resources: game.xtrabits.loading.Resources,
    /// The flight's HUD resources, opened once a network session's loading screen draws its
    /// roster, whose scoreboard art and fonts the roster table stands in.
    hud: ?*game.hud.Resources = null,
    archive: *const game.bigfile.Hog,
    presenter: *Presenter,
    strings: *const game.language.Language,
    splash: game.xtrabits.loading.Splash,
    /// The player and menu scripts, which draw over the loading screen; null without them.
    scripts: ?*ScriptFrames = null,

    fn close(loading: *Loading) void {
        loading.resources.close();
    }

    /// The size the frames are drawn at.
    fn size(loading: *Loading) [2]u32 {
        return loading.presenter.size();
    }

    /// Draws `frame` and puts it on the window, after the scripts' frame.
    fn show(loading: *Loading, frame: game.xtrabits.loading.Frame) !void {
        loading.presenter.window.drain();
        loading.resources.show(loading.archive.*, frame);
        const pixels = loading.size();
        if (loading.scripts) |scripts| scripts.screenFrame(pixels, null);
        var shown: Shown = .{
            .loading = loading,
            .window = pixels,
            .line = if (frame.line) |id| loading.strings.string(@backingInt(id)) else null,
            .players = frame.players,
            .ready = loading.strings.stringOr(0x145, "READY"),
        };
        try loading.presenter.present(shown.overlay());
    }

    /// A frame's overlay: the loading screen, on the front end's screen fitted to the window, and
    /// what the scripts drew.
    const Shown = struct {
        loading: *Loading,
        window: [2]u32,
        line: ?[]const u8,
        players: []const game.xtrabits.loading.Player = &.{},
        ready: []const u8 = "READY",
        /// The roster rows the table draws, filled from `players` as the overlay draws.
        rows: [16]game.hud.standings.LoadingRow = undefined,

        fn overlay(shown: *Shown) srcore.Overlay {
            return .{ .context = shown, .draw = draw };
        }

        fn draw(context: *anyopaque) Allocator.Error!void {
            const shown: *Shown = @ptrCast(@alignCast(context));
            const resources = &shown.loading.resources;
            const target = shown.loading.presenter.gpu.interface();
            try resources.draw(.{
                .gpa = resources.gpa,
                .target = target,
                .window = shown.window,
                .fonts = .{ .large = &resources.large.font, .small = &resources.small.font },
                .strings = shown.loading.strings,
                .version = version.string,
            }, shown.line);
            if (shown.players.len > 0) {
                const hud_resources = shown.loading.hud;
                const rows = shown.rosterRows();
                const art = if (hud_resources) |held| held.standingsArt(resources.gpa) catch null else null;
                const labels = if (hud_resources) |held|
                    (if (held.standings_font) |*font| font else &held.font)
                else
                    &resources.large.font;
                const pen: game.hud.Pen = .{
                    .art = if (hud_resources) |held| &held.art else undefined,
                    .font = if (hud_resources) |held| &held.font else undefined,
                    .strings = shown.loading.strings,
                    .gpa = resources.gpa,
                    .device = target,
                    .screen = shown.window,
                    .colour = @splat(1),
                    .scale = @as(f32, @floatFromInt(shown.window[1])) / 480.0,
                };
                try game.hud.standings.drawLoading(pen, rows, art, labels, shown.ready);
            }
            if (shown.loading.scripts) |scripts| try scripts.drawUi(target);
        }

        /// The roster rows the loading screen's table draws, built where the frame holds them.
        fn rosterRows(shown: *Shown) []const game.hud.standings.LoadingRow {
            for (shown.players, 0..) |player, at| shown.rows[at] = .{
                .name = player.name,
                .ready = player.ready,
            };
            return shown.rows[0..shown.players.len];
        }
    };
};

/// The editor link (`--editor-link`): the port a mission editor or a script debugger connects to,
/// the link's messages, and the session that works on each mission with them. It mustn't move
/// once opened.
const EditorLink = struct {
    server: platform.link.Server,
    link: engine.link.Link,
    session: game.mission.editor.Session,

    fn open(editor: *EditorLink, gpa: Allocator, io: Io, port: u16) !void {
        try editor.server.start(gpa, io, port);
        editor.link = .init(gpa, editor.server.transport(), game.mission.editor.game, version.string);
        editor.session = .init(&editor.link, io);
        std.log.info("the editor link listens at 127.0.0.1:{d}", .{port});
    }

    fn close(editor: *EditorLink) void {
        editor.session.deinit();
        editor.link.deinit();
        editor.server.stop();
    }
};

/// The mission being played: the file it starts from, and the mission loaded for play, which
/// starts again as each attempt ends, with what each start readies (`game.main.startMission`).
const Play = struct {
    gpa: Allocator,
    /// The number the mission is flown as, and the number of the file it is read from, which a
    /// game mode can set apart (`game.interface.main_menu.Flight.file`). The mods' scripts hear of
    /// the file's name, which picks the scripts a manifest lists under `[Missions]`.
    number: u16,
    file_number: u16,
    /// The names a game mode gives the mission's objectives, if it gives any, and the pilots it
    /// seats in the player's wing.
    objectives: ?*const game.hud.Objectives.Names = null,
    wing: []const game.pilots.Number = &.{},
    /// The mission's file as read, of which each start binds a copy, as the game reads the file
    /// again for each.
    file: []const u8,
    loaded: ?*game.mission.Loaded = null,
    clock: *game.main.Clock,
    tables: *game.create.Stats,
    types: *game.create.library.TypeCache,
    cockpit: *game.main.cockpit.Cockpit,
    display: *game.hud.State,
    /// Whether the attempt is over, the pause menu standing in the debriefing's place.
    over: bool = false,
    /// Whether `WinMain` flies the mission (`main_menu.Flight.byWinMain`), which lands after it.
    winmain_flight: bool = false,
    /// The loading screen each start shows.
    loading: ?*Loading = null,
    /// The campaign the mission is flown in, whose variables each attempt starts from; none
    /// outside it.
    campaign: ?*const game.gameflow.Campaign = null,
    /// The objects and the player, whose ending the mods' scripts hear as a mission ends.
    objects: *game.create.Objects,
    player: *const engine.input.Player,
    /// The pilot the front end set, and the pilot's profile, which each start writes with the
    /// pilot's call sign.
    pilot: *const game.interface.pilot_roster.Pilot,
    pilot_profile: *game.gameflow.ProfileFile,
    /// The player and menu scripts, which hear as each mission starts and ends.
    presentation: ?*scripting.Presentation = null,
    /// What drawing hands the game (`game.main.Handed`), such as a switch of view a script asks for
    /// as the mission ends. The game takes it up before the next mission starts, which resets some
    /// of it, so the game finds it as it would if drawing had written it into the game at once.
    handed: *game.main.Handed,
    /// The radio, whose line playing stops as a mission ends (`letGo`).
    radio: *game.radio.Radio,
    /// The sound, which plays at once what a start or an end asks of it (`sounds`).
    hearing: game.hog_snd.Hearing,
    sounds: *game.hog_snd.commands.Commands,
    /// The seed each start gives the game's random numbers (`game.main.Start.seed`): the one the
    /// options fix (`Options.fixedSeed`), or else the clock's at the start, as the game takes the
    /// time.
    seed: ?u64 = null,
    /// The editor link's session, which works on each mission from its script's start
    /// (`--editor-link`); null where no editor can link.
    editor: ?*game.mission.editor.Session = null,
    io: Io,

    /// Plays what the game asked of the sound (`game.hog_snd.commands.Commands.play`).
    fn playSounds(play: *Play) void {
        play.sounds.play(play.hearing.sound, play.hearing.camera.*);
    }

    /// Starts the mission, letting go of the one before, the loading screen shown first
    /// (`game.xtrabits.loading.missionFrames`).
    fn start(play: *Play, orders: game.aigeneric.Context) !void {
        play.end();
        play.handed.takeUp(orders.world);
        play.over = false;
        var last_frame: ?game.xtrabits.loading.Frame = null;
        if (play.loading) |loading| {
            const frames = game.xtrabits.loading.missionFrames(loading.splash, loading.size()[0], orders.world.objects.simulator.mode);
            for (frames) |frame| try loading.show(frame);
            if (frames.len > 0) last_frame = frames[frames.len - 1];
        }
        play.loaded = try game.main.startMission(play.gpa, .{
            .orders = orders,
            .clock = play.clock,
            .tables = play.tables,
            .types = play.types,
            .cockpit = play.cockpit,
            .display = play.display,
            .campaign = play.campaign,
            .profile = play.pilot_profile,
            .call_sign = play.pilot.call_sign.slice(),
            .file = play.file_number,
            .objectives = play.objectives,
            .wing = play.wing,
            .seed = play.seed orelse clockSeed(play.io),
            .editor = play.editor,
        }, try play.gpa.dupe(u8, play.file), play.number);
        // What the mission's start asked of the sound plays at once: the last mission's sounds end,
        // and a ship that starts in space starts its engine.
        play.playSounds();
        // The textures the mission loaded go up to the GPU while the loading screen's last frame
        // shows again, and the GPU finishes with them, so that none holds up a frame of the mission.
        // Their pixels are let go of here too: with large textures, that takes a while.
        if (play.loading) |loading| if (last_frame) |frame| {
            const gpu = loading.presenter.gpu;
            for (play.types.textures.waiting()) |image| gpu.sendAhead(image);
            try loading.show(frame);
            gpu.finishSending();
            play.types.textures.releaseHeld();
        };
        // The game's ticks count from here, as `mission_run` counts them from where they stand as
        // its loop begins, so that the time the start took, the editor's holds in it among it,
        // passes with none.
        play.clock.skipTo(platform.window.ticks());
        const all = orders.world.objects;
        if (play.presentation) |shown| {
            var file_buffer: [game.winmain.mission_path_size]u8 = undefined;
            shown.missionStarted(game.main.scriptMission(&file_buffer, all, play.number, play.file_number));
        }
        // A launch holds the camera until the ship is out; a ship that does not launch starts in
        // its view at once.
        if (!orders.world.player.viewing.locked) _ = camera.switchView(orders.world, startingView(&all.slots[all.player], orders.world.player.viewing.cockpit_mode), all.player, false, true);
    }

    /// Starts the mission again as an attempt ends, or as RESTART starts it again: outside the
    /// campaign, the kills kept where the ending keeps them, as when the ejected pilot is picked up
    /// by a nanny ship (`gameflow.endMission`). The campaign records its missions only as they end
    /// (`campaignGoesOn`).
    fn again(play: *Play, orders: game.aigeneric.Context) !void {
        if (play.campaign == null) if (play.loaded) |loaded| {
            _ = game.gameflow.endMission(orders.world.player, &loaded.script.variables, play.number, orders.world.objects.campaign_tier, null, &orders.world.objects.wingmen);
        };
        try play.start(orders);
    }

    /// Starts the mission again with the loadout's ship the type `step` on from the player's
    /// (`test_keys.nextShipType`), passing over the types whose models the game lacks; with none
    /// to go to, in the ship it was.
    fn changeShip(play: *Play, orders: game.aigeneric.Context, step: isize) !void {
        const all = orders.world.objects;
        const was: usize = all.slots[all.player].object.type.untwinned().number();
        var candidate = was;
        while (true) {
            candidate = test_keys.nextShipType(candidate, step);
            all.loadout_ships[all.player] = @fromBackingInt(@intCast(candidate));
            try play.start(orders);
            if (all.slots[all.player].type != null or candidate == was) return;
            std.log.warn("ship type {d} is left out: the game has no model for it", .{candidate});
        }
    }

    fn end(play: *Play) void {
        if (play.loaded) |loaded| {
            if (play.presentation) |shown| shown.missionEnded(game.main.scriptOutcome(game.main.displayedEnding(play.objects, play.player), loaded));
            game.main.endMission(play.objects, play.player, loaded);
        }
        play.loaded = null;
    }

    /// What `play_landing_movie` plays after the mission ended as `ending`, by its rating and the
    /// game's variables, where `WinMain` flew it and plays it (`game.winmain.landsAfter`).
    /// `second_part` is mission 25's second part.
    fn landing(play: *Play, ending: game.main.Ending, second_part: bool) ?game.xtrabits.landing.Landing {
        if (!play.winmain_flight) return null;
        const loaded = play.loaded orelse return null;
        if (!game.winmain.landsAfter(ending, play.number, second_part)) return null;
        return game.xtrabits.landing.landing(play.number, second_part, ending, &loaded.script.variables);
    }
};

/// Reads the file of mission `number` as the game does (`game.mission.bind.read`): from a mod, the
/// game's `missions` folder, or `resource.hog`. Mission 0, OpenReliant's sandbox, comes from the
/// copy built into `openreliant` if the game has none.
fn missionFile(io: Io, arena: Allocator, directory: Io.Dir, resources: *const game.bigfile.Hog, number: u16, second_part: bool) ![]const u8 {
    var path_buffer: [game.winmain.mission_path_size]u8 = undefined;
    const path = game.winmain.missionPath(&path_buffer, number, second_part, false);
    if (try game.mission.bind.read(io, arena, directory, resources, path)) |file| {
        // A mod's mission names the ship types, pilots and game variables the mod adds by the
        // numbers its manifest gives them.
        if (file.source == .mod) if (resources.mods.holder(engine.files.leaf(path))) |mod| try game.additions.remapMission(arena, file.image, mod.name);
        return file.image;
    }
    if (number == mission0.number) return mission0.file;
    std.debug.print("openreliant: the game has no mission {d}: {s} isn't in a mod, the missions folder or {s}\n", .{ number, engine.files.leaf(path), game.bigfile.resource_name });
    return error.MissingMission;
}

/// What draws the head-up display over the finished scene: `hud_draw`, given the mission's game.
/// `srcore.render` reaches it where Surrender reaches `hud_draw`, through the overlay it is handed.
const Display = struct {
    resources: game.hud.Resources,
    /// The allocator its resources were loaded in. The display, the pause menu and the scripts
    /// make the images of its shapes and glyphs in it.
    gpa: Allocator,
    /// What it draws into, filled in each frame before the scene is drawn.
    device: srd3d.device.Device,
    screen: [2]u32,
    /// How large the display and the pause menu are drawn, which the settings screen changes.
    ui_scale: game.hud.UiScale,
    /// What the cockpit view shows, which leaves the reticle out of the chase view.
    cockpit_mode: camera.CockpitMode = .cockpit,
    /// Where the line starts that places the marker for a target out of sight.
    edge_line: game.hud.EdgeLine,
    /// The drawn frame's copy of the game, which the display draws: the objects, whose player's
    /// ship it shows, the display's state, the player's record, the clock, the radio, whose window
    /// shows the speaker's face, and the mission's variables, which have what is ready for JUMP
    /// DRIVE (`game.main.Drawn`).
    drawn: *game.main.Drawn,
    multiplayer: bool = false,
    standings_first: ?usize = null,
    chat_line: ?[]const u8 = null,
    network_pause: ?struct {
        view: game.hudoptions.multiplayer.View,
        state: *const game.hudoptions.multiplayer.State,
        fonts: game.interface.canvas.Fonts,
        paging_art: ?*game.hud.Art,
    } = null,
    /// What drawing hands the game (`game.main.Handed`), here what the player aimed at as the
    /// display was drawn.
    handed: *game.main.Handed,
    /// The camera, whose shake shakes the power ball too.
    view: *const camera.Camera,
    /// The speaker's face film as drawing decodes it, following the radio's.
    film: game.hudmovie.Picture,
    /// The game's random numbers (`Random`), which the camera and the display both draw from.
    random: *engine.random.Random,
    /// What drawing keeps of the display from one frame to the next.
    drawing: game.hud.Drawing = .{},
    /// The scene as it was last drawn, which the target is drawn over and the object under the
    /// reticle is found in; null until the first frame.
    sight: ?game.hud.Sight = null,
    /// What the display shows ready for JUMP DRIVE while no mission is loaded: nothing.
    idle: game.hud.Readiness = .{},
    /// The game's strings, which the views without the instruments are named by.
    strings: *const game.language.Language,
    /// The pause menu, which stands in the display's place while the game is paused, the devices
    /// its pointer reads, and the settings its screens change.
    pause_menu: *game.hudoptions.PauseMenu,
    devices: *engine.input.Devices,
    settings: game.hudoptions.Settings,
    /// The player and menu scripts, which draw over the display and the pause menu.
    presentation: ?*scripting.Presentation = null,
    /// Where the mods' displays put the instruments this frame, and which they stand in for, as
    /// the scripts' frame leaves them (`hud.Frame.placements`).
    placements: std.EnumArray(game.hud.Instrument, game.hud.Placement) = .initFill(.{}),
    /// Where they put the instruments' parts (`hud.Frame.parts`).
    parts: std.EnumArray(game.hud.parts.Part, game.hud.parts.Placement) = .initFill(.{}),
    /// The scripting console, which stands in the pause menu's place while it's up.
    console: ?*ScriptConsole = null,

    fn overlay(display: *Display) srcore.Overlay {
        return .{ .context = display, .draw = draw };
    }

    fn draw(context: *anyopaque) Allocator.Error!void {
        const display: *Display = @ptrCast(@alignCast(context));
        return display.drawOverlay();
    }

    /// What Surrender's overlay slot (`sr + 0x88`) holds: the pause menu while paused
    /// (`pause_menu_draw`), and the display otherwise (`hud_draw`), each with what the player and
    /// menu scripts draw over it.
    fn drawOverlay(display: *Display) !void {
        if (display.console) |console| if (console.isUp()) return console.draw(display.device, display.screen, display.strings, .mission);
        if (display.network_pause) |menu| {
            const canvas: game.interface.canvas.Canvas = .{
                .gpa = display.gpa,
                .target = display.device,
                .window = display.screen,
                .share = display.ui_scale.share(),
                .fonts = menu.fonts,
                .strings = display.strings,
                .version = version.string,
            };
            const art = game.hudoptions.multiplayer.Art{
                .menu = &display.resources.art,
                .flight_font = &display.resources.font,
                .scoreboard = if (menu.view == .match) try display.resources.standingsArt(display.gpa) else null,
                .scoreboard_font = if (display.resources.standings_font) |*font| font else &display.resources.font,
                .paging = menu.paging_art,
            };
            try menu.state.draw(menu.view, canvas, art);
            if (display.presentation) |scripts| try scripts.draw(.ui, display.device, null);
            return menu.state.drawPointer(canvas, art);
        }
        if (display.pause_menu.isOpen()) {
            const frame = display.pauseFrame();
            try display.pause_menu.draw(frame);
            if (display.presentation) |scripts| try scripts.draw(.ui, display.device, null);
            return display.pause_menu.drawPointer(frame);
        }
        try display.drawDisplay();
        if (display.presentation) |scripts| {
            try scripts.draw(.hud, display.device, display.sight);
            if (scripts.runtime.registries.selected_screen != null) try scripts.draw(.ui, display.device, null);
        }
    }

    /// What the pause menu draws with this frame.
    fn pauseFrame(display: *Display) game.hudoptions.Frame {
        return .{
            .target = display.device,
            .screen = display.screen,
            .ui_scale = display.ui_scale,
            .art = &display.resources.art,
            .font = &display.resources.font,
            .strings = display.strings,
            .devices = display.devices,
            .settings = display.settings,
            .version = version.string,
            .timer = platform.window.ticks(),
        };
    }

    /// Draws the display from the drawn frame's copy of the game, then hands the game what the
    /// player aimed at as it was drawn, which the game frames take as input with the keys
    /// (`game.hud.State.aim`, `game.main.Handed`).
    fn drawDisplay(display: *Display) !void {
        const drawn = display.drawn;
        try game.hud.draw(&drawn.display, &display.drawing, &display.resources, .{
            .gpa = display.gpa,
            .device = display.device,
            .screen = display.screen,
            .ui_scale = display.ui_scale,
            .sight = display.sight,
            .all = drawn.objects,
            .tag_bomb = drawn.tag_bomb,
            .shadow = drawn.shadow,
            .vampire_roles = drawn.vampire_roles,
            .relay_carrier = drawn.relay_carrier,
            .beacon_snapshot = if (drawn.beacon_snapshot) |*snapshot| snapshot else null,
            .player = &drawn.player,
            .clock = &drawn.clock,
            .last_view = drawn.player.viewing.last,
            .mode = display.cockpit_mode,
            .strings = display.strings,
            .hit_shake = if (display.multiplayer) 0 else display.view.shake_left,
            .multiplayer = display.multiplayer,
            .standings_first = display.standings_first,
            .chat_line = display.chat_line,
            .sound = display.settings.sound,
            .radio = if (drawn.radio) |*on_air| on_air else null,
            .film = &display.film,
            .random = display.random,
            .ready = if (drawn.variables) |*variables| &variables.ready else &display.idle,
            .edge_line = display.edge_line,
            .variables = if (drawn.variables) |*variables| variables else null,
            .placements = display.placements,
            .parts = display.parts,
            .devices = display.devices,
        });
        if (display.multiplayer) {
            display.drawn.display.aim = display.drawing.aim;
        } else {
            display.handed.aim = display.drawing.aim;
        }
    }
};

test {
    _ = NetworkPilot;
    _ = Directory;
    _ = @import("network/lan.zig");
    _ = CoopSave;
    _ = @import("network/wire.zig");
    _ = @import("network/chat_budget.zig");
    _ = @import("network/flight_chat.zig");
    _ = @import("network/rendezvous.zig");
    _ = @import("network/dedicated.zig");
    std.testing.refAllDecls(@This());
}

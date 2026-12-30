//! `C:\lancer\GenILib\interf.cpp`: the loop the front end's screens run in, `interface_run`
//! (`0x004289D0`), which runs the screen of its number until one hands WinMain an outcome.
//!
//! **Unverified:** the file of `interface_run` and of the front end's start-up (`0x004288E0`),
//! which lie after the file's known code and before `interface.cpp`'s; they run the screens rather
//! than being one, so they go with GenILib's.

const std = @import("std");
const Allocator = std.mem.Allocator;

const fat = @import("../../formats/fat.zig");
const layout = @import("../../formats/layout.zig");
const spr = @import("../../formats/spr.zig");
const input = @import("../input.zig");
const profile = @import("../profile.zig");
const game = @import("../game.zig");
const bigfile = game.bigfile;
const hog_snd = game.hog_snd;
const hud = game.hud;
const language = game.language;
const winmain = game.winmain;
const matmanager = game.matmanager;
const interface = game.interface;
const canvas = interface.canvas;
const main_menu = interface.main_menu;
const mod_catalogue = interface.mod_catalogue;
const mod_manager = interface.mod_manager;
const mod_options = interface.mod_options;
const game_modes = interface.game_modes;
const game_options = interface.game_options;
const pilot_roster = interface.pilot_roster;
const saved_games = interface.saved_games;
const settings = interface.settings;
const movie = game.xtrabits.movie;
const device = @import("../surrender/srd3d/device.zig");

pub const ease = @import("interf/ease.zig");
pub const i3d = @import("interf/i3d.zig");

const log = std.log.scoped(.interface);

/// The front end's screens, by the number `interface_run` runs them by (`0x0051DAC4`). Numbers 10
/// and 11 are the multiplayer sessions, and 17 and 18 a session's loadout, each pair the same
/// screen with a flag set or clear (`0x0051D54C`); a number without a screen ends the front end.
pub const Screen = enum(u8) {
    /// The name scripts know these values by.
    pub const script_name = "FrontEndScreen";

    main_menu = 0,
    game_options = 1,
    audio = 3,
    briefing = 7,
    landing_movie = 8,
    pilot_roster = 12,
    saved_games = 13,
    connection = 14,
    video = 15,
    controls = 16,
    /// OpenReliant's mods screen (`mod_manager`), which has no number in the game.
    mods = 100,
    /// The page of options a mod's scripts offer (`mod_options`), which the mods screen opens.
    mod_options = 101,
    /// OpenReliant's game modes screen (`game_modes`), which the main menu's GAME MODES opens.
    game_modes = 102,
    /// OpenReliant's briefing of a game mode, before each of its missions: the mod's screen that
    /// the mode names stands in for it (`Scripted`). Without one, the front end goes straight on to
    /// the mission.
    mode_briefing = 103,
    /// OpenReliant's ending of a game mode, after its last mission: the mod's screen that the mode
    /// names stands in for it. Without one, the front end goes straight on to the main menu.
    mode_ending = 104,
    /// OpenReliant's GET MODS screen (`mod_catalogue`): the catalogue of mods on the web, opened by
    /// the mods screen's GET MODS button. Scripts see the tag's name, so it has American spelling.
    mod_catalog = 105,
    _,

    pub fn format(screen: Screen, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        return layout.formatTagAs(Screen, screen, "screen", writer);
    }
};

/// What the front end ends in, which `interface_run` returns to WinMain.
pub const Outcome = union(enum) {
    join_server: []const u8,
    host_lan: game.interface.Connection.HostChoice.Kind,
    leave_session,
    launch_session,
    new_coop_campaign,
    loaded_coop_campaign,
    lobby_ready: bool,
    remove_lobby_pilot: interface.Connection.Lobby.Admission,
    debrief_choice: game.interface.Connection.DebriefCrew.Choice,
    choose_ship: game.dmscenarios.Fighter,
    choose_team: game.interface.Connection.Lobby.Team,
    team_play: bool,
    arena_option: game.deathmatch.Options.Setting,
    /// The host's choice of who its game is open to.
    open_to: interface.Connection.Lobby.Reach,
    /// The host's click on its invite, which goes to the clipboard.
    copy_invite,
    send_chat: game.chat.Line,
    /// QUIT, answered YES: 3.
    quit,
    /// START GAME: 1, a single-player campaign, which `WinMain` takes into the Reliant's rooms
    /// before the mission of its number (`winmain.CampaignStart`): the first of the campaign's
    /// order, where the game's `campaign_new` sets mission 1. The pilot the roster set flies its
    /// missions (`Interface.pilot`).
    campaign: u16,
    /// A mission to fly without its briefing: the developers' keys' (1, with `skip_briefing` set),
    /// or INSTANT ACTION's, which the main menu flies itself.
    fly: main_menu.Flight,
    /// The developers' briefing of the mission of its number, from its loadout on
    /// (`briefing_from_loadout`): screen 7, whose -1 takes `WinMain` back to the front end's main
    /// menu.
    briefing: u16,
    /// LOAD GAME's saved game loaded: 1, which `WinMain` takes as START GAME's, into the Reliant's
    /// rooms before the loaded campaign's mission (`0x004AA1AB` on).
    loaded,
    /// OpenReliant's: the game mode of this place in `Context.modes`, which PLAY on the game modes
    /// screen starts.
    game_mode: u8,
    /// OpenReliant's: the next mission of the game mode that runs, which its briefing flies.
    mode_mission,
    /// OpenReliant's: the game mode that runs left from its briefing or its ending, for the screen
    /// the front end now shows.
    mode_left,
};

/// OpenReliant's: the mods' screens that stand in for the front end's own (the scripts'
/// `ui.replace_screen`, [#560](https://github.com/OpenReliant/openreliant/issues/560)). While one
/// stands in for the screen shown, the front end runs and draws it in place of its own, over the
/// screen's background, with the pointer over it, and goes where it asks (`Request`).
///
/// **Improvement:** the original's menus are its own alone.
pub const Scripted = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// Whether a mod's screen stands in for `screen`.
        replaces: *const fn (context: *anyopaque, screen: Screen) bool,
        /// Shows the mod's screen that stands in for `screen`, or none.
        show: *const fn (context: *anyopaque, screen: ?Screen) void,
        /// What the mod's screen shown has asked for since the last pass, if anything.
        take: *const fn (context: *anyopaque) ?Request,
    };

    fn replaces(scripted: Scripted, screen: Screen) bool {
        return scripted.vtable.replaces(scripted.context, screen);
    }

    fn show(scripted: Scripted, screen: ?Screen) void {
        scripted.vtable.show(scripted.context, screen);
    }

    fn take(scripted: Scripted) ?Request {
        return scripted.vtable.take(scripted.context);
    }
};

/// Where a mod's screen asks the front end to go.
pub const Request = union(enum) {
    /// To one of the front end's screens, or the mod's screen that stands in for it.
    go: Screen,
    /// Into the game mode of this place in `Context.modes`.
    game_mode: u8,
    /// From a game mode's briefing, on to its next mission.
    launch_mission,
    /// Out of the game.
    quit,
};

/// The sprite set `name` of `archive`, read as `file`, with the mods' pictures that replace its
/// shapes, and its cut-short shapes logged (`hud.warnCutShort`).
fn openShapes(gpa: Allocator, archive: bigfile.Hog, file: []const u8, name: []const u8) !hud.Art {
    const set = try spr.Sprite.parse(file);
    hud.warnCutShort(set, name);
    return .init(gpa, set, null, .of(archive.mods, name));
}

/// What the front end draws with, which it opens as it starts and frees as it ends: the fonts its
/// start-up opens (`interface_init`, `0x004288E0`), the developers' font the display opens
/// (`font_01`), the dialog's shapes and ABOUT STARLANCER's box's, which `about_box` reads as it
/// opens (`0x0042A556`); and the shown screen's shapes (`interface_shapes`, `0x0051D60C`) and
/// background, which a screen reads as it starts and frees as it leaves (`show`).
pub const Resources = struct {
    gpa: Allocator,
    archive: bigfile.Hog,
    files: std.EnumArray(File, []u8),
    large: hud.FontFile,
    small: hud.FontFile,
    developer: hud.FontFile,
    dialog: hud.Art,
    about: hud.Art,
    /// The screen whose shapes and background are read, its shapes, and the file they are read
    /// from.
    screen: ?Screen = null,
    shapes: ?hud.Art = null,
    shapes_file: []u8 = &.{},
    background: matmanager.Background = .{},
    fighter_pictures: ?canvas.Shapes = null,
    tried_fighter_pictures: bool = false,
    paging_shapes: ?canvas.Shapes = null,
    tried_paging_shapes: bool = false,
    itac_strings: language.Language = .{ .strings = &.{} },
    outlines: ?*hud.outline.Outlines = null,
    debrief_background: matmanager.Background = .{},
    lobby_background: matmanager.Background = .{},
    tried_lobby_background: bool = false,
    original_look: bool = false,
    multiplayer_help_font: ?hud.FontFile = null,
    multiplayer_help_shapes: ?canvas.Shapes = null,
    tried_multiplayer_help: bool = false,
    debrief_large: ?hud.FontFile = null,
    debrief_small: ?hud.FontFile = null,
    debrief_shapes: ?canvas.Shapes = null,
    tried_debrief: bool = false,

    /// The files it reads, which the dialogs' shapes are made of.
    pub const File = enum { dialog, about };

    const names = std.EnumArray(File, []const u8).init(.{
        .dialog = interface.dialog.shapes_name,
        .about = interface.in_game_options.about_shapes_name,
    });

    /// Opens what the front end draws with, its fonts with the outline fonts of `outlines` that
    /// stand in for them, and the main menu's shapes and background.
    pub fn open(gpa: Allocator, archive: bigfile.Hog, outlines: ?*hud.outline.Outlines) !Resources {
        var large: hud.FontFile = try .open(gpa, archive, hud.large_menu_font, outlines);
        errdefer large.deinit(gpa);
        var small: hud.FontFile = try .open(gpa, archive, hud.small_menu_font, outlines);
        errdefer small.deinit(gpa);
        var developer: hud.FontFile = try .open(gpa, archive, main_menu.developer_font_name, outlines);
        errdefer developer.deinit(gpa);
        var files: std.EnumArray(File, []u8) = undefined;
        var read: usize = 0;
        errdefer for (files.values[0..read]) |file| gpa.free(file);
        for (&files.values, names.values) |*file, name| {
            file.* = try archive.readFile(gpa, name);
            read += 1;
        }
        var resources: Resources = .{
            .gpa = gpa,
            .archive = archive,
            .files = files,
            .large = large,
            .small = small,
            .developer = developer,
            .outlines = outlines,
            .dialog = try openShapes(gpa, archive, files.get(.dialog), names.get(.dialog)),
            .about = undefined,
        };
        errdefer resources.dialog.deinit(gpa);
        resources.about = try openShapes(gpa, archive, files.get(.about), names.get(.about));
        errdefer resources.about.deinit(gpa);
        try resources.show(.main_menu);
        return resources;
    }

    /// Reads the shapes and the background of `screen`, where it has its own, in place of the
    /// last screen's.
    pub fn show(resources: *Resources, screen: Screen) !void {
        if (resources.screen == screen) return;
        const shown = screenFiles(screen) orelse return;
        const gpa = resources.gpa;
        const file = try resources.archive.readFile(gpa, shown.shapes);
        errdefer gpa.free(file);
        var art = try openShapes(gpa, resources.archive, file, shown.shapes);
        errdefer art.deinit(gpa);
        try resources.background.set(gpa, resources.archive, shown.background);
        resources.dropShapes();
        resources.shapes = art;
        resources.shapes_file = file;
        resources.screen = screen;
        if (screen == .connection and !resources.tried_fighter_pictures) {
            resources.tried_fighter_pictures = true;
            resources.fighter_pictures = canvas.Shapes.read(gpa, &resources.archive, game.itac.fighters.pictures_name);
        }
    }

    /// The settings arrow pair can also page a list on another screen.
    pub fn pagingArt(resources: *Resources) ?*hud.Art {
        if (!resources.tried_paging_shapes) {
            resources.paging_shapes = canvas.Shapes.read(resources.gpa, &resources.archive, settings.shapes_name);
            resources.tried_paging_shapes = true;
        }
        return if (resources.paging_shapes) |*loaded| &loaded.art else null;
    }

    fn drawMultiplayerHelp(resources: *Resources, drawn: canvas.Canvas, state: game.itac.tooltips.Tooltips, shown: ?game.itac.tooltips.Tooltip) canvas.Error!void {
        const tip = shown orelse return;
        if (!resources.tried_multiplayer_help) {
            resources.tried_multiplayer_help = true;
            resources.multiplayer_help_font = .read(resources.gpa, resources.archive, game.itac.tooltips.font_name, resources.outlines);
            resources.multiplayer_help_shapes = canvas.Shapes.read(resources.gpa, &resources.archive, game.itac.shapes_name);
        }
        if (resources.multiplayer_help_font) |*font| {
            if (resources.multiplayer_help_shapes) |*shapes| {
                try state.draw(drawn, &font.font, shapes, drawn.strings.source().words(tip.ref()));
            }
        }
    }

    /// The separate co-op debrief uses the installed ITAC fonts and mpdebr backdrop
    /// (multiplayer_debriefing, 0x004297B8 to 0x00429863).
    fn debriefResources(resources: *Resources) void {
        if (resources.tried_debrief) return;
        resources.tried_debrief = true;
        resources.debrief_background.show(resources.gpa, resources.archive, "mpdebr.tga");
        resources.debrief_shapes = canvas.Shapes.read(resources.gpa, &resources.archive, "interface\\mpdebr.spr");
        resources.debrief_large = .read(resources.gpa, resources.archive, game.itac.large_font_name, resources.outlines);
        resources.debrief_small = .read(resources.gpa, resources.archive, game.itac.small_font_name, resources.outlines);
    }

    fn dropShapes(resources: *Resources) void {
        if (resources.shapes) |*art| art.deinit(resources.gpa);
        resources.gpa.free(resources.shapes_file);
        resources.shapes = null;
        resources.shapes_file = &.{};
        resources.screen = null;
    }

    pub fn close(resources: *Resources) void {
        const gpa = resources.gpa;
        resources.background.deinit(gpa);
        resources.debrief_background.deinit(gpa);
        resources.lobby_background.deinit(gpa);
        if (resources.multiplayer_help_font) |*font| font.deinit(gpa);
        if (resources.multiplayer_help_shapes) |*shapes| shapes.deinit(gpa);
        if (resources.debrief_large) |*font| font.deinit(gpa);
        if (resources.debrief_small) |*font| font.deinit(gpa);
        if (resources.debrief_shapes) |*art| art.deinit(gpa);
        resources.dropShapes();
        resources.dialog.deinit(gpa);
        resources.about.deinit(gpa);
        if (resources.fighter_pictures) |*pictures| pictures.deinit(gpa);
        if (resources.paging_shapes) |*paging| paging.deinit(gpa);
        inline for (.{ &resources.large, &resources.small, &resources.developer }) |font| font.deinit(gpa);
        for (resources.files.values) |file| gpa.free(file);
    }
};

/// The shapes and the background of each screen ported.
fn screenFiles(screen: Screen) ?struct { shapes: []const u8, background: []const u8 } {
    return switch (screen) {
        .connection => .{ .shapes = interface.Connection.shapes, .background = interface.Connection.background },
        .main_menu => .{ .shapes = main_menu.shapes_name, .background = main_menu.background_name },
        .game_options => .{ .shapes = game_options.shapes_name, .background = game_options.background_name },
        .audio => .{ .shapes = settings.shapes_name, .background = settings.opening(.game_options, .audio).?.background },
        .controls => .{ .shapes = settings.shapes_name, .background = settings.opening(.game_options, .controls).?.background },
        .video => .{ .shapes = settings.shapes_name, .background = settings.opening(.game_options, .video).?.background },
        .mods, .mod_options, .mod_catalog => .{ .shapes = settings.shapes_name, .background = mod_manager.opening.background },
        .game_modes, .mode_briefing, .mode_ending => .{ .shapes = settings.shapes_name, .background = game_modes.opening.background },
        .pilot_roster => .{ .shapes = pilot_roster.shapes_name, .background = pilot_roster.background_name },
        .saved_games => .{ .shapes = saved_games.shapes_name, .background = saved_games.opening(.roster).background },
        else => null,
    };
}

/// What a frame of the front end reads and plays through.
pub const Context = struct {
    devices: *input.Devices,
    strings: language.Language = .{ .strings = &.{} },
    /// The characters typed into the window.
    typed: *winmain.Typed,
    /// The window's size in pixels.
    window: [2]u32,
    /// The timer's ticks since the last frame.
    elapsed: i32,
    sound: ?*hog_snd.Sound = null,
    /// `bank_stdsmp`.
    bank: ?fat.Bank = null,
    /// What the front end draws with, whose shown screen's shapes and background a screen reads
    /// as it is entered; none reads nothing.
    resources: ?*Resources = null,
    /// `starlancer.ini`, which keeps the roster's call signs and the settings; none leaves them
    /// unsaved, and the settings screen shut.
    settings: ?*profile.File = null,
    /// The pilot's profile, which the roster writes with the call sign; none leaves it.
    pilot_profile: ?*game.gameflow.ProfileFile = null,
    /// OpenReliant's own options, which the settings screen shows; none shows them as they come.
    own: ?settings.Own = null,
    /// The game's video settings, which the settings screen changes; none leaves them as they are.
    video: ?settings.Video = null,
    /// The saved games LOAD GAME lists, and the game it loads into; none leaves LOAD GAME on the
    /// roster.
    saves: ?saved_games.Saves = null,
    coop_saves: ?saved_games.Saves = null,
    /// The mods OpenReliant started with and where to find them again, which the mods screen lists
    /// and orders; none leaves the screen shut.
    mods: ?mod_manager.Source = null,
    /// The game modes the mods' scripts registered, which GAME MODES lists; none leaves it off the
    /// main menu.
    modes: []const game_modes.Mode = &.{},
    /// The mods' screens that stand in for the front end's own; none leaves the front end its own.
    scripted: ?Scripted = null,
    /// OpenReliant's: the newer release the main menu shows the player, if any.
    release: ?main_menu.Release = null,
};

/// The front end's state, which the game keeps in globals.
pub const Interface = struct {
    screen: Screen = .main_menu,
    loading_pilot: bool = false,
    /// The screen whose entering has run.
    entered: ?Screen = null,
    using_renderer: bool = false,
    pointer: canvas.Pointer = .{},
    main_menu: main_menu.MainMenu = .{},
    game_options: game_options.GameOptions = .{},
    settings: settings.Settings = .{},
    mod_manager: mod_manager.ModManager = .{},
    mod_options: mod_options.ModOptions = .{},
    mod_catalogue: mod_catalogue.ModCatalogue = .{},
    /// Whether the GET MODS screen installed a mod. The mods screen then rereads the `mods` folder
    /// when it is entered.
    mods_installed: bool = false,
    connection: interface.Connection = .{},
    game_modes: game_modes.GameModes = .{},
    /// The screen a mod's screen stands in for, while it is shown (`Scripted`).
    scripted_shown: ?Screen = null,
    /// The mod the mods screen has opened the options of, while they are shown.
    options_of: []const u8 = "",
    /// The id of the mod the mods screen had chosen as it opened GET MODS, which GET MODS chooses
    /// as it is entered; none once it has.
    catalogue_of: ?[]const u8 = null,
    pilot_roster: pilot_roster.Roster = .{},
    saved_games: saved_games.SavedGames = .{},
    save_source: saved_games.From = .roster,
    /// The pilot the roster sets, which every mission the front end starts is flown by.
    pilot: pilot_roster.Pilot = .{},
    /// The timer's ticks since the front end began, which the saved games' cursor blinks by, and
    /// the settings screen's list scrolls by.
    ticks: u32 = 0,
    /// The pointer's button, which the shown screen takes only once the press held as it was
    /// entered has come up.
    press: input.FreshPress = .{},
    /// The movie a screen plays as it leads to another (`play_bink_movie_no_clear`), which the
    /// driver plays before the next frame (`game.xtrabits.movie`).
    movie: ?[]const u8 = null,

    /// Frees what the screens keep for the whole run, such as the mods' thumbnails and the catalogue.
    pub fn deinit(front: *Interface) void {
        front.mod_manager.deinit();
        front.mod_catalogue.deinit();
    }

    /// A frame of `interface_run`: the shown screen entered where it has just been chosen, the
    /// pointer brought up to date (`interface_pointer_update`), then the screen's frame. Returns
    /// what the front end ends in, once it does.
    ///
    /// **Fix:** a screen takes no press until the button held as it was entered comes up. The
    /// movie between two screens gives the press that chose the second time to end; where the
    /// transitions are off, the game lets it go on to what lies under the pointer on the new
    /// screen.
    pub fn frame(front: *Interface, context: Context) ?Outcome {
        front.ticks +%= @intCast(@max(context.elapsed, 0));
        front.enterShown(context);
        const nav = &context.devices.navigation;
        const focus = nav.native();
        const skin = nav.panel;
        if (focus != null) nav.hint = .{};
        var pointer: canvas.Pointer = .{};
        if (skin == null) {
            front.pointer.update(&context.devices.mouse, context.window, canvas.fitted, context.elapsed);
            pointer = front.pointer;
            pointer.down = front.press.pressed(front.pointer.down);
        }
        const mode_screen = front.screen == .mode_briefing or front.screen == .mode_ending;
        if (skin) |panel| {
            if (mode_screen) panel.hide() else front.hideScripted(context);
        }
        if (context.scripted) |scripted| {
            if ((skin == null or mode_screen) and scripted.replaces(front.screen)) {
                // Let the skin draw its prompts and real pointer while the
                // registered screen owns the layout and handles selection.
                if (skin != null) nav.hint = .{};
                if (front.scripted_shown != front.screen) {
                    scripted.show(front.screen);
                    front.scripted_shown = front.screen;
                }
                return front.requested(scripted.take() orelse return null, context);
            }
            if (front.scripted_shown != null) {
                scripted.show(null);
                front.scripted_shown = null;
            }
        }
        switch (front.screen) {
            .main_menu => {
                const choice = front.main_menu.frame(.{
                    .panel = skin,
                    .focus = focus,
                    .pointer = pointer,
                    .keyboard = &context.devices.keyboard,
                    .sound = context.sound,
                    .bank = context.bank,
                    .game_modes = context.modes.len > 0,
                    .release = context.release,
                }) orelse return null;
                return switch (choice) {
                    .quit => .quit,
                    .fly => |flight| .{ .fly = flight },
                    .briefing => |mission| .{ .briefing = mission },
                    // On the way into SINGLE PLAYER, the wing's pilots start again
                    // (`campaign_pilots_reset`, `0x0042910A`).
                    .pilot_roster, .load_game => {
                        front.loading_pilot = choice == .load_game;
                        if (context.saves) |saves| saves.game.wingmen.reset();
                        front.transition(.pilot_roster, movie.main_to_single);
                        return null;
                    },
                    .instant_action => .{ .fly = main_menu.instant_action },
                    .game_modes => {
                        front.screen = .game_modes;
                        return null;
                    },
                    .game_options => {
                        front.transition(.game_options, movie.main_to_options);
                        return null;
                    },
                    .connection => {
                        front.screen = .connection;
                        return null;
                    },
                };
            },
            .connection => {
                if (front.connection.lobby) |*lobby| {
                    lobby.caret.update(front.ticks);
                    const uncovered = !lobby.mode_open and !lobby.team_open and front.connection.ship_picker == null and front.connection.quit_prompt == null;
                    lobby.updateHelp(if (uncovered) pointer.at else null, front.ticks);
                    if (uncovered) if (context.resources) |resources| {
                        lobby.scrollDescription(pointer, &resources.small.font, context.strings);
                    };
                }
                if (front.connection.debrief) |*debrief| {
                    if (context.resources) |resources| {
                        resources.debriefResources();
                        const font = if (resources.debrief_small) |*file| &file.font else &resources.small.font;
                        debrief.updateText(font, pointer, front.ticks);
                    }
                }
                const result = if (skin) |p|
                    front.connection.presentMenu(p, context.strings.source())
                else
                    front.connection.navigate(pointer, &context.devices.keyboard, context.typed, context.window, if (nav.owner == .pad) focus else null);
                front.connection.updateHelp(context.strings.source(), pointer.at, context.window, front.ticks);
                const action = result orelse return null;
                switch (action) {
                    .join => |target| return .{ .join_server = target },
                    .host_lan => |kind| return .{ .host_lan = kind },
                    .quit => return .quit,
                    .leave_session => return .leave_session,
                    .launch_session => return .launch_session,
                    .new_campaign => return .new_coop_campaign,
                    .load_campaign, .save_campaign => {
                        if (context.coop_saves == null) return null;
                        front.save_source = if (action == .load_campaign) .coop_lobby else .coop_debrief;
                        front.screen = .saved_games;
                        return null;
                    },
                    .lobby_ready => |ready| return .{ .lobby_ready = ready },
                    .remove_lobby_pilot => |pilot| return .{ .remove_lobby_pilot = pilot },
                    .debrief_choice => |choice| return .{ .debrief_choice = choice },
                    .send_chat => |line| return .{ .send_chat = line },
                    .choose_ship => |ship| return .{ .choose_ship = ship },
                    .choose_team => |team| return .{ .choose_team = team },
                    .team_play => |enabled| return .{ .team_play = enabled },
                    .arena_option => |setting| return .{ .arena_option = setting },
                    .open_to => |reach| return .{ .open_to = reach },
                    .copy_invite => return .copy_invite,
                    .back => {
                        front.screen = .main_menu;
                        return null;
                    },
                }
            },
            .game_options => {
                const choice = (if (skin) |panel|
                    front.game_options.presentMenu(panel, context.mods != null)
                else
                    front.game_options.navigate(pointer, &context.devices.keyboard, focus, !nav.config.enabled or context.mods != null)) orelse return null;
                switch (choice) {
                    .main_menu => {
                        front.transition(.main_menu, game_options.to_main_menu);
                    },
                    .quit => return .quit,
                    .settings => |tab| if (context.settings != null) {
                        front.transition(screenOf(tab), settings.opening(.game_options, tab).?.movie);
                    },
                    .mods => if (context.settings != null and context.mods != null) {
                        front.transition(.mods, mod_manager.opening.movie);
                    },
                }
                return null;
            },
            .mods => {
                const mods = context.mods orelse return front.backToOptions();
                const settings_file = context.settings orelse return front.backToOptions();
                const args = modsContext(front, context, settings_file, mods, pointer);
                const left = (if (skin) |p|
                    front.mod_manager.presentMenu(p, args)
                else
                    front.mod_manager.frame(args)) orelse return null;
                switch (left) {
                    .end => |end| front.leaveToMenus(end, context),
                    .options => |mod| {
                        front.options_of = mod;
                        front.screen = .mod_options;
                    },
                    .catalogue => |chosen| {
                        front.catalogue_of = chosen;
                        front.screen = .mod_catalog;
                    },
                }
                return null;
            },
            .mod_catalog => {
                const mods = context.mods orelse return front.backToOptions();
                const settings_file = context.settings orelse return front.backToOptions();
                const args = catalogueContext(front, context, settings_file, mods, pointer);
                const left = (if (skin) |p|
                    front.mod_catalogue.presentMenu(p, args, context.strings.source())
                else
                    front.mod_catalogue.frame(args)) orelse return null;
                switch (left) {
                    // Back to the mods screen, with no movie in between. It rereads the `mods` folder
                    // if a mod was installed.
                    .mods => |outcome| {
                        front.mods_installed = outcome.installed;
                        front.screen = .mods;
                    },
                    .main_menu => front.leaveToMenus(.main_menu, context),
                }
                return null;
            },
            .mod_options => {
                const mods = context.mods orelse return front.backToOptions();
                const args = optionsContext(front, context, mods, pointer);
                const end = (if (skin) |p|
                    front.mod_options.presentMenu(p, args, context.strings.source())
                else
                    front.mod_options.frame(args)) orelse return null;
                switch (end) {
                    // Back to the mods screen as it was left, with no movie between.
                    .back, .continue_mission => {
                        front.screen = .mods;
                        front.entered = .mods;
                    },
                    .main_menu => front.leaveToMenus(end, context),
                }
                return null;
            },
            .game_modes => {
                const left = (if (skin) |panel|
                    front.game_modes.presentMenu(panel, context.strings.source())
                else
                    front.game_modes.frame(modesContext(front, context, pointer))) orelse return null;
                switch (left) {
                    .main_menu => front.screen = .main_menu,
                    .play => |mode| {
                        front.leave(context);
                        front.screen = .main_menu;
                        return .{ .game_mode = mode };
                    },
                }
                return null;
            },
            .audio, .controls, .video => {
                const settings_file = context.settings orelse {
                    front.screen = .game_options;
                    return null;
                };
                const end = front.settings.frame(settingsContext(front, &context, settings_file, pointer)) orelse return null;
                front.leaveToMenus(end, context);
                return null;
            },
            .pilot_roster => {
                const roster: pilot_roster.Context = .{
                    .focus = focus,
                    .pointer = pointer,
                    .keyboard = &context.devices.keyboard,
                    .typed = context.typed,
                    .elapsed = context.elapsed,
                    .small = if (context.resources) |resources| &resources.small.font else null,
                    .pilot = &front.pilot,
                    .settings = context.settings,
                    .pilot_profile = context.pilot_profile,
                };
                const choice = (if (skin) |panel|
                    front.pilot_roster.presentMenu(roster, panel, front.loading_pilot, context.saves != null)
                else
                    front.pilot_roster.frame(roster)) orelse return null;
                switch (choice) {
                    .main_menu => {
                        front.transition(.main_menu, movie.single_to_main);
                    },
                    .saved_games => if (context.saves != null) {
                        front.save_source = .roster;
                        front.transition(.saved_games, saved_games.opening(.roster).movie);
                    },
                    // START GAME starts a campaign, whose wing's pilots start again
                    // (`campaign_pilots_reset`, `0x00430AB4`).
                    .start_game => {
                        if (context.saves) |saves| saves.game.wingmen.reset();
                        front.leave(context);
                        return .{ .campaign = game.gameflow.campaignOrder().first() };
                    },
                    .quit => return .quit,
                }
                return null;
            },
            .saved_games => {
                const source = front.save_source;
                const saves = (if (source.cooperative()) context.coop_saves else context.saves) orelse {
                    front.screen = if (source.cooperative()) .connection else .pilot_roster;
                    return null;
                };
                if ((source == .coop_debrief and front.connection.debrief == null) or
                    (source == .coop_lobby and front.connection.lobby == null))
                {
                    front.saved_games.cancel(saves);
                    front.screen = .connection;
                    return null;
                }
                const saved_context = savesContext(front, context, saves, pointer);
                const end = (if (skin) |p| front.saved_games.presentMenu(saved_context, p) else front.saved_games.frame(saved_context)) orelse return null;
                if (source.cooperative()) {
                    front.screen = .connection;
                    switch (end) {
                        .back => {},
                        .main_menu => {
                            front.screen = .main_menu;
                            return .leave_session;
                        },
                        .quit => return .quit,
                        .done => if (source == .coop_lobby) return .loaded_coop_campaign,
                    }
                    return null;
                }
                if (skin == null) front.movie = saved_games.leavingMovie(.load, .roster, end);
                switch (end) {
                    .back => front.screen = .pilot_roster,
                    .main_menu => front.screen = .main_menu,
                    .quit => return .quit,
                    .done => {
                        front.leave(context);
                        return .loaded;
                    },
                }
                return null;
            },
            // No mod's screen briefs the player, so the mission follows at once.
            .mode_briefing => {
                front.leave(context);
                return .mode_mission;
            },
            // No mod's screen ends the mode, so the main menu follows at once.
            .mode_ending => {
                front.screen = .main_menu;
                return .mode_left;
            },
            else => {
                log.info("{f} is not ported yet", .{front.screen});
                front.screen = .main_menu;
                return null;
            },
        }
    }

    /// Native transition movies belong to the original artwork.
    fn transition(front: *Interface, screen: Screen, clip: ?[]const u8) void {
        front.screen = screen;
        front.movie = if (front.using_renderer) null else clip;
    }

    /// Goes where a mod's screen asks: to one of the front end's screens, which can be shown, into
    /// a game mode, from a game mode's briefing on to its mission, or out of the game. Going to
    /// another screen from a game mode's briefing or its ending leaves the mode. What can't be done
    /// is left undone, which the log says.
    fn requested(front: *Interface, request: Request, context: Context) ?Outcome {
        const briefing = front.screen == .mode_briefing;
        const in_mode = briefing or front.screen == .mode_ending;
        switch (request) {
            .go => |screen| {
                if (!front.shows(screen, context)) {
                    log.warn("a mod's screen asks for {f}, which can't be shown", .{screen});
                    return null;
                }
                front.screen = screen;
                return if (in_mode) .mode_left else null;
            },
            .game_mode => |mode| {
                if (mode >= context.modes.len) return null;
                if (in_mode) {
                    log.warn("a game mode's briefing or ending can't start another game mode", .{});
                    return null;
                }
                front.hideScripted(context);
                front.leave(context);
                return .{ .game_mode = mode };
            },
            .launch_mission => {
                if (!briefing) {
                    log.warn("a mod's screen asks for a game mode's mission outside its briefing", .{});
                    return null;
                }
                front.hideScripted(context);
                front.leave(context);
                return .mode_mission;
            },
            .quit => {
                front.hideScripted(context);
                return .quit;
            },
        }
    }

    /// Whether the front end can show `screen` with `context`: one it has ported, with what it
    /// reads.
    fn shows(front: *const Interface, screen: Screen, context: Context) bool {
        _ = front;
        return switch (screen) {
            .main_menu, .game_options, .connection, .pilot_roster => true,
            .audio, .controls, .video => context.settings != null,
            .mods, .mod_options => context.settings != null and context.mods != null,
            .mod_catalog => context.settings != null and context.mods != null and game.bigfile.catalogue.Repositories.of(context.settings.?.profile).any(),
            .saved_games => context.saves != null,
            .game_modes => context.modes.len > 0,
            .briefing, .landing_movie, .mode_briefing, .mode_ending, _ => false,
        };
    }

    /// Release the registered screen before leaving or playing its movie.
    pub fn hideScripted(front: *Interface, context: Context) void {
        if (front.scripted_shown == null) return;
        if (context.scripted) |scripted| scripted.show(null);
        front.scripted_shown = null;
    }

    /// The shown screen entered where it has not been yet, as a pass begins, and as the driver does
    /// before it draws a screen a transition's movie or a mission's end has just led to, so that
    /// its first frame is drawn with its own shapes and background.
    pub fn enterShown(front: *Interface, context: Context) void {
        // A reload or failed renderer may return the same screen to the
        // original menu. Reopen its resources before drawing that screen.
        const renderer = context.devices.navigation.panel != null;
        if (front.using_renderer != renderer) {
            front.using_renderer = renderer;
            if (!renderer) front.settings.controls.endWait(context.devices);
            front.enter(context);
        } else if (front.entered != front.screen) front.enter(context);
    }

    /// Enters the shown screen, as each screen does before its loop, leaving the last: its shapes
    /// and background read where the front end's resources are given, and the press held then
    /// not taken.
    fn enter(front: *Interface, context: Context) void {
        front.leave(context);
        front.press = .{};
        switch (front.screen) {
            .main_menu => {
                front.main_menu.enter(if (!context.devices.navigation.config.enabled) &front.pointer else null, context.sound);
                if (context.pilot_profile) |pilot_profile| pilot_profile.open(&front.pilot.call_sign);
            },
            .connection => {
                context.typed.clear();
                front.connection.message = .none;
                front.connection.editing = true;
                front.connection.host_choice = null;
                front.connection.ship_picker = null;
            },
            .game_options => front.game_options = .{},
            .audio => if (context.settings) |settings_file| front.settings.enter(.game_options, .audio, settingsContext(front, &context, settings_file, front.pointer)),
            .controls => if (context.settings) |settings_file| front.settings.enter(.game_options, .controls, settingsContext(front, &context, settings_file, front.pointer)),
            .video => if (context.settings) |settings_file| front.settings.enter(.game_options, .video, settingsContext(front, &context, settings_file, front.pointer)),
            .mods => if (context.settings) |settings_file| if (context.mods) |mods| {
                const mods_context = modsContext(front, context, settings_file, mods, front.pointer);
                front.mod_manager.enter(mods_context);
                // Rereads the mods folder, like REFRESH does, to list the mods GET MODS installed.
                if (front.mods_installed) front.mod_manager.refresh(mods_context) catch |err| log.warn("the mods folder can't be read again: {s}", .{@errorName(err)});
                front.mods_installed = false;
            },
            .mod_catalog => if (context.settings) |settings_file| if (context.mods) |mods| {
                front.mod_catalogue.enter(catalogueContext(front, context, settings_file, mods, front.pointer));
                // On the mod the mods screen had chosen, where the catalogue lists it.
                if (front.catalogue_of) |chosen| front.mod_catalogue.chooseMod(chosen);
                front.catalogue_of = null;
            },
            .mod_options => if (context.mods) |mods| {
                const shown = front.mod_options.enter(front.options_of, optionsContext(front, context, mods, front.pointer));
                if (!shown) front.screen = .mods;
            },
            .pilot_roster => {
                front.pilot_roster.enter(context.typed, &front.pilot);
                if (context.devices.navigation.panel != null) {
                    front.pilot_roster.typing = false;
                    front.pilot.difficulty = .medium;
                }
            },
            .game_modes => front.game_modes.enter(modesContext(front, context, front.pointer)),
            .saved_games => {
                const source = front.save_source;
                if (if (source.cooperative()) context.coop_saves else context.saves) |saves| {
                    front.saved_games.enter(if (source == .coop_debrief) .save else .load, source, savesContext(front, context, saves, front.pointer));
                }
            },
            else => {},
        }
        if (context.devices.navigation.panel == null) if (context.resources) |resources| resources.show(front.screen) catch |err| {
            log.warn("{f}'s shapes and background are left out: {s}", .{ front.screen, @errorName(err) });
        };
        if (context.devices.navigation.panel == null and front.screen == .saved_games and front.save_source.cooperative()) {
            if (context.resources) |resources| resources.background.show(resources.gpa, resources.archive, saved_games.opening(front.save_source).background);
        }
        front.entered = front.screen;
    }

    /// Ends the settings screen or the mods screen, which GAME OPTIONS opened, as `end` says: back to
    /// GAME OPTIONS or on to the main menu, after the movie that leads there.
    fn leaveToMenus(front: *Interface, end: settings.End, context: Context) void {
        if (context.devices.navigation.panel == null) front.movie = settings.leavingMovie(.game_options, end);
        front.screen = switch (end) {
            .back, .continue_mission => .game_options,
            .main_menu => .main_menu,
        };
    }

    /// Goes back to GAME OPTIONS from a screen that has nothing to show, and so no frame to give.
    fn backToOptions(front: *Interface) ?Outcome {
        front.screen = .game_options;
        return null;
    }

    /// Leaves the screen entered, as it ends its loop.
    fn leave(front: *Interface, context: Context) void {
        if (front.entered == .pilot_roster) pilot_roster.Roster.leave(context.typed);
        // The mods screen keeps what REFRESH opened while a mod's options or the catalogue are shown,
        // and frees it when any of the three is left for another screen.
        const to_own = front.entered == .mods and (front.screen == .mod_options or front.screen == .mod_catalog);
        if ((front.entered == .mods or front.entered == .mod_options or front.entered == .mod_catalog) and !to_own) front.mod_manager.release();
        front.entered = null;
    }

    /// Whether the front end takes text as it is typed: while the roster's call sign is, or a saved
    /// game's name.
    pub fn takesText(front: *const Interface) bool {
        return switch (front.screen) {
            .pilot_roster => front.pilot_roster.typing,
            .connection => front.connection.takesText(),
            .saved_games => front.saved_games.takesText(),
            .mod_options => front.mod_options.takesText(),
            else => false,
        };
    }

    /// Comes back to the front end's main menu, as a mission started from it ends, or the campaign
    /// is left (`interface_screen` 0, `0x004A982C`).
    pub fn back(front: *Interface) void {
        front.screen = .main_menu;
        front.entered = null;
    }

    /// Comes to the briefing of the game mode that runs, before its next mission.
    pub fn brief(front: *Interface) void {
        front.screen = .mode_briefing;
        front.entered = null;
    }

    /// Comes to the ending of the game mode that runs, after its last mission.
    pub fn ending(front: *Interface) void {
        front.screen = .mode_ending;
        front.entered = null;
    }

    /// The front end's frame as its render hook draws it (`sr + 0x88`): the background behind all,
    /// then the shown screen, the settings screen's of `shown`, with OpenReliant's `version` in the
    /// window's corner where there is one (`canvas.Canvas.drawVersion`).
    pub fn draw(front: Interface, resources: *Resources, target: device.Device, window: [2]u32, strings: *const language.Language, shown: settings.Shown, version: ?[]const u8) canvas.Error!void {
        var drawn: canvas.Canvas = .{
            .gpa = resources.gpa,
            .target = target,
            .window = window,
            .fonts = .{ .large = &resources.large.font, .small = &resources.small.font },
            .strings = strings,
            .original_look = resources.original_look,
            .version = version,
        };
        var background = &resources.background;
        if (front.screen == .connection and front.connection.debrief != null) {
            resources.debriefResources();
            if (resources.debrief_background.image != null) background = &resources.debrief_background;
            if (resources.debrief_large) |*file| drawn.fonts.large = &file.font;
            if (resources.debrief_small) |*file| drawn.fonts.small = &file.font;
        } else if (front.screen == .connection and front.connection.lobby != null) {
            // Both multiplayer_sessions_screen (0x0043CA50) and session_loadout_screen
            // (0x0044B950) load this picture.
            if (!resources.tried_lobby_background) {
                resources.tried_lobby_background = true;
                resources.lobby_background.show(resources.gpa, resources.archive, "interface\\mulfade.tga");
            }
            if (resources.lobby_background.image != null) background = &resources.lobby_background;
        }
        if (background.image) |*picture| drawn.fill(picture);
        const art = if (resources.shapes) |*shapes| shapes else return;
        // A mod's screen stands in for the screen's own, drawn by its scripts over this.
        if (front.scripted_shown != null) return;
        switch (front.screen) {
            .main_menu => try front.main_menu.draw(drawn, art, &resources.dialog, &resources.developer.font),
            .connection => {
                if (front.connection.debrief) |*debrief| {
                    const stock = if (resources.debrief_shapes) |*shapes| &shapes.art else null;
                    try debrief.draw(drawn, &resources.small.font, stock);
                } else {
                    try front.connection.draw(drawn, art, &resources.dialog, if (front.connection.lobby != null) resources.pagingArt() else null, .{
                        .pictures = if (resources.fighter_pictures) |*pictures| pictures else null,
                        .strings = resources.itac_strings,
                    }, front.ticks);
                    if (front.connection.lobby) |*lobby| {
                        if (!lobby.mode_open and !lobby.team_open and front.connection.ship_picker == null and front.connection.quit_prompt == null)
                            try resources.drawMultiplayerHelp(drawn, lobby.help, lobby.shown_help);
                    } else if (front.connection.ship_picker == null and front.connection.quit_prompt == null) {
                        try resources.drawMultiplayerHelp(drawn, front.connection.help, front.connection.shown_help);
                    }
                    try drawn.drawVersion();
                }
            },
            .game_options => try front.game_options.draw(drawn, art, &resources.dialog, &resources.about),
            .audio, .controls, .video => try front.settings.draw(drawn, art, &resources.dialog, shown),
            .mods => try front.mod_manager.draw(drawn, art),
            .mod_options => try front.mod_options.draw(drawn, art),
            .mod_catalog => try front.mod_catalogue.draw(drawn, art),
            .game_modes => try front.game_modes.draw(drawn, art),
            .pilot_roster => try front.pilot_roster.draw(drawn, art, &resources.dialog, front.pilot),
            .saved_games => try front.saved_games.draw(drawn, art, &resources.dialog, front.pilot.call_sign.slice()),
            else => {},
        }
    }

    /// Whether the front end shows a screen, which `draw` draws, or a mod's screen in its place.
    fn showsScreen(front: Interface) bool {
        if (front.scripted_shown != null) return true;
        return switch (front.screen) {
            .main_menu, .connection, .game_options, .audio, .controls, .video, .mods, .mod_options, .mod_catalog, .game_modes, .pilot_roster, .saved_games => true,
            else => false,
        };
    }

    /// The pointer over the screen shown, its own or a mod's, which each of the front end's screens
    /// draws last. The front end draws it after the scripts' drawing, so that it stays on top
    /// (`canvas.Canvas.drawPointer`).
    pub fn drawPointer(front: Interface, resources: *Resources, target: device.Device, window: [2]u32, strings: *const language.Language) canvas.Error!void {
        if (!front.showsScreen()) return;
        const is_debrief = front.screen == .connection and front.connection.debrief != null and resources.debrief_shapes != null;
        const art = if (is_debrief)
            &resources.debrief_shapes.?.art
        else if (resources.shapes) |*shapes|
            shapes
        else
            return;
        const previous_palette = art.global;
        if (is_debrief) art.global = art.set.paletteAt(1);
        defer art.global = previous_palette;
        const drawn: canvas.Canvas = .{
            .gpa = resources.gpa,
            .target = target,
            .window = window,
            .fonts = .{ .large = &resources.large.font, .small = &resources.small.font },
            .strings = strings,
        };
        try drawn.drawPointer(art, front.pointer);
    }
};

/// What a pass of the settings screen reads, with the pointer at `pointer`.
fn settingsContext(front: *const Interface, context: *const Context, settings_file: *profile.File, pointer: canvas.Pointer) settings.Context {
    return .{ .pointer = pointer, .devices = context.devices, .settings_file = settings_file, .ticks = front.ticks, .sound = context.sound, .own = context.own, .video = context.video, .window = context.window, .text = context.strings.source() };
}

/// What a pass of the mods screen reads, with the pointer at `pointer`.
fn modsContext(front: *Interface, context: Context, settings_file: *profile.File, source: mod_manager.Source, pointer: canvas.Pointer) mod_manager.Context {
    // The mods screen reads the catalogue through the GET MODS screen, where CHECK FOR UPDATES is
    // on; without OpenReliant's options, as in the tests, it reads nothing from the web.
    const update_check = if (context.own) |own| own.display().chosen.update_check else false;
    return .{ .focus = context.devices.navigation.native(), .pointer = pointer, .keyboard = &context.devices.keyboard, .settings_file = settings_file, .ticks = front.ticks, .source = source, .catalogue = &front.mod_catalogue, .update_check = update_check, .window = context.window };
}

/// What a pass of the GET MODS screen reads, with the pointer at `pointer`.
fn catalogueContext(front: *const Interface, context: Context, settings_file: *profile.File, source: mod_manager.Source, pointer: canvas.Pointer) mod_catalogue.Context {
    return .{ .focus = context.devices.navigation.native(), .pointer = pointer, .keyboard = &context.devices.keyboard, .settings_file = settings_file, .ticks = front.ticks, .source = source, .window = context.window };
}

/// What a pass of the game modes screen reads, with the pointer at `pointer`.
fn modesContext(front: *const Interface, context: Context, pointer: canvas.Pointer) game_modes.Context {
    return .{ .focus = context.devices.navigation.native(), .pointer = pointer, .keyboard = &context.devices.keyboard, .ticks = front.ticks, .modes = context.modes, .window = context.window };
}

/// What a pass of a mod's options reads, with the pointer at `pointer`.
fn optionsContext(front: *const Interface, context: Context, source: mod_manager.Source, pointer: canvas.Pointer) mod_options.Context {
    return .{ .focus = context.devices.navigation.native(), .pointer = pointer, .keyboard = &context.devices.keyboard, .typed = context.typed, .ticks = front.ticks, .pages = source.pages, .window = context.window };
}

/// The screen of the settings screen's `tab`, the game's screen for it.
fn screenOf(tab: settings.Tab) Screen {
    return switch (tab) {
        .audio => .audio,
        .controls => .controls,
        .video => .video,
    };
}

/// What a pass of the saved games reads, with the pointer at `pointer`.
fn savesContext(front: *const Interface, context: Context, saves: saved_games.Saves, pointer: canvas.Pointer) saved_games.Context {
    return .{ .focus = context.devices.navigation.native(), .pointer = pointer, .keyboard = &context.devices.keyboard, .typed = context.typed, .ticks = front.ticks, .saves = saves };
}

test "the front end's first choices" {
    var devices: input.Devices = .{};
    var typed: winmain.Typed = .{};
    var front: Interface = .{};
    const context: Context = .{ .devices = &devices, .typed = &typed, .window = .{ 640, 480 }, .elapsed = 1 };
    // SINGLE PLAYER opens the pilot roster, whose call sign takes what is typed. The press held
    // from the main menu picks nothing there, so the typing goes on.
    devices.mouse.at = .{ 100.0 / 640.0, 200.0 / 480.0 };
    _ = front.frame(context);
    devices.mouse.buttons.left = true;
    try std.testing.expectEqual(null, front.frame(context));
    try std.testing.expectEqual(Screen.pilot_roster, front.screen);
    // The roster is entered before its first frame is drawn, as its movie ends.
    try std.testing.expectEqual(Screen.main_menu, front.entered);
    front.enterShown(context);
    try std.testing.expectEqual(Screen.pilot_roster, front.entered);
    _ = front.frame(context);
    _ = front.frame(context);
    try std.testing.expect(front.takesText() and typed.file_names);
    devices.mouse.buttons.left = false;
    _ = front.frame(context);
    // MAIN MENU leads back, and the characters typed are no longer refused. Held on, the press
    // does not go on to INSTANT ACTION, which stands where MAIN MENU did.
    devices.mouse.at = .{ 310.0 / 640.0, 445.0 / 480.0 };
    devices.mouse.buttons.left = true;
    _ = front.frame(context);
    try std.testing.expectEqual(null, front.frame(context));
    try std.testing.expectEqual(Screen.main_menu, front.screen);
    try std.testing.expect(!typed.file_names);
    devices.mouse.buttons.left = false;
    _ = front.frame(context);
    // GAME OPTIONS leads to its menu, after its movie.
    devices.mouse.at = .{ 500.0 / 640.0, 300.0 / 480.0 };
    devices.mouse.buttons.left = true;
    try std.testing.expectEqual(null, front.frame(context));
    try std.testing.expectEqual(Screen.game_options, front.screen);
    try std.testing.expectEqualStrings(movie.main_to_options, front.movie.?);
    front.movie = null;
    // Escape leads back.
    devices.mouse.buttons.left = false;
    devices.keyboard.down[input.scan.escape] = true;
    _ = front.frame(context);
    try std.testing.expectEqual(Screen.main_menu, front.screen);
    devices.keyboard.down[input.scan.escape] = false;
    devices.keyboard.read();
    _ = front.frame(context);
    devices.mouse.buttons.left = true;
    // INSTANT ACTION flies mission 29 in the simulator.
    devices.mouse.at = .{ 310.0 / 640.0, 450.0 / 480.0 };
    try std.testing.expectEqual(main_menu.instant_action, front.frame(context).?.fly);
}

test "LOAD GAME opens the saved games, where there are saves to list" {
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    var devices: input.Devices = .{};
    var typed: winmain.Typed = .{};
    var front: Interface = .{ .screen = .pilot_roster };
    var campaign: game.gameflow.Campaign = .begin();
    var player: input.Player = .{};
    var tier: u2 = 0;
    var saved: @import("../interface/loadout/loadout.zig").Saved = .{};
    var wingmen: game.pilots.Wingmen = .{};
    const strings: language.Language = .{ .strings = &.{} };
    var context: Context = .{ .devices = &devices, .typed = &typed, .window = .{ 640, 480 }, .elapsed = 1 };
    const click = struct {
        fn at(on: *Interface, with: Context, x: f32, y: f32) ?Outcome {
            with.devices.mouse.at = .{ x / 640.0, y / 480.0 };
            with.devices.mouse.buttons.left = false;
            _ = on.frame(with);
            with.devices.mouse.buttons.left = true;
            return on.frame(with);
        }
    }.at;
    // Without the saved games to list, LOAD GAME stays on the roster.
    try std.testing.expectEqual(null, click(&front, context, 450, 305));
    try std.testing.expectEqual(Screen.pilot_roster, front.screen);
    // With them, it leads to the saved games after the roster's movie, loading, with none found.
    context.saves = .{
        .gpa = std.testing.allocator,
        .folder = .{ .io = std.testing.io, .dir = tmp.dir },
        .game = .{ .campaign = &campaign, .player = &player, .tier = &tier, .pilot = &front.pilot, .saved = &saved, .wingmen = &wingmen },
        .strings = &strings,
    };
    try std.testing.expectEqual(null, click(&front, context, 450, 305));
    try std.testing.expectEqual(Screen.saved_games, front.screen);
    try std.testing.expectEqualStrings(saved_games.opening(.roster).movie.?, front.movie.?);
    front.movie = null;
    front.enterShown(context);
    try std.testing.expectEqual(saved_games.Mode.load, front.saved_games.mode);
    try std.testing.expectEqual(0, front.saved_games.scrolled.count);
    // BACK goes back to the roster, after its movie.
    try std.testing.expectEqual(null, click(&front, context, 300, 428));
    try std.testing.expectEqual(Screen.pilot_roster, front.screen);
    try std.testing.expectEqualStrings("interface\\sinfade2.bik", front.movie.?);
}

test {
    std.testing.refAllDecls(@This());
}

test Screen {
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("pilot_roster", try std.mem.print(&buffer, "{f}", .{Screen.pilot_roster}));
    try std.testing.expectEqualStrings("screen 10", try std.mem.print(&buffer, "{f}", .{@as(Screen, @fromBackingInt(10))}));
}

test "a mod's screen stands in for the front end's own, and goes where it asks" {
    // Scripts whose screen stands in for the main menu, and asks for each request in turn.
    const Stand = struct {
        shown: ?Screen = null,
        asked: ?Request = null,

        fn scripted(stand: *@This()) Scripted {
            return .{ .context = stand, .vtable = &.{ .replaces = replaces, .show = show, .take = take } };
        }

        fn from(context: *anyopaque) *@This() {
            return @ptrCast(@alignCast(context));
        }

        fn replaces(_: *anyopaque, screen: Screen) bool {
            return screen == .main_menu or screen == .mode_briefing or screen == .mode_ending;
        }

        fn show(context: *anyopaque, screen: ?Screen) void {
            from(context).shown = screen;
        }

        fn take(context: *anyopaque) ?Request {
            const stand = from(context);
            defer stand.asked = null;
            return stand.asked;
        }
    };
    var stand: Stand = .{};
    var devices: input.Devices = .{};
    var typed: winmain.Typed = .{};
    var front: Interface = .{};
    const modes = [_]game_modes.Mode{.{ .label = "ARENA", .mod = "arena", .missions = 1 }};
    const context: Context = .{ .devices = &devices, .typed = &typed, .window = .{ 640, 480 }, .elapsed = 1, .scripted = stand.scripted(), .modes = &modes };
    // The main menu's own items take nothing: the mod's screen is shown in its place.
    devices.mouse.at = .{ 100.0 / 640.0, 200.0 / 480.0 };
    devices.mouse.buttons.left = true;
    try std.testing.expectEqual(null, front.frame(context));
    try std.testing.expectEqual(Screen.main_menu, front.screen);
    try std.testing.expectEqual(Screen.main_menu, stand.shown.?);
    // It goes to a screen that can be shown, and not one that can't.
    stand.asked = .{ .go = .landing_movie };
    _ = front.frame(context);
    try std.testing.expectEqual(Screen.main_menu, front.screen);
    stand.asked = .{ .go = .game_options };
    _ = front.frame(context);
    try std.testing.expectEqual(Screen.game_options, front.screen);
    // Off the main menu, the front end's own screen runs, and the mod's is taken away.
    _ = front.frame(context);
    try std.testing.expectEqual(null, stand.shown);
    // Back on it, a game mode, and quitting.
    front.screen = .main_menu;
    _ = front.frame(context);
    stand.asked = .{ .game_mode = 0 };
    try std.testing.expectEqual(Outcome{ .game_mode = 0 }, front.frame(context).?);
    front.screen = .main_menu;
    _ = front.frame(context);
    stand.asked = .quit;
    try std.testing.expectEqual(Outcome.quit, front.frame(context).?);
    // A game mode's mission is flown only from its briefing.
    front.screen = .main_menu;
    _ = front.frame(context);
    stand.asked = .launch_mission;
    try std.testing.expectEqual(null, front.frame(context));
    front.brief();
    _ = front.frame(context);
    try std.testing.expectEqual(Screen.mode_briefing, stand.shown.?);
    stand.asked = .launch_mission;
    try std.testing.expectEqual(Outcome.mode_mission, front.frame(context).?);
    try std.testing.expectEqual(null, stand.shown);
    // Going to another screen from the briefing leaves the mode, and the briefing can't start
    // another.
    front.brief();
    _ = front.frame(context);
    stand.asked = .{ .game_mode = 0 };
    try std.testing.expectEqual(null, front.frame(context));
    stand.asked = .{ .go = .main_menu };
    try std.testing.expectEqual(Outcome.mode_left, front.frame(context).?);
    try std.testing.expectEqual(Screen.main_menu, front.screen);
    // The ending leaves the mode for the main menu, and flies no mission.
    front.ending();
    _ = front.frame(context);
    try std.testing.expectEqual(Screen.mode_ending, stand.shown.?);
    stand.asked = .launch_mission;
    try std.testing.expectEqual(null, front.frame(context));
    stand.asked = .{ .go = .main_menu };
    try std.testing.expectEqual(Outcome.mode_left, front.frame(context).?);
    try std.testing.expectEqual(Screen.main_menu, front.screen);
}

test "without a mod's screen, a game mode's briefing goes straight on to the mission" {
    var devices: input.Devices = .{};
    var typed: winmain.Typed = .{};
    var front: Interface = .{};
    front.brief();
    try std.testing.expectEqual(Outcome.mode_mission, front.frame(.{ .devices = &devices, .typed = &typed, .window = .{ 640, 480 }, .elapsed = 1 }).?);
    // And its ending to the main menu, leaving the mode.
    front.ending();
    try std.testing.expectEqual(Outcome.mode_left, front.frame(.{ .devices = &devices, .typed = &typed, .window = .{ 640, 480 }, .elapsed = 1 }).?);
    try std.testing.expectEqual(Screen.main_menu, front.screen);
}

test "back from GET MODS, the mods screen rereads the mods folder when a mod was installed" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "mods/alpha");
    var mods: game.bigfile.Mods = try .open(gpa, io, tmp.dir, null);
    defer mods.close(gpa);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    // The settings file names no repository, so the GET MODS screen reads nothing from the web.
    var settings_file: profile.File = .{ .arena = arena.allocator(), .profile = .{ .text = "[OpenReliantModRepositories]\n" } };
    var recorder: mod_options.Recorder = .{ .mod = "", .kept = .{ .page = .{ .title = .{ .words = "" }, .rows = &.{} } } };
    var devices: input.Devices = .{};
    var typed: winmain.Typed = .{};
    var front: Interface = .{ .screen = .mod_catalog };
    defer front.deinit();
    const context: Context = .{
        .devices = &devices,
        .typed = &typed,
        .window = .{ 640, 480 },
        .elapsed = 1,
        .settings = &settings_file,
        .mods = .{ .loaded = &mods, .gpa = gpa, .io = io, .game = tmp.dir, .version = null, .pages = recorder.pages() },
    };
    front.enterShown(context);
    try std.testing.expectEqual(Screen.mod_catalog, front.entered);
    // Escape leaves for the mods screen, telling it that a mod was installed meanwhile.
    front.mod_catalogue.installed_any = true;
    devices.keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(null, front.frame(context));
    try std.testing.expectEqual(Screen.mods, front.screen);
    try std.testing.expect(front.mods_installed);
    devices.keyboard.down[input.scan.escape] = false;
    devices.keyboard.read();
    // Entered, the mods screen lists the mod added since OpenReliant started, as REFRESH would.
    try tmp.dir.createDirPath(io, "mods/beta");
    front.enterShown(context);
    try std.testing.expectEqual(Screen.mods, front.entered);
    try std.testing.expectEqual(2, front.mod_manager.count);
    try std.testing.expect(!front.mods_installed);
    // Back from GET MODS without an install, it lists the mods OpenReliant started with.
    front.screen = .mod_catalog;
    front.enterShown(context);
    devices.keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(null, front.frame(context));
    try std.testing.expectEqual(Screen.mods, front.screen);
    try std.testing.expect(!front.mods_installed);
    front.enterShown(context);
    try std.testing.expectEqual(1, front.mod_manager.count);
}

test "replacement menu drives transitions without movies, routes campaigns, and keeps instant action" {
    var panel: input.menu.Panel = .{ .allocator = std.testing.allocator };
    defer panel.reset();
    const p = &panel;
    var devices: input.Devices = .{};
    devices.navigation.panel = p;
    var typed: winmain.Typed = .{};
    var state: Interface = .{};
    defer state.deinit();
    const ctx: Context = .{ .devices = &devices, .typed = &typed, .window = .{ 800, 600 }, .elapsed = 1 };
    _ = state.frame(ctx);
    try std.testing.expect(p.select("new", .accept, null));
    _ = state.frame(ctx);
    _ = state.frame(ctx);
    try std.testing.expectEqual(Screen.pilot_roster, state.screen);
    try std.testing.expectEqual(null, state.movie);
    try std.testing.expect(p.select("name", .accept, "MIRAGE"));
    _ = state.frame(ctx);
    try std.testing.expectEqualStrings("MIRAGE", state.pilot.call_sign.slice());
    try std.testing.expect(p.select("difficulty", .right, null));
    _ = state.frame(ctx);
    try std.testing.expectEqual(.hard, state.pilot.difficulty);
    try std.testing.expect(p.select("start", .accept, null));
    try std.testing.expect(state.frame(ctx).? == .campaign);
    _ = state.frame(ctx);
    try std.testing.expect(p.select(null, .back, null));
    _ = state.frame(ctx);
    _ = state.frame(ctx);
    try std.testing.expect(p.select("options", .accept, null));
    _ = state.frame(ctx);
    _ = state.frame(ctx);
    try std.testing.expectEqual(Screen.game_options, state.screen);
    try std.testing.expectEqual(null, state.movie);
    try std.testing.expect(p.select(null, .back, null));
    _ = state.frame(ctx);
    _ = state.frame(ctx);
    try std.testing.expect(p.select("instant", .accept, null));
    try std.testing.expectEqual(main_menu.instant_action.mission, state.frame(ctx).?.fly.mission);
}

test "native selection opens the original controls screen without pointer input" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var file: profile.File = .{ .arena = arena.allocator(), .profile = .empty };
    var devices: input.Devices = .{};
    const nav = &devices.navigation;
    nav.* = .{ .config = .{ .enabled = true }, .owner = .pad, .context = .menu };
    var typed: winmain.Typed = .{};
    var front: Interface = .{};
    defer front.deinit();
    const ctx: Context = .{ .devices = &devices, .typed = &typed, .window = .{ 800, 600 }, .elapsed = 1, .settings = &file };
    const at = devices.mouse.at;
    nav.action = .right;
    _ = front.frame(ctx);
    _ = front.frame(ctx);
    nav.action = .accept;
    _ = front.frame(ctx);
    try std.testing.expectEqual(Screen.game_options, front.screen);
    try std.testing.expectEqualStrings(movie.main_to_options, front.movie.?);
    front.movie = null;
    nav.action = .right;
    _ = front.frame(ctx);
    nav.action = .accept;
    _ = front.frame(ctx);
    try std.testing.expectEqual(Screen.controls, front.screen);
    try std.testing.expectEqual(at, devices.mouse.at);
    try std.testing.expect(!devices.mouse.buttons.left and !nav.pointerVisible());
}

test "both presentations use the roster list and the same difficulty cycle" {
    var panel: input.menu.Panel = .{ .allocator = std.testing.allocator };
    defer panel.reset();
    var devices: input.Devices = .{};
    devices.navigation.panel = &panel;
    var typed: winmain.Typed = .{};
    var front: Interface = .{};
    defer front.deinit();
    const ctx: Context = .{ .devices = &devices, .typed = &typed, .window = .{ 800, 600 }, .elapsed = 1 };
    _ = front.frame(ctx);
    try std.testing.expect(panel.select("new", .accept, null));
    _ = front.frame(ctx);
    _ = front.frame(ctx);
    try std.testing.expect(panel.select("name", .accept, "RAVEN"));
    _ = front.frame(ctx);
    try std.testing.expectEqualStrings("RAVEN", front.pilot_roster.list.names[0].slice());
    for (0..3) |_| {
        try std.testing.expect(panel.select("difficulty", .left, null));
        _ = front.frame(ctx);
    }
    try std.testing.expectEqual(.medium, front.pilot.difficulty);
    try std.testing.expect(panel.select("back", .accept, null));
    _ = front.frame(ctx);
    _ = front.frame(ctx);
    try std.testing.expect(panel.select("load", .accept, null));
    _ = front.frame(ctx);
    _ = front.frame(ctx);
    try std.testing.expectEqualStrings("load", panel.view(0).?.id);
    try std.testing.expect(!panel.select("start", .accept, null));
    try std.testing.expect(panel.select("roster", .accept, null));
    _ = front.frame(ctx);
    _ = front.frame(ctx);
    try std.testing.expect(panel.select("name0", .accept, null));
    _ = front.frame(ctx);
    try std.testing.expectEqualStrings("RAVEN", front.pilot.call_sign.slice());
    try std.testing.expectEqual(null, front.movie);
}

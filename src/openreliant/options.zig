//! What `openreliant` takes on its command line: its options, the help page that lists them, and
//! how they are read.

const std = @import("std");

const openreliant = @import("openreliant");
const platform = @import("platform");
const HdrLevels = platform.gpu.Settings.HdrLevels;
const engine = openreliant.engine;
const game = engine.game;
const camera = game.camera;
const FrameSize = engine.surrender.srd3d.device.FrameSize;
const help = @import("help.zig");
const version = @import("version");

/// Everything `openreliant` takes on its command line, in the order the help page lists them.
pub const Arg = enum {
    @"--original",
    @"--mission",
    @"--ship",
    @"--view",
    @"--difficulty",
    @"--music",
    @"--no-pause-menu",
    @"--skip-launch",
    @"--part",
    @"--watch",
    @"--watch-from",
    @"--fullscreen",
    @"--size",
    @"--fps",
    @"--no-vsync",
    @"--fov",
    @"--ui-scale",
    @"--16-bit",
    @"--msaa",
    @"--filter",
    @"--no-bloom",
    @"--no-volumetric-light",
    @"--no-hdr",
    @"--hdr-white",
    @"--hdr-peak",
    @"--no-dither",
    @"--no-pixel-lighting",
    @"--gamma-space",
    @"--no-materials",
    @"--shadows",
    @"--no-cockpit-shadows",
    @"--no-smooth-motion",
    @"--few-shot-lights",
    @"--baked-lights",
    @"--launch-steam",
    @"--bitmap-fonts",
    @"--uncompressed-textures",
    @"--no-mod-effects",
    @"--hrtf",
    @"--no-hrtf",
    @"--no-reverb",
    @"--no-compressor",
    @"--no-sound",
    @"--no-mods",
    @"--prompt-family",
    @"--confirm-position",
    @"--mods",
    @"--no-intro",
    @"--developer-mode",
    @"--editor-link",
    @"--editor-link-port",
    @"--no-update-check",
    @"--screenshot",
    @"--screenshot-ticks",
    @"--seed",
    @"--version",
    @"--help",

    /// The value it takes, as the help page shows it, or null for none.
    fn value(arg: Arg) ?[]const u8 {
        return docs.get(arg).value;
    }
};

/// The help page's sections, in order.
const Section = enum {
    original,
    mission,
    display,
    graphics,
    sound,
    other,

    fn title(section: Section) []const u8 {
        return switch (section) {
            .original => "The original",
            .mission => "The mission",
            .display => "Display",
            .graphics => "Graphics",
            .sound => "Sound",
            .other => "Other",
        };
    }
};

/// What the help page says of an option: its section, the value it takes, and what it does.
const Doc = struct {
    section: Section,
    value: ?[]const u8 = null,
    /// Another name for it, shown before it.
    alias: ?[]const u8 = null,
    text: []const u8,
};

/// Every option's help, which the compiler holds to having one for each.
const docs: std.enums.EnumArray(Arg, Doc) = .init(.{
    .@"--original" = .{ .section = .original, .text = "the original's look and sound: 16-bit colour, one sample a pixel, bilinear filtering, lighting each vertex, light worked out on encoded colours, no material maps, no shadows, motion that moves on with the game's ticks, a launching ship a frame behind the retainer that lowers it, lights from the latest shots only, muzzle flashes that light nothing and none from the turrets, a jump's flare that lights nothing, the force feedback's own effects only, a blow shaking the camera only while the controller rumbles, an explosion's debris lit by every light, its fireballs, rings, particles and burning bits as few, plain and brief as the original's, the Uber Explode as coarse, unlit and tied to the frame rate as the original's, a damaged ship's smoke as even as the original's, the shields' bubbles as coarse as the original's, the tractor beams as thin as the original's, the hangar's beacons falling short of the launching ship, a ship landing on the Reliant tilted as it came, its tube's door left open, the planets' atmospheres as coarse and fleeting as the original's and their terminators as hard, the Ice Field's rocks drawn only near the middle of the view, the bombardment of Titan in mission 25 unseen, the loading screen's picture picked by the screen's width, the movies drawn at their size in the middle of the screen with Bink's blocks and its colour in steps of two pixels, the gates' tunnels as coarse as the original's, the ride through the worm rumbling the more often the higher the frame rate, the sun and its lens flares from their small textures and the sun's glow going out at once behind what hides it, the stars shining right up to the sun, the levels of detail changing as near as the original's, the marker for a target out of sight placed as the original misplaces it, a missile's sound left where it was launched, the player's own jump-in sound unheard after a long jump, the radio's lines cut flat at their loudest and heard dry, Enriquez's last word in the briefing as loud as its recording, the loadout's ships and missiles solid, the interface's text in the game's bitmap fonts, and the sound mixed plainly in stereo" },
    .@"--mission" = .{ .section = .mission, .value = "<number>", .text = "start this mission right away instead of opening the main menu. The number is the one in the mission's file name, mission<number>.dte, loaded from a mod, the game's missions folder or resource.hog. Mission 0 is OpenReliant's sandbox, which is built into openreliant for games without a mission 0" },
    .@"--ship" = .{ .section = .mission, .value = "<type>", .text = "the ship type to fly, by its number in shipstats.bin or its name, such as predator or a mod's teapot:teapot, in place of the loadout screen's choice, with its default missiles; the mission's own by default" },
    .@"--view" = .{ .section = .mission, .value = "<0|1|2>", .text = "the view it starts in, as the game's settings keep it: 0 the cockpit; 1 the chase view; 2 no cockpit. The settings' own by default, which the settings screen's VIDEO changes" },
    .@"--difficulty" = .{ .section = .mission, .value = "<easy|medium|hard>", .text = "the game's difficulty: how hard hits land on your ship, and shots on the enemy. By default, as in the game, medium with --mission, where a new campaign's starts, and easy in the main menu until SET GAME DIFFICULTY sets it" },
    .@"--music" = .{ .section = .mission, .value = "<file>", .text = "a piece from the game's music folder to play from the start, until the mission's script plays its own; none by default" },
    .@"--no-pause-menu" = .{ .section = .mission, .text = "with --mission, fly the mission again as soon as it ends, where it otherwise ends in the game's pause menu" },
    .@"--skip-launch" = .{ .section = .mission, .text = "with --mission, play the player's launch through without drawing it, so that the mission shows from the moment the ship is out; --screenshot-ticks count from there" },
    .@"--part" = .{ .section = .mission, .value = "<name|number>", .text = "with --mission, run this part of the mission's script once the player's launch is over, as a trigger would; by its number, or its name or a piece of it in any case, as sltool dte parts lists them. Give it again for more parts, up to 8, which run in the order given" },
    .@"--watch" = .{ .section = .mission, .value = "<name|number>", .text = "with --mission, watch this ship of the mission once the player's launch is over and the ship is there, from a place beside it that moves with it; by its number, or its name or a piece of it in any case, as sltool dte ships lists them" },
    .@"--watch-from" = .{ .section = .mission, .value = "<x,y,z>", .text = "where --watch watches from, in the ship's own axes, in multiples of its size: x to its right, y down and z ahead; 1,-0.5,2.5 by default, ahead of it, to its right and above" },
    .@"--fullscreen" = .{ .section = .display, .text = "fill the display; Alt and Enter switch while playing" },
    .@"--size" = .{ .section = .display, .value = "<width>x<height>|<percent>%", .text = "draw frames of this size in pixels whatever the window's, which shows them scaled, as for a screenshot larger than the display; or a share of the window's own, such as 50%, to draw faster; the window's own by default" },
    .@"--fps" = .{ .section = .display, .value = "<rate>", .text = "frames a second at most; without vsync, the display's rate by default; 0 for no limit" },
    .@"--no-vsync" = .{ .section = .display, .text = "draw without waiting for the display" },
    .@"--fov" = .{ .section = .display, .value = "<degrees>", .text = std.fmt.comptimePrint("how far the views you fly in see up and down, from {d} to {d} degrees; the original's, about {d}, by default. A wider window shows more at the sides", .{ camera.least_field_of_view, camera.most_field_of_view, @round(camera.original_field_of_view) }) },
    .@"--ui-scale" = .{ .section = .display, .value = "<percent>", .text = std.fmt.comptimePrint("how large the display and the pause menu are drawn, from {d} to {d} percent of the size the menus are drawn at; {d} by default, the original's size at 800 by 600", .{ game.hud.UiScale.least, game.hud.UiScale.most, (game.hud.UiScale{}).percent }) },
    .@"--16-bit" = .{ .section = .graphics, .text = "16-bit colour, dithered" },
    .@"--msaa" = .{ .section = .graphics, .value = "<1|2|4|8>", .text = "samples a pixel, for smooth edges; 4 by default" },
    .@"--filter" = .{ .section = .graphics, .value = "<original|trilinear|crisp>", .text = "how textures are filtered; crisp by default" },
    .@"--no-bloom" = .{ .section = .graphics, .text = "draw without the bloom around bright things" },
    .@"--no-volumetric-light" = .{ .section = .graphics, .text = "draw without the sun's light between the ships: its shafts behind hulls, its glare and the glow of dust" },
    .@"--no-hdr" = .{ .section = .graphics, .text = "keep highlights at white on a display in HDR, rather than brighter" },
    .@"--hdr-white" = .{ .section = .graphics, .value = "<nits>|system", .text = std.fmt.comptimePrint("how bright white is in HDR, from {d} to {d} nits, or the system's, the default; not on macOS", .{ HdrLevels.white_range[0], HdrLevels.white_range[1] }) },
    .@"--hdr-peak" = .{ .section = .graphics, .value = "<nits>|system", .text = std.fmt.comptimePrint("how bright highlights go in HDR, from {d} to {d} nits, or by default as bright as the system says the display goes, up to 1000; not on macOS", .{ HdrLevels.peak_range[0], HdrLevels.peak_range[1] }) },
    .@"--no-dither" = .{ .section = .graphics, .text = "draw 32-bit colour without dithering" },
    .@"--no-pixel-lighting" = .{ .section = .graphics, .text = "light each vertex rather than each pixel, as the original does" },
    .@"--gamma-space" = .{ .section = .graphics, .text = "light, blend and filter the encoded colours, as the original does, rather than in linear light" },
    .@"--no-materials" = .{ .section = .graphics, .text = "ignore the material maps of mod textures: no normal maps or reflections, and the original highlights instead of the maps' highlights" },
    .@"--no-cockpit-shadows" = .{ .section = .graphics, .text = "leave the shadows out of the cockpit, keeping them on the ships" },
    .@"--shadows" = .{ .section = .graphics, .value = "<off|low|high>", .text = "shadows from the sun: low is soft and light on older GPUs, high sharp and smooth; high by default, and none without lighting each pixel" },
    .@"--no-smooth-motion" = .{ .section = .graphics, .text = "move what moves on with the game's ticks, a hundred a second, as the original does, rather than on every frame" },
    .@"--few-shot-lights" = .{ .section = .graphics, .text = "light only the latest two of the player's shots and the latest two of everyone else's, as the original does" },
    .@"--baked-lights" = .{ .section = .graphics, .text = "bake the steady lights of ships and stations into their hulls, as the original does, rather than shine them as lights on what stands near" },
    .@"--launch-steam" = .{ .section = .graphics, .value = "<original|soft>", .text = "the Yamato's launch steam: original brightness or softer jets with less glare; soft by default" },
    .@"--bitmap-fonts" = .{ .section = .graphics, .text = "draw the interface text with the original bitmap fonts, scaled up to the window, instead of outline fonts drawn at the window's resolution (the built-in Newtown, or a font from a mod)" },
    .@"--uncompressed-textures" = .{ .section = .graphics, .text = "keep the mods' pictures uncompressed on the GPU, as 8-bit RGBA, rather than compressed in BC7 and BC5: four times the memory, and a slower start" },
    .@"--no-mod-effects" = .{ .section = .graphics, .text = "don't draw the mods' shaders: their post effects, their surface and lighting functions, and their replacements for OpenReliant's shaders" },
    .@"--hrtf" = .{ .section = .sound, .text = "place the sounds for headphones whatever the output; by default they are while the output is headphones" },
    .@"--no-hrtf" = .{ .section = .sound, .text = "place the sounds for speakers whatever the output" },
    .@"--no-reverb" = .{ .section = .sound, .text = "play the sounds around you, the cockpit's voice and the Reliant's rooms without reverb" },
    .@"--no-compressor" = .{ .section = .sound, .text = "leave the mix's loudness as it is, only keeping its peaks in check" },
    .@"--no-sound" = .{ .section = .sound, .text = "play without sound" },
    .@"--no-mods" = .{ .section = .other, .text = "start without the mods in the game's mods folder" },
    .@"--prompt-family" = .{ .section = .other, .value = "<auto|xbox|playstation|nintendo|generic>", .text = "choose the labels for a gamepad in controller menus (auto by default)" },
    .@"--confirm-position" = .{ .section = .other, .value = "<south|east>", .text = "physical gamepad button that confirms a choice (south by default)" },
    .@"--mods" = .{ .section = .other, .value = "<mod,...>", .text = "start with only these mods, up to 64, in this order, whatever the mods screen has on. Give the name of a mod in the game's mods folder, or the path to a mod's folder or .hog file elsewhere. A mod that needs another loads only if that one comes before it. The mods screen stays shut, so its list doesn't change. --no-mods overrides it" },
    .@"--no-intro" = .{ .section = .other, .text = "start without the three movies the game plays as it starts, as --mission and --screenshot do" },
    .@"--developer-mode" = .{ .section = .other, .text = "the tools for writing mods' scripts: the scripting console, which F11 brings up where a mod has scripts, and folder mods' scripts reloading when they or their shaders are saved" },
    .@"--editor-link" = .{ .section = .other, .text = "listen for a mission editor or a script debugger, such as openreliant debug, on this computer's own address, 127.0.0.1, which can then pause the mission and stop and step its script, as the original's editor link does" },
    .@"--editor-link-port" = .{ .section = .other, .value = "<port>", .text = std.fmt.comptimePrint("with --editor-link, the port to listen at; {d} by default", .{engine.link.default_port}) },
    .@"--no-update-check" = .{ .section = .other, .text = "don't check for a newer release of OpenReliant. By default it checks as it starts, logs a newer release and shows it once in the main menu" },
    .@"--screenshot" = .{ .section = .other, .value = "<file.png>", .text = "save a PNG from a hidden window and quit. Use --size to set the image size. The run skips controls and [OpenReliant] settings, uses the highest [Device] details, and leaves disabled mods off" },
    .@"--screenshot-ticks" = .{ .section = .other, .value = "<ticks>", .text = "with --screenshot, how many game ticks to run first, one a frame, so that the scene plays out; 2 by default" },
    .@"--seed" = .{ .section = .other, .value = "<number>", .text = "start each mission's random numbers from this seed, so that a run comes out the same each time, for testing; by default, as in the game, from the clock as the mission starts, and from a fixed seed with --screenshot" },
    .@"--version" = .{ .section = .other, .text = "show the version" },
    .@"--help" = .{ .section = .other, .alias = "-h", .text = "show this page" },
});

/// `openreliant session --help`.
pub const session_help =
    \\Join by IP or invite. The default UDP port is 27020.
    \\
    \\usage: openreliant session host <ip:port> <root-public-key> <certificate> [round-ticks]
    \\       openreliant session join <ip-address|invite> [keyboard|left|straight|right] [views-before-leaving]
    \\       openreliant session join <ip:port> stall <seconds>
    \\       openreliant session join <ip-address|invite> intrude
    \\       openreliant session join <ip:port> <root-public-key> <certificate> <host-identity> <keyboard|left|straight|right> [views-before-leaving]
    \\
;

pub const headless_help =
    \\usage: openreliant --headless [<server.ini>]
    \\
    \\Start the headless arena host. The INI file defaults to server.ini in the current folder.
    \\Set the address, port, and round options under [Server]. The host manages its identity by default.
    \\Set GameDirectory under [Server] to the installed game folder for Nuclear Threat.
    \\Set RootPublicKey and Certificate under [Identity] to use managed credentials.
    \\
;
/// `openreliant --help`.
pub const help_page = page: {
    var out: []const u8 = help.paragraph("OpenReliant " ++ version.string ++ " plays StarLancer from an installed copy of the game.", 0) ++
        \\
        \\usage: openreliant [<game-directory>] [<option>...]
        \\       openreliant install [--from <disc>]... [--force] <directory>
        \\       openreliant joysticks [<game-directory>] [--watch]
        \\       openreliant missions [<game-directory>] [--no-mods]
        \\       openreliant hooks [<hook>] [--definitions]
        \\       openreliant debug [--port <port>]
        \\       openreliant --headless [<server.ini>]
        \\       openreliant session --help
        \\
        \\
    ++ help.table(&.{.{ .typed = "<game-directory>", .text = "where StarLancer is installed, with resource.hog and tcachehw.dat; by default the first that holds the game of the current directory, the directories in it, the directory openreliant is in and the directories beside it" }}) ++
        "\n" ++ help.paragraph("The game keeps its settings in starlancer.ini in its directory, and OpenReliant its own in that file's [OpenReliant] section. The options below change them for the run.", 0);
    for (std.enums.values(Section)) |section| {
        out = out ++ "\n" ++ section.title() ++ ":\n";
        if (section == .original) out = out ++ help.paragraph("OpenReliant improves on the original's look and sound. --original turns the improvements off, and an option after it turns one back on.", 2);
        var rows: []const help.Row = &.{};
        for (std.enums.values(Arg)) |arg| {
            const doc = docs.get(arg);
            if (doc.section != section) continue;
            const named = (if (doc.alias) |alias| alias ++ ", " else "") ++ @tagName(arg);
            rows = rows ++ .{help.Row{ .typed = if (doc.value) |shown| named ++ " " ++ shown else named, .text = doc.text }};
        }
        out = out ++ help.table(rows);
    }
    break :page out ++ "\nWhile playing:\n" ++
        help.paragraph("The flight keys are the game's own, as starlancer.ini binds them. OpenReliant adds:", 2) ++
        help.table(&.{
            .{ .typed = "F2, F3", .text = "in the sandbox, start it again in the previous or next ship type" },
            .{ .typed = "F4", .text = "in the sandbox, bring in another wing" },
            .{ .typed = "Alt+Enter", .text = "switch between the window and the full screen" },
            .{ .typed = "Escape", .text = "the pause menu, whose LEAVE MISSION quits" },
            .{ .typed = "F11", .text = "in the developer mode, the scripting console, where a mod has scripts, in the menus too" },
            .{ .typed = "0", .text = "save a screenshot, a PNG in the screenshots folder of the game's directory; O does the same in the briefing" },
        }) ++ "\nCommands:\n" ++
        help.table(&.{
            .{ .typed = "install", .text = "install the game's files from the StarLancer discs into a directory" },
            .{ .typed = "joysticks", .text = "list the joysticks and gamepads, and which one the game uses" },
            .{ .typed = "missions", .text = "list the game's missions, its own and those added to its missions folder, and check that each loads" },
            .{ .typed = "hooks", .text = "list what mods' scripts can hook, or write the definitions file for Luau's language server" },
        }) ++ help.paragraph("Each command's --help shows its options.", 2);
};

/// What the command line asks for.
pub const Command = union(enum) {
    play: Options,
    help,
    version,
    wrong: Problem,
};

/// What is wrong with the command line.
pub const Problem = union(enum) {
    /// An option there is no such thing as.
    unknown: []const u8,
    /// An option with no value after it.
    missing: Arg,
    /// An option with a value it doesn't take.
    bad: struct { arg: Arg, value: []const u8 },

    pub fn format(problem: Problem, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (problem) {
            .unknown => |arg| try writer.print("unknown option '{s}'", .{arg}),
            .missing => |arg| try writer.print("{s} takes a value, {s}", .{ @tagName(arg), arg.value().? }),
            .bad => |wrong| try writer.print("{s} takes {s}, not '{s}'", .{ @tagName(wrong.arg), wrong.arg.value().?, wrong.value }),
        }
    }
};

pub const Options = struct {
    navigation: engine.input.navigation.Config = .{ .enabled = true },
    /// The folder the game is installed in, as the command line names it; null to look for it
    /// (`install.findGame`).
    directory: ?[]const u8 = null,
    /// The mission to play at once, by its number, or null to open the front end.
    mission: ?u16 = null,
    /// The ship the player flies, in place of the loadout screen's choice, as the command line
    /// names it: a ship type's number, or its name, which may be a mod's (`main.shipNamed`); null
    /// for the mission's own.
    ship: ?[]const u8 = null,
    /// The options' cockpit setting, for the run; the ini's `[Device] View` without it.
    cockpit: ?camera.CockpitSetting = null,
    /// The game's difficulty, for the run; null for medium with `--mission`, and for the game's
    /// own, easy until SET GAME DIFFICULTY sets it, in the front end.
    difficulty: ?game.collision.Difficulty = null,
    screenshot: ?[]const u8 = null,
    /// The game ticks a screenshot runs before it is taken, one a frame.
    screenshot_ticks: u32 = minimum_screenshot_ticks,
    /// The seed each mission's random numbers start from (`fixedSeed`); null for the clock's.
    seed: ?u64 = null,
    /// Whether a mission `--mission` names ends in the pause menu (`endsInPauseMenu`).
    pause_menu: bool = true,
    /// Whether a mission `--mission` names plays the player's launch through without drawing it
    /// (`main.PlayerLaunch`).
    skip_launch: bool = false,
    /// The script parts `--part` names, which run once the player's launch is over
    /// (`main.partsNamed`): the first `part_count`.
    part_names: [max_parts][]const u8 = undefined,
    part_count: u8 = 0,
    /// The ship `--watch` names (`main.Watch`), and where it is watched from, in the ship's own
    /// axes, in multiples of its radius.
    watch: ?[]const u8 = null,
    watch_from: [3]f32 = .{ 1, -0.5, 2.5 },
    /// Whether the game plays the movies of its start as it starts (`xtrabits.movie.intro`).
    intro: bool = true,
    /// Whether to load the mods in the game's `mods` folder (`game.bigfile.Mods`).
    mods: bool = true,
    /// The mods `--mods` names, separated by commas, which are the only ones loaded
    /// (`chosenMods`); null to load the ones the mods screen has on.
    mods_chosen: ?[]const u8 = null,
    /// Whether the tools for writing mods' scripts are on: the scripting console, and folder mods'
    /// scripts reloading as they're saved (`console.Driver`).
    developer_mode: bool = false,
    /// Whether an editor can link to the game (`engine.link`), and the port it connects to.
    editor_link: bool = false,
    editor_link_port: u16 = engine.link.default_port,
    /// Whether OpenReliant checks for a newer release of itself as it starts (`updates.zig`).
    update_check: bool = true,
    /// Whether the original's look and sound were taken (`--original`), which the options after it
    /// change.
    original: bool = false,
    fullscreen: bool = false,
    settings: platform.gpu.Settings = .{},
    /// Frames a second at most, 0 for no limit; null for the display's rate without vsync.
    fps: ?f32 = null,
    /// How far the views the player flies in see up and down, in degrees (`camera.factorsFor`).
    field_of_view: f32 = camera.original_field_of_view,
    /// How large the display and the pause menu are drawn (`hud.UiScale`).
    ui_scale: game.hud.UiScale = .{},
    /// Draw what moves between the game's ticks as well as between its steps
    /// (`Clock.stepFraction`).
    smooth_motion: bool = true,
    /// When a ship riding a node, as a launching ship rides the hangar's retainer, is placed on it.
    riders: game.objects.Riders = .together,
    /// Which shots cast a light: every one, or the latest two of each side as the original does.
    shot_lights: game.guns.ShotLights = .every_shot,
    /// Whether the steady lights of ships and stations shine as lights, or are baked into their
    /// hulls as the original bakes them (`game.srofiles.Settings.real_lights`).
    real_lights: bool = true,
    /// Whether a muzzle's flash lights what stands round it, and whether the turrets' guns flash.
    flashes: game.guns.flash.Settings = .{},
    /// Whether the effects the game never reads play on the controller, and whether hits shake the
    /// camera whatever the controller.
    forces: engine.input.force.Settings = .{},
    /// Which lights reach an explosion's debris: a ship's, or every one as the original lets them.
    debris_lights: game.explode.DebrisLights = .like_ships,
    /// How many burning bits the explosions keep flying, and for how long.
    bit_pool: game.explode.BitPool = .lasting,
    /// How full the explosions look: their fireballs, their shockwaves' rings, and the particles
    /// sent far from the camera.
    fireballs: game.explode.Fireballs = .fuller,
    /// How the Uber Explode is shown.
    uber: game.explode.uber.Style = .fuller,
    rings: game.shockwave.Roundness = .round,
    distant: game.particles.Pool.Distant = .whole,
    /// How alike a damaged ship's smoke's particles are.
    smoke: game.particles.Pool.Variety = .varied,
    /// How the shields' bubbles are drawn.
    shields: game.shield.Style = .smooth,
    /// How far the launch's hangar's beacons reach.
    hangar_beacons: game.objects.HangarBeacons = .to_the_ship,
    launch_steam: game.launch.yamato.Steam = .soft,
    /// How the Reliant's landing brings the ship down.
    touchdown: game.ailand.reliant.Touchdown = .level,
    /// When the player hears their own ship jump in.
    arrival_sound: game.jump.ArrivalSound = .heard,
    /// How the radio's lines sound.
    speech: game.cbox.Style = .{},
    /// How the tractors' and the Rippers' beams are drawn.
    beam_glow: game.tractor.Glow = .halo,
    /// Whether a jump's flare lights what stands round it.
    jump_light: game.jump.effect.Lighting = .flare,
    /// How the sun and the lens flares are drawn.
    sun: game.backdrop.Sun = .smooth,
    /// How the planets' atmospheres are drawn.
    atmospheres: game.create.atmosphere.Style = .haze,
    /// Which of its pictures the loading screen shows before a mission.
    loading_splash: game.xtrabits.loading.Splash = .largest,
    movie_size: game.xtrabits.movie.Size = .fitted,
    movie_look: engine.bink.Look = .{},
    /// Which of the Ice Field's rocks are drawn.
    ice_field: game.environfx.IceField.Reach = .whole_view,
    /// Whether Planet Bombard's flashes over Titan are drawn.
    bombard: game.environfx.bombard.Shown = .drawn,
    /// How finely the gates' tunnels are built, and how often the ride through the worm rumbles.
    gates: game.wgate.Settings = .{},
    /// How far the finer levels of detail reach.
    detail_reach: game.main.DetailReach = .far,
    /// Where the line starts that places the marker for a target out of sight.
    edge_line: game.hud.EdgeLine = .from_tip,
    /// How the loadout draws its ships and missiles.
    loadout_look: engine.interface.loadout.Look = .hologram,
    /// Whether the interface's text is drawn in outline fonts at the window's resolution
    /// (`game.hud.outline`), or in the game's bitmap fonts alone.
    outline_fonts: bool = true,
    /// Whether the mods' pictures are compressed for the GPU (`platform.texture_cache`), where it
    /// takes compressed textures.
    texture_compression: bool = true,
    /// Whether the mods' shaders draw (`scripting.postprocessing`, `scripting.shaders`).
    /// `--original` leaves them on, as it leaves the mods on.
    mod_effects: bool = true,
    /// How the sound plays, or null for none.
    sound: ?platform.audio.Options = .{},
    /// Where a missile's sound is heard from.
    missile_sound: game.sound3d.MissileSound = .follows,
    /// A piece of music to play from the start, from `music\`, before the mission's script plays
    /// its own; none by default.
    music: ?[]const u8 = null,

    /// The script parts `--part` names, in the order given.
    pub fn parts(options: *const Options) []const []const u8 {
        return options.part_names[0..options.part_count];
    }

    /// The mods `--mods` names, in the order given, put into `names`: each with the spaces around
    /// it trimmed, and the empty ones left out. Parsing allows no more than `names` holds.
    pub fn chosenMods(options: *const Options, names: *[max_chosen_mods][]const u8) []const []const u8 {
        var count: usize = 0;
        var each = std.mem.splitScalar(u8, options.mods_chosen orelse return &.{}, ',');
        while (each.next()) |name| {
            const trimmed = std.mem.trim(u8, name, " ");
            if (trimmed.len == 0 or count == names.len) continue;
            names[count] = trimmed;
            count += 1;
        }
        return names[0..count];
    }

    /// The seed each mission's random numbers start from, where the run fixes one: `--seed`'s, or
    /// with `--screenshot`, so that its frame comes out the same each time, the runtime's first
    /// seed. Null leaves each start to take the clock's.
    pub fn fixedSeed(options: *const Options) ?u64 {
        if (options.seed) |seed| return seed;
        if (options.screenshot != null) return engine.random.Random.default_seed;
        return null;
    }

    /// OpenAL Soft's settings, which a setting for it after `--original` plays with again.
    pub fn openAl(options: *Options) ?*platform.audio.openal.Settings {
        const sound = &(options.sound orelse return null);
        if (sound.player == .software) sound.player = .{ .openal = .{} };
        return &sound.player.openal;
    }

    /// What `args` ask for: to play with `base`, what the settings file keeps (`settings.read`),
    /// changed for the run by the options they give; the help page; the version; or what is wrong
    /// with them.
    pub fn parse(args: []const [:0]const u8, base: Options) Command {
        var options = base;
        var i: usize = 0;
        while (i < args.len) : (i += 1) {
            const text = args[i];
            if (std.mem.eql(u8, text, "-h")) return .help;
            const arg = std.meta.stringToEnum(Arg, text) orelse {
                if (std.mem.startsWith(u8, text, "-")) return .{ .wrong = .{ .unknown = text } };
                options.directory = text;
                continue;
            };
            const value: [:0]const u8 = if (arg.value() == null) "" else value: {
                i += 1;
                if (i == args.len) return .{ .wrong = .{ .missing = arg } };
                break :value args[i];
            };
            options.apply(arg, value) catch return .{ .wrong = .{ .bad = .{ .arg = arg, .value = value } } };
            switch (arg) {
                .@"--help" => return .help,
                .@"--version" => return .version,
                else => {},
            }
        }
        return .{ .play = options };
    }

    /// Takes in `arg`, with its value where it has one.
    pub fn apply(options: *Options, arg: Arg, value: []const u8) error{BadValue}!void {
        switch (arg) {
            .@"--confirm-position" => options.navigation.confirm = std.meta.stringToEnum(engine.input.navigation.Confirm, value) orelse return error.BadValue,
            .@"--prompt-family" => {
                if (std.mem.eql(u8, value, "auto")) {
                    options.navigation.family = null;
                } else {
                    const family = std.meta.stringToEnum(engine.input.navigation.Family, value) orelse return error.BadValue;
                    if (family == .mouse or family == .keyboard) return error.BadValue;
                    options.navigation.family = family;
                }
            },
            .@"--original" => {
                options.navigation.enabled = false;
                options.original = true;
                options.settings = .original;
                options.smooth_motion = false;
                options.riders = .in_turn;
                options.shot_lights = .latest_two;
                options.real_lights = false;
                options.flashes = .original;
                options.forces = .original;
                options.debris_lights = .every_light;
                options.bit_pool = .original;
                options.fireballs = .original;
                options.uber = .original;
                options.rings = .octagon;
                options.distant = .thinned;
                options.smoke = .alike;
                options.shields = .original;
                options.hangar_beacons = .own;
                options.launch_steam = .original;
                options.touchdown = .original;
                options.arrival_sound = .original;
                options.speech = .original;
                options.beam_glow = .none;
                options.jump_light = .none;
                options.sun = .original;
                options.atmospheres = .original;
                options.loading_splash = .by_width;
                options.movie_size = .screen;
                options.movie_look = .original;
                options.ice_field = .original;
                options.bombard = .original;
                options.gates = .original;
                options.detail_reach = .original;
                options.edge_line = .original;
                options.loadout_look = .original;
                options.outline_fonts = false;
                if (options.sound) |*sound| sound.* = .{ .player = .software, .master = null };
                options.missile_sound = .stays;
            },
            .@"--mission" => options.mission = std.fmt.parseInt(u16, value, 10) catch return error.BadValue,
            // Checked once the mods' ship types are read (`main.shipNamed`).
            .@"--ship" => options.ship = value,
            .@"--view" => {
                const number = std.fmt.parseInt(u32, value, 10) catch return error.BadValue;
                options.cockpit = switch (@as(camera.CockpitSetting, @fromBackingInt(number))) {
                    .cockpit, .chase, .none => |setting| setting,
                    _ => return error.BadValue,
                };
            },
            .@"--difficulty" => options.difficulty = std.meta.stringToEnum(game.collision.Difficulty, value) orelse return error.BadValue,
            .@"--music" => options.music = if (std.mem.eql(u8, value, "none")) null else value,
            .@"--no-pause-menu" => options.pause_menu = false,
            .@"--skip-launch" => options.skip_launch = true,
            .@"--part" => {
                if (options.part_count == max_parts) return error.BadValue;
                options.part_names[options.part_count] = value;
                options.part_count += 1;
            },
            .@"--watch" => options.watch = value,
            .@"--watch-from" => {
                var axes = std.mem.splitScalar(u8, value, ',');
                for (&options.watch_from) |*axis| {
                    axis.* = std.fmt.parseFloat(f32, axes.next() orelse return error.BadValue) catch return error.BadValue;
                    if (!std.math.isFinite(axis.*)) return error.BadValue;
                }
                if (axes.next() != null) return error.BadValue;
            },
            .@"--no-mods" => options.mods = false,
            .@"--mods" => {
                if (std.mem.trim(u8, value, ", ").len == 0) return error.BadValue;
                if (std.mem.count(u8, value, ",") >= max_chosen_mods) return error.BadValue;
                options.mods_chosen = value;
            },
            .@"--no-intro" => options.intro = false,
            .@"--developer-mode" => options.developer_mode = true,
            .@"--editor-link" => options.editor_link = true,
            .@"--editor-link-port" => options.editor_link_port = std.fmt.parseInt(u16, value, 10) catch return error.BadValue,
            .@"--no-update-check" => options.update_check = false,
            .@"--fullscreen" => options.fullscreen = true,
            .@"--size" => options.settings.size = parseSize(value) orelse return error.BadValue,
            .@"--fps" => {
                const fps = std.fmt.parseFloat(f32, value) catch return error.BadValue;
                if (!(fps >= 0 and fps <= 10_000)) return error.BadValue;
                options.fps = fps;
            },
            .@"--no-vsync" => options.settings.vsync = false,
            .@"--fov" => {
                const degrees = std.fmt.parseFloat(f32, value) catch return error.BadValue;
                if (!(degrees >= camera.least_field_of_view and degrees <= camera.most_field_of_view)) return error.BadValue;
                options.field_of_view = degrees;
            },
            .@"--ui-scale" => {
                const percent = std.fmt.parseInt(u8, value, 10) catch return error.BadValue;
                if (percent < game.hud.UiScale.least or percent > game.hud.UiScale.most) return error.BadValue;
                options.ui_scale = .{ .percent = percent };
            },
            .@"--16-bit" => options.settings.sixteen_bit = true,
            .@"--msaa" => {
                const samples = std.fmt.parseInt(u8, value, 10) catch return error.BadValue;
                if (std.mem.findScalar(u8, &.{ 1, 2, 4, 8 }, samples) == null) return error.BadValue;
                options.settings.samples = samples;
            },
            .@"--filter" => options.settings.filter = std.meta.stringToEnum(platform.gpu.Settings.Filter, value) orelse return error.BadValue,
            .@"--no-bloom" => options.settings.bloom = false,
            .@"--no-volumetric-light" => options.settings.volumetric_light = false,
            .@"--no-hdr" => options.settings.hdr = false,
            .@"--hdr-white" => options.settings.hdr_levels.white = HdrLevels.Nits.parse(value, HdrLevels.white_range) orelse return error.BadValue,
            .@"--hdr-peak" => options.settings.hdr_levels.peak = HdrLevels.Nits.parse(value, HdrLevels.peak_range) orelse return error.BadValue,
            .@"--no-dither" => options.settings.dither = false,
            .@"--no-pixel-lighting" => options.settings.pixel_lighting = false,
            .@"--gamma-space" => options.settings.linear_light = false,
            .@"--no-materials" => options.settings.materials = false,
            .@"--shadows" => options.settings.shadows = std.meta.stringToEnum(platform.gpu.Settings.Shadows, value) orelse return error.BadValue,
            .@"--no-cockpit-shadows" => options.settings.cockpit_shadows = false,
            .@"--no-smooth-motion" => options.smooth_motion = false,
            .@"--few-shot-lights" => options.shot_lights = .latest_two,
            .@"--baked-lights" => options.real_lights = false,
            .@"--launch-steam" => options.launch_steam = std.meta.stringToEnum(game.launch.yamato.Steam, value) orelse return error.BadValue,
            .@"--bitmap-fonts" => options.outline_fonts = false,
            .@"--uncompressed-textures" => options.texture_compression = false,
            .@"--no-mod-effects" => options.mod_effects = false,
            .@"--hrtf" => if (options.openAl()) |settings| {
                settings.hrtf = .on;
            },
            .@"--no-hrtf" => if (options.openAl()) |settings| {
                settings.hrtf = .off;
            },
            .@"--no-reverb" => if (options.openAl()) |settings| {
                settings.reverb = false;
            },
            .@"--no-compressor" => if (options.sound) |*sound| {
                // The limiter stays.
                const bus: engine.mss.master.Settings = sound.master orelse .{};
                sound.master = bus.withoutCompressor();
            },
            .@"--no-sound" => options.sound = null,
            .@"--screenshot" => options.screenshot = value,
            .@"--screenshot-ticks" => options.screenshot_ticks = @max(std.fmt.parseInt(u32, value, 10) catch return error.BadValue, minimum_screenshot_ticks),
            .@"--seed" => options.seed = std.fmt.parseInt(u64, value, 10) catch return error.BadValue,
            .@"--help", .@"--version" => {},
        }
    }

    /// A size given as `<width>x<height>`, each from 1 to `max_size`, or as `<percent>%` of the
    /// window's own, from 1 to the whole.
    fn parseSize(text: []const u8) ?FrameSize {
        if (std.mem.endsWith(u8, text, "%")) {
            const share = std.fmt.parseInt(u8, text[0 .. text.len - 1], 10) catch return null;
            return if (share >= 1 and share <= FrameSize.whole) .{ .share = share } else null;
        }
        var halves = std.mem.splitScalar(u8, text, 'x');
        var size: [2]u32 = undefined;
        for (&size) |*side| {
            const digits = halves.next() orelse return null;
            side.* = std.fmt.parseInt(u32, digits, 10) catch return null;
            if (side.* == 0 or side.* > max_size) return null;
        }
        return if (halves.next() == null) .{ .pixels = size } else null;
    }

    /// The largest side `--size` takes, which GPUs draw to.
    const max_size = 16384;

    /// How the frames are paced as the game starts.
    pub fn pacing(options: Options) Pacing {
        return .{ .fps = options.fps, .vsync = options.settings.vsync };
    }
};

/// How the frames are paced, which the settings screen changes as the game plays: frames a second at
/// most, and whether the display paces them.
pub const Pacing = struct {
    /// Frames a second at most, 0 for no limit; null for the display's rate without vsync.
    fps: ?f32 = null,
    vsync: bool = true,

    /// The frames a second to hold to, where the display does not already.
    pub fn rate(pacing: Pacing, window: platform.window.Window) ?f32 {
        if (pacing.fps) |fps| return if (fps > 0) fps else null;
        if (pacing.vsync) return null;
        return window.refreshRate();
    }
};

/// The game ticks a screenshot runs at least, one a frame.
const minimum_screenshot_ticks = 2;

/// The most script parts `--part` names.
const max_parts = 8;

/// The most mods `--mods` names.
pub const max_chosen_mods = 64;

/// Reading the options, for the tests.
pub const testing = struct {
    /// The options `args` play with.
    pub fn parsed(args: []const [:0]const u8) error{Usage}!Options {
        return switch (Options.parse(args, .{})) {
            .play => |options| options,
            .help, .version, .wrong => error.Usage,
        };
    }
};

const parsed = testing.parsed;

test Options {
    try std.testing.expectEqual(null, (try parsed(&.{})).directory);
    const given = try parsed(&.{ "game/install", "--ship", "3" });
    try std.testing.expectEqualStrings("game/install", given.directory.?);
    try std.testing.expectEqualStrings("3", given.ship.?);
    try std.testing.expectEqual(null, given.cockpit);
    try std.testing.expectEqual(camera.CockpitSetting.chase, (try parsed(&.{ "--view", "1" })).cockpit.?);
    try std.testing.expectError(error.Usage, parsed(&.{ "--view", "3" }));
    try std.testing.expectError(error.Usage, parsed(&.{"--ship"}));
    // The mission by its number, mission 0 by default.
    try std.testing.expectEqual(null, (try parsed(&.{})).mission);
    try std.testing.expectEqual(25, (try parsed(&.{ "--mission", "25" })).mission);
    try std.testing.expectEqual(null, (try parsed(&.{})).ship);
    try std.testing.expectError(error.Usage, parsed(&.{ "--mission", "x" }));
    // A ship by its name, which `main` looks up once the mods are read.
    try std.testing.expectEqualStrings("predator", (try parsed(&.{ "--ship", "predator" })).ship.?);
    // Script parts in the order given, up to `max_parts`.
    try std.testing.expectEqual(0, (try parsed(&.{})).parts().len);
    const parts = try parsed(&.{ "--part", "zakov launch", "--part", "19" });
    try std.testing.expectEqual(2, parts.parts().len);
    try std.testing.expectEqualStrings("zakov launch", parts.parts()[0]);
    try std.testing.expectEqualStrings("19", parts.parts()[1]);
    const too_many: [2 * (max_parts + 1)][:0]const u8 = @splat("--part");
    try std.testing.expectError(error.Usage, parsed(&too_many));
    // A ship to watch, and where from.
    const watched = try parsed(&.{ "--watch", "zakov", "--watch-from", "0,-1,-3.5" });
    try std.testing.expectEqualStrings("zakov", watched.watch.?);
    try std.testing.expectEqual([3]f32{ 0, -1, -3.5 }, watched.watch_from);
    try std.testing.expectError(error.Usage, parsed(&.{ "--watch-from", "1,2" }));
    try std.testing.expectError(error.Usage, parsed(&.{ "--watch-from", "1,2,3,4" }));
    try std.testing.expectError(error.Usage, parsed(&.{ "--watch-from", "1,nan,3" }));
    try std.testing.expectError(error.Usage, parsed(&.{"--bogus"}));
    try std.testing.expectEqualStrings("shot.png", (try parsed(&.{ "--screenshot", "shot.png" })).screenshot.?);
    // The missions' seed: the clock's unless `--seed` or `--screenshot` fixes one.
    try std.testing.expectEqual(null, (try parsed(&.{})).fixedSeed());
    try std.testing.expectEqual(42, (try parsed(&.{ "--seed", "42" })).fixedSeed());
    try std.testing.expectEqual(engine.random.Random.default_seed, (try parsed(&.{ "--screenshot", "shot.png" })).fixedSeed());
    try std.testing.expectEqual(7, (try parsed(&.{ "--screenshot", "shot.png", "--seed", "7" })).fixedSeed());
    try std.testing.expectError(error.Usage, parsed(&.{ "--seed", "-1" }));
    try std.testing.expect((try parsed(&.{})).intro);
    try std.testing.expect(!(try parsed(&.{"--no-intro"})).intro);
    // Mods are loaded unless `--no-mods` is given: the ones the mods screen has on, or the ones
    // `--mods` names.
    try std.testing.expect((try parsed(&.{})).mods);
    try std.testing.expect(!(try parsed(&.{"--no-mods"})).mods);
    try std.testing.expectEqual(null, (try parsed(&.{})).mods_chosen);
    var names: [max_chosen_mods][]const u8 = undefined;
    const with_mods = try parsed(&.{ "--mods", "bananas, dist/music.hog,,teapot" });
    const chosen_mods = with_mods.chosenMods(&names);
    try std.testing.expectEqual(3, chosen_mods.len);
    try std.testing.expectEqualStrings("bananas", chosen_mods[0]);
    try std.testing.expectEqualStrings("dist/music.hog", chosen_mods[1]);
    try std.testing.expectEqualStrings("teapot", chosen_mods[2]);
    try std.testing.expectError(error.Usage, parsed(&.{ "--mods", " , " }));
    const too_many_mods: [max_chosen_mods]u8 = @splat(',');
    try std.testing.expectError(error.Usage, parsed(&.{ "--mods", "a" ++ too_many_mods }));
    // The check for a newer release is on, with `--original` too, until `--no-update-check`.
    try std.testing.expect((try parsed(&.{"--original"})).update_check);
    try std.testing.expect(!(try parsed(&.{"--no-update-check"})).update_check);
    // As the game has it unless told otherwise.
    try std.testing.expectEqual(null, (try parsed(&.{})).difficulty);
    try std.testing.expectEqual(.hard, (try parsed(&.{ "--difficulty", "hard" })).difficulty.?);
    try std.testing.expectEqual(.medium, (try parsed(&.{ "--original", "--difficulty", "medium" })).difficulty.?);
    try std.testing.expectError(error.Usage, parsed(&.{ "--difficulty", "ace" }));

    // The improvements on by default; the original's look, and single settings after it.
    const plain = try parsed(&.{});
    try std.testing.expectEqual(platform.gpu.Settings{}, plain.settings);
    try std.testing.expectEqual(null, plain.fps);
    const retro = try parsed(&.{ "--original", "--msaa", "8", "--no-vsync", "--fps", "0" });
    try std.testing.expect(retro.original and !plain.original);
    try std.testing.expect(retro.settings.sixteen_bit);
    try std.testing.expectEqual(.off, retro.settings.shadows);
    try std.testing.expectEqual(.low, (try parsed(&.{ "--shadows", "low" })).settings.shadows);
    try std.testing.expect(!(try parsed(&.{"--no-cockpit-shadows"})).settings.cockpit_shadows);
    // The sun's light between the ships is on, off with its option, and off with the original's look.
    try std.testing.expect((try parsed(&.{})).settings.volumetric_light);
    try std.testing.expect(!(try parsed(&.{"--no-volumetric-light"})).settings.volumetric_light);
    try std.testing.expect(!(try parsed(&.{"--original"})).settings.volumetric_light);
    try std.testing.expect((try parsed(&.{})).settings.hdr);
    try std.testing.expect(!(try parsed(&.{"--no-hdr"})).settings.hdr);
    try std.testing.expectEqual(HdrLevels{ .white = .of(203), .peak = .of(800) }, (try parsed(&.{ "--hdr-white", "203", "--hdr-peak", "800" })).settings.hdr_levels);
    try std.testing.expectError(error.Usage, parsed(&.{ "--hdr-white", "5" }));
    try std.testing.expect(!(try parsed(&.{"--original"})).settings.hdr);
    try std.testing.expect(!(try parsed(&.{"--gamma-space"})).settings.linear_light);
    try std.testing.expect(plain.settings.materials);
    try std.testing.expect(!(try parsed(&.{"--no-materials"})).settings.materials);
    try std.testing.expect(!retro.settings.materials);
    try std.testing.expect(!retro.settings.linear_light);
    try std.testing.expectEqual(.original, retro.settings.filter);
    try std.testing.expectEqual(8, retro.settings.samples);
    try std.testing.expect(!retro.settings.vsync);
    try std.testing.expectEqual(0, retro.fps.?);
    try std.testing.expect(!retro.smooth_motion);
    try std.testing.expectEqual(.together, plain.riders);
    try std.testing.expectEqual(.in_turn, retro.riders);
    try std.testing.expectEqual(.latest_two, retro.shot_lights);
    try std.testing.expect(plain.real_lights and !retro.real_lights);
    try std.testing.expectEqual(game.guns.flash.Settings.original, retro.flashes);
    try std.testing.expectEqual(game.guns.flash.Settings{}, plain.flashes);
    try std.testing.expectEqual(engine.input.force.Settings.original, retro.forces);
    try std.testing.expectEqual(engine.input.force.Settings{}, plain.forces);
    try std.testing.expectEqual(.stays, retro.missile_sound);
    try std.testing.expectEqual(.every_light, retro.debris_lights);
    try std.testing.expectEqual(.like_ships, plain.debris_lights);
    try std.testing.expectEqual(.lasting, plain.bit_pool);
    try std.testing.expectEqual(.original, retro.bit_pool);
    try std.testing.expectEqual(.original, retro.fireballs);
    try std.testing.expectEqual(.original, retro.uber);
    try std.testing.expectEqual(.fuller, plain.uber);
    try std.testing.expectEqual(.octagon, retro.rings);
    try std.testing.expectEqual(.thinned, retro.distant);
    try std.testing.expectEqual(.alike, retro.smoke);
    try std.testing.expectEqual(.varied, plain.smoke);
    try std.testing.expectEqual(.fuller, plain.fireballs);
    try std.testing.expectEqual(.smooth, plain.shields);
    try std.testing.expectEqual(.original, retro.shields);
    try std.testing.expectEqual(.haze, plain.atmospheres);
    try std.testing.expectEqual(.original, retro.atmospheres);
    try std.testing.expectEqual(.largest, plain.loading_splash);
    try std.testing.expectEqual(.by_width, retro.loading_splash);
    try std.testing.expectEqual(.hologram, plain.loadout_look);
    try std.testing.expectEqual(.original, retro.loadout_look);
    try std.testing.expectEqual(.fitted, plain.movie_size);
    try std.testing.expectEqual(.screen, retro.movie_size);
    try std.testing.expect(plain.movie_look.deblock and !retro.movie_look.deblock);
    try std.testing.expect(plain.outline_fonts and !retro.outline_fonts);
    try std.testing.expect(!(try parsed(&.{"--bitmap-fonts"})).outline_fonts);
    try std.testing.expect(plain.mod_effects and retro.mod_effects);
    try std.testing.expect(!(try parsed(&.{"--no-mod-effects"})).mod_effects);
    try std.testing.expectEqual(.whole_view, plain.ice_field);
    try std.testing.expectEqual(.original, retro.ice_field);
    try std.testing.expectEqual(.drawn, plain.bombard);
    try std.testing.expectEqual(.original, retro.bombard);
    try std.testing.expectEqual(game.wgate.Settings{}, plain.gates);
    try std.testing.expectEqual(game.wgate.Settings.original, retro.gates);
    try std.testing.expectEqual(.level, plain.touchdown);
    try std.testing.expectEqual(.original, retro.touchdown);
    try std.testing.expectEqual(.heard, plain.arrival_sound);
    try std.testing.expectEqual(.original, retro.arrival_sound);
    try std.testing.expectEqual(game.cbox.Style.original, retro.speech);
    try std.testing.expectEqual(game.cbox.Style{}, plain.speech);
    try std.testing.expectEqual(.to_the_ship, plain.hangar_beacons);
    try std.testing.expectEqual(.own, retro.hangar_beacons);
    try std.testing.expectEqual(.soft, plain.launch_steam);
    try std.testing.expectEqual(.original, retro.launch_steam);
    try std.testing.expectEqual(.soft, (try parsed(&.{ "--original", "--launch-steam", "soft" })).launch_steam);
    try std.testing.expectEqual(.halo, plain.beam_glow);
    try std.testing.expectEqual(.none, retro.beam_glow);
    try std.testing.expectEqual(.flare, plain.jump_light);
    try std.testing.expectEqual(.none, retro.jump_light);
    try std.testing.expectEqual(.far, plain.detail_reach);
    try std.testing.expectEqual(.original, retro.detail_reach);
    try std.testing.expect(!(try parsed(&.{"--no-smooth-motion"})).smooth_motion);
    try std.testing.expectEqual(.latest_two, (try parsed(&.{"--few-shot-lights"})).shot_lights);
    try std.testing.expect(!(try parsed(&.{"--baked-lights"})).real_lights);
    // Sound is on unless told otherwise, and the mission's script plays its music.
    try std.testing.expect((try parsed(&.{})).sound.?.player == .openal);
    try std.testing.expectEqual(null, (try parsed(&.{"--no-sound"})).sound);
    try std.testing.expectEqual(null, (try parsed(&.{ "--no-sound", "--hrtf" })).sound);
    // The original's sound is the plain mixer with no master bus; OpenAL's settings bring OpenAL
    // back.
    const original_sound = (try parsed(&.{"--original"})).sound.?;
    try std.testing.expect(original_sound.player == .software and original_sound.master == null);
    const headphones = (try parsed(&.{ "--original", "--hrtf", "--no-reverb" })).sound.?;
    try std.testing.expect(headphones.player.openal.hrtf == .on and !headphones.player.openal.reverb);
    try std.testing.expectEqual(.auto, (try parsed(&.{})).sound.?.player.openal.hrtf);
    try std.testing.expectEqual(.off, (try parsed(&.{"--no-hrtf"})).sound.?.player.openal.hrtf);
    const uncompressed = (try parsed(&.{"--no-compressor"})).sound.?.master.?;
    try std.testing.expectEqual(1, uncompressed.ratio);
    try std.testing.expectEqual(null, (try parsed(&.{})).music);
    try std.testing.expectEqualStrings("New_Sim01.wav", (try parsed(&.{ "--music", "New_Sim01.wav" })).music.?);
    try std.testing.expectEqual(null, (try parsed(&.{ "--music", "none" })).music);
    try std.testing.expect((try parsed(&.{})).smooth_motion);
    try std.testing.expectEqual(FrameSize{ .pixels = .{ 3840, 2160 } }, (try parsed(&.{ "--size", "3840x2160" })).settings.size);
    try std.testing.expectEqual(FrameSize{ .share = 50 }, (try parsed(&.{ "--size", "50%" })).settings.size);
    try std.testing.expectEqual(FrameSize.window, (try parsed(&.{})).settings.size);
    for ([_][:0]const u8{ "3840", "0x100", "100x", "1x2x3", "99999x100", "0%", "101%", "%", "x%" }) |bad| {
        try std.testing.expectError(error.Usage, parsed(&.{ "--size", bad }));
    }
    const chosen = try parsed(&.{ "--filter", "trilinear", "--16-bit", "--fullscreen" });
    try std.testing.expectEqual(.trilinear, chosen.settings.filter);
    try std.testing.expect(chosen.settings.sixteen_bit and chosen.fullscreen);
    try std.testing.expectError(error.Usage, parsed(&.{ "--msaa", "3" }));
    try std.testing.expectError(error.Usage, parsed(&.{ "--filter", "sharp" }));
    try std.testing.expectError(error.Usage, parsed(&.{ "--fps", "-1" }));
    try std.testing.expectError(error.Usage, parsed(&.{ "--fps", "nan" }));
    // The field of view and the UI's scale, the player's own, which `--original` leaves alone.
    try std.testing.expectEqual(camera.original_field_of_view, plain.field_of_view);
    try std.testing.expectEqual(80, (try parsed(&.{ "--fov", "80", "--original" })).field_of_view);
    for ([_][:0]const u8{ "20", "120", "nan", "wide" }) |bad| try std.testing.expectError(error.Usage, parsed(&.{ "--fov", bad }));
    try std.testing.expectEqual(game.hud.UiScale{}, plain.ui_scale);
    try std.testing.expectEqual(100, (try parsed(&.{ "--ui-scale", "100", "--original" })).ui_scale.percent);
    for ([_][:0]const u8{ "40", "101", "80%" }) |bad| try std.testing.expectError(error.Usage, parsed(&.{ "--ui-scale", bad }));
}

test "Options asks for help or the version, and says what is wrong" {
    try std.testing.expectEqual(.help, std.meta.activeTag(Options.parse(&.{"--help"}, .{})));
    try std.testing.expectEqual(.help, std.meta.activeTag(Options.parse(&.{ "game", "-h" }, .{})));
    try std.testing.expectEqual(.version, std.meta.activeTag(Options.parse(&.{ "game", "--version" }, .{})));
    var buffer: [128]u8 = undefined;
    const cases = [_]struct { []const [:0]const u8, []const u8 }{
        .{ &.{"--bogus"}, "unknown option '--bogus'" },
        .{ &.{"--msaa"}, "--msaa takes a value, <1|2|4|8>" },
        .{ &.{ "--msaa", "3" }, "--msaa takes <1|2|4|8>, not '3'" },
        .{ &.{ "--no-sound", "--view", "cockpit" }, "--view takes <0|1|2>, not 'cockpit'" },
    };
    for (cases) |case| {
        const problem = Options.parse(case[0], .{}).wrong;
        try std.testing.expectEqualStrings(case[1], try std.mem.print(&buffer, "{f}", .{problem}));
    }
}

test help_page {
    // It starts with the version, every option is on it, and it fits in 80 columns.
    try std.testing.expect(std.mem.startsWith(u8, help_page, "OpenReliant " ++ version.string ++ " plays"));
    for (std.enums.values(Arg)) |arg| {
        try std.testing.expect(std.mem.find(u8, help_page, @tagName(arg)) != null);
    }
    var lines = std.mem.splitScalar(u8, help_page, '\n');
    while (lines.next()) |line| try std.testing.expect(line.len <= help.width);
}

test "native navigation and installed menus work without launch switches" {
    try std.testing.expect((try testing.parsed(&.{})).navigation.enabled);
    try std.testing.expect(!(try testing.parsed(&.{"--original"})).navigation.enabled);
    try std.testing.expect((try testing.parsed(&.{"--no-mods"})).navigation.enabled);
    const chosen = (try testing.parsed(&.{ "--prompt-family", "nintendo", "--confirm-position", "east" })).navigation;
    try std.testing.expect(chosen.enabled);
    try std.testing.expectEqual(engine.input.navigation.Family.nintendo, chosen.family.?);
    try std.testing.expectEqual(engine.input.navigation.Confirm.east, chosen.confirm);
    try std.testing.expectError(error.Usage, testing.parsed(&.{ "--confirm-position", "a" }));
    try std.testing.expectError(error.Usage, testing.parsed(&.{ "--prompt-family", "keyboard" }));
}

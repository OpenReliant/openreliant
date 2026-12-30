//! The head-up display's driver: what draws the display, the pause menu, the multiplayer menu or
//! the scripts' console over the finished scene.

const std = @import("std");
const Allocator = std.mem.Allocator;

const openreliant = @import("openreliant");
const platform = @import("platform");
const scripting = @import("scripting");
const version = @import("version");
const engine = openreliant.engine;
const srcore = engine.surrender.surrenderlib.srcore;
const srd3d = engine.surrender.srd3d;
const game = engine.game;
const camera = game.camera;
const ScriptConsole = @import("console.zig").Driver;

/// What draws the head-up display over the finished scene: `hud_draw`, given the mission's game.
/// `srcore.render` reaches it where Surrender reaches `hud_draw`, through the overlay it is handed.
pub const Display = struct {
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

    pub fn overlay(display: *Display) srcore.Overlay {
        return .{ .context = display, .draw = draw };
    }

    pub fn draw(context: *anyopaque) Allocator.Error!void {
        const display: *Display = @ptrCast(@alignCast(context));
        return display.drawOverlay();
    }

    /// What Surrender's overlay slot (`sr + 0x88`) holds: the pause menu while paused
    /// (`pause_menu_draw`), and the display otherwise (`hud_draw`), each with what the player and
    /// menu scripts draw over it.
    pub fn drawOverlay(display: *Display) !void {
        if (display.console) |console| if (console.isUp()) return console.draw(display.device, display.screen, display.strings, .mission);
        if (display.network_pause) |menu| {
            if (display.devices.navigation.panel != null) {
                if (display.presentation) |scripts| try scripts.draw(.ui, display.device, null);
                return;
            }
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
            if (display.devices.navigation.pointerVisible()) try menu.state.drawPointer(canvas, art);
            return;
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
    pub fn pauseFrame(display: *Display) game.hudoptions.Frame {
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
    pub fn drawDisplay(display: *Display) !void {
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

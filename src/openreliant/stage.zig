//! What the main loop draws a flight with, whichever kind of flight it is: the scene and the
//! context, the display, and what drawing keeps from one frame to the next that no flight owns,
//! such as the sky, the cockpit's model and the planets' atmospheres. A flight hands it a `Shot`,
//! and the stage draws the frame (`Stage.draw`).

const std = @import("std");
const Allocator = std.mem.Allocator;

const openreliant = @import("openreliant");
const platform = @import("platform");
const engine = openreliant.engine;
const srapi = engine.surrender.surrenderlib.srapi;
const srcore = engine.surrender.surrenderlib.srcore;
const srtexture = engine.surrender.surrenderlib.srtexture;
const srd3d = engine.surrender.srd3d;
const game = engine.game;
const camera = game.camera;
const Display = @import("display.zig").Display;

/// One drawn frame of a flight: the copy of the game it draws, the camera it is seen through,
/// how it is projected, and what only this flight has to draw with.
pub const Shot = struct {
    drawn: *game.main.Drawn,
    /// The flight's camera, as its view frame left it (`game.main.viewFrame`): where the frame is
    /// seen from, where the cockpit hangs, and whether the view cut.
    camera: *camera.Camera,
    projection: srapi.Projection,
    /// How far past the tick what moves is drawn (`game.objects.pastTick`).
    ahead: f32,
    /// Whether the arena's pick-ups show their rings.
    pickup_rings: bool,
    trails: ?*game.missiles.trail.Trails = null,
    countermeasures: ?*game.cloak.Countermeasures = null,
    environment: ?*const game.environfx.Environment = null,
    rays_drawing: ?*game.erayfx.Drawing = null,
    rippers_drawing: ?*game.airipper.Drawing = null,
    respawns: ?*const game.deathmatch.respawn.View = null,
    wall: ?game.main.Frame.Wall = null,
};

pub const Stage = struct {
    gpa: Allocator,
    /// What a frame needs until it is drawn.
    frame: *std.heap.ArenaAllocator,
    scene: *srcore.Scene,
    context: *srapi.Context,
    gpu: *platform.gpu.Gpu,
    driver: *srd3d.srd3d.Driver,
    display: *Display,
    devices: *engine.input.Devices,
    cockpit: *game.main.cockpit.Cockpit,
    backing: *game.main.RadarBacking,
    textures: *srtexture.Table,
    space: *game.backdrop.Backdrop,
    sky: *game.nebula.Sky,
    /// The random numbers of what is only drawn.
    random: *engine.random.Random,
    atmospheres: *game.create.atmosphere.Atmospheres,
    escort_marker: *game.create.escort.Marker,
    shields: *game.shield.Shields,
    lock_rings: *game.main.lock.Rings,
    chase: *game.hud.chase.Chase,
    tractors_drawing: *game.tractor.Drawing,
    pickup_rings: *game.deathmatch.pickup_rings.Rings,

    /// What a flight alone keeps that its cues reach (`takeUp`).
    pub const Kept = struct {
        trails: ?*game.missiles.trail.Trails = null,
        flashes: ?*game.environfx.bombard.Bombard = null,
    };

    /// Drawing takes up what a flight's game frames asked of it since the last drawn frame
    /// (`game.main.cues.Cues.takeUp`): the stage's own, and what the flight keeps.
    pub fn takeUp(stage: *const Stage, cues: *game.main.cues.Cues, objects: *game.create.Objects, kept: Kept) void {
        cues.takeUp(.{
            .objects = objects,
            .trails = kept.trails,
            .atmospheres = stage.atmospheres,
            .escort_marker = stage.escort_marker,
            .flashes = kept.flashes,
            .sky = stage.sky,
            .space = stage.space,
            .textures = stage.textures,
            .cockpit = if (stage.cockpit.shown) |*shown| &shown.model else null,
        });
    }

    /// Draws a flight's frame in a window of `size`. The camera and the projection are the
    /// shot's, the cockpit's model hangs from the camera and the radar's backing stands on the
    /// radar, the display is told where it is seen from, and the frame draws the copy
    /// (`game.main.drawFrame`). The view's cut is then done with.
    ///
    /// The radar's backing is hidden with the radar, where a mod's display stands in for it, and
    /// under a pause menu, which stands in the radar's place.
    pub fn draw(stage: *const Stage, size: [2]u32, shot: Shot) !void {
        const context = stage.context;
        const display = stage.display;
        const place = shot.camera.place;
        context.camera = .{ .position = place.position, .orientation = place.orientation };
        context.projection = shot.projection;
        if (stage.cockpit.shown) |*shown| if (shot.camera.cockpit_place) |placed| game.main.cockpit.place(&shown.model, place, placed);
        stage.backing.place(context.projection, place, display.ui_scale.of(size), display.placements.get(.radar));
        display.device = stage.gpu.interface();
        display.screen = size;
        display.sight = .{ .place = place, .projection = context.projection };
        display.cockpit_mode = shot.drawn.player.viewing.cockpit_mode;
        const menu_up = shot.drawn.clock.paused or display.network_pause != null;
        try game.main.drawFrame(stage.gpa, stage.frame.allocator(), stage.scene, context, .of(shot.drawn, .{
            .space = stage.space,
            .sky = stage.sky,
            .camera = place.position,
            .random = stage.random,
            .cut = shot.camera.cut,
            .overlay = display.overlay(),
            .cockpit = if (stage.cockpit.shown) |*shown| &shown.model else null,
            .backing = if (menu_up or display.placements.get(.radar).hidden) null else stage.backing,
            .kills_shown = stage.devices.active(.display_kills, false),
            .ahead = shot.ahead,
            .pickup_rings = if (shot.pickup_rings) stage.pickup_rings else null,
            .trails = shot.trails,
            .lock_rings = stage.lock_rings,
            .chase = stage.chase,
            .display = &display.drawing,
            .shields = stage.shields,
            .rays_drawing = shot.rays_drawing,
            .tractors_drawing = stage.tractors_drawing,
            .rippers_drawing = shot.rippers_drawing,
            .atmospheres = stage.atmospheres,
            .escort_marker = stage.escort_marker,
            .interference = &display.drawing.interference,
            .respawns = shot.respawns,
            .wall = shot.wall,
            .environment = shot.environment,
            .countermeasures = shot.countermeasures,
        }), stage.driver.interface());
        shot.camera.cut = false;
    }
};

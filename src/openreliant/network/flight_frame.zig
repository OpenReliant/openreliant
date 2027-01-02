//! The client's view of a host snapshot, in the records the flight renderer and HUD already read.
const std = @import("std");
const log = std.log.scoped(.flight_frame);
const engine = @import("openreliant").engine;
const game = engine.game;
const flight_input = @import("flight_input.zig");
const wire = @import("wire.zig");
const stock = @import("stock_arena.zig");
const Projectiles = @import("projectiles.zig");
const FlightFrame = @This();

/// One predict-and-correct lane per object slot: pilots' ships, an arena's rocks and a mission's
/// objects all take their lane by their slot.
const lanes = game.gameobj.max_objects;
const powerups = game.deathmatch.powerups;

drawn: game.main.Drawn,
rays_drawing: game.erayfx.Drawing,
rippers_drawing: game.airipper.Drawing,
tables: game.create.Stats,
random: engine.random.Random = .{},
round_start: u32 = 0,
tick: ?u32 = null,
scenery_tick: u32 = 0,
/// What the host's fixed gates last showed (`presentGates`).
gates_page: ?wire.GatesPage = null,
/// What the host's jumps last showed (`presentJumps`).
jump_page: ?wire.JumpPage = null,
bomb_was_active: ?bool = null,
shadow_was_active: ?bool = null,
vampires_started: bool = false,
host_ship_reuse: [wire.slots]u32 = @splat(0),
/// The pilot's held flight command, which the local simulation applies to the pilot's own ship
/// each step it runs (`submitPlayerCommand`). The original simulated the player's ship on the
/// player's own machine outright (`FUN_004b5590`); under the host's authority the same feel comes
/// from the client's simulation running the held command and each snapshot correcting the result.
command: engine.input.flight.Command = .{},
/// The simulation's step takes devices but a client's never reads them: the graphical client
/// samples the controls once a frame into `command`.
devices: engine.input.Devices = .{},
/// The tick the last step reached and the command it flew, which the client sends the host so
/// it flies the pilot's ship the same way at the same step.
flown: ?Flown = null,
/// Whether the local simulation has started its clock.
running: bool = false,
/// Where the local simulation carried each ship, step by step, which each snapshot is matched
/// against at the same moment (`correct`); rocks and a mission's objects share the lanes (Rocket
/// League GDC 2018 predicts every object; Fiedler, "Snapshot Interpolation").
tracks: [lanes]Track = @splat(.{}),
/// What each tracked object still has to take in of its last correction, a share every step (`ease`).
easing: [lanes]Ease = @splat(.{}),
/// The facing and tick each rock was last seen at, and the filtered turn carried between them.
rock_seen: [wire.Rocks.max]?RockPrior = @splat(null),
rock_spin: [wire.Rocks.max]?Vector = @splat(null),
/// The mission clock of the snapshot last applied, whose step the scenery rides.
applied_clock: i32 = 0,
/// How far each ship is drawn from where its simulation flies it, taken away over the next
/// frames so a correction never moves a drawn ship at once (Fiedler, "Networked Physics"):
/// `position` in world space, `turn` applied after the ship's orientation. The pilot's own ship
/// is one of these: its offset is the camera's. A mission's objects have them too.
offsets: [lanes]struct { position: Vector = @splat(0), turn: engine.surrender.math.Matrix = engine.surrender.math.identity } = @splat(.{}),
/// The host's echo of every pilot's command, step by step, which the simulation flies the
/// other pilots' ships by (Rocket League GDC 2018).
commands: CommandRing = .{},
/// The pilot's held trigger this frame, which the muzzle prediction fires through the single
/// player path while the host alone decides what each shot does (Overwatch GDC 2017).
own_trigger: bool = false,
/// The presses made since the last step, which the next step flies once and sends the host
/// with its tick, so the host flies them at the same step.
pending: flight_input.Step = .{},
/// The client's own predicted bolts, oldest first, each given up when the host's shot for it
/// arrives: `index` the local bullets pool slot, `fired_at` the client tick it left at.
own_muzzles: struct {
    const depth = 16;
    entries: [depth]struct { index: u8, fired_at: i32 } = undefined,
    count: u8 = 0,
    next: u8 = 0,
} = .{},
/// The host's margin of the pilot's inputs, in ticks, while the clock takes in its last
/// correction (`reconcile`).
margin: ?f32 = null,
/// The host tick the last margin report rode.
margin_tick: i32 = 0,
/// Microseconds the mission clock runs ahead of real time, so the host's snapshots arrive at a
/// steady lead (`keepClock`).
skew_us: i64 = 0,
/// What remains of the skew to take in, a little each frame.
owed_us: f32 = 0,
/// How far the mission clock is ahead of the host's when its snapshots arrive, in ticks, held
/// near its lows so a late snapshot does not pull the clock back.
lead: ?f32 = null,
/// The real time of the last frame, in microseconds.
frame_us: i64 = 0,
/// The host's mission objects, as its messages brought them (`mirror.Replica`).
mirror: *wire.mirror.Replica,
/// The host's reuse of each slot the client shows one of the host's objects in.
mirror_reuses: [lanes]?u32 = @splat(null),
/// The tick of the host's state each slot shows.
mirror_ticks: [lanes]u32 = @splat(0),
/// The host's wing as it last came (`mirror.Replica.wingAt`).
mirror_wing: game.mission.WingSlots = @splat(null),
lead_announced: bool = false,
script_aim: u32 = 0,
scanner_command: u32 = 0,
landing_camera: ?game.camera.Place = null,
camera: game.camera.Camera = .{},
landing_tick: u32 = 0,
radio_tick: u32 = 0,
director: ?wire.MissionView.Director = null,
respawns: game.deathmatch.respawn.View = .{},
wall: game.deathmatch.Boundary.Flashes = .{},
wall_mesh: ?engine.surrender.surrenderlib.srapiext.Mesh = null,
loaded: ?*game.mission.Loaded = null,
environment: game.environfx.Environment = .{},
beacon_slots: [wire.beacon_count]?u16 = @splat(null),
dark_reign: ?struct {
    relay: game.gameobj.ObjectRef,
    tower: game.gameobj.ObjectRef,
    cannon: game.aiioncan.View = .{},
} = null,
rocks: stock.RockSlots = .{},
pickups: powerups.Pickups = .{},
mine_start: ?u16 = null,
host_mines: [powerups.mine_count]?u32 = @splat(null),
shot_ended_at: [game.guns.max_bullets]i32 = @splat(-1),
wreck_seen_at: [wire.slots]i32 = @splat(-1),
death_view: ?DeathView = null,
/// Whether the pilot, out of the game, watches the other pilots' ships (`spectating`, `0x0057E058`),
/// and whose (`watched_player`, `0x00588324`).
spectating: bool = false,
watched: ?u16 = null,
spin_outs: game.aiexplode.SpinOuts = .{},
eject_view: ?struct { started: i32, offset: engine.surrender.math.Vector } = null,
ending_scene: ?EndingScene = null,
/// Whether the pilot's own ending scene is over and the pilot is back with the crew (`rejoinCrew`).
out: bool = false,
/// Whether the pilot landed in that scene.
landed: bool = false,
/// Set until the host's objects are next presented, which then shows without sound what the pilot
/// missed during the scene.
catching_up: bool = false,
effect_tick: ?i32 = null,
blast_started: ?i32 = null,
/// Whether the flight, not the pilot, chose the view at the last snapshot (`apply`).
view_taken: bool = false,
audio: ?Audio = null,
/// The controller's force feedback (`CombatAssets.forces`), which the pilot's own guns and
/// afterburner start (`rumble`).
forces: ?*engine.input.force.Forces = null,
/// Single player's world, for its settings (`CombatAssets.shows`).
shows: ?*const game.gameobj.World = null,
/// What the flight asks of drawing, as the game frames ask it in single player: a planet made or
/// gone, for its atmosphere (`main.cues`).
cues: game.main.cues.Cues,
/// The Dark Reign's own pictures, in its arena.
extras: ?game.create.extra.Images = null,
/// The nebula the flight last asked drawing for (`askSky`); none before its first frame.
sky_asked: ?u32 = null,
engine_ship: ?game.gameobj.ObjectRef = null,
lock_tone: game.main.lock.Tone = .{},
projectiles: ?Projectiles = null,

/// The camera on a ship's end: the pilot's own, or, while spectating, the watched pilot's
/// (`explode_ship_init`, `0x0040893B`).
pub const DeathView = struct {
    started: i32,
    watching_from: ?engine.surrender.math.Vector,
    subject: u16,
};

const EndingScene = struct {
    const most_ticks = 60 * game.main.ticks_per_second;

    camera: game.camera.Camera = .{},
    controls: engine.input.Devices = .{},
    expires: u64,
    landing: bool,
    jump_only: bool = false,
    landed: bool = false,
    finished: bool = false,
    /// The player's record from before the scene, which `rejoinCrew` puts back.
    player: engine.input.Player,
};

/// The host chooses the outcome. The stock orders, camera and effects play on this pilot's
/// presentation copy after the ship has left the shared action.
pub fn startEnding(frame: *FlightFrame, result: wire.MissionView, types: game.create.Types, textures: *engine.surrender.surrenderlib.srtexture.Table, now: u64) !void {
    const kind = result.ending_scene;
    if (kind == .none or frame.ending_scene != null or frame.out) return;
    const player = frame.drawn.player;
    errdefer frame.ending_scene = .{ .landing = false, .expires = 0, .finished = true, .player = player };
    var scene = frame.endingWorld(types);
    const all = scene.objects;
    const index = all.player;
    if (!all.slots[index].object.created) return error.MissingEndingShip;
    const orders: game.aigeneric.Context = .of(scene);
    const actor = &all.slots[index].object;
    for (all.slots[0..all.count], 0..) |*slot, at| slot.object.flags.disabled = at != index;
    frame.drawn.display.target = null;
    frame.drawn.player.ending = result.ending;
    all.player_states[index].membership = .local_rules;
    frame.director = null;
    actor.flags.sent_off = false;
    actor.flags.hidden = false;
    actor.flags.jumping = false;
    actor.flags.no_collisions = kind != .pod_shot;
    actor.invulnerable = .none;
    game.aigeneric.popAll(orders, index);
    // The jumps that the host ran end here. The ending's own jump runs on this machine.
    game.jump.mirror(scene, &.{});
    const carrier: ?game.gameobj.Type = switch (kind) {
        .reliant_landing, .jump_to_reliant => .of(.reliant),
        .yamato_landing, .jump_to_yamato => .of(.yamato),
        else => null,
    };
    const jumping = switch (kind) {
        .jump_out, .jump_to_reliant, .jump_to_yamato => true,
        else => false,
    };
    if (carrier) |kind_of_carrier| {
        const home = (try game.create.make(scene, null, kind_of_carrier)) orelse return error.MissingLandingCarrier;
        frame.drawn.player.carrier = .of(all, home);
        if (!game.aigeneric.giveShip(orders, index, .land, home, null)) return error.MissingLandingOrder;
    } else if (!jumping) {
        frame.drawn.effects.tractors = try .init(frame.drawn.gpa, textures);
        scene.tractors = &frame.drawn.effects.tractors.?;
        game.aieject.awaitPickup(&all.slots[index]);
        game.aieject.beginPickup(.of(scene), index, switch (kind) {
            .rescue => .rescued,
            .capture => .captured,
            .pod_shot => .killed,
            else => unreachable,
        }, .queued);
    }
    if (jumping) {
        if (scene.jump_effects == null) scene.jump_effects = try frame.makeJumpEffects(textures);
        if (!game.aigeneric.giveShip(.of(scene), index, .jump_out, index, null)) return error.MissingJumpOrder;
        actor.flags.sent_off = true;
    }
    const clock = &frame.drawn.clock;
    clock.timer_at = now;
    clock.ran_to = clock.game_ticks;
    frame.ending_scene = .{ .landing = carrier != null, .jump_only = kind == .jump_out, .expires = now + EndingScene.most_ticks, .player = player };
    frame.stepEnding(types, now);
}

/// The world an ending plays in. No host follows it, so this machine makes its ships and decides
/// its hits, such as those on a pod the Sabre shoots down.
fn endingWorld(frame: *FlightFrame, types: game.create.Types) game.gameobj.World {
    var scene = frame.world();
    scene.presentation_only = false;
    scene.spawn = .{ .tables = &frame.tables, .types = types };
    return scene;
}

/// Makes the jump effects the flight draws.
fn makeJumpEffects(frame: *FlightFrame, textures: *engine.surrender.surrenderlib.srtexture.Table) !*game.jump.effect.Effects {
    frame.drawn.effects.jump_effects = @as(game.jump.effect.Effects, undefined);
    const effects = &frame.drawn.effects.jump_effects.?;
    effects.init(frame.drawn.gpa, textures) catch |err| {
        frame.drawn.effects.jump_effects = null;
        return err;
    };
    return effects;
}

/// Whether another pilot is still in the mission, for a pilot who is out of it to watch.
fn crewFlies(snapshot: *const wire.Snapshot, own: u16) bool {
    for (snapshot.ships, 0..) |entry, index| {
        const ship = entry orelse continue;
        if (index != own and !ship.dying) return true;
    }
    return false;
}

/// Once the pilot's ending scene is over and while other pilots fly on, puts back what the scene
/// changed in this machine's copy of the world. The host's next state then brings the world up to
/// date, and the pilot watches the crew (`spectate`), as `mission_frame` has it in a network game
/// (`0x004926CE`).
pub fn rejoinCrew(frame: *FlightFrame, snapshot: *const wire.Snapshot) void {
    const ending = if (frame.ending_scene) |*scene| scene else return;
    const scene = frame.world();
    const all = scene.objects;
    const own = all.player;
    if (!ending.finished or !crewFlies(snapshot, own)) return;
    for (all.slots[0..lanes], 0..) |*slot, at| {
        const index: u16 = @intCast(at);
        slot.object.flags.disabled = false;
        const kept = if (index < all.players) index != own else if (frame.mirror.at(index, std.math.maxInt(u32))) |held|
            frame.mirror_reuses[index] == held.reuse
        else
            false;
        if (kept or !slot.object.created) continue;
        game.create.leavesWorld(scene, index);
        game.create.resetSlot(.of(scene), index);
        frame.mirror_reuses[index] = null;
    }
    frame.mirror_ticks = @splat(0);
    all.player_states[own].membership = .vacant;
    all.bullets.reset();
    if (frame.projectiles) |*shown| shown.reset(all);
    if (frame.drawn.effects.tractors) |*tractors| tractors.deinit();
    frame.drawn.effects.tractors = null;
    if (scene.jump_effects) |effects| effects.reset();
    frame.drawn.variables = null;
    frame.drawn.player = ending.player;
    frame.drawn.player.showing = .everything;
    frame.landed = ending.landed;
    frame.ending_scene = null;
    frame.death_view = null;
    frame.eject_view = null;
    frame.landing_camera = null;
    frame.running = false;
    frame.catching_up = true;
    frame.out = true;
    frame.spectating = true;
    frame.watched = null;
}

pub fn stepEnding(frame: *FlightFrame, types: game.create.Types, now: u64) void {
    const ending = &frame.ending_scene.?;
    if (ending.finished) return;
    const clock = &frame.drawn.clock;
    if (clock.paused) {
        ending.expires += now -| clock.timer_at;
        clock.skipTo(now);
        return;
    }
    if (now >= ending.expires) {
        std.log.warn("the local co-op ending did not finish in time", .{});
        ending.finished = true;
        return;
    }
    const drawn = &frame.drawn;
    var scene = frame.endingWorld(types);
    scene.variables = &drawn.variables.?;
    clock.advanceTo(now);
    _ = game.main.gameFrames(clock, &ending.controls, null, scene, .in_turn, null);
    ending.landed = ending.landing and scene.variables.?.mission_over != 0;
    const all = scene.objects;
    ending.finished = if (ending.jump_only)
        all.slots[all.player].running(.jump_out) == null
    else if (ending.landing)
        ending.landed
    else
        game.main.missionOver(scene);
    const viewing = &drawn.player.viewing;
    const seen = viewing.objectIn(all) orelse all.player;
    ending.camera.frame(.{
        .object = .of(&all.slots[seen]),
        .player = .of(&all.slots[all.player]),
        .ticks = clock.frameTicks(),
        .now = clock.viewTime(),
        .random = &frame.random,
        .landing = game.ailand.seen(all, seen),
        .game = scene,
        .viewing = viewing,
    });
}

/// `mission_frame` (`0x004926CE`) in a network game: once the camera has watched a ship's end for
/// `game.main.end_watched` ticks, the pilot watches the next pilot (`camera_watch_next_player`),
/// where the single-player game would end the mission. With nobody left to watch, the game ends
/// the mission on that machine; the host decides that here, and the camera stays on the ship's end.
///
/// **Fix:** the game keeps the camera on a pilot who has left the game; OpenReliant watches the next.
fn spectate(frame: *FlightFrame, own: u16) void {
    const all = frame.drawn.objects;
    if (frame.death_view) |death| {
        if (frame.drawn.clock.frame_start <= death.started + game.main.end_watched) return;
        const next = game.camera.nextWatched(all, own, frame.watched orelse own) orelse return;
        frame.death_view = null;
        frame.spectating = true;
        frame.watched = next;
        return;
    }
    if (!frame.spectating) return;
    const next = game.camera.nextWatched(all, own, frame.watched orelse own);
    if (frame.watched) |watched| {
        const seen = &all.slots[watched].object;
        const adrift = seen.flags.ejected and !seen.flags.targetable;
        if (seen.created and !(adrift and next != null and !all.slots[next.?].object.flags.ejected)) return;
    }
    frame.watched = next;
}

/// COCKPIT CAMERA while spectating (`0x004776ED`): the next pilot's ship, even while the camera
/// watches a pilot's end.
pub fn watchNext(frame: *FlightFrame, own: u16) void {
    if (!frame.spectating) return;
    const next = game.camera.nextWatched(frame.drawn.objects, own, frame.watched orelse own) orelse return;
    frame.death_view = null;
    frame.watched = next;
}

pub fn create(gpa: std.mem.Allocator, local: *const game.create.Objects, tables: *const game.create.Stats) !*FlightFrame {
    const frame = try gpa.create(FlightFrame);
    errdefer gpa.destroy(frame);
    const mirrored = try wire.mirror.Replica.allocate(gpa);
    errdefer gpa.destroy(mirrored);
    var random: engine.random.Random = .{};
    const objects = try game.create.Objects.create(gpa, &random);
    objects.count = wire.slots;
    objects.players = wire.slots;
    objects.reuses = local.reuses;
    objects.gun_stats = local.gun_stats;
    objects.missile_stats = local.missile_stats;
    objects.bullets.looks = local.bullets.looks;
    objects.bullets.shot_lights = local.bullets.shot_lights;
    frame.* = .{
        .drawn = .{
            .gpa = gpa,
            .objects = objects,
            .arena = .init(gpa),
            .player = .{ .viewing = .{ .cockpit_mode = .chase } },
        },
        .rays_drawing = .{ .gpa = gpa },
        .rippers_drawing = .{ .gpa = gpa },
        .tables = tables.*,
        .random = random,
        .cues = .{ .gpa = gpa },
        .mirror = mirrored,
    };
    // Drawing starts the flight as it starts a mission: without the last one's atmospheres.
    frame.cues.add(.mission_started);
    return frame;
}

pub const CombatAssets = struct {
    textures: *engine.surrender.surrenderlib.srtexture.Table,
    images: ?game.explode.Explosions.Images,
    ordnance_models: game.objects.Effects,
    trails: game.missiles.trail.Trails.Images,
    audio: ?Audio = null,
    explosions: game.explode.Settings,
    /// How the gates' tunnels are built and how the ride rumbles, as in single player.
    gates: game.wgate.Settings = .{},
    /// Whether the Rippers' beams glow, as in single player.
    beam_glow: game.tractor.Glow = .halo,
    /// Whether a jump's flare lights what stands round it, as in single player.
    jump_light: game.jump.effect.Lighting = .flare,
    particles: game.particles.Pool.Settings,
    /// How the damaged ships' smoke is sent and drawn, as in single player.
    smoke: game.particles.Pool.Settings,
    /// The local cockpit, which the client loads for its own ship once it is known, as a
    /// mission's start does in single player (`start.cockpit`); null where there is none.
    cockpit: ?*game.main.cockpit.Cockpit = null,
    archive: ?*const game.bigfile.Hog = null,
    models: game.srofiles.Settings = .{},
    /// The force feedback the pilot's controller plays, as in single player; null where it plays
    /// none.
    forces: ?*engine.input.force.Forces = null,
    /// Single player's world, whose settings for how the game shows things the flight takes
    /// (`World.showAs`).
    shows: ?*const game.gameobj.World = null,
};

pub const Audio = struct {
    commands: *game.hog_snd.commands.Commands,
    sound: *game.hog_snd.Sound,
};

pub fn beginAudio(frame: *FlightFrame, audio: ?Audio) void {
    frame.audio = audio;
    if (audio) |ready| ready.sound.stopMusic();
}

pub fn endAudio(frame: *FlightFrame) void {
    if (frame.audio) |ready| ready.commands.endFlight(ready.sound);
    frame.audio = null;
}

pub fn playAudio(frame: *FlightFrame, listener: game.camera.Place, music: []const wire.MissionMusic, timer: u32, paused: bool) void {
    const audio = frame.audio orelse return;
    const scene = frame.world();
    for (music) |cue| {
        const command = cue.commands(timer);
        audio.sound.playMusic(command.piece.pathOf(), command.piece.loops, command.piece.level, command.when);
    }
    if (paused) return audio.sound.updateMusic();
    audio.commands.play(audio.sound, listener);
    audio.sound.surround(scene.player.showing.surroundings(scene.view()));
    // The frame's sound, as single player's drawn frame hears it (`Hearing.frame`).
    const heard: game.hog_snd.Hearing = .{ .sound = audio.sound, .camera = &listener, .clock = scene.clock, .deathmatch = frame.loaded != null };
    heard.frame(scene);
    if (audio.sound.stdsmp == null) {
        audio.sound.updateMusic();
        audio.sound.update3D(heard.scene(scene));
    }
}

fn setEngineShip(frame: *FlightFrame, scene: game.gameobj.World, ship: ?game.gameobj.ObjectRef) void {
    const audio = frame.audio orelse return;
    if (std.meta.eql(frame.engine_ship, ship)) return;
    if (frame.engine_ship != null) audio.commands.add(.engine_ended);
    if (ship != null) game.sound3d.hearEngine(scene);
    frame.engine_ship = ship;
}

pub fn enableCombat(frame: *FlightFrame, assets: CombatAssets, types: game.create.Types) !void {
    const gpa = frame.drawn.gpa;
    frame.forces = assets.forces;
    frame.shows = assets.shows;
    frame.drawn.effects.explosions = try .init(gpa, assets.images);
    frame.drawn.effects.explosions.?.settings = assets.explosions;
    var kept: game.create.TypeSet = .empty;
    frame.drawn.effects.explosions.?.debris = .load(types, &kept);
    frame.drawn.effects.particles = try .load(gpa, assets.textures, .standard, assets.particles);
    frame.drawn.effects.smoke = try .load(gpa, assets.textures, assets.smoke);
    // The guns' particles and the capital ships' shields, as single player keeps them.
    frame.drawn.effects.gun_particles = try .load(gpa, assets.textures, .{ .distant = assets.smoke.distant });
    frame.drawn.effects.capital_shields = .{};
    frame.drawn.effects.sparks = try .create(gpa, assets.textures);
    frame.drawn.effects.shockwaves = try .create(gpa, assets.textures, .round);
    frame.drawn.effects.flash = .{};
    // The fixed gates' tunnels, which show what the host's do (`presentGates`).
    frame.drawn.effects.gates = try .init(gpa, assets.textures, assets.explosions.detail, assets.gates);
    // The Rippers' beams, likewise.
    frame.drawn.effects.rippers = try .init(gpa, assets.textures);
    if (frame.drawn.effects.rippers.?.look) |*look| look.glow = assets.beam_glow;
    // The ships' jumps, likewise (`game.jump.mirror`).
    (try frame.makeJumpEffects(assets.textures)).lighting = assets.jump_light;
    if (frame.dark_reign != null) {
        frame.drawn.effects.rays = try .init(gpa, assets.textures);
        frame.drawn.effects.ion_cannons = try .init(gpa, assets.textures);
        frame.extras = try .load(assets.textures);
        const scene = frame.world();
        if (frame.dark_reign.?.tower.resolve(scene.objects)) |tower| game.create.extra.hatMade(scene, tower);
    }
    try frame.respawns.load(gpa, assets.textures);
    frame.wall_mesh = try game.deathmatch.Boundary.Flashes.mesh(gpa, assets.textures);
    frame.projectiles = .init(gpa, assets.ordnance_models, assets.trails);
}

pub fn destroy(frame: *FlightFrame) void {
    const gpa = frame.drawn.gpa;
    frame.endAudio();
    if (frame.drawn.radio) |*radio| {
        radio.deinit();
    }
    if (frame.loaded) |loaded| loaded.destroy();
    if (frame.projectiles) |*shown| shown.deinit();
    if (frame.drawn.effects.gates) |*gates| gates.deinit();
    if (frame.drawn.effects.rippers) |*rippers| rippers.deinit();
    frame.rippers_drawing.deinit();
    if (frame.drawn.effects.explosions) |*effects| effects.deinit();
    if (frame.drawn.effects.particles) |*particles| particles.deinit();
    if (frame.drawn.effects.smoke) |*smoke| smoke.deinit();
    if (frame.drawn.effects.gun_particles) |*pools| pools.deinit();
    if (frame.drawn.effects.sparks) |*sparks| sparks.deinit();
    if (frame.drawn.effects.shockwaves) |*rings| rings.deinit(gpa);
    if (frame.drawn.effects.ion_cannons) |*cannons| cannons.deinit();
    if (frame.drawn.effects.tractors) |*tractors| tractors.deinit();
    if (frame.drawn.effects.jump_effects) |*effects| effects.deinit();
    frame.rays_drawing.deinit();
    frame.cues.deinit();
    if (frame.drawn.effects.rays) |*rays| rays.deinit();
    frame.respawns.deinit(gpa);
    if (frame.wall_mesh) |*mesh| mesh.deinit(gpa);
    frame.drawn.objects.destroy();
    frame.drawn.arena.deinit();
    gpa.destroy(frame.mirror);
    gpa.destroy(frame);
}

pub fn presentRadio(frame: *FlightFrame, lines: []const wire.CampaignLine) void {
    const scene = frame.world();
    if (!frame.stepRadio(scene)) return;
    for (lines) |entry| frame.localLine(entry.line).present(scene, entry.tick);
}

/// Steps the radio once for the host's tick, before the tick's lines are said. Whether the radio
/// is on the air.
fn stepRadio(frame: *FlightFrame, scene: game.gameobj.World) bool {
    const radio, const context = game.radio.onAir(scene) orelse return false;
    const tick = frame.tick orelse return false;
    if (frame.radio_tick != tick) {
        radio.step(context, scene.clock.frameTicks(), scene.clock.game_ticks);
        frame.radio_tick = tick;
    }
    return true;
}

/// A line the host sent, with its speaker as this flight knows the ship, or nobody for a ship
/// the flight hasn't seen.
fn localLine(frame: *const FlightFrame, sent: game.radio.RoutedLine) game.radio.RoutedLine {
    var line = sent;
    if (line.speaker == .ship) {
        if (frame.seenObject(line.speaker.ship.object)) |slot| {
            line.speaker.ship.object = .of(frame.drawn.objects, slot);
        } else {
            line.speaker = .{ .other = game.radio.nobody };
        }
    }
    return line;
}

/// Shows what the host said happened to the pilot's own ship, by the code that shows it in
/// single player (`collision.HitFeedback.Addressed.present`): the display's interference, a
/// blow's shake and its push on the controller, an armour quadrant's flash, Betty's warning, the
/// hull's sounds, a line said to the pilot and a shockwave's shake. What was for a ship the host
/// has since replaced is passed over.
pub fn presentFeedback(frame: *FlightFrame, sent: *const wire.Feedback) void {
    const scene = frame.world();
    const all = scene.objects;
    if (frame.host_ship_reuse[all.player] != sent.ship) return;
    const viewer = all.playerBinding(all.player) orelse return;
    var effect = sent.effect;
    switch (effect) {
        .radio_line => |*line| {
            if (!frame.stepRadio(scene)) return;
            line.* = frame.localLine(line.*);
        },
        .kill_remarks => |*remarks| {
            if (!frame.stepRadio(scene)) return;
            for (&remarks.lines) |*held| if (held.*) |line| {
                held.* = frame.localLine(line);
            };
        },
        else => {},
    }
    const notice: game.collision.HitFeedback.Addressed = .{ .recipient = viewer, .tick = sent.tick, .effect = effect };
    _ = notice.present(scene);
}

pub fn presentProjectiles(frame: *FlightFrame, pages: *const [wire.ordnance.Page.pages]?wire.ordnance.Page) !void {
    if (frame.projectiles) |*shown| try shown.apply(frame.world(), pages, frame.tick orelse return);
}

pub fn loadArena(frame: *FlightFrame, files: stock.Files, scenario: wire.Scenario, types: game.create.Types) !void {
    const drawn = &frame.drawn;
    frame.loaded = try files.load(drawn.gpa, scenario, .{
        .objects = drawn.objects,
        .player = &drawn.player,
        .clock = &drawn.clock,
        .shake = &drawn.shake,
        .random = &frame.random,
        .spawn = .{ .tables = &frame.tables, .types = types },
        .environment = &frame.environment,
    });
    frame.rocks = try .collect(drawn.objects);
    frame.pickups = try .collect(drawn.objects);
    frame.mine_start = try powerups.reserveMines(drawn.objects);
    if (scenario == .dark_reign) {
        const Round = game.deathmatch.dark_reign.Round;
        frame.dark_reign = .{
            .relay = Round.find(drawn.objects, .comms_relay) orelse return error.MissingCommsRelay,
            .tower = Round.find(drawn.objects, .darkreign) orelse return error.MissingDarkReign,
        };
    }
    if (scenario != .nuclear_threat) return;
    var count: usize = 0;
    for (drawn.objects.slots[0..drawn.objects.count], 0..) |*slot, index| {
        if (!slot.object.created or slot.object.type.base() != .dm_beacon) continue;
        if (count == frame.beacon_slots.len) return error.InvalidArenaBeacons;
        frame.beacon_slots[count] = @intCast(index);
        count += 1;
    }
    if (count != frame.beacon_slots.len) return error.InvalidArenaBeacons;
}

pub fn applyRoster(frame: *FlightFrame, roster: wire.Roster) void {
    const all = frame.drawn.objects;
    const local_team = if (roster.pilots[all.player]) |local| local.team else null;
    for (roster.pilots, 0..) |entry, index| {
        const membership = &all.player_states[index].membership;
        if (membership.* != .joined) continue;
        const peer = entry orelse continue;
        if (peer.generation != membership.joined.generation) continue;
        membership.joined.name.set(peer.name.slice());
        if (all.arena_scores == .teams) {
            membership.joined.team = peer.team;
            all.slots[index].object.side = if (local_team == peer.team) .friendly else .hostile;
        }
    }
}

pub fn weaponAim(frame: *FlightFrame) wire.ordnance.Aim {
    const all = frame.drawn.objects;
    var aim: wire.ordnance.Aim = .{ .reuse = frame.host_ship_reuse[all.player], .script_aim = frame.script_aim, .blind_fire = frame.drawn.display.aim.blind_fire };
    const entry = game.ai.controlEntry(all, all.player) orelse return aim;
    const target = entry.target.slotIn(all) orelse return aim;
    if (target != all.player and target < wire.slots and all.playerBinding(target) != null)
        aim.target = .{ .slot = target, .reuse = frame.host_ship_reuse[target] };
    if (frame.mirror_reuses[target]) |reuse| aim.target = .{ .slot = target, .reuse = reuse };
    const component = entry.target.resolve(all).component;
    if (aim.target != null and component >= 0) aim.component = @intCast(component);
    return aim;
}

pub fn seenObject(frame: *const FlightFrame, ref: ?game.gameobj.ObjectRef) ?u16 {
    const object = ref orelse return null;
    const all = frame.drawn.objects;
    if (!all.slots[object.slot].object.created) return null;
    const reuse = if (object.slot < all.players) frame.host_ship_reuse[object.slot] else frame.mirror_reuses[object.slot];
    return if (reuse == object.reuse) object.slot else null;
}

pub fn presentGuide(frame: *FlightFrame, guide: wire.MissionView.Guide) void {
    const all = frame.drawn.objects;
    const ship = &all.slots[all.player];
    const escort = frame.seenObject(guide.escort);
    ship.object.escort_point = .from(escort);
    all.escort_place = null;
    if (escort) |at| all.placeEscort(at, guide.escort_place);
    ship.object.nav_point = .from(frame.seenObject(guide.nav));
    frame.drawn.player.primary_target = if (frame.seenObject(guide.primary)) |target| .of(all, .at(target, null)) else null;
    if (guide.aim != frame.script_aim) scripted: {
        const target = if (guide.target) |aim| frame.seenObject(aim.object) orelse break :scripted else null;
        const part: ?u16 = if (guide.target) |aim| if (aim.component) |component| component else null else null;
        const aim = game.aigeneric.Target.at(target orelse 0, part);
        const chosen: game.aigeneric.Target = if (target != null) aim else .none;
        if (engine.input.setPilotTarget(&frame.drawn.display, all, all.player, chosen.index, chosen.component, false))
            frame.script_aim = guide.aim;
    }
    const scanner = &frame.drawn.player.scanner;
    const target = frame.seenObject(guide.scanner_target);
    if (scanner.object != target or frame.scanner_command != guide.scanner_command) {
        frame.scanner_command = guide.scanner_command;
        scanner.set(target);
        frame.drawn.display.restartScanner();
    }
    const scene = frame.world();
    scanner.frame(scene, scene.clock.frame_start);
    const landing = guide.landing orelse return;
    const at = frame.seenObject(landing.carrier) orelse return;
    const carrier = &all.slots[at];
    const view: game.camera.View = if (landing.view == .tube) .landing_tube else .landing_aside;
    if (frame.landing_camera == null) game.ailand.reliant.openTube(frame.world(), carrier);
    const tick = frame.tick orelse return;
    if (tick != frame.landing_tick) {
        game.gameobj.updateTree(&carrier.object.root, if (carrier.model) |*model| model else null, null);
        frame.landing_tick = tick;
    }
    frame.drawn.player.showing = .landing;
    frame.drawn.player.viewing.view = view;
    frame.view_taken = true;
    frame.drawn.player.viewing.last = view;
    for (all.slots[0..all.count], 0..) |*slot, index| {
        slot.object.flags.hidden = index != all.player and index != at;
    }
    frame.landing_camera = game.camera.reliantLanding(landing.tube, carrier.drawn.orientation, ship.drawn.position, view);
}

/// Takes up the host's mission objects once the client's views reach them (`mirror.Replica`).
/// Each slot holds what the host's object holds (`mirror.Record`): its damage, its orders, its
/// flags and the rest. The client's simulation flies each object between the host's states, and
/// each new state is flown on to the present as another pilot's ship is (`flyToNow`), so the
/// object moves every frame and a correction only fades in where it is drawn. The wing comes with
/// the objects.
pub fn presentMirror(frame: *FlightFrame, inbox: *wire.mirror.Inbox, types: game.create.Types) !void {
    try inbox.deliver(frame.mirror);
    const tick = frame.tick orelse return;
    var scene = frame.world();
    scene.spawn = .{ .tables = &frame.tables, .types = types };
    if (frame.catching_up) scene.sounds = null;
    frame.catching_up = false;
    const all = scene.objects;
    if (frame.mirror.wingAt(tick)) |wing| if (!std.meta.eql(wing, frame.mirror_wing)) {
        // Every machine lists the wing in the host's order, slot 0 first, as `mission_start` does.
        frame.mirror_wing = wing;
        all.wing = wing;
        all.slots[all.player].object.wing = .player;
        game.main.startWing(all);
    };
    // The host's moments show as the clock reaches them, of the objects as the client holds them
    // before and after their new states.
    frame.showMoments(scene, null);
    for (all.players..lanes) |index| {
        const held = frame.mirror.at(index, tick) orelse continue;
        if (held.tick <= frame.mirror_ticks[index]) continue;
        // A state from ahead of the simulation is taken up once the clock reaches it.
        if (held.reuse != 0 and frame.drawn.clock.mission_ticks -% held.clock < 0) continue;
        frame.mirror_ticks[index] = held.tick;
        try frame.showMirrored(scene, @intCast(index), held);
    }
    frame.showMoments(scene, null);
}

/// How long a moment waits for the objects it made to arrive, in mission ticks: a second. It then
/// shows without them, or goes unshown where its own object never came.
const moment_wait = game.main.ticks_per_second;

/// Shows the host's moments the clock has reached (`game.moments.show`), each once and in order
/// for each object, where the client holds the object as the host had it then and the objects the
/// moment made. With `forced`, it shows at once every moment of the object the client holds in
/// that slot, which is about to go.
fn showMoments(frame: *FlightFrame, scene: game.gameobj.World, forced: ?u16) void {
    const replica = frame.mirror;
    const now = frame.drawn.clock.mission_ticks;
    var waiting: std.StaticBitSet(lanes) = .empty;
    var at: usize = 0;
    while (at < replica.pendingMoments().len) {
        const noted = replica.pendingMoments()[at];
        const body = &noted.body;
        const holds = frame.mirror_reuses[body.slot] == body.reuse;
        if (forced) |slot| {
            if (body.slot != slot or !holds) {
                at += 1;
                continue;
            }
        } else if (waiting.isSet(body.slot) or now -% noted.due < 0) {
            waiting.set(body.slot);
            at += 1;
            continue;
        } else if (!holds or !frame.holdsMade(body)) {
            if (now -% noted.due > moment_wait) {
                if (holds) frame.showMoment(scene, &noted);
                replica.dropMoment(at);
                continue;
            }
            waiting.set(body.slot);
            at += 1;
            continue;
        }
        frame.showMoment(scene, &noted);
        replica.dropMoment(at);
    }
}

/// Whether the client holds each object the moment made as the host made it.
fn holdsMade(frame: *const FlightFrame, body: *const wire.mirror.Noted.Body) bool {
    for (body.made) |entry| if (entry) |made| if (frame.mirror_reuses[made.slot] != made.reuse) return false;
    return true;
}

fn showMoment(frame: *FlightFrame, scene: game.gameobj.World, noted: *const wire.mirror.Noted) void {
    var moment = noted.asMoment();
    // An object the moment made that the client doesn't hold is left out of the show.
    for (noted.body.made, &moment.made) |entry, *slot| if (entry) |made| {
        if (frame.mirror_reuses[made.slot] != made.reuse) slot.* = null;
    };
    game.moments.show(scene, noted.body.slot, &moment, noted.due);
}

/// Shows the host's state `held` in slot `index`: makes the object where the slot holds none
/// or another, removes it where the host's slot is empty, and otherwise takes the state in and
/// flies it on to the present (`flyToNow`).
fn showMirrored(frame: *FlightFrame, scene: game.gameobj.World, index: u16, held: wire.mirror.Replica.Held) !void {
    const all = scene.objects;
    const shown = &frame.mirror_reuses[index];
    if (shown.* != null and shown.* != held.reuse) {
        // What the object still has to show of its end shows before it goes.
        frame.showMoments(scene, index);
        game.create.leavesWorld(scene, index);
        game.create.resetSlot(.of(scene), index);
        shown.* = null;
    }
    if (held.reuse == 0) return;
    const slot = &all.slots[index];
    const made = shown.* == null;
    if (made) {
        const spawn = scene.spawn orelse return error.MissingSceneModels;
        _ = try game.create.createObject(all, spawn.tables, spawn.types, index, held.record.object.type, 0, held.pose.position, scene.random);
        all.count = @max(all.count, index + 1);
        shown.* = held.reuse;
        all.reuses[index] = held.reuse;
    }
    const before = motion.Kinematics.of(&slot.object);
    const drawn = slot.drawn;
    held.record.copyTo(slot);
    held.pose.put(&slot.object, &slot.drawn);
    if (made) game.create.madeInWorld(scene, index);
    game.cloak.follow(scene, index, held.record.cloaking);
    frame.flyToNow(index, before, drawn, held.clock, false);
    // A new object is drawn where it is from the first, and a ship riding its carrier where the
    // carrier is (`launch.hold`).
    if (made or held.record.seat != null) {
        frame.offsets[index] = .{};
        slot.drawn = .{ .position = slot.object.root.next_position.vector(), .orientation = slot.object.root.next_orientation };
        if (slot.model) |*model| model.place(slot.drawn.position, slot.drawn.orientation);
    }
}

/// Takes what the host's fixed gates show, which each frame gives the client's own tunnels
/// (`wgate.Gates.show`).
pub fn presentGates(frame: *FlightFrame, page: *const wire.GatesPage) void {
    const tick = frame.tick orelse return;
    if (page.tick <= tick) frame.gates_page = page.*;
}

/// Takes what the host's jumps show, which each frame gives the client's own jump effects
/// (`jump.mirror`).
pub fn presentJumps(frame: *FlightFrame, page: *const wire.JumpPage) void {
    const tick = frame.tick orelse return;
    if (page.tick <= tick) frame.jump_page = page.*;
}

pub fn presentScenery(frame: *FlightFrame, scenery: *const wire.Scenery, types: game.create.Types) !void {
    const tick = frame.tick orelse return;
    if (scenery.tick > tick or scenery.tick <= frame.scenery_tick) return;
    // The scenery rides the step of the last applied snapshot, whose clock carries the same
    // moment in mission ticks the tracks are recorded in.
    try frame.presentRocks(&scenery.rocks, frame.applied_clock);
    try frame.presentMines(&scenery.mines, types);
    frame.scenery_tick = scenery.tick;
}

/// The shortest signed way from one angle to another.
fn angleDelta(from: f32, to: f32) f32 {
    const tau = 2 * std.math.pi;
    return @mod(to - from + std.math.pi, tau) - std.math.pi;
}

/// A rock the host sends once places it exactly; the next pair of sceneries measures its turn,
/// which the simulation carries it by from then (Rocket League GDC 2018), and every later
/// scenery only eases the drift the wire's quantized angles leave (`correctRock`).
fn presentRocks(frame: *FlightFrame, rocks: *const wire.Rocks, tick: i32) !void {
    const math = engine.surrender.math;
    const all = frame.drawn.objects;
    if (rocks.count != frame.rocks.count) return error.ArenaRockCountMismatch;
    for (rocks.angles[0..rocks.count], 0..) |entry, at| {
        const index: u16 = @intCast(frame.rocks.entries[at].resolve(all) orelse continue);
        const slot = &all.slots[index];
        slot.object.flags.disabled = entry == null;
        const facing = entry orelse {
            frame.rock_seen[at] = null;
            frame.rock_spin[at] = null;
            frame.tracks[index] = .{};
            frame.easing[index] = .{};
            continue;
        };
        const angles = math.angles(wire.unpackFacing(facing));
        const prior = frame.rock_seen[at];
        frame.rock_seen[at] = .{ .tick = tick, .angles = angles };
        if (prior == null or !slot.object.created) {
            game.objects.setPlace(&slot.object, &slot.drawn, .{ .position = slot.drawn.position, .orientation = wire.unpackFacing(facing) });
            if (slot.model) |*model| model.place(slot.drawn.position, slot.drawn.orientation);
            frame.tracks[index] = .{};
            frame.easing[index] = .{};
            continue;
        }
        frame.spinRock(at, index, prior.?, tick, angles);
        frame.correctRock(index, facing, tick);
    }
}

/// Feeds the rock the rates the host was seen turning it by: with each rate already at its
/// settle target, `steer` holds it there, so both simulations turn the rock identically.
fn spinRock(frame: *FlightFrame, at: usize, index: u16, prior: RockPrior, tick: i32, angles: Vector) void {
    const flight = frame.drawn.objects.slots[index].flight orelse return;
    const steps: f32 = @floatFromInt(@max(1, @divTrunc(tick -% prior.tick, game.gameobj.ticks_per_step)));
    const seen: Vector = .{
        angleDelta(prior.angles[0], angles[0]) / steps,
        angleDelta(prior.angles[1], angles[1]) / steps,
        angleDelta(prior.angles[2], angles[2]) / steps,
    };
    // The wire quantizes each axis, so the rate is filtered toward what the sceneries keep saying.
    const held = if (frame.rock_spin[at]) |kept| kept + (seen - kept) * @as(Vector, @splat(0.25)) else seen;
    frame.rock_spin[at] = held;
    const full: Vector = .{ flight.pitch_rate, flight.yaw_rate, flight.roll_rate };
    const object = &frame.drawn.objects.slots[index].object;
    const reach = held * @as(Vector, @splat(motion.turn_slowing_at_rest)) / full;
    if (@abs(reach[0]) > 1 or @abs(reach[1]) > 1 or @abs(reach[2]) > 1) return;
    object.pitch_input = reach[0];
    object.yaw_input = reach[1];
    object.roll_input = reach[2];
    object.pitch_rate = held[0];
    object.yaw_rate = held[1];
    object.roll_rate = held[2];
    object.throttle = 0;
}

/// Measures the simulated rock against the host's facing at the same tick and eases the
/// difference in like a ship's correction; a torn-off rock is placed exactly and starts over.
fn correctRock(frame: *FlightFrame, index: u16, facing: wire.Facing, tick: i32) void {
    const math = engine.surrender.math;
    const all = frame.drawn.objects;
    const track = &frame.tracks[index];
    const entry = track.byTick(tick) orelse track.byTick(tick - game.gameobj.ticks_per_step) orelse return;
    const turn = math.angles(math.product(math.transpose(entry.orientation), wire.unpackFacing(facing)));
    if (@reduce(.Max, @abs(turn)) > std.math.pi * 0.5) {
        const slot = &all.slots[index];
        game.objects.setPlace(&slot.object, &slot.drawn, .{ .position = slot.drawn.position, .orientation = wire.unpackFacing(facing) });
        if (slot.model) |*model| model.place(slot.drawn.position, slot.drawn.orientation);
        frame.tracks[index] = .{};
        frame.easing[index] = .{};
        return;
    }
    frame.easing[index] = .{ .angles = turn };
}

fn presentWeapons(frame: *FlightFrame, status: ?wire.ordnance.Status) void {
    const all = frame.drawn.objects;
    const slot = &all.slots[all.player];
    const weapons = &all.player_states[all.player].weapons;
    const prior = weapons.ring;
    if (status) |shown| {
        shown.panels.apply(slot);
        // The host owns the devices' charges; the bars read what it last sent.
        const charges = &all.player_states[all.player].charges;
        for (std.enums.values(game.ship_devices.Device), shown.charges) |device, share|
            charges.getPtr(device).ticks = @intFromFloat(@as(f32, @floatFromInt(share)) / 255 * @as(f32, @floatFromInt(device.spec().full)));
        // Whether its ECM and spectral shields are on, which their keys' sounds go by.
        slot.object.flags.ecm = shown.ecm;
        slot.object.flags.spectral_shields = shown.spectral_shields;
    }
    const decoys_before = slot.object.countermeasures;
    weapons.ring = if (status) |shown| shown.ring() else .{};
    weapons.lock = if (status) |shown| shown.held else .{};
    slot.object.countermeasures = if (status) |shown| shown.countermeasures else 0;
    if (slot.object.countermeasures < decoys_before) game.hud.beep(frame.world(), .done);
    slot.object.missile_homing = @intFromBool(if (status) |shown| shown.incoming else false);
    if (status != null and (weapons.ring.left < prior.left or weapons.ring.armed != prior.armed)) {
        if (frame.drawn.display.windows.open(.missiles, false))
            frame.drawn.display.windows.status.getPtr(.missiles).held = true;
    }
    if (frame.audio) |audio| frame.lock_tone.sound(weapons.lock.locked(), audio.commands, frame.drawn.player.viewing.last);
}

fn presentPower(frame: *FlightFrame, power: ?wire.Power) void {
    const all = frame.drawn.objects;
    const ship = &all.slots[all.player].object;
    if (power) |held| {
        ship.power_up = held.kind;
        ship.power_up_since = held.since;
        ship.power_up_until = if (powerups.rule(held.kind).?.ticks) |duration| held.since +| duration else -1;
    } else ship.power_up = .none;
}

fn presentPickups(frame: *FlightFrame, mask: powerups.Pickups.Mask) !void {
    const scene = frame.world();
    const before = if (frame.tick != null) frame.pickups.visible(scene.objects) else mask;
    try frame.pickups.show(scene.objects, mask);
    var collected = before & ~mask;
    while (collected != 0) {
        const index = @ctz(collected);
        collected &= collected - 1;
        if (frame.pickups.slots[index].resolve(scene.objects)) |slot|
            game.sound3d.playIn(scene, null, null, slot, .dmpickup, 1, .not_reserved);
    }
}

fn presentMines(frame: *FlightFrame, mines: *const [powerups.mine_count]?wire.Mine, types: game.create.Types) !void {
    const first = frame.mine_start orelse return;
    const scene = frame.world();
    const all = scene.objects;
    for (mines, &frame.host_mines, 0..) |entry, *known, offset| {
        const index = first + @as(u16, @intCast(offset));
        const slot = &all.slots[index];
        if (known.*) |before| if (entry == null or entry.?.reuse != before) {
            if (entry == null) game.explode.fighterFireball(scene, slot.drawn.position, @splat(0), slot.object.radius);
            game.create.resetSlot(.of(scene), index);
            known.* = null;
        };
        const mine = entry orelse continue;
        if (known.* == null) {
            try powerups.makeMine(all, index, &frame.tables, types, &frame.random);
            known.* = mine.reuse;
        }
        game.objects.setPlace(&slot.object, &slot.drawn, .{ .position = mine.position, .orientation = wire.unpackFacing(mine.angles) });
        if (slot.model) |*model| model.place(slot.drawn.position, slot.drawn.orientation);
    }
}

pub fn world(frame: *FlightFrame) game.gameobj.World {
    var scene: game.gameobj.World = .from(.{
        .objects = frame.drawn.objects,
        .player = &frame.drawn.player,
        .random = &frame.random,
        .clock = &frame.drawn.clock,
        .presentation_only = true,
        .forces = frame.forces,
        .spin_outs = &frame.spin_outs,
        // The host makes the objects, but the client flies them by the same stats.
        .stats = &frame.tables,
        .shake = &frame.drawn.shake,
        .sounds = if (frame.audio) |audio| audio.commands else null,
        .radio = if (frame.drawn.radio) |*radio| radio else null,
        .display = &frame.drawn.display,
        .cues = &frame.cues,
        .extras = if (frame.extras) |*images| images else null,
        .gun_effects = game.guns.FlightEffect.Sink{ .context = frame, .send = noteOwnShot },
    }, &(world_left_out ++ game.main.Drawn.Effects.world_fields ++ game.gameobj.World.shows));
    // Every effect the flight has, under its name, as a drawn frame of single player's sees them.
    frame.drawn.effects.show(&scene);
    // How the game shows things is as single player's settings have it.
    if (frame.shows) |settings| scene.showAs(settings);
    return scene;
}

/// What a network flight's world leaves out, besides the effects (`world`).
const world_left_out = [_]game.gameobj.World.Field{
    // A client decides nothing, so the rules stay at their defaults.
    .difficulty,       .damage_rules,     .arena_options,
    // The mission and its script are the host's.
    .mission,          .events,           .variables,
    .spawn,            .music_output,     .hit_feedback,
    .arena_wrecks,     .tag_bomb_notices, .shadow_notices,
    .vampires_notices, .beacon_notices,   .uber_kills,
    // The host's moments, which a client only shows: `replay` is set only while it shows one
    // (`moments.show`). A client's effects draw from its one random, as nothing here has to repeat.
    .moments,          .replay,           .effects_random,
};

/// Asks drawing for the flight's nebula, and to place the backdrop for its ships, on its first
/// frame and whenever the host's mission asks for another nebula. Single player's game frames ask
/// the same way (`environfx.Environment.update`, `executor`'s `UpdateEnvironmentFXState`), and
/// drawing takes both up as its next frame begins (`main.cues.Cues.takeUp`).
fn askSky(frame: *FlightFrame) void {
    const asked = frame.environment.requested;
    if (frame.sky_asked) |last| if (last == asked) return;
    frame.sky_asked = asked;
    frame.cues.add(.{ .nebula_asked = asked });
    frame.cues.add(.{ .backdrop_placed = frame.drawn.objects.count });
}

/// Lets the force feedback play on the pilot's controller, and starts or stops the afterburner's
/// effect with the pilot's ship, as its orders do in single player (`objectOrders`). The frame's
/// pushes and the motors are single player's own steps (`main.presentation.effects`,
/// `main.viewFrame`), and the pilot's own shots start theirs as they leave (`guns.shoot`). The
/// hits the pilot's ship takes come from the host (`presentFeedback`).
pub fn feedback(frame: *FlightFrame, joystick: *const engine.input.Joystick, setting: bool) void {
    const forces = frame.forces orelse return;
    const all = frame.drawn.objects;
    forces.allow(joystick.rumbles, setting);
    const ship = &all.slots[all.player].object;
    forces.afterburner(ship.created and !ship.flags.stand_in and ship.afterburner, frame.drawn.clock.frame_start);
}

/// Records the client's own predicted muzzle shots as they leave (`guns.shoot` on this world),
/// so the host's authoritative shot for each can end its predicted bolt instead of doubling it.
fn noteOwnShot(context: *anyopaque, effect: game.guns.FlightEffect) void {
    const frame: *FlightFrame = @ptrCast(@alignCast(context));
    const shot = switch (effect) {
        .shot => |shot| shot,
        else => return,
    };
    if (shot.owner != frame.drawn.objects.player) return;
    const queue = &frame.own_muzzles;
    if (queue.count == queue.entries.len) {
        queue.next = @intCast((queue.next + 1) % queue.entries.len);
        queue.count -= 1;
    }
    queue.entries[(queue.next + queue.count) % queue.entries.len] = .{ .index = shot.index, .fired_at = shot.fired_at };
    queue.count += 1;
}

/// Ends the oldest predicted own bolt still flying, which the client's lead over the host makes
/// the one the arriving shot speaks for; false when nothing was predicted for it.
fn endPredictedShot(frame: *FlightFrame) bool {
    const queue = &frame.own_muzzles;
    if (queue.count == 0) return false;
    const entry = queue.entries[queue.next];
    queue.next = @intCast((queue.next + 1) % queue.entries.len);
    queue.count -= 1;
    game.guns.endReplica(frame.world(), entry.index, entry.fired_at);
    return true;
}

pub fn presentWreck(frame: *FlightFrame, wreck: wire.Wreck, types: game.create.Types) !void {
    const scene = frame.world();
    const seen = &frame.wreck_seen_at[wreck.pilot.participant.slot];
    if (wreck.tick <= seen.* or scene.clock.frame_start -| wreck.tick > wire.wreck_window) return;
    seen.* = wreck.tick;
    try wreck.present(scene, types);
}

fn presentBlast(frame: *FlightFrame, scene: game.gameobj.World, blast: wire.Blast) void {
    if (frame.blast_started == blast.started) return;
    frame.blast_started = blast.started;
    const effects = scene.explosions orelse return;
    const place: engine.surrender.math.Place = .{ .position = blast.position, .orientation = wire.unpackFacing(blast.angles) };
    effects.uber.replay(scene, .{
        .owner = blast.owner,
        .place = place,
        .size = blast.size,
        .started = blast.started,
        .duration = game.deathmatch.six_beacons.blast_ticks,
    }, effects.settings.uber);
    if (scene.clock.frame_start - blast.started < game.main.flash.flash_ticks) {
        frame.drawn.shake = 1;
        const owner: ?u16 = if (scene.objects.playerBinding(blast.owner) != null) blast.owner else null;
        game.sound3d.playIn(scene, if (owner == null) blast.position else null, null, owner, .dmdrop, 1, game.sound3d.fxClass(scene.objects, blast.owner));
    }
}

fn remoteShip(frame: *const FlightFrame, ref: game.gameobj.ObjectRef) ?u16 {
    if (ref.slot >= wire.slots or frame.host_ship_reuse[ref.slot] != ref.reuse) return null;
    return if (frame.drawn.objects.playerBinding(ref.slot) != null) ref.slot else null;
}

pub fn presentCombat(frame: *FlightFrame, effects: []const game.guns.FlightEffect) void {
    const scene = frame.world();
    if (effects.len == 0 and frame.effect_tick == scene.clock.frame_start) return;
    frame.effect_tick = scene.clock.frame_start;
    for (effects) |effect| switch (effect) {
        .shot => |shot| {
            if (shot.fired_at > frame.shot_ended_at[shot.index]) {
                // The host's own shot takes the place of the predicted bolt that already spoke
                // for it at the muzzle (Overwatch GDC 2017).
                const spoke = shot.owner == scene.objects.player and frame.endPredictedShot();
                game.guns.showShot(scene, shot, !spoke);
                if (shot.owner == scene.objects.player) _ = frame.drawn.display.windows.open(.gunnery, false);
            }
        },
        .impact => |hit| {
            frame.shot_ended_at[hit.shot] = @max(frame.shot_ended_at[hit.shot], hit.fired_at);
            game.guns.showImpact(scene, hit, frame.remoteShip(hit.target));
        },
        .nova => |beam| if (frame.remoteShip(beam.owner)) |owner| game.guns.nova.show(scene, owner, beam),
        .wall => |wall| {
            if (wall.shot) |shot| {
                frame.shot_ended_at[shot.index] = @max(frame.shot_ended_at[shot.index], shot.fired_at);
                game.guns.endReplica(scene, shot.index, shot.fired_at);
            }
            wall.present(scene);
            if (wall.flare) frame.wall.add(wall);
        },
        .knock => |knock| if (frame.remoteShip(knock.target)) |index| game.shield.flare(scene, index, knock.at),
    };
    game.guns.frameReplicas(scene);
}

fn presentPickup(all: *game.create.Objects, index: u16, value: wire.Beacon) void {
    const slot = &all.slots[index];
    slot.object.flags.disabled = value != .loose;
    if (value == .loose) {
        game.objects.setPosition(&slot.object, &slot.drawn, value.loose);
        if (slot.model) |*model| model.place(slot.drawn.position, slot.drawn.orientation);
    }
}

fn presentDarkReign(frame: *FlightFrame, scene: game.gameobj.World, view: wire.DarkReign) !void {
    const map = if (frame.dark_reign) |*found| found else return error.UnexpectedArena;
    const all = scene.objects;
    // A relay or a tower that is gone is left out, and the rest of the view still shows.
    const relay = map.relay.resolve(all) orelse return;
    const tower = map.tower.resolve(all) orelse return;
    const before = frame.drawn.relay_carrier;
    presentPickup(all, relay, view.relay);
    const carrier = if (view.relay == .carried) all.playerBinding(view.relay.carried) else null;
    frame.drawn.relay_carrier = carrier;
    if (carrier) |binding| {
        if (frame.tick != null and !std.meta.eql(before, carrier)) {
            game.sound3d.playIn(scene, null, null, binding.participant.slot, .dmpickup, 1, .not_reserved);
            const target = game.ai.controlEntry(all, all.player);
            if (target != null and target.?.target.slotIn(all) == relay)
                _ = engine.input.cycleTargetFor(scene.display, all, all.player, .next, .hostile, true);
        }
    }
    try map.cannon.show(scene, tower, wire.unpackAngle(view.yaw), view.shot);
}

/// Keep the host's snapshots authoritative while the client runs the same simulation single
/// player does: each frame's real time owes the ticks the world has not run, the drawing frames
/// what has run by the share of the step and the tick the frame catches it at, whatever the
/// display's refresh rate, and each snapshot corrects what the simulation could not know
/// (`apply`), as the original's mission loop ran on every player's machine (`frame_controls`,
/// `0x00414060`). The simulation decides nothing (`World.presentation_only`). While the game is
/// paused, the time that passes is taken off the clock's skew, so the flight stands still and goes
/// on from there.
pub fn present(frame: *FlightFrame, snapshot: *const wire.Snapshot, admission: wire.Admission, local: *game.create.Objects, types: game.create.Types, now: i64) !void {
    if (frame.tick == null or snapshot.tick != frame.tick.?)
        try frame.apply(snapshot, admission, local, types);
    frame.askSky();
    const clock = &frame.drawn.clock;
    if (!frame.running) {
        // The clock starts at the host's, so the snapshots and the host's shots share its ticks.
        clock.start(@as(u64, @intCast(@max(now, 0))) / tick_us);
        clock.mission_ticks = snapshot.clock;
        clock.play = .fromTicks(@intCast(@max(snapshot.clock, 0)));
        clock.frameReset();
        frame.skew_us = 0;
        frame.owed_us = 0;
        frame.lead = null;
        frame.margin = null;
        frame.offsets = @splat(.{});
        frame.own_muzzles = .{};
        frame.frame_us = now;
        for (&frame.tracks) |*track| track.* = .{};
        frame.easing = @splat(.{});
        frame.running = true;
        return;
    }
    const elapsed = @max(now - frame.frame_us, 0);
    frame.frame_us = now;
    if (clock.paused) frame.skew_us -= elapsed;
    const most = if (clock.paused) 0 else @as(f32, @floatFromInt(elapsed)) * skew_rate;
    const slew = std.math.clamp(frame.owed_us, -most, most);
    frame.owed_us -= slew;
    frame.skew_us += @intFromFloat(slew);
    if (frame.lead) |*lead| lead.* += slew / @as(f32, @floatFromInt(tick_us));
    if (frame.margin) |*margin| margin.* += slew / @as(f32, @floatFromInt(tick_us));
    clock.advanceToFine(@intCast(@max(now + frame.skew_us, 0)), tick_us);
    const scene = frame.world();
    const all = scene.objects;
    if (all.playerBinding(admission.slot)) |binding|
        _ = all.submitPlayerCommand(binding, .{ .flight = frame.pending.command(frame.command), .match_speed = frame.pending.match_speed });
    while (clock.nextTick(&frame.devices, scene)) |stepped_tick| {
        // The client's own guns fire through the single player path each tick (Overwatch GDC
        // 2017): the muzzle speaks at once, and the host's word on the shot replaces the bolt.
        engine.input.predictOwnGuns(scene, admission.slot, frame.own_trigger);
        game.guns.step(scene, clock, admission.slot);
        if (stepped_tick) {
            frame.ease();
            // The presses ride the command until a step has flown them, as a press lasts until
            // the key is read. The step takes them from the command it was given.
            frame.record();
            frame.pending = .{};
        }
    }
    clock.frameBegin();
    clock.drawBegin();
    const cockpit = game.camera.Cockpit;
    frame.drawn.shake = @max(@min(frame.drawn.shake, cockpit.shake_most) - cockpit.shake_fade * @as(f32, @floatFromInt(clock.frame_duration)), 0);
    if (snapshot.ships[admission.slot]) |ship| if (ship.at_wall) {
        frame.drawn.shake = 1;
    };
    // What `mission_frame` shows of a frame, by its own code and in its order. The host does the
    // game's steps that single player runs between these (`main.presentation`).
    const shows = game.main.presentation;
    // The host runs the gates' orders. The tunnels here show what its tunnels do, through the
    // frame the game gives them in single player (`main.gameFrames`).
    if (scene.gates) |gates| {
        gates.beginFrame();
        if (frame.gates_page) |*page| {
            gates.show(scene, page.items()) catch |err| std.log.warn("a gate's tunnel is left out: {s}", .{@errorName(err)});
            // The pilot's own ship rides the worm between two gates as it does in single player.
            gates.showRide(scene, admission.slot, admission.slot < 8 and page.riders >> @intCast(admission.slot) & 1 != 0);
        }
    }
    if (scene.rippers) |rippers| {
        rippers.beginFrame();
        if (frame.gates_page) |*page| rippers.show(scene, page.shownTethers());
    }
    // The host runs the jumps too. Their effects, sounds and the pilot's own views follow the
    // steps it sends.
    game.jump.mirror(scene, if (frame.jump_page) |*page| page.items() else &.{});
    // What the objects' orders show from frame to frame, as the host runs them.
    for (all.players..all.count) |index| {
        if (frame.mirror_reuses[index] != null) game.moments.frame(scene, @intCast(index));
    }
    shows.begin(scene);
    shows.particles(scene);
    shows.effects(scene);
    shows.blasts(scene);
    for (all.slots[0..all.count]) |*slot| {
        if (slot.cloak != null) game.cloak.frame(slot, clock.frame_start);
    }
    const timing: game.objects.Timing = .of(clock, true, .together);
    game.main.frameDrawn(all, timing, clock.frame_start);
    frame.drawOffsets(@as(f32, @floatFromInt(clock.frame_duration)) / game.main.ticks_per_second);
    // A ship riding its carrier stands where the carrier is drawn, correction and all.
    game.main.holdRiders(all, timing, clock.frame_start);
    // Drawing's portals stand for the respawn sweeps' and the gates', and cut the ships
    // (`main.Drawn.take`).
    frame.drawn.portals.begin();
    frame.respawns.frame(all, &frame.drawn.portals, clock.mission_ticks, clock.past_tick);
    if (scene.gates) |gates| {
        gates.endFrame(clock.frame_start);
        gates.standPortals(&frame.drawn.portals, all);
    }
    frame.drawn.portals.end();
    if (scene.gates != null) for (all.slots[0..all.count]) |*slot| {
        if (slot.object.created) if (slot.model) |*model| frame.drawn.portals.cut(model);
    };
    game.guns.frameReplicas(scene);
    frame.drawn.display.followTarget(all, true);
    frame.drawn.display.finishGameFrame(scene);
    frame.drawn.display.messages.expire(clock.frame_start);
}

const tick_us: u64 = std.time.us_per_s / game.main.ticks_per_second;
/// How much faster or slower than real time the mission clock may run while it takes in a skew.
const skew_rate = 0.05;
/// The lead over the host's clock the client's snapshots should arrive at, in ticks: two of the
/// host's snapshots, which it sends on the original's steps (`server.sendsFlightView`).
const target_lead = 2 * game.gameobj.original_ticks_per_step;
/// A lead or lag beyond this many ticks restarts the clock at the host's.
const lost_lead = 50;
/// The share of a ship's outstanding correction each step takes in: a correction spreads over
/// about a quarter second, a slight change of course the drawing blends like any other step.
const ease_share = 0.15;

/// The part of a correction a ship has not taken in yet.
const Ease = struct {
    position: Vector = @splat(0),
    angles: Vector = @splat(0),
    velocity: Vector = @splat(0),
};

/// The place the local simulation reached at each step for one ship, newest last.
const Track = struct {
    const length = 64;
    const Entry = struct {
        /// `mission_ticks` of the step.
        tick: i32,
        /// The input the step flew the pilot's own ship by.
        position: Vector,
        orientation: engine.surrender.math.Matrix,
        velocity: Vector,
    };
    entries: [length]Entry = undefined,
    count: u8 = 0,
    newest: u8 = length - 1,

    fn push(track: *Track, entry: Entry) void {
        track.newest = (track.newest + 1) % length;
        track.entries[track.newest] = entry;
        track.count = @min(track.count + 1, length);
    }

    /// The entries oldest first.
    fn at(track: *Track, age: usize) *Entry {
        return &track.entries[(track.newest + length + 1 - track.count + age) % length];
    }

    fn byTick(track: *Track, tick: i32) ?*Entry {
        for (0..track.count) |age| if (track.at(age).tick == tick) return track.at(age);
        return null;
    }

    /// Moves `from` and every later step, as the correction moved the ship.
    fn shift(track: *Track, from: i32, position: Vector, velocity: Vector, turn: engine.surrender.math.Matrix) void {
        const math = engine.surrender.math;
        for (0..track.count) |age| {
            const entry = track.at(age);
            if (entry.tick -% from < 0) continue;
            entry.position += position;
            entry.velocity += velocity;
            entry.orientation = math.product(entry.orientation, turn);
        }
    }
};

const Vector = engine.surrender.math.Vector;
const motion = game.motion;

/// The host's per-step echo of every pilot's command, newest last (Rocket League GDC 2018).
const CommandRing = struct {
    const depth = 32;

    entries: [depth]wire.Commands = undefined,
    count: u8 = 0,
    newest: u8 = depth - 1,

    fn push(ring: *CommandRing, entry: wire.Commands) void {
        if (ring.count > 0 and ring.entries[ring.newest].tick == entry.tick) {
            ring.entries[ring.newest] = entry;
            return;
        }
        ring.newest = (ring.newest + 1) % depth;
        ring.entries[ring.newest] = entry;
        ring.count = @min(ring.count + 1, depth);
    }

    /// The command the pilot of `slot` held at `tick`: the newest echo at or before it.
    fn held(ring: *const CommandRing, slot: usize, tick: i32) ?engine.input.flight.Command {
        for (0..ring.count) |age| {
            const entry = &ring.entries[(ring.newest + depth - age) % depth];
            if (entry.tick > tick) continue;
            return if (entry.carried >> @intCast(slot) & 1 != 0) entry.held[slot] else null;
        }
        return null;
    }
};

/// Takes the host's per-step echo of the pilots' commands: the simulation flies the other
/// pilots' ships by them through the order the host flies them with (Rocket League GDC 2018).
pub fn noteCommands(frame: *FlightFrame, entry: wire.Commands) void {
    frame.commands.push(entry);
    const all = frame.drawn.objects;
    for (0..wire.slots) |slot| {
        const index: u16 = @intCast(slot);
        if (index == all.player) continue;
        const binding = all.playerBinding(index) orelse continue;
        const command = frame.commands.held(slot, frame.drawn.clock.mission_ticks) orelse continue;
        _ = all.submitPlayerCommand(binding, .{ .flight = command });
    }
}

pub const Flown = struct { tick: i32, command: engine.input.flight.Command, step: flight_input.Step = .{} };

/// A rock's last two sceneries measure the turn it carried between them.
const RockPrior = struct { tick: i32, angles: Vector };

fn record(frame: *FlightFrame) void {
    const all = frame.drawn.objects;
    var step = frame.pending;
    step.fire = frame.own_trigger;
    frame.flown = .{ .tick = frame.drawn.clock.mission_ticks, .command = frame.command, .step = step };
    for (all.slots[0..lanes], &frame.tracks) |*slot, *track| {
        if (!slot.object.created) {
            track.* = .{};
            continue;
        }
        track.push(.{
            .tick = frame.drawn.clock.mission_ticks,
            .position = slot.object.root.next_position.vector(),
            .orientation = slot.object.root.next_orientation,
            .velocity = slot.object.velocity.vector(),
        });
    }
}

/// Measures the lead the snapshot arrived at and owes the clock the difference from the target.
/// A clock lost from the host's starts over at it.
fn keepClock(frame: *FlightFrame, snapshot: *const wire.Snapshot) void {
    if (!frame.running) return;
    const clock = &frame.drawn.clock;
    const lead = @as(f32, @floatFromInt(clock.mission_ticks -% snapshot.clock)) + clock.past_tick;
    if (@abs(lead) > lost_lead) {
        frame.running = false;
        return;
    }
    const kept = if (frame.lead) |held| if (lead < held) lead else held + (lead - held) * 0.02 else lead;
    frame.lead = kept;
    // The host's margin of the inputs steers the clock once it flows; without a fresh report
    // for a while the measured lead takes over again, so a lost stream never strands the clock.
    const stale = frame.margin != null and clock.mission_ticks -% frame.margin_tick > lost_lead;
    if (frame.margin == null or stale) frame.owed_us = (target_lead - kept) * @as(f32, @floatFromInt(tick_us));
}

/// How many steps of its flight, and how many units besides, a ship may stand from the host's
/// place and still be brought there gradually.
const reach_steps = 3;
const reach_slack = 25;

/// Measures how far a ship the simulation carries on stood from the host's place at the same
/// moment, the step at the snapshot's tick. The host flies the pilot's own inputs at the ticks
/// the client flew them, so on its own ship the difference is only what neither predicted. The
/// difference is taken in over the next steps (`ease`), so what no one could predict, a
/// collision or a hit, bends the course rather than moving the ship. A ship without echoed
/// commands (a rock, or a pilot before the first echo) beyond `reach_steps` of its flight from
/// the host's place is placed where that place has reached by now.
///
/// Another pilot's ship with echoed commands is flown on from the host's place at every snapshot
/// (`resimulate`), however far ahead of the host the client's clock runs.
fn correct(frame: *FlightFrame, index: u16, ship: wire.Ship, own: bool, snapshot: *const wire.Snapshot) void {
    // The pilot's own ship takes the host's state from `reconcile`.
    if (own) return;
    const slot = &frame.drawn.objects.slots[index];
    const orientation = ship.orientationMatrix();
    const velocity: Vector = ship.velocity;
    if (slot.object.created and frame.commands.held(index, snapshot.clock) != null) {
        frame.resimulate(index, ship, snapshot);
        return;
    }
    frame.correctLane(index, .{ .position = ship.position, .orientation = orientation, .velocity = velocity, .clock = snapshot.clock });
}

/// Where the host had an object at a step of its mission clock.
const Seen = struct {
    position: Vector,
    orientation: engine.surrender.math.Matrix,
    velocity: Vector,
    clock: i32,
};

/// Matches where the host had the object in slot `index` against where the client's simulation
/// carried it at the same step, and leaves the difference to `ease` over the steps that follow.
/// A difference larger than the object travels in `reach_steps` moves it at once, as a ship put
/// back at a spawn point does.
fn correctLane(frame: *FlightFrame, index: u16, seen: Seen) void {
    const math = engine.surrender.math;
    const slot = &frame.drawn.objects.slots[index];
    const track = &frame.tracks[index];
    if (track.byTick(seen.clock)) |entry| {
        const travel = math.length(entry.velocity);
        const reach = travel * reach_steps + reach_slack;
        const apart = seen.position - entry.position;
        if (math.dot(apart, apart) <= reach * reach) {
            frame.easing[index] = .{
                .position = apart,
                .angles = math.angles(math.product(math.transpose(entry.orientation), seen.orientation)),
                .velocity = seen.velocity - entry.velocity,
            };
            return;
        }
    } else if (track.count < Track.length) return;
    const clock = &frame.drawn.clock;
    const steps: f32 = @floatFromInt(@divTrunc((clock.mission_ticks - @as(i32, @intCast(clock.simulation_counter))) -% seen.clock, game.gameobj.ticks_per_step));
    game.objects.setPlace(&slot.object, &slot.drawn, .{ .position = seen.position + seen.velocity * @as(Vector, @splat(steps)), .orientation = seen.orientation });
    slot.object.velocity = .of(seen.velocity);
    track.* = .{};
    frame.easing[index] = .{};
}

/// Rewinds another pilot's ship to the host's state at the snapshot's tick and flies it to the
/// present by the host's echoed commands (`flyToNow`).
fn resimulate(frame: *FlightFrame, index: u16, ship: wire.Ship, snapshot: *const wire.Snapshot) void {
    const slot = &frame.drawn.objects.slots[index];
    const before = motion.Kinematics.of(&slot.object);
    const drawn = slot.drawn;
    game.objects.setPlace(&slot.object, &slot.drawn, .{ .position = ship.position, .orientation = ship.orientationMatrix() });
    slot.object.velocity = .of(ship.velocity);
    slot.object.speed = ship.speed;
    slot.object.pitch_rate = ship.rates[0];
    slot.object.yaw_rate = ship.rates[1];
    slot.object.roll_rate = ship.rates[2];
    frame.flyToNow(index, before, drawn, snapshot.clock, true);
}

/// Flies the object in slot `index`, which holds the host's state at `clock`, through the steps
/// since, by the code every ship flies with (`engine.input.stepShip`): another pilot's ship by the
/// host's echo of its commands when `commanded`, any other object by the inputs it holds (Rocket
/// League GDC 2018 brings every object to the present so). The drawn object keeps its place
/// `drawn` this frame, and the simulation's difference from `before` goes to its offset, which
/// fades (Fiedler, "Networked Physics"). Only a difference no flight explains, larger than the
/// object travels in those steps and `reach_steps` more, such as a ship put back at a spawn
/// point, moves the drawn object at once.
fn flyToNow(frame: *FlightFrame, index: u16, before: motion.Kinematics, drawn: game.objects.Model.Local, clock: i32, commanded: bool) void {
    const math = engine.surrender.math;
    const slot = &frame.drawn.objects.slots[index];
    const now = frame.drawn.clock.mission_ticks;
    const seen = math.product(before.orientation, frame.offsets[index].turn);
    const scene = frame.world();
    var tick = clock + game.gameobj.ticks_per_step;
    while (now -% tick >= 0) : (tick += game.gameobj.ticks_per_step) {
        engine.input.stepShip(scene, index, if (commanded) frame.commands.held(index, tick) else null, game.gameobj.ticks_per_step);
    }
    const after = &slot.object.root;
    const offset = &frame.offsets[index];
    offset.position += before.position - after.next_position.vector();
    offset.turn = math.product(math.transpose(after.next_orientation), seen);
    const ahead: f32 = @floatFromInt(@divTrunc(now -% clock, game.gameobj.ticks_per_step));
    const speed = @max(math.length(slot.object.velocity.vector()), math.length(@as(Vector, before.velocity)));
    const reach = speed * (ahead + reach_steps) + reach_slack;
    if (math.length(offset.position) > reach) offset.* = .{};
    slot.drawn = drawn;
    frame.tracks[index] = .{};
    frame.easing[index] = .{};
}

/// How long before its step the pilot's newest input should reach the host, in ticks of real
/// time: half a step. The clock keeps the lows of the margin here (`reconcile`), so jitter and
/// loss push the average up, as Overwatch (GDC 2017) grows its buffer while packets are lost.
/// A whole step would add its 20 ms to every input.
const target_margin: f32 = game.gameobj.ticks_per_step / 2;
/// The share of the way back up the kept margin goes with each report, 25 a second: a low
/// margin is taken at once and forgotten over about two seconds, so a link that loses packets
/// now and then keeps the larger buffer its losses ask for, and a clean one a small one.
const margin_recovery = 0.02;
/// The time the drawn offset of the pilot's own ship takes to fall to about a third.
const offset_fade_s = 0.1;

/// Takes up the host's state of the pilot's own ship at `own.tick` and flies it again through
/// `replay`, the steps the pilot flew since, by the code single player flies it with
/// (`engine.input.stepShip`), so the ship stands where the host will have it once those inputs
/// arrive (Overwatch GDC 2017; Rocket League GDC 2018). The difference from where it stood moves
/// to the drawn offset (`own_offset`), and the host's margin of the inputs steers the clock.
pub fn reconcile(frame: *FlightFrame, own: wire.OwnFlight, replay: []const wire.Flown, index: u16) void {
    if (!frame.running) return;
    const math = engine.surrender.math;
    const all = frame.drawn.objects;
    const slot = &all.slots[index];
    const clock = &frame.drawn.clock;
    if (!slot.object.created or slot.combat == null) return;
    const now = clock.mission_ticks;
    // A state from ahead of the simulation is taken up once the clock reaches it.
    if (now -% own.tick < 0) return;
    const before = motion.Kinematics.of(&slot.object);
    const seen = math.product(before.orientation, frame.offsets[index].turn);
    own.kinematics.put(&slot.object);
    all.player_states[index].controls = own.controls;
    const scene = frame.world();
    var tick = own.tick + game.gameobj.ticks_per_step;
    var flown: usize = 0;
    var command: ?engine.input.flight.Command = null;
    while (now -% tick >= 0) : (tick += game.gameobj.ticks_per_step) {
        // The presses of the steps taken here fly once, as they first did.
        var pressed: flight_input.Step = .{};
        while (flown < replay.len and replay[flown].tick -% tick <= 0) : (flown += 1) {
            command = replay[flown].command;
            pressed.merge(replay[flown].step);
        }
        engine.input.stepShip(scene, index, if (command) |held| pressed.command(held) else null, game.gameobj.ticks_per_step);
        if (pressed.match_speed) _ = engine.input.switchMatchSpeed(all, index, &all.player_states[index].controls, scene.view());
    }
    const after = &slot.object.root;
    frame.offsets[index].position += before.position - after.next_position.vector();
    frame.offsets[index].turn = math.product(math.transpose(after.next_orientation), seen);
    frame.tracks[index] = .{};
    frame.easing[index] = .{};
    const margin: f32 = @floatFromInt(own.margin);
    const kept = if (frame.margin) |held| if (margin < held) margin else held + (margin - held) * margin_recovery else margin;
    frame.margin = kept;
    frame.margin_tick = own.tick;
    frame.owed_us = (target_margin - kept) * @as(f32, @floatFromInt(tick_us));
}

/// Draws each ship by its offset from where its simulation flies it, then lets the offset fade
/// by `seconds`: a correction never moves a drawn ship at once, the pilot's own ship and the
/// camera least of all (Fiedler, "Networked Physics").
fn drawOffsets(frame: *FlightFrame, seconds: f32) void {
    const math = engine.surrender.math;
    for (frame.drawn.objects.slots[0..lanes], &frame.offsets) |*slot, *offset| {
        if (!slot.object.created) {
            offset.* = .{};
            continue;
        }
        slot.drawn.position += offset.position;
        slot.drawn.orientation = math.product(slot.drawn.orientation, offset.turn);
        if (slot.model) |*model| model.place(slot.drawn.position, slot.drawn.orientation);
        const keep = @exp(-seconds / offset_fade_s);
        offset.position *= @splat(keep);
        offset.turn = math.fromAngleVector(math.angles(offset.turn) * @as(Vector, @splat(keep)));
    }
}

/// Takes in a share of every ship's outstanding correction after a step, and moves the steps
/// already recorded with it, so the next snapshot measures only what is still left.
fn ease(frame: *FlightFrame) void {
    const math = engine.surrender.math;
    const share: Vector = @splat(ease_share);
    for (frame.drawn.objects.slots[0..lanes], &frame.easing, &frame.tracks) |*slot, *left, *track| {
        if (!slot.object.created) {
            left.* = .{};
            continue;
        }
        if (std.meta.eql(left.*, Ease{})) continue;
        const position = left.position * share;
        const velocity = left.velocity * share;
        const turn = math.fromAngleVector(left.angles * share);
        left.position -= position;
        left.velocity -= velocity;
        left.angles -= left.angles * share;
        const root = &slot.object.root;
        root.next_position = .of(root.next_position.vector() + position);
        root.next_orientation = math.product(root.next_orientation, turn);
        slot.object.velocity = .of(slot.object.velocity.vector() + velocity);
        if (track.count > 0) track.shift(track.at(0).tick, position, velocity, turn);
    }
}

pub fn apply(frame: *FlightFrame, snapshot: *const wire.Snapshot, admission: wire.Admission, local: *game.create.Objects, types: game.create.Types) !void {
    if (frame.tick == snapshot.tick) return;
    frame.keepClock(snapshot);
    frame.applied_clock = snapshot.clock;
    const all = frame.drawn.objects;
    all.player = admission.slot;
    if (snapshot.mission) |mission| {
        all.players = mission.pilot_slots;
        all.mission_number = mission.number;
        all.mission25_second_part = mission.second_part;
        frame.environment.requested = mission.nebula;
        frame.director = mission.director;
        var objectives = &frame.drawn.display.objectives;
        if (frame.tick == null) objectives.reset(mission.number, mission.second_part, null);
        // Only a newly current objective changes the pilot's selected page.
        for (mission.objectives, 0..) |state, index| {
            if (objectives.states[index] != state) _ = objectives.set(@intCast(index), state);
        }
        if (frame.drawn.variables == null) frame.drawn.variables = .{};
        const ready = &frame.drawn.variables.?.ready;
        const leads = mission.lead == admission.slot;
        if (!leads or !mission.travel.jump) ready.jump = .no else if (ready.jump == .no) {
            ready.jump = .newly;
        }
        if (!leads or !mission.travel.warp) ready.warp = .no else if (ready.warp == .no) {
            ready.warp = .newly;
        }
        frame.drawn.display.readyPrompt(ready);
    }
    const scene = frame.world();
    if (snapshot.scenario != null) try frame.presentPickups(snapshot.pickups);
    for (snapshot.ships, 0..) |entry, offset| {
        const index: u16 = @intCast(offset);
        const prior = all.playerBinding(index);
        if (prior != null and (entry == null or prior.?.participant.generation != entry.?.generation or frame.host_ship_reuse[index] != entry.?.reuse or all.slots[index].object.type != entry.?.kind())) {
            game.create.resetSlot(.of(scene), index);
            all.player_states[index] = .{ .membership = .vacant };
        }
        const ship = entry orelse {
            frame.respawns.forget(index);
            frame.spin_outs.forget(index);
            if (index == admission.slot) frame.death_view = null;
            continue;
        };
        var made = false;
        if (!all.slots[index].object.created) {
            made = true;
            all.loadout_racks[index] = @splat(.of(.none));
            _ = try game.create.createObject(all, &frame.tables, types, index, ship.kind(), 0, ship.position, &frame.random);
            if (snapshot.hasOrdnance()) all.slots[index].object.countermeasures = 0;
            // What the host says of this ship names it by the host's count of the slot.
            all.reuses[index] = ship.reuse;
            all.player_states[index] = .{ .membership = .{ .joined = .{
                .generation = ship.generation,
                .ship = .of(all, index),
            } } };
            frame.host_ship_reuse[index] = ship.reuse;
            if (index == admission.slot) {
                _ = try game.aigeneric.push(.of(scene), index, .player_control, .none);
                game.main.fitDevices(&all.player_states[index].charges, &frame.drawn.display, game.main.fittedShip(all, index, ship.kind()), false);
            } else {
                // Another pilot's ship flies by the host's echo of their command, under the
                // order the host flies it with (Rocket League GDC 2018).
                _ = try game.aigeneric.push(.of(scene), index, .multiplayer_control, .none);
                if (snapshot.mission == null) all.slots[index].object.side = .hostile;
            }
        }
        const slot = &all.slots[index];
        const ejected = ship.pod and !slot.object.flags.ejected;
        if (ejected) {
            game.aieject.showPod(slot);
            if (index == admission.slot and !frame.out) frame.eject_view = .{
                .started = scene.clock.frame_start,
                .offset = engine.surrender.math.xAxis(ship.orientationMatrix()) * @as(engine.surrender.math.Vector, @splat(game.camera.eject_reach)),
            };
        }
        if (snapshot.mission != null) slot.object.side = @fromBackingInt(@backingInt(ship.side));
        slot.object.flags.ejected = ship.pod;
        slot.object.flags.jumping = ship.jumping;
        slot.object.flags.hidden = ship.pod_clear and index != admission.slot and index != frame.watched;
        if (ship.pod) slot.object.flags.targetable = !ship.pod_clear;
        const own = index == admission.slot;
        const carried_on = frame.running and !made;
        if (carried_on) frame.correct(index, ship, own, snapshot) else {
            const orientation = ship.orientationMatrix();
            game.objects.setPlace(&slot.object, &slot.drawn, .{ .position = ship.position, .orientation = orientation });
            slot.object.velocity = .of(ship.velocity);
            frame.tracks[index] = .{};
            frame.easing[index] = .{};
        }
        // order_eject breaks off the cockpit and plays EJECT01 from the abandoned fighter (0x00415808).
        if (ejected and !made) game.aieject.playSeparation(scene, index);
        if (frame.respawns.note(index, snapshot.clock, ship.respawn) and ship.respawn + game.gameobj.ticks_per_step >= game.deathmatch.respawn.duration)
            game.deathmatch.respawn.sound(scene, index);
        // The pilot's own ship flies by the local simulation's controls; another ship's are the
        // last its pilot gave the host. Where the host's command echo carries the ship, its
        // steering comes from that instead, at full precision (Rocket League GDC 2018).
        const echoed = carried_on and !own and frame.commands.held(index, snapshot.clock) != null;
        if (!carried_on or !own) {
            slot.object.speed = ship.speed;
            slot.object.speed_factor = wire.dequantizeShare(ship.speed_factor);
            if (!echoed) {
                slot.object.pitch_rate = ship.rates[0];
                slot.object.yaw_rate = ship.rates[1];
                slot.object.roll_rate = ship.rates[2];
                slot.object.pitch_input = wire.dequantizeInput(ship.inputs[0]);
                slot.object.yaw_input = wire.dequantizeInput(ship.inputs[1]);
                slot.object.roll_input = wire.dequantizeInput(ship.inputs[2]);
                slot.object.lateral_input = @floatFromInt(ship.lateral);
                slot.object.throttle = ship.throttle;
                slot.object.last_throttle = ship.throttle;
                slot.object.afterburner = ship.afterburner;
                slot.object.reverse_thrust = ship.reverse_thrust;
            }
        }
        slot.object.engines_intact = wire.dequantizeShare(ship.engines);
        if (!carried_on or !own) slot.object.afterburner_fuel = ship.fuel;
        slot.object.shields = ship.shields;
        slot.object.armor = ship.armor;
        if (ship.dying and !slot.object.flags.exploding) {
            if (prior != null and prior.?.participant.generation == ship.generation) {
                game.explode.fireballAt(scene, slot.drawn.position, .{ .size = slot.object.radius });
                if (game.explode.soundClass(scene, slot.drawn.position) == .guaranteed)
                    game.explode.sound(scene, slot.drawn.position, .guaranteed);
            }
            if ((index == admission.slot and !frame.out) or (frame.spectating and frame.watched == index)) {
                const viewing = &frame.drawn.player.viewing;
                const slow = game.aiexplode.movingSlowly(slot, viewing.view);
                frame.death_view = .{
                    .started = scene.clock.frame_start,
                    .watching_from = if (!slow and viewing.seen_from != null) viewing.seen_from.?.position else null,
                    .subject = index,
                };
            }
        }
        slot.object.flags.exploding = ship.dying;
        frame.spin_outs.note(index, snapshot.clock, if (ship.dying) ship.spin else null);
        if (snapshot.scenario != null) slot.object.flags.targetable = ship.targetable;
        if (!ship.dying) if (frame.death_view) |death| if (death.subject == index) {
            frame.death_view = null;
        };
        // **Fix:** the game keeps watching once its pilot flies again, such as after an arena's
        // respawn, so COCKPIT CAMERA keeps leaving the cockpit; OpenReliant stops.
        if (index == admission.slot and !ship.dying and !ship.pod and !frame.out) {
            frame.spectating = false;
            frame.watched = null;
        }
        all.player_states[index].membership.joined.kills.count = ship.kills;
        all.player_states[index].membership.joined.deaths = ship.deaths;
        all.player_states[index].membership.joined.ping_ms = ship.ping_ms;
        game.cloak.follow(scene, index, ship.cloaked);
    }
    all.arena_scores = if (snapshot.teams) |teams| .{ .teams = teams } else .free_for_all;
    const local_ship = snapshot.ships[admission.slot];
    const sounding = if (local_ship) |ship| !frame.out and !ship.pod and !ship.dying and !ship.engine_waiting else false;
    frame.setEngineShip(scene, if (sounding) .of(all, admission.slot) else null);
    frame.spectate(admission.slot);
    const viewing = &frame.drawn.player.viewing;
    viewing.last = viewing.view;
    // What the flight shows takes the view: the director's shot, the respawn, the pilot's end, the
    // spectator's view or the ejection. Otherwise the view is the pilot's own choice, such as a
    // side view or the chase view, and stays. Once a taken view ends, the cockpit's comes back.
    const taken: ?game.camera.View = if (frame.director != null)
        .director
    else if (frame.respawns.running(admission.slot, frame.drawn.clock.mission_ticks))
        game.camera.deathmatch_respawn_view
    else if (frame.death_view) |death|
        (if (death.watching_from == null) .pull_back else .watch)
    else if (frame.spectating and frame.watched != null)
        .spectator
    else if (frame.eject_view != null)
        .eject
    else
        null;
    if (taken) |view| viewing.view = view else if (frame.view_taken) viewing.view = .cockpit;
    frame.view_taken = taken != null;
    // The ship the camera sits in is not drawn, as `camera_set_view` sets its flag for the views
    // from the cockpit (`camera.Viewing.inside`). Its pod, and the ship in the chase mode, are.
    const own_ship = &all.slots[admission.slot].object;
    if (own_ship.created) own_ship.flags.hidden = frame.out or game.camera.inCockpit(viewing.view, viewing.cockpit_mode);
    if (snapshot.blast) |blast| frame.presentBlast(scene, blast);
    if (snapshot.hasOrdnance()) frame.presentWeapons(snapshot.weapons);
    if (snapshot.scenario != null) frame.presentPower(snapshot.power);
    // Reserve the identities used during the session in the local mission's slot counters.
    for (local.reuses[0..wire.slots], all.reuses[0..wire.slots]) |*reuse, received| reuse.* = received +% 1;
    frame.drawn.tag_bomb = switch (snapshot.objectives) {
        .tag_bomb => |active| if (active) |bomb| .{
            .carrier = if (all.playerBinding(bomb.carrier)) |pilot| pilot.participant else null,
            .remaining = bomb.remaining,
        } else .{},
        else => null,
    };
    frame.drawn.shadow = if (snapshot.objectives == .hunt_the_shadow)
        if (snapshot.objectives.hunt_the_shadow) |owner|
            if (all.playerBinding(owner)) |pilot| pilot.participant else null
        else
            null
    else
        null;
    frame.drawn.vampire_roles = if (snapshot.objectives == .vampires) snapshot.objectives.vampires else null;
    frame.drawn.beacon_snapshot = switch (snapshot.objectives) {
        .none, .tag_bomb, .hunt_the_shadow, .vampires => null,
        .dark_reign => |mode| view: {
            try frame.presentDarkReign(scene, mode);
            break :view null;
        },
        .six_beacons => |beacons| view: {
            var captured: game.deathmatch.six_beacons.HudSnapshot = .{};
            for (&captured.carriers, beacons, frame.beacon_slots) |*carrier, value, marker| {
                if (value == .carried) carrier.* = all.playerBinding(value.carried);
                if (marker) |index| presentPickup(all, index, value);
            }
            break :view captured;
        },
    };
    frame.tick = snapshot.tick;
}

test "the flight view follows host admissions and objective carriers" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 1, .generation = 2 };
    var snapshot: wire.Snapshot = .{
        .tick = 1,
        .ships = @splat(null),
        .objectives = .{ .six_beacons = @splat(.{ .loose = @splat(0) }) },
    };
    snapshot.ships[0] = .{ .generation = 1, .position = .{ 3, 4, 5 } };
    snapshot.ships[1] = .{ .generation = 2, .position = .{ 8, 0, 1 }, .speed = 12, .throttle = 0.75, .fuel = 240 };
    snapshot.objectives.six_beacons[0] = .{ .carried = 1 };
    snapshot.ships[1].?.shields = .{ .left = 1, .right = 2, .fore = 3, .aft = 4 };
    snapshot.ships[1].?.armor = .all(40);
    snapshot.ships[1].?.kills = 2;
    try frame.apply(&snapshot, admission, local, no_models);
    const all = frame.drawn.objects;
    try std.testing.expectEqual(admission.slot, all.player);
    try std.testing.expectEqual(@as(engine.surrender.math.Vector, .{ 3, 4, 5 }), all.slots[0].drawn.position);
    // In the chase mode the pilot's own ship is drawn. From the cockpit it isn't, and the other
    // pilot's still is.
    try std.testing.expect(!all.slots[all.player].object.flags.hidden);
    frame.drawn.player.viewing.cockpit_mode = .open;
    snapshot.tick = 2;
    try frame.apply(&snapshot, admission, local, no_models);
    try std.testing.expectEqual(.cockpit, frame.drawn.player.viewing.view);
    try std.testing.expect(all.slots[all.player].object.flags.hidden);
    try std.testing.expect(!all.slots[0].object.flags.hidden);
    try std.testing.expectEqual(1, frame.drawn.beacon_snapshot.?.countAt(all, all.player));
    // A view the pilot chose stays through the host's snapshots.
    frame.drawn.player.viewing.view = .cockpit_left;
    snapshot.tick = 3;
    try frame.apply(&snapshot, admission, local, no_models);
    try std.testing.expectEqual(.cockpit_left, frame.drawn.player.viewing.view);
    frame.drawn.player.viewing.view = .cockpit;
    const slot = &all.slots[all.player];
    const gauges = game.hud.Cluster.Gauges.of(slot).?;
    try std.testing.expectEqual(12, gauges.speed);
    try std.testing.expectEqual(0.75, gauges.throttle);
    try std.testing.expectEqual(240, slot.object.afterburner_fuel);
    try std.testing.expectEqual(snapshot.ships[1].?.shields, slot.object.shields);
    try std.testing.expectEqual(snapshot.ships[1].?.armor, slot.object.armor);
    try std.testing.expectEqual(2, game.hud.Readout.skull.value(all, &frame.drawn.player));
    var roster: wire.Roster = .{};
    roster.pilots[0] = .{ .generation = 1, .name = wire.lobbyName("Falcon") };
    frame.applyRoster(roster);
    try std.testing.expectEqualStrings("Falcon", all.player_states[0].membership.joined.name.slice());
    const earlier = all.playerBinding(0).?.ship;
    try std.testing.expect(!earlier.valid(local));

    snapshot.tick += 1;
    snapshot.ships[0].?.generation = 3;
    snapshot.ships[0].?.reuse += 1;
    snapshot.ships[1].?.reuse = 8;
    snapshot.objectives.six_beacons[0] = .{ .loose = .{ 8, 0, 1 } };
    try frame.apply(&snapshot, admission, local, no_models);
    try std.testing.expect(!earlier.valid(all));
    try std.testing.expectEqual(3, all.playerBinding(0).?.participant.generation);
    frame.applyRoster(roster);
    try std.testing.expectEqualStrings("", all.player_states[0].membership.joined.name.slice());
    try std.testing.expectEqual(0, frame.drawn.beacon_snapshot.?.countAt(all, all.player));
    try std.testing.expectEqual(2, game.hud.Readout.skull.value(all, &frame.drawn.player));
}

test "the mixer follows the local fighter across launch, burn, ejection and replacement" {
    const gpa = std.testing.allocator;
    var speaker: game.hog_snd.testing.Speaker = undefined;
    try speaker.init(4, null);
    defer speaker.deinit();
    const bank = comptime game.hog_snd.testing.bank(80);
    speaker.sound.open3D(try @import("openreliant").fat.Bank.parse(&bank), &.{});
    const sound = &speaker.sound;
    const driver = speaker.mixer.driver();
    const engine_voice = &sound.voices_3d[sound.engine_voice.?];
    const burner = &sound.voices_3d[sound.burner_voice.?];

    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    frame.beginAudio(.{ .commands = &speaker.asked, .sound = sound });

    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    const no_models = game.create.testing.no_models;
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null), .mission = .{ .number = 1, .pilot_slots = 1, .lead = 0 } };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0), .engine_waiting = true };
    try frame.apply(&snapshot, admission, local, no_models);
    frame.playAudio(speaker.listener, &.{}, 4, false);
    try std.testing.expect(engine_voice.isFree());

    snapshot.tick += 1;
    snapshot.ships[0].?.engine_waiting = false;
    snapshot.ships[0].?.throttle = game.motion.afterburner_throttle;
    snapshot.ships[0].?.afterburner = true;
    try frame.apply(&snapshot, admission, local, no_models);
    frame.playAudio(speaker.listener, &.{}, 8, false);
    try std.testing.expectEqual(.playing, driver.sample3DStatus(engine_voice.sample));
    try std.testing.expectEqual(.playing, driver.sample3DStatus(burner.sample));

    game.main.pauseFlightVoices(sound, true);
    frame.playAudio(speaker.listener, &.{}, 12, true);
    try std.testing.expectEqual(.stopped, driver.sample3DStatus(burner.sample));
    game.main.pauseFlightVoices(sound, false);
    try std.testing.expectEqual(.playing, driver.sample3DStatus(burner.sample));

    snapshot.tick += 1;
    snapshot.ships[0].?.pod = true;
    try frame.apply(&snapshot, admission, local, no_models);
    frame.playAudio(speaker.listener, &.{}, 16, false);
    try std.testing.expect(engine_voice.isFree() and burner.isFree());
    try std.testing.expectEqual(.idle, sound.effects.engine);

    snapshot.tick += 1;
    snapshot.ships[0] = .{ .generation = 1, .reuse = 2, .fighter = .naginata, .position = @splat(0) };
    try frame.apply(&snapshot, admission, local, no_models);
    frame.playAudio(speaker.listener, &.{}, 20, false);
    try std.testing.expectEqual(@backingInt(game.sound3d.engineSound(.of(.naginata))), engine_voice.sound);
    try std.testing.expect(burner.isFree());
    frame.endAudio();
    try std.testing.expect(engine_voice.isFree());
}

test "the target panel opens and closes as flight snapshots advance" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const all = frame.drawn.objects;
    const display = &frame.drawn.display;
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    var snapshot: wire.Snapshot = .{
        .tick = 1,
        .ships = @splat(null),
    };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    snapshot.ships[1] = .{ .generation = 2, .position = .{ 0, 0, 2000 } };
    try frame.apply(&snapshot, admission, local, no_models);
    try std.testing.expect(engine.input.setPilotTarget(display, all, 0, 1, game.aigeneric.Target.whole, true));
    try std.testing.expectEqual(.opening, display.windows.status.get(.target).phase);

    // A duplicate view while paused must leave the window's phase alone.
    try frame.apply(&snapshot, admission, local, no_models);
    try std.testing.expectEqual(0, display.windows.status.get(.target).progress);
    var now: i64 = 0;
    var opened = false;
    for (0..100) |_| {
        now += 5 * tick_us;
        snapshot.tick += 1;
        try frame.present(&snapshot, admission, local, no_models, now);
        if (display.windows.status.get(.target).phase == .open) {
            opened = true;
            break;
        }
    }
    try std.testing.expect(opened);

    try std.testing.expect(engine.input.setPilotTarget(display, all, 0, -1, game.aigeneric.Target.whole, true));
    try std.testing.expectEqual(.closing, display.windows.status.get(.target).phase);
    var shut = false;
    for (0..100) |_| {
        now += 5 * tick_us;
        snapshot.tick += 1;
        try frame.present(&snapshot, admission, local, no_models, now);
        if (display.windows.status.get(.target).phase == .shut) {
            shut = true;
            break;
        }
    }
    try std.testing.expect(shut);
}

test "a paused flight stands still, and goes on from where it stood" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    const step = 5 * tick_us;
    var now: i64 = step;
    try frame.present(&snapshot, admission, local, no_models, now);
    now += step + tick_us / 2;
    try frame.present(&snapshot, admission, local, no_models, now);
    const clock = &frame.drawn.clock;
    const stood = clock.*;
    clock.paused = true;
    for (0..1000) |_| {
        now += step;
        try frame.present(&snapshot, admission, local, no_models, now);
    }
    try std.testing.expectEqual(stood.mission_ticks, clock.mission_ticks);
    try std.testing.expectEqual(stood.past_tick, clock.past_tick);
    clock.paused = false;
    now += step;
    try frame.present(&snapshot, admission, local, no_models, now);
    try std.testing.expectEqual(stood.mission_ticks + 5, clock.mission_ticks);
}

test "the pilot's own ship flies the held command and takes up the host's state without a jump" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const all = frame.drawn.objects;
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    frame.command = .{ .steering = .{ .axes = .{ 0, 0, 0 } }, .throttle = .{ .axis = 1.0 } };
    var now: i64 = 0;
    try frame.present(&snapshot, admission, local, no_models, now);
    const slot = &all.slots[0];
    try std.testing.expect(slot.object.created);

    // Frames pass with no new snapshot: the held throttle carries the ship by itself.
    var carried = false;
    for (0..120) |_| {
        now += 5 * tick_us;
        try frame.present(&snapshot, admission, local, no_models, now);
        const place = slot.drawn.position;
        if (@abs(place[0]) + @abs(place[1]) + @abs(place[2]) > 10) {
            carried = true;
            break;
        }
    }
    try std.testing.expect(carried);

    // The host's state of a step already flown, with the steps since flown again over it,
    // stands where the simulation stands.
    const math = engine.surrender.math;
    const host_tick = frame.drawn.clock.mission_ticks;
    var host = motion.Kinematics.of(&slot.object);
    const controls = all.player_states[0].controls;
    var replay: [16]wire.Flown = undefined;
    var flown: usize = 0;
    for (0..8) |_| {
        now += 5 * tick_us;
        try frame.present(&snapshot, admission, local, no_models, now);
        const step = frame.flown.?;
        if (flown == 0 or replay[flown - 1].tick != step.tick) {
            replay[flown] = .{ .tick = step.tick, .command = step.command };
            flown += 1;
        }
    }
    const travel = math.length(slot.object.velocity.vector());
    try std.testing.expect(travel > 1);
    frame.reconcile(.{ .tick = host_tick, .margin = 4, .kinematics = host, .controls = controls }, replay[0..flown], 0);
    try std.testing.expect(math.length(frame.offsets[0].position) < 0.01);

    // A host state elsewhere moves the simulation at once but never the drawn ship: the
    // offset carries the difference and fades over the frames that follow.
    host.position[0] += travel * 2;
    const held = math.length(frame.offsets[0].position);
    frame.reconcile(.{ .tick = host_tick, .margin = 4, .kinematics = host, .controls = controls }, replay[0..flown], 0);
    const owed = math.length(frame.offsets[0].position);
    try std.testing.expect(owed > travel * 2 - 0.01 - held);
    for (0..40) |_| {
        now += 5 * tick_us;
        try frame.present(&snapshot, admission, local, no_models, now);
    }
    try std.testing.expect(math.length(frame.offsets[0].position) < owed / 10);
}

test "a planet the host's objects bring is set up as a mission's script sets it up" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const no_models = game.create.testing.no_models;
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    try frame.present(&snapshot, .{ .slot = 0, .generation = 1 }, local, no_models, 0);

    var host: game.gameobj.testing.Mission = undefined;
    try host.init(gpa);
    defer host.deinit();
    const objects = host.objects;
    objects.players = wire.slots;
    const index = wire.slots;
    _ = try game.create.createObject(objects, &host.tables, no_models, index, .of(.jupiter_hi), 0, .{ 100, 200, 300 }, &host.random);
    objects.count = index + 1;
    const sender = try wire.mirror.Sender.allocate(gpa);
    defer gpa.destroy(sender);
    var inbox: wire.mirror.Inbox = .{};
    var bytes: [wire.mirror.capacity]u8 = undefined;
    sender.take(objects, null, 1, snapshot.clock);
    inbox.keep((try sender.page(objects, 0, 1, snapshot.clock, &bytes)).?);
    frame.cues.list.clearRetainingCapacity();
    try frame.presentMirror(&inbox, no_models);
    const planet = &frame.drawn.objects.slots[index].object;
    try std.testing.expect(planet.flags.frozen);
    try std.testing.expect(planet.flags.no_collisions);
    try std.testing.expectEqual(index, frame.cues.list.items[0].planet_made.slot);

    // Once the host's planet is gone, drawing hears of it.
    objects.slots[index].object.created = false;
    sender.ack(0, inbox.serials[0], 2);
    sender.take(objects, null, 2, snapshot.clock);
    snapshot.tick = 2;
    try frame.present(&snapshot, .{ .slot = 0, .generation = 1 }, local, no_models, 5 * tick_us);
    inbox.keep((try sender.page(objects, 0, 2, snapshot.clock, &bytes)).?);
    try frame.presentMirror(&inbox, no_models);
    try std.testing.expectEqual(index, frame.cues.list.items[1].planet_gone);
}

test "a mission's object moves every step between the host's messages and takes up the next without a jump" {
    const gpa = std.testing.allocator;
    const math = engine.surrender.math;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const all = frame.drawn.objects;
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    var now: i64 = 0;
    try frame.present(&snapshot, admission, local, no_models, now);

    // The host's object flies along x.
    var host: game.gameobj.testing.Mission = undefined;
    try host.init(gpa);
    defer host.deinit();
    const objects = host.objects;
    objects.players = wire.slots;
    const index = wire.slots + 2;
    _ = try game.create.createObject(objects, &host.tables, no_models, index, .of(.predator), 0, .{ 0, 0, 0 }, &host.random);
    objects.count = index + 1;
    const ship = &objects.slots[index].object;
    ship.velocity = .of(.{ 100, 0, 0 });
    ship.armor = .all(30);
    objects.wing = .{ 1, index, null, null, null, null };
    const sender = try wire.mirror.Sender.allocate(gpa);
    defer gpa.destroy(sender);
    var inbox: wire.mirror.Inbox = .{};
    var bytes: [wire.mirror.capacity]u8 = undefined;
    sender.take(objects, null, 1, snapshot.clock);
    inbox.keep((try sender.page(objects, 0, 1, snapshot.clock, &bytes)).?);
    try frame.presentMirror(&inbox, no_models);
    const slot = &all.slots[index];
    try std.testing.expect(slot.object.created);
    try std.testing.expectEqual(30, slot.object.armor.fore);
    try std.testing.expectEqual(objects.reuses[index], all.reuses[index]);
    // The host's wing, with the pilot's own ship first.
    try std.testing.expectEqual(game.mission.WingSlots{ all.player, index, null, null, null, null }, all.wing);

    // Between messages, the client's simulation carries it on every step.
    var steps: usize = 0;
    var last = slot.object.root.next_position.vector()[0];
    for (0..20) |_| {
        now += 5 * tick_us;
        try frame.present(&snapshot, admission, local, no_models, now);
        const x = slot.object.root.next_position.vector()[0];
        if (x > last) steps += 1;
        last = x;
    }
    try std.testing.expect(steps > 10);

    // The next message has it a little off where the client carried it, and damaged. The damage
    // shows at once. The simulation takes the host's place, flown on to the present, but the drawn
    // object doesn't jump: the difference fades over the frames that follow.
    const clock = frame.drawn.clock.mission_ticks - 2 * game.gameobj.ticks_per_step;
    const carried = frame.tracks[index].byTick(clock).?.position;
    snapshot.tick = 2;
    snapshot.clock = clock;
    try frame.present(&snapshot, admission, local, no_models, now);
    game.objects.setPlace(ship, &objects.slots[index].drawn, .{ .position = carried + Vector{ 0, 30, 0 }, .orientation = math.identity });
    ship.armor.fore = 12;
    sender.ack(0, inbox.serials[0], 3);
    sender.take(objects, null, 2, clock);
    inbox.keep((try sender.page(objects, 0, 2, snapshot.clock, &bytes)).?);
    const drawn = slot.drawn.position;
    try frame.presentMirror(&inbox, no_models);
    try std.testing.expectEqual(drawn, slot.drawn.position);
    try std.testing.expectApproxEqAbs(30, slot.object.root.next_position.vector()[1], 1);
    try std.testing.expectEqual(12, slot.object.armor.fore);
    for (0..40) |_| {
        now += 5 * tick_us;
        try frame.present(&snapshot, admission, local, no_models, now);
    }
    try std.testing.expectApproxEqAbs(30, slot.drawn.position[1], 1);

    // Once the host's object is gone, so is the client's.
    ship.created = false;
    snapshot.tick = 3;
    try frame.present(&snapshot, admission, local, no_models, now);
    sender.take(objects, null, 3, clock);
    inbox.keep((try sender.page(objects, 0, 3, snapshot.clock, &bytes)).?);
    try frame.presentMirror(&inbox, no_models);
    try std.testing.expect(!slot.object.created);
}

test "a remote ship sweeps smoothly under the client's own simulation" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    // A ship's velocity is the distance it crosses a step (`motion.move`), so the snapshots
    // carry the seeded pace forward.
    const pace: f32 = 63;
    snapshot.ships[1] = .{ .generation = 2, .position = @splat(0), .velocity = .{ 0, 0, pace } };
    var now: i64 = 0;
    try frame.present(&snapshot, admission, local, no_models, now);
    const remote = &frame.drawn.objects.slots[1];
    var previous = remote.drawn.position[2];
    var frames: usize = 0;
    var largest_frame: f32 = 0;
    const frame_us = tick_us * 5 / 3;
    for (1..25) |round| {
        // A snapshot every step of forty milliseconds, frames every sixteen and two thirds as
        // a display at sixty a second shows them.
        snapshot.tick += 1;
        // The host's ship crosses exactly what its velocity says, drag and all, so the
        // snapshot's place is the track the simulation itself has reached.
        // It reports from the lead behind, where the client's own track has been.
        const behind = if (frame.flown) |flown| frame.tracks[1].byTick(flown.tick - target_lead) else null;
        if (behind) |entry| {
            snapshot.clock = entry.tick;
            snapshot.ships[1].?.position[2] = entry.position[2];
            snapshot.ships[1].?.velocity = .{ 0, 0, entry.velocity[2] };
        }
        for (0..6) |_| {
            now += frame_us;
            try frame.present(&snapshot, admission, local, no_models, now);
            const at = remote.drawn.position[2];
            // The first steps only commit the track the simulation runs on, before the
            // frames between the commits carry the drawing; measure once they do.
            if (round > 3) {
                largest_frame = @max(largest_frame, @abs(at - previous));
                frames += 1;
            }
            previous = at;
        }
    }
    // A frame at sixty a second carries the drawing under two fifths of a step; a snapped or
    // frozen track moves in whole steps at once.
    try std.testing.expect(largest_frame < pace * 0.4);
    try std.testing.expect(frames > 100);
}

test "a rock the host carries turns by the rate two sceneries measure" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    var now: i64 = 0;
    try frame.present(&snapshot, admission, local, no_models, now);
    // A slot past the pilots stands in for the rock, as the arena's rocks sit: never in the
    // snapshot's ships, only in the scenery.
    const all = frame.drawn.objects;
    all.count = @max(all.count, all.players + 1);
    _ = try game.create.createObject(
        all,
        &frame.tables,
        no_models,
        all.players,
        all.slots[0].object.type,
        0,
        @splat(0),
        &frame.random,
    );
    const rock_slot = all.players;
    frame.rocks.entries[0] = .of(all, rock_slot);
    frame.rocks.count = 1;
    const rock = &all.slots[rock_slot];
    const flight = rock.flight.?;
    // A slow spin, as the arena's `random_spin_slow` gives: small enough that the facings'
    // angles change by the turn itself each step, which is what the derivation reads.
    _ = flight;
    const turn: Vector = @splat(0.002);
    var facing = engine.surrender.math.identity;

    // The first scenery places the rock; the second pair measures its turn.
    var scenery: wire.Scenery = .{ .tick = 1, .scenario = .asteroid_field, .rocks = .{ .count = 1 } };
    var seen: usize = 0;
    while (seen < 4) : (seen += 1) {
        snapshot.tick += 1;
        snapshot.clock += game.gameobj.ticks_per_step;
        now += 5 * tick_us;
        try frame.present(&snapshot, admission, local, no_models, now);
        if (seen == 0) facing = engine.surrender.math.identity;
        facing = engine.surrender.math.product(facing, engine.surrender.math.fromAngleVector(turn));
        scenery.tick = snapshot.tick;
        scenery.rocks.angles[0] = wire.packFacing(facing);
        try frame.presentScenery(&scenery, no_models);
    }
    // The measured rate is the turn the host was seen applying each step, within what the
    // wire's ten-bit angles can say.
    try std.testing.expect(@abs(rock.object.pitch_rate - turn[0]) < 0.001);
    try std.testing.expect(@abs(rock.object.yaw_rate - turn[1]) < 0.001);
    try std.testing.expect(@abs(rock.object.roll_rate - turn[2]) < 0.001);

    // Flown on by the measured rate, the rock stands where the next scenery finds it, so the
    // correction eases in nearly nothing.
    const angles = engine.surrender.math.angles(engine.surrender.math.product(
        engine.surrender.math.transpose(rock.object.root.next_orientation),
        facing,
    ));
    try std.testing.expect(@reduce(.Max, @abs(angles)) < 0.2);
}

test "the host's own shot takes the place of the bolt the client spoke for it" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    try frame.present(&snapshot, admission, local, no_models, 0);

    // A predicted muzzle shot is recorded as it leaves; the host's word on that shot ends it
    // instead of drawing a second bolt beside it (Overwatch GDC 2017).
    const sink = frame.world().gun_effects.?;
    sink.send(@ptrCast(frame), .{ .shot = .{
        .index = 3,
        .owner = 0,
        .kind = .laser_cannon,
        .fired_at = 100,
        .dies_at = 200,
        .origin = @splat(0),
        .velocity = @splat(1),
    } });
    sink.send(@ptrCast(frame), .{ .shot = .{
        .index = 4,
        .owner = 0,
        .kind = .laser_cannon,
        .fired_at = 104,
        .dies_at = 204,
        .origin = @splat(0),
        .velocity = @splat(1),
    } });
    try std.testing.expectEqual(@as(u8, 2), frame.own_muzzles.count);
    frame.presentCombat(&.{.{ .shot = .{
        .index = 30,
        .owner = 0,
        .kind = .laser_cannon,
        .fired_at = 96,
        .dies_at = 300,
        .origin = @splat(0),
        .velocity = @splat(1),
    } }});
    try std.testing.expectEqual(@as(u8, 1), frame.own_muzzles.count);
    // Another pilot's shot takes none of the client's predicted bolts.
    frame.presentCombat(&.{.{ .shot = .{
        .index = 31,
        .owner = 1,
        .kind = .laser_cannon,
        .fired_at = 108,
        .dies_at = 300,
        .origin = @splat(0),
        .velocity = @splat(1),
    } }});
    try std.testing.expectEqual(@as(u8, 1), frame.own_muzzles.count);
}

test "the host's echoed commands carry another pilot's ship and its correction never jumps" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    snapshot.ships[1] = .{ .generation = 2, .position = @splat(0) };
    var now: i64 = 0;
    try frame.present(&snapshot, admission, local, no_models, now);

    // The host's echo carries the other pilot's held turn at full precision.
    var commands: wire.Commands = .{ .tick = snapshot.clock, .carried = 0b0010 };
    commands.held[1].steering = .{ .axes = .{ 0, 0, 0.5 } };
    frame.noteCommands(commands);
    var turned = false;
    // Snapshots at twenty-five a second, frames at sixty: four rounds keep the clock's lead
    // well inside its bound while the echoed turn is flown.
    for (0..4) |_| {
        snapshot.tick += 1;
        snapshot.clock += game.gameobj.ticks_per_step;
        for (0..6) |_| {
            now += tick_us * 5 / 3;
            try frame.present(&snapshot, admission, local, no_models, now);
            if (@abs(frame.drawn.objects.slots[1].object.roll_rate) > 0.01) turned = true;
        }
    }
    try std.testing.expect(turned);

    // A snapshot far from the track rewinds and resimulates by those commands; the drawn ship
    // holds its place and the offset takes the difference (Rocket League GDC 2018).
    const remote = &frame.drawn.objects.slots[1];
    const drawn_before = remote.drawn.position;
    // The snapshot reports from behind, at a tick the tracks hold, its ship a little aside
    // from where the simulation stands there.
    snapshot.tick += 1;
    const behind = frame.tracks[1].byTick(frame.flown.?.tick - target_lead) orelse frame.tracks[1].at(0);
    snapshot.clock = behind.tick;
    snapshot.ships[1].?.position = behind.position + @as(Vector, @splat(12));
    now += tick_us * 5 / 3;
    try frame.present(&snapshot, admission, local, no_models, now);
    try std.testing.expect(engine.surrender.math.length(frame.offsets[1].position) > 15);
    // The drawn ship holds its place: the whole difference went to the fading offset.
    try std.testing.expect(engine.surrender.math.length(remote.drawn.position - drawn_before) < 1);
}

test "a crew ship is on the side the host has it on, and the host's references find it" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    var tables = game.create.testing.tables();
    tables.combat[@backingInt(game.gameobj.GameType.kamov)].side = .hostile;
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const host_count = 7;
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null), .mission = .{ .number = 25, .pilot_slots = 2, .lead = 0 } };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0), .kamov = true };
    snapshot.ships[1] = .{ .generation = 2, .reuse = host_count, .position = .{ 0, 0, 500 }, .kamov = true };
    try frame.apply(&snapshot, .{ .slot = 0, .generation = 1 }, local, game.create.testing.no_models);

    const all = frame.drawn.objects;
    for (all.slots[0..2]) |*slot| try std.testing.expectEqual(.friendly, slot.object.side);
    try std.testing.expectEqual(1, (game.gameobj.ObjectRef{ .slot = 1, .reuse = host_count }).resolve(all));
    try std.testing.expect(all.playerBinding(1) != null);
}

test "a ship the host holds still isn't flown on ahead of the host" {
    const gpa = std.testing.allocator;
    const length = engine.surrender.math.length;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    const held: Vector = .{ 0, 0, 500 };
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    snapshot.ships[1] = .{ .generation = 2, .position = held, .velocity = .{ 0, 0, 300 }, .speed = 300, .jumping = true };
    var now: i64 = 0;
    try frame.present(&snapshot, admission, local, no_models, now);
    frame.noteCommands(.{ .tick = snapshot.clock, .carried = 0b0010 });
    const remote = &frame.drawn.objects.slots[1];
    for (0..40) |shown| {
        now += tick_us * 5 / 3;
        if (shown % 3 == 0) {
            snapshot.tick += 1;
            snapshot.clock = frame.drawn.clock.mission_ticks - target_lead;
        }
        try frame.present(&snapshot, admission, local, no_models, now);
        try std.testing.expect(length(remote.drawn.position - held) < 1);
    }

    snapshot.ships[1].?.jumping = false;
    snapshot.tick += 1;
    snapshot.clock = frame.drawn.clock.mission_ticks - target_lead;
    now += tick_us * 5 / 3;
    try frame.present(&snapshot, admission, local, no_models, now);
    try std.testing.expect(!remote.object.flags.jumping);
    try std.testing.expect(length(remote.object.root.next_position.vector() - held) > 100);
}

test "the time played is the host's, after a late join and after a stall" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    const second = game.main.PlayTime.ticks_per_display_second;
    var snapshot: wire.Snapshot = .{ .tick = 1, .clock = 65 * second, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    try frame.present(&snapshot, admission, local, no_models, 0);
    const clock = &frame.drawn.clock;
    try std.testing.expectEqual(game.main.PlayTime{ .minutes = 1, .seconds = 5 }, clock.play);

    snapshot.tick += 1;
    snapshot.clock = 130 * second;
    for (1..3) |shown| try frame.present(&snapshot, admission, local, no_models, @intCast(shown * tick_us));
    try std.testing.expectEqual(2, clock.play.minutes);
    try std.testing.expectEqual(10, clock.play.seconds);
}

test "a pilot out of the game watches the others in turn" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 1, .generation = 2 };
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = .{ 0, 0, 1000 } };
    snapshot.ships[1] = .{ .generation = 2, .position = .{ 0, 0, 0 } };
    snapshot.ships[2] = .{ .generation = 3, .position = .{ 0, 0, 2000 } };
    try frame.apply(&snapshot, admission, local, no_models);
    const clock = &frame.drawn.clock;

    // The pilot's ship's end is watched first.
    clock.frame_start = 100;
    snapshot.tick = 2;
    snapshot.ships[1].?.dying = true;
    try frame.apply(&snapshot, admission, local, no_models);
    try std.testing.expectEqual(admission.slot, frame.death_view.?.subject);
    try std.testing.expect(!frame.spectating);

    // Once it has been watched for its time, the camera watches the next pilot's ship.
    clock.frame_start = 100 + game.main.end_watched + 1;
    snapshot.tick = 3;
    try frame.apply(&snapshot, admission, local, no_models);
    try std.testing.expect(frame.spectating);
    try std.testing.expectEqual(2, frame.watched.?);
    try std.testing.expectEqual(null, frame.death_view);
    try std.testing.expectEqual(game.camera.View.spectator, frame.drawn.player.viewing.view);

    // COCKPIT CAMERA moves on round the pilots, the pilot's own passed over.
    frame.watchNext(admission.slot);
    try std.testing.expectEqual(0, frame.watched.?);

    // The watched pilot's end is watched in turn.
    snapshot.tick = 4;
    snapshot.ships[0].?.dying = true;
    try frame.apply(&snapshot, admission, local, no_models);
    try std.testing.expectEqual(0, frame.death_view.?.subject);
}

test "a shot at the pod of a pilot who isn't picked up bursts it, which ends the scene" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    // The test's pod has no hull to strike, which a Huge Gun's shot doesn't need.
    const gun: game.guns.GunType = .of(.coalition_huge_gun);
    local.gun_stats.types[gun.number()].damage = .{ .shield = 10, .hull = 10 };
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const textures = try engine.surrender.surrenderlib.srtexture.testing.Textures.init(gpa, &.{"laser2"});
    defer textures.deinit(gpa);
    const no_models = game.create.testing.no_models;
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0), .pod = true };
    try frame.apply(&snapshot, .{ .slot = 0, .generation = 1 }, local, no_models);

    const all = frame.drawn.objects;
    const pod = &all.slots[0];
    pod.object.radius = 100;
    pod.object.throttle = 2;
    pod.object.velocity = .of(.{ 0, 0, 300 });
    frame.drawn.variables = .{};
    const result: wire.MissionView = .{ .number = 19, .lead = 0, .pilot_slots = 2, .rating = .total_failure, .ending = .destroyed, .ending_scene = .pod_shot };
    var now: u64 = 1;
    try frame.startEnding(result, no_models, &textures.table, now);
    try std.testing.expectEqual(@as(engine.surrender.math.Vector, @splat(0)), pod.object.velocity.vector());
    // The test's Sabre has no model to fire its guns from.
    const short: engine.surrender.math.Vector = .{ 0, 0, -2000 };
    const shot = &all.bullets.pool[0];
    shot.* = .{
        .live = true,
        .kind = gun,
        .dies_at = EndingScene.most_ticks,
        .last = pod.drawn.position + short,
        .at = pod.drawn.position + short,
        .velocity = .{ 0, 0, 500 },
        .owner = .of(all, game.create.cutaway_slot),
        .candidate_count = 1,
    };
    shot.candidates[0] = .{ .object = .of(all, 0) };
    while (!frame.ending_scene.?.finished) : (now += 2) frame.stepEnding(no_models, now);
    try std.testing.expect(pod.object.flags.exploding);
    try std.testing.expect(now < EndingScene.most_ticks);
}

test "a pilot whose ending scene is over watches the crew" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const textures = try engine.surrender.surrenderlib.srtexture.testing.Textures.init(gpa, &.{"laser2"});
    defer textures.deinit(gpa);
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    const mission: wire.MissionView = .{ .number = 19, .lead = 1, .pilot_slots = 2, .ending = .rescued, .ending_scene = .rescue };
    var snapshot: wire.Snapshot = .{ .tick = 1, .clock = 100, .ships = @splat(null), .mission = mission };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0), .pod = true, .pod_clear = true };
    snapshot.ships[1] = .{ .generation = 2, .position = .{ 0, 0, 1000 } };
    try frame.present(&snapshot, admission, local, no_models, 0);

    // The host's objects: one lasts through the scene, and one is gone by its end.
    const host = try game.create.Objects.create(gpa, &random);
    defer host.destroy();
    host.players = 2;
    host.count = 2;
    for (2..4) |index| _ = try game.create.createObject(host, &frame.tables, no_models, @intCast(index), .of(.predator), 0, .{ 0, 0, 5000 }, &random);
    host.count = 4;
    const sender = try wire.mirror.Sender.allocate(gpa);
    defer gpa.destroy(sender);
    var buffer: [1400]u8 = undefined;
    var inbox: wire.mirror.Inbox = .{};
    sender.take(host, null, 1, 100);
    inbox.keep((try sender.page(host, 0, 1, 100, &buffer)).?);
    try frame.presentMirror(&inbox, no_models);
    const all = frame.drawn.objects;
    try std.testing.expect(all.slots[2].object.created and all.slots[3].object.created);

    try frame.startEnding(mission, no_models, &textures.table, 1);
    try std.testing.expect(all.slots[1].object.flags.disabled);
    try std.testing.expect(all.slots[game.create.cutaway_slot].object.created);
    frame.rejoinCrew(&snapshot);
    try std.testing.expect(frame.ending_scene != null);

    sender.ack(0, frame.mirror.serials[0], 2);
    host.reuses[3] +%= 1;
    host.slots[3].object.created = false;
    host.slots[2].object.armor = .all(7);
    sender.take(host, null, 2, 200);
    inbox.keep((try sender.page(host, 0, 2, 200, &buffer)).?);
    try inbox.deliver(frame.mirror);
    frame.ending_scene.?.finished = true;
    snapshot.tick = 2;
    snapshot.clock = 200;

    // With nobody left in the mission, the scene's picture stays.
    snapshot.ships[1].?.dying = true;
    frame.rejoinCrew(&snapshot);
    try std.testing.expect(frame.ending_scene != null);

    snapshot.ships[1].?.dying = false;
    frame.rejoinCrew(&snapshot);
    try std.testing.expectEqual(null, frame.ending_scene);
    try frame.present(&snapshot, admission, local, no_models, 1_000_000);
    try frame.presentMirror(&inbox, no_models);
    try std.testing.expectEqual(1, frame.watched.?);
    try std.testing.expectEqual(game.camera.View.spectator, frame.drawn.player.viewing.view);
    try std.testing.expectEqual(.everything, frame.drawn.player.showing);
    try std.testing.expect(!all.slots[1].object.flags.disabled);
    try std.testing.expect(!all.slots[2].object.flags.disabled);
    try std.testing.expectEqual(7, all.slots[2].object.armor.fore);
    try std.testing.expect(!all.slots[3].object.created);
    try std.testing.expect(!all.slots[game.create.cutaway_slot].object.created);

    // The scene plays once.
    try frame.startEnding(mission, no_models, &textures.table, 200);
    try std.testing.expectEqual(null, frame.ending_scene);
}

test "a client follows a damaged ship's smoke from the armour and shields the host sends" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 1, .generation = 2 };
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null), .objectives = .none };
    // The other pilot's ship has its shields down and a third of its armour left: it burns.
    snapshot.ships[0] = .{ .generation = 1, .position = .{ 3, 4, 5 }, .armor = .all(10) };
    snapshot.ships[1] = .{ .generation = 2, .position = .{ 8, 0, 1 }, .shields = .all(48), .armor = .all(30) };
    // The first frame starts the clock, and the next runs the smoke's pass.
    try frame.present(&snapshot, admission, local, no_models, 0);
    try frame.present(&snapshot, admission, local, no_models, 20_000);
    const all = frame.drawn.objects;
    try std.testing.expectEqual(.burning, all.slots[0].object.smoke_level);
    try std.testing.expectEqual(.none, all.slots[1].object.smoke_level);
}

test "a flight asks drawing for its nebula and backdrop once, and again for another nebula" {
    const gpa = std.testing.allocator;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    // A new flight starts drawing as a mission's start does.
    try std.testing.expect(frame.cues.list.items[0] == .mission_started);
    frame.askSky();
    frame.askSky();
    try std.testing.expectEqual(3, frame.cues.list.items.len);
    try std.testing.expectEqual(frame.environment.requested, frame.cues.list.items[1].nebula_asked);
    try std.testing.expectEqual(frame.drawn.objects.count, frame.cues.list.items[2].backdrop_placed);
    frame.environment.requested += 1;
    frame.askSky();
    try std.testing.expectEqual(5, frame.cues.list.items.len);
}

test "another pilot's ship never jumps, however far the client's clock runs ahead of the host" {
    const gpa = std.testing.allocator;
    const math = engine.surrender.math;
    const tables = game.create.testing.tables();
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    const step = game.gameobj.ticks_per_step;
    // The client's lead over the host's snapshots in ticks: a LAN, a 120 ms link, a 250 ms link.
    for ([_]i32{ 4, 20, 30 }) |lead| {
        var random: engine.random.Random = .{};
        const local = try game.create.Objects.create(gpa, &random);
        defer local.destroy();
        const frame = try create(gpa, local, &tables);
        defer frame.destroy();
        // A second flight stands in for the host: it flies the other pilot's ship by a script,
        // through the code every ship flies with.
        var host_random: engine.random.Random = .{};
        const host_local = try game.create.Objects.create(gpa, &host_random);
        defer host_local.destroy();
        const host = try create(gpa, host_local, &tables);
        defer host.destroy();
        var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
        snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
        snapshot.ships[1] = .{ .generation = 2, .position = .{ 0, 0, 500 } };
        var now: i64 = 0;
        try host.present(&snapshot, admission, host_local, no_models, now);
        try frame.present(&snapshot, admission, local, no_models, now);
        const host_scene = host.world();
        const flown = &host.drawn.objects.slots[1].object;
        const remote = &frame.drawn.objects.slots[1];
        const Sent = struct { ship: wire.Ship, command: engine.input.flight.Command };
        var history: [400]Sent = undefined;
        var host_steps: i32 = 0;
        var delivered: i32 = 0;
        var previous = remote.drawn.position;
        var worst_move: f32 = 0;
        var fastest: f32 = 0;
        for (0..360) |shown| {
            now += tick_us * 5 / 3;
            // The host's margin report holds the clock at its lead, as a real link's does.
            frame.margin = target_margin;
            frame.margin_tick = frame.drawn.clock.mission_ticks;
            frame.owed_us = 0;
            const client_tick = frame.drawn.clock.mission_ticks;
            // The pilot weaves, changes throttle and lights the afterburner now and then.
            while (host_steps * step <= client_tick) : (host_steps += 1) {
                const phase = @divTrunc(host_steps * step, 60);
                const command: engine.input.flight.Command = .{
                    .steering = .{ .axes = .{ if (@mod(phase, 3) == 0) 0.5 else -0.3, if (@mod(phase, 2) == 0) 0.8 else -0.8, 0 } },
                    .throttle = .{ .axis = if (@mod(phase, 4) < 2) 1.0 else 0.3 },
                    .afterburner = @mod(phase, 5) == 1,
                };
                engine.input.stepShip(host_scene, 1, command, step);
                var ship: wire.Ship = .{
                    .generation = 2,
                    .position = flown.root.next_position.vector(),
                    .velocity = flown.velocity.vector(),
                    .speed = flown.speed,
                    .rates = .{ flown.pitch_rate, flown.yaw_rate, flown.roll_rate },
                };
                ship.face(flown.root.next_orientation);
                history[@intCast(host_steps)] = .{ .ship = ship, .command = command };
                fastest = @max(fastest, math.length(flown.velocity.vector()));
            }
            // The echo of every step and the snapshot of every second one arrive `lead` late.
            while (delivered * step <= client_tick - lead and delivered < host_steps) : (delivered += 1) {
                const sent = history[@intCast(delivered)];
                const tick = (delivered + 1) * step;
                var commands: wire.Commands = .{ .tick = tick, .carried = 0b0010 };
                commands.held[1] = sent.command;
                frame.noteCommands(commands);
                if (@mod(delivered, 2) == 1) {
                    snapshot.tick += 1;
                    snapshot.clock = tick;
                    snapshot.ships[1] = sent.ship;
                }
            }
            try frame.present(&snapshot, admission, local, no_models, now);
            if (shown > 60) worst_move = @max(worst_move, math.length(remote.drawn.position - previous));
            previous = remote.drawn.position;
        }
        // A frame at sixty a second shows under a step of the ship's fastest flight. A ship placed
        // outright crosses many steps in one frame.
        try std.testing.expect(fastest > 100);
        try std.testing.expect(worst_move < fastest);
    }
}

/// A link between the host and a client in the tests below: its one-way delay in ticks, which
/// swings by `swing` over `period` ticks and varies by up to `jitter` from message to message, and
/// one message in `lost` that never arrives, either way.
const TestLink = struct {
    delay: i32,
    swing: i32 = 0,
    period: f32 = 1,
    jitter: i32,
    lost: u8,

    /// The one-way delay of a message sent at `tick`.
    fn delayAt(link: TestLink, tick: i32, chance: std.Random) i32 {
        const at: f32 = @floatFromInt(tick);
        const swung: i32 = @intFromFloat(@round(@as(f32, @floatFromInt(link.swing)) * @sin(at / link.period * 2 * std.math.pi)));
        return link.delay + swung + chance.intRangeAtMost(i32, 0, link.jitter);
    }

    fn drops(link: TestLink, chance: std.Random) bool {
        return chance.uintLessThan(u8, link.lost) == 0;
    }
};

/// How a mission's object that a host steers is drawn on a client over `link`: how far it is on
/// average from the host's, the most a drawn frame bends its course, and the host's fastest step.
const LinkRun = struct { apart: f32, worst_bend: f32, fastest: f32, start_overs: u32 };

fn flyOverLink(gpa: std.mem.Allocator, link: TestLink, seed: u64) !LinkRun {
    const math = engine.surrender.math;
    const no_models = game.create.testing.no_models;
    const admission: wire.Admission = .{ .slot = 0, .generation = 1 };
    const step = game.gameobj.ticks_per_step;
    const index = wire.slots + 2;
    var random: engine.random.Random = .{};
    const local = try game.create.Objects.create(gpa, &random);
    defer local.destroy();
    const tables = game.create.testing.tables();
    const frame = try create(gpa, local, &tables);
    defer frame.destroy();
    var snapshot: wire.Snapshot = .{ .tick = 1, .ships = @splat(null) };
    snapshot.ships[0] = .{ .generation = 1, .position = @splat(0) };
    var now: i64 = 0;
    try frame.present(&snapshot, admission, local, no_models, now);
    var host: game.gameobj.testing.Mission = undefined;
    try host.init(gpa);
    defer host.deinit();
    const objects = host.objects;
    objects.players = wire.slots;
    _ = try game.create.createObject(objects, &host.tables, no_models, index, .of(.predator), 0, .{ 0, 0, 0 }, &host.random);
    objects.count = index + 1;
    const ship = &objects.slots[index].object;
    const sender = try wire.mirror.Sender.allocate(gpa);
    defer gpa.destroy(sender);
    var inbox: wire.mirror.Inbox = .{};
    // The host's messages on their way to the client, and the client's acks and requests to start
    // over on their way back.
    const Message = struct { arrive: i32, len: usize, bytes: [wire.mirror.capacity]u8 };
    const Reply = struct { arrive: i32, serials: @TypeOf(inbox.serials), lost: ?u8 };
    var messages: std.ArrayList(Message) = .empty;
    defer messages.deinit(gpa);
    var replies: std.ArrayList(Reply) = .empty;
    defer replies.deinit(gpa);
    var path: [1600]Vector = undefined;
    var host_steps: i32 = 0;
    var host_tick: u32 = 1;
    var prng = std.Random.DefaultPrng.init(seed);
    const chance = prng.random();
    var run: LinkRun = .{ .apart = 0, .worst_bend = 0, .fastest = 0, .start_overs = 0 };
    var samples: f32 = 0;
    var drawn: [2]?Vector = .{ null, null };
    for (0..1500) |shown| {
        now += tick_us * 5 / 3;
        frame.margin = target_margin;
        frame.margin_tick = frame.drawn.clock.mission_ticks;
        frame.owed_us = 0;
        const client_tick = frame.drawn.clock.mission_ticks;
        // The host steers the ship as an order would, with inputs that change every step.
        while (host_steps * step <= client_tick) : (host_steps += 1) {
            const at: f32 = @floatFromInt(host_steps * step);
            ship.pitch_input = 0.6 * @sin(at / 80);
            ship.yaw_input = 0.8 * @sin(at / 53);
            ship.throttle = 0.65 + 0.35 * @sin(at / 97);
            game.gameobj.updateTree(&ship.root, null, null);
            game.motion.moveSlot(host.world(), index);
            path[@intCast(host_steps)] = ship.root.next_position.vector();
            if (host_steps > 0) run.fastest = @max(run.fastest, math.length(path[@intCast(host_steps)] - path[@intCast(host_steps - 1)]));
            const tick = (host_steps + 1) * step;
            if (@mod(tick, game.gameobj.original_ticks_per_step) != 0) continue;
            host_tick += 1;
            var reply: usize = 0;
            while (reply < replies.items.len) {
                const back = replies.items[reply];
                if (back.arrive > tick) {
                    reply += 1;
                    continue;
                }
                for (back.serials) |serial| sender.ack(0, serial, host_tick);
                if (back.lost) |epoch| sender.startOver(0, epoch);
                _ = replies.orderedRemove(reply);
            }
            sender.take(objects, null, host_tick, tick);
            var buffer: [wire.mirror.capacity]u8 = undefined;
            while (try sender.page(objects, 0, host_tick, tick, &buffer)) |page| {
                if (link.drops(chance)) continue;
                var message: Message = .{ .arrive = tick + link.delayAt(tick, chance), .len = page.len, .bytes = undefined };
                @memcpy(message.bytes[0..page.len], page);
                try messages.append(gpa, message);
            }
        }
        // The snapshots hold the clock at the link's lead.
        const delivered = client_tick - link.delayAt(client_tick, chance);
        if (delivered > snapshot.clock) {
            snapshot.tick += 1;
            snapshot.clock = delivered - @mod(delivered, game.gameobj.original_ticks_per_step);
        }
        var at: usize = 0;
        while (at < messages.items.len) {
            if (messages.items[at].arrive > client_tick) {
                at += 1;
                continue;
            }
            inbox.keep(messages.items[at].bytes[0..messages.items[at].len]);
            _ = messages.orderedRemove(at);
        }
        try frame.present(&snapshot, admission, local, no_models, now);
        try frame.presentMirror(&inbox, no_models);
        // The client's input carries its acks back.
        if (inbox.lost != null) run.start_overs += 1;
        if (!link.drops(chance)) try replies.append(gpa, .{ .arrive = client_tick + link.delayAt(client_tick, chance), .serials = inbox.serials, .lost = inbox.lost });
        const slot = &frame.drawn.objects.slots[index];
        if (!slot.object.created or shown < 200) continue;
        run.apart += math.length(slot.object.root.next_position.vector() - path[@intCast(@divTrunc(frame.drawn.clock.mission_ticks, step) - 1)]);
        samples += 1;
        if (drawn[0] != null and drawn[1] != null) run.worst_bend = @max(run.worst_bend, math.length(slot.drawn.position - drawn[0].? * @as(Vector, @splat(2)) + drawn[1].?));
        drawn = .{ slot.drawn.position, drawn[0] };
    }
    run.apart /= samples;
    return run;
}

test "a mission's object a host steers is drawn near the host's and never jumps, however the link's ping varies and it loses messages" {
    // Links whose one-way delay is 100 ms give or take 50, swinging slowly over five seconds or
    // fast over 1.2 seconds, plus up to 60 ms of jitter, losing one message in a hundred, in fifty
    // and in twenty, both ways.
    const links = [_]TestLink{
        .{ .delay = 10, .swing = 5, .period = 500, .jitter = 6, .lost = 100 },
        .{ .delay = 10, .swing = 5, .period = 500, .jitter = 6, .lost = 50 },
        .{ .delay = 10, .swing = 5, .period = 500, .jitter = 6, .lost = 20 },
        .{ .delay = 10, .swing = 5, .period = 120, .jitter = 6, .lost = 20 },
    };
    for (links, 0..) |link, seed| {
        const run = try flyOverLink(std.testing.allocator, link, seed + 7);
        // On average the client's ship stays within a step of the host's, whose fastest step is
        // over a hundred units.
        try std.testing.expect(run.fastest > 100);
        try std.testing.expect(run.apart < run.fastest);
        // A frame here shows one step or none, which bends a drawn course by up to a step; the
        // corrections add less than another. A correction placed outright bends it by thousands.
        try std.testing.expect(run.worst_bend < 2 * run.fastest);
        // The host never has to send it whole again.
        try std.testing.expectEqual(0, run.start_overs);
    }
    // Long links: a steady 200 ms each way give or take 60 losing one message in twenty, and a
    // ping that swings between 40 and 360 ms each way losing one in fifty. The client flies the
    // host's states on for up to 18 steps by inputs this ship changes every step, so its
    // corrections grow to more than ten steps. They still fade rather than jump, and the ship stays
    // as near.
    const long_links = [_]TestLink{
        .{ .delay = 20, .jitter = 6, .lost = 20 },
        .{ .delay = 20, .swing = 16, .period = 500, .jitter = 4, .lost = 50 },
    };
    for (long_links, 0..) |link, seed| {
        const run = try flyOverLink(std.testing.allocator, link, seed + 3);
        try std.testing.expect(run.apart < run.fastest);
        try std.testing.expect(run.worst_bend < 3 * run.fastest);
        try std.testing.expectEqual(0, run.start_overs);
    }
}

//! `C:\lancer\game\main.cpp`: a mission's loop. `mission_run` (`0x00494040`) runs a game tick for
//! each tick of the timer and draws a frame with `mission_frame` (`0x004924B0`). **Unverified:**
//! the two lie after `language.cpp`'s code, where `main.cpp`'s begins; by what they do they are
//! this file's.
//!
//! Ported so far: the clocks and the pacing, the mission's start (`startMission`), how
//! `mission_frame` runs the mission's script, frames the objects, reads the controls, moves the
//! camera, plays the frame's sound and puts the scene together and draws it, the damaged ships'
//! smoke (`smoke`), the armour's conditions (`0x00492370`), the pause (`game_pause`) and the paused
//! frame (`pausedFrame`). Not yet: the rest of the effects and of what it adds to the scene.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const input = @import("../input.zig");
const Random = @import("../random.zig").Random;
const mss = @import("../mss.zig");
const shp = @import("../../formats/shp.zig");
const math = @import("../surrender/math.zig");
const srapi = @import("../surrender/surrenderlib/srapi.zig");
const srapiext = @import("../surrender/surrenderlib/srapiext.zig");
const srcore = @import("../surrender/surrenderlib/srcore.zig");
const srtexture = @import("../surrender/surrenderlib/srtexture.zig");
const backdrop = @import("backdrop.zig");
const environfx = @import("environfx.zig");
const wgate = @import("wgate.zig");
const camera = @import("camera.zig");
const ship_devices = @import("ship_devices.zig");
const ai = @import("ai.zig");
const aigeneric = @import("aigeneric.zig");
const aiioncan = @import("aiioncan.zig");
const ailand = @import("ailand.zig");
const create = @import("create.zig");
const pilots = @import("pilots.zig");
const gameobj = @import("gameobj.zig");
const additions = @import("additions.zig");
const guns = @import("guns.zig");
const launch = @import("launch.zig");
const cloak = @import("cloak.zig");
pub const lock = @import("main/lock.zig");
const missiles = @import("missiles.zig");
const explode = @import("explode.zig");
const deathmatch = @import("deathmatch.zig");
const friendly_fire = @import("friendly_fire.zig");
const particles = @import("particles.zig");
const shield = @import("shield.zig");
const erayfx = @import("erayfx.zig");
const tractor = @import("tractor.zig");
const airipper = @import("airipper.zig");
const jump = @import("jump.zig");
pub const cues = @import("main/cues.zig");
pub const game_thread = @import("main/game_thread.zig");
pub const retired = @import("main/retired.zig");
pub const flash = @import("main/flash.zig");
pub const scanner = @import("main/scanner.zig");
pub const cockpit = @import("main/cockpit.zig");
const shockwave = @import("shockwave.zig");
const sparks = @import("sparks.zig");
const bigfile = @import("bigfile.zig");
const hog_snd = @import("hog_snd.zig");
const hooks = @import("../hooks.zig");
const hud = @import("hud.zig");
const hudoptions = @import("hudoptions.zig");
const radio_module = @import("radio.zig");
const vm = @import("../vm.zig");
const sound3d = @import("sound3d.zig");
const matmanager = @import("matmanager.zig");
const nebula = @import("nebula.zig");
const objects = @import("objects.zig");
const srofiles = @import("srofiles.zig");
const xtrabits = @import("xtrabits.zig");
const winmain = @import("winmain.zig");
const gameflow = @import("gameflow.zig");
const Loaded = @import("mission.zig").Loaded;

pub const smoke = @import("main/smoke.zig");

test {
    std.testing.refAllDecls(@This());
}

// --- The clocks and the loop ---------------------------------------------------------------

/// The play time `tick_timer` keeps (`play_time_ticks` to `play_time_hours`, `0x00565070` to
/// `0x00565076`). A second takes 101 ticks, as the roll below has it, so the play time runs a
/// hundredth slow.
pub const PlayTime = struct {
    ticks: u16 = 0,
    seconds: u16 = 0,
    minutes: u16 = 0,
    hours: u16 = 0,

    /// tick_timer (0x004827C0) rolls from tick 100 to zero before advancing a second.
    pub const ticks_per_display_second = ticks_per_second + 1;

    pub fn fromTicks(ticks: u32) PlayTime {
        const seconds = ticks / ticks_per_display_second;
        return .{
            .ticks = @intCast(ticks % ticks_per_display_second),
            .seconds = @intCast(seconds % std.time.s_per_min),
            .minutes = @intCast(seconds % std.time.s_per_hour / std.time.s_per_min),
            .hours = @intCast(seconds / std.time.s_per_hour),
        };
    }
};

test "a late join reads the same play time as the running mission timer" {
    var clock: Clock = .{};
    for (0..PlayTime.ticks_per_display_second * std.time.s_per_min + 1) |tick| {
        try std.testing.expectEqual(clock.play, PlayTime.fromTicks(@intCast(tick)));
        clock.advanceTimer(1);
    }
}

/// How the mission is ending (`0x00588394`), which its end and the debriefing go by. Nothing ends a
/// mission while it is `playing`. An ejection is `ejecting` until the pilot's pod has drifted its
/// time (`order_eject`, `0x00415C50`), when the mission's odds (`SetRescueProbabilities`; by
/// default always picked up) settle it: the pilot killed, which counts as `destroyed`, picked up by
/// a nanny ship, or picked up by the enemy. The others are not known yet.
pub const Ending = enum(u8) {
    playing = 0,
    /// The player's ship destroyed, or the ejected pilot killed.
    destroyed = 1,
    /// The ejected pilot picked up by a nanny ship (type `0x18`).
    rescued = 2,
    /// The ejected pilot picked up by the enemy (type `0x46`).
    captured = 3,
    /// The mission left from the pause menu (LEAVE MISSION, `mission_paused_frame`, `0x00492149`).
    left = 4,
    /// The script rated the mission a total failure, which `mission_end_record` settles as the
    /// mission ends (`0x00475CE5`, `gameflow.endMission`).
    total_failure = 5,
    /// The player's ship sent home for destroying a friend (`0x00474B40`), which gives it Friendly
    /// Fire, order 117; its landing begins at once (`ailand`).
    friendly_fire = 6,
    /// The crew's mission was aborted by another pilot (recall mark 3). Scripts read this as 7.
    _unknown_7 = 7,
    ejecting = 8,
    _,

    /// Whether the player's ship is being sent home for its friendly fire (`friendly_fire.zig`),
    /// which lands it at once and plays no landing (`land_reliant_init`, `0x0040F5C0`).
    pub fn sentHome(ending: Ending) bool {
        return switch (ending) {
            .friendly_fire, ._unknown_7 => true,
            .playing, .destroyed, .rescued, .captured, .left, .total_failure, .ejecting, _ => false,
        };
    }
};

test "Ending.sentHome" {
    try std.testing.expect(Ending.friendly_fire.sentHome());
    try std.testing.expect(Ending._unknown_7.sentHome());
    try std.testing.expect(!Ending.playing.sentHome());
    try std.testing.expect(!Ending.ejecting.sentHome());
    try std.testing.expect(!@as(Ending, @fromBackingInt(9)).sentHome());
}

/// What the mission's scene shows (`0x00587CD4`), which a mission's start sets to `everything`.
pub const Showing = enum(u8) {
    everything = 0,
    /// A launch's cutaway (`launch.reliant`), which leaves out the ship the player launches from
    /// (`input.Player.carrier`), its bay seen from within.
    launch = 2,
    /// A landing's cutaway, which the landing orders set (`0x0040EF55`, `0x0040F9A7`): the
    /// Reliant's disables every object but the ship and its carrier (`ailand`). `mission_frame`
    /// passes over the mission's events and `0x0045A570` while it is so.
    landing = 3,
    /// The end of the player's ejection (`aieject.pickUp`): only the pilot's pod and the ship in
    /// the cutaway slot, which picks it up or shoots it down. The pod bursts at once when it is
    /// destroyed, with neither the camera's watch nor the pilot counted killed on the way.
    ejection = 4,
    _,

    /// **Improvement:** what surrounds the camera as the scene shows it in `view`, for the reverb:
    /// a hangar while a launch's cutaway shows the bay from within, or the landing's is seen from
    /// within the launch tube the ship lands in (`camera.View.landing_tube`), and space otherwise.
    pub fn surroundings(showing: Showing, view: camera.View) mss.Surroundings {
        return switch (showing) {
            .launch => .hangar,
            .landing => if (view == .landing_tube) .hangar else .space,
            .everything, .ejection, _ => .space,
        };
    }
};

/// What the mission's scene shows, as the player's state has it: `Showing`, and the ship the
/// player launched from, which a launch's cutaway leaves out.
pub const Shown = struct {
    showing: Showing = .everything,
    carrier: ?gameobj.ObjectRef = null,

    pub fn of(player: *const input.Player) Shown {
        return .{ .showing = player.showing, .carrier = player.carrier };
    }

    /// Whether the scene leaves out the object in slot `index` of `all` (`mission_frame`,
    /// `0x00492CEF`): a launch's cutaway the ship the player launches from, and the end of the
    /// player's ejection all but the player's pod and the cutaway slot's ship.
    pub fn leavesOut(shown: Shown, all: *const create.Objects, index: u16) bool {
        return switch (shown.showing) {
            .launch => if (shown.carrier) |carrier| carrier.resolve(all) == index else false,
            .ejection => index != all.player and index != create.cutaway_slot,
            else => false,
        };
    }
};

/// The game's ticks a second: `tick_timer` (`0x004827C0`) runs every hundredth of a second.
pub const ticks_per_second = 100;

/// A mission's clocks, and the pacing they drive: the timer ticks 100 times a second, the loop
/// runs one game tick for each tick of the timer, and the simulation steps on every fourth.
///
/// **Improvement:** OpenReliant has no periodic timer. The platform's monotonic counter of
/// hundredths of a second stands in for the multimedia timer `timer_start` (`0x004A70F0`) sets up,
/// so the clocks advance at the same rate without a thread of their own and without the drift a
/// timer whose period the device rounds would bring.
pub const Clock = struct {
    /// `timer_ticks` (`0x005DB8E8`): every tick of the timer, the paused ones included.
    timer_ticks: u32 = 0,
    /// `game_ticks` (`0x00565064`): the timer's ticks, the paused ones aside, since the sound's
    /// start (`sound_init`). Only the timer moves it on, and nothing zeroes it (`start`).
    game_ticks: u32 = 0,
    /// `mission_ticks` (`0x00587CC4`): ticks `game_tick` has run, the paused ones aside.
    mission_ticks: i32 = 0,
    /// `paused_ticks` (`0x00587CB0`): ticks `game_tick` skipped while the game was paused.
    paused_ticks: u32 = 0,
    play: PlayTime = .{},
    /// `paused` (`0x0057E04C`), which stops the ticks and the script clock.
    paused: bool = false,
    /// `frame_start` (`0x005883B0`): `mission_ticks` when the current frame began.
    frame_start: i32 = 0,
    /// `frame_duration` (`0x00588330`): ticks between the previous frame and this one.
    frame_duration: i32 = 0,
    /// OpenReliant's: `mission_ticks` when the current drawn frame began, and the ticks since the
    /// drawn frame before it (`drawBegin`). The frame's game work runs once a tick (`gameFrames`),
    /// so `frame_start` and `frame_duration` belong to that. The work that runs once a drawn frame
    /// (the controls, the camera, the sound and the display) measures its time by these instead.
    drawn_start: i32 = 0,
    drawn_duration: i32 = 0,
    /// `simulation_counter` (`0x00588718`).
    simulation_counter: u32 = 0,
    /// `simulation_turn` (`0x00562FFC`): the object whose orientation `simulation_step`
    /// orthonormalizes this step (`nextTurn`).
    simulation_turn: u32 = 0,
    /// What the loop has already run game ticks for, which `mission_run` keeps to itself.
    ran_to: u32 = 0,
    /// Where the platform's count of hundredths stood at the last tick, in place of the timer.
    timer_at: u64 = 0,
    /// OpenReliant's: how far the platform's time has run past the last tick, as a share of a tick,
    /// which `stepFraction` draws between the ticks by.
    past_tick: f32 = 0,

    /// The mission's ticks as a count, none before it starts, which the camera times its views by
    /// (`camera.Camera.switched`).
    pub fn viewTime(clock: *const Clock) u32 {
        return @intCast(@max(clock.mission_ticks, 0));
    }

    /// Starts the clocks again from `now`, the platform's count of hundredths of a second. The
    /// mission's clocks start from zero, as `mission_run` zeroes `mission_ticks`, `frame_start`,
    /// `frame_duration` and the play time before it loops. The timer's own counts, `timer_ticks`
    /// and `game_ticks`, keep running, as the original's do from the sound's start (`sound_init`),
    /// so a fade the sound timed by them goes on (`hog_snd.Sound.timerTick`). The loop owes no
    /// ticks yet (`nextTick`).
    pub fn start(clock: *Clock, now: u64) void {
        const timer_ticks = clock.timer_ticks;
        const game_ticks = clock.game_ticks;
        clock.* = .{ .timer_ticks = timer_ticks, .game_ticks = game_ticks, .ran_to = game_ticks, .timer_at = now };
    }

    /// Runs the timer on to `now`, the platform's count of hundredths of a second. The ticks come
    /// from the difference between two counts, never from the length of a frame, so a frame that
    /// falls between two ticks loses nothing, a frame that spans several runs all of them, and the
    /// clocks keep to the platform's count however the frames fall.
    pub fn advanceTo(clock: *Clock, now: u64) void {
        const elapsed = now -% clock.timer_at;
        clock.timer_at = now;
        clock.advanceTimer(@truncate(elapsed));
    }

    /// `advanceTo`, from a finer count: the platform's time in units of which `per_tick` make a
    /// tick. What is left past the last tick is kept for drawing between the ticks.
    pub fn advanceToFine(clock: *Clock, now: u64, per_tick: u64) void {
        clock.advanceTo(now / per_tick);
        clock.past_tick = @as(f32, @floatFromInt(now % per_tick)) / @as(f32, @floatFromInt(per_tick));
    }

    /// OpenReliant's: sets `past_tick` for `now`, a time on the finer count, as a drawn frame takes
    /// its copies while the game frames run on the game thread (`game_thread.GameThread`): how far
    /// `now` is past the last tick the timer reached, at most a whole tick, since the game thread
    /// may not have run the next one yet.
    pub fn pastTickAt(clock: *Clock, now: u64, per_tick: u64) void {
        const since = now -| clock.timer_at * per_tick;
        clock.past_tick = @min(@as(f32, @floatFromInt(since)) / @as(f32, @floatFromInt(per_tick)), 1);
    }

    /// Runs `ticks` ticks and takes `now` as where the platform's count has reached, for a
    /// screenshot, which takes a tick a frame so that every run settles alike.
    pub fn advanceBy(clock: *Clock, now: u64, ticks: u32) void {
        clock.timer_at = now;
        clock.past_tick = 0;
        clock.advanceTimer(ticks);
    }

    /// Takes `now`, the platform's count of hundredths of a second, as where the timer has reached,
    /// with none of its ticks run: past the mission's start, as `mission_run` counts the timer's
    /// ticks from where they stand as its loop begins (`0x00494148`), and while the editor pauses
    /// the mission, when the timer runs none of its routines (`0x004A6FC0`).
    pub fn skipTo(clock: *Clock, now: u64) void {
        clock.timer_at = now;
    }

    /// Runs the timer on for `ticks` hundredths of a second.
    pub fn advanceTimer(clock: *Clock, ticks: u32) void {
        for (0..ticks) |_| hog_snd.tickTimer(clock);
    }

    /// Runs the next game tick the loop owes, as `mission_run` (`0x00494040`) paces them: one for
    /// each tick of the timer since the last pass. Returns whether the simulation stepped, or null
    /// once the loop has caught up with the timer.
    pub fn nextTick(clock: *Clock, devices: *input.Devices, world: gameobj.World) ?bool {
        if (!clock.owesTick()) return null;
        clock.ran_to +%= 1;
        return gameobj.gameTick(clock, devices, world);
    }

    /// Whether the loop owes a tick (`nextTick`).
    pub fn owesTick(clock: *const Clock) bool {
        return clock.ran_to != clock.game_ticks;
    }

    /// Every tick the loop owes. Returns how many simulation steps ran.
    pub fn runTicks(clock: *Clock, devices: *input.Devices, world: gameobj.World) u32 {
        var steps: u32 = 0;
        while (clock.nextTick(devices, world)) |stepped| {
            if (stepped) steps += 1;
        }
        return steps;
    }

    /// `frame_begin` (`0x00491E00`): `frame_duration` becomes the ticks since `frame_start`, and
    /// `frame_start` becomes `mission_ticks`. Code that runs once a frame measures time with these.
    pub fn frameBegin(clock: *Clock) void {
        begin(clock.mission_ticks, &clock.frame_start, &clock.frame_duration);
    }

    /// `frame_reset` (`0x00491DE0`), and the drawn frame's clock with it.
    pub fn frameReset(clock: *Clock) void {
        clock.frame_start = clock.mission_ticks;
        clock.frame_duration = 0;
        clock.drawn_start = clock.mission_ticks;
        clock.drawn_duration = 0;
    }

    /// The ticks the current frame covers (`frame_duration`), none where the clock ran back.
    pub fn frameTicks(clock: *const Clock) u32 {
        return ticksIn(clock.frame_duration);
    }

    /// OpenReliant's `frameBegin` for a drawn frame: `drawn_duration` becomes the ticks since
    /// `drawn_start`, and `drawn_start` becomes `mission_ticks`.
    pub fn drawBegin(clock: *Clock) void {
        begin(clock.mission_ticks, &clock.drawn_start, &clock.drawn_duration);
    }

    /// The ticks the current drawn frame covers (`drawn_duration`), none where the clock ran back.
    pub fn drawnTicks(clock: *const Clock) u32 {
        return ticksIn(clock.drawn_duration);
    }

    /// Begins a frame at `now`, the frame before having begun at `began`: `duration` becomes the
    /// ticks since then, and `began` becomes `now`.
    fn begin(now: i32, began: *i32, duration: *i32) void {
        duration.* = now -% began.*;
        began.* = now;
    }

    fn ticksIn(duration: i32) u32 {
        return @intCast(@max(duration, 0));
    }
};

/// What `mission_frame` draws a frame of.
pub const Frame = struct {
    /// An arena's wall, where a ship is at it: its flashes and the mesh they light.
    pub const Wall = struct {
        flashes: *const @import("deathmatch.zig").Boundary.Flashes,
        mesh: *const srapiext.Mesh,
    };

    /// What a caller gives a frame besides the copy it draws (`of`): what drawing keeps from one
    /// frame to the next, and what only the caller knows. Each goes to the field of its name.
    /// `environment` and `countermeasures` stand in for the copy's own where the caller has
    /// them: a network flight keeps both outside its copy's effects.
    pub const Own = struct {
        space: *backdrop.Backdrop,
        sky: *nebula.Sky,
        /// Where the frame is drawn from, and what the attachments draw at random with.
        camera: math.Vector,
        random: ?*Random = null,
        overlay: ?srcore.Overlay = null,
        cockpit: ?*objects.Model = null,
        backing: ?*RadarBacking = null,
        kills_shown: bool = false,
        cut: bool = false,
        ahead: f32 = 0,
        pickup_rings: ?*deathmatch.pickup_rings.Rings = null,
        trails: ?*missiles.trail.Trails = null,
        lock_rings: ?*lock.Rings = null,
        chase: ?*hud.chase.Chase = null,
        display: ?*const hud.Drawing = null,
        shields: ?*shield.Shields = null,
        rays_drawing: ?*erayfx.Drawing = null,
        tractors_drawing: ?*tractor.Drawing = null,
        rippers_drawing: ?*airipper.Drawing = null,
        atmospheres: ?*create.atmosphere.Atmospheres = null,
        escort_marker: ?*create.escort.Marker = null,
        interference: ?*hud.Interference.Shown = null,
        respawns: ?*const @import("deathmatch.zig").respawn.View = null,
        wall: ?Wall = null,
        environment: ?*const environfx.Environment = null,
        countermeasures: ?*cloak.Countermeasures = null,
    };

    /// The frame that draws `drawn`, a copy of the game as single player's frames or a network
    /// flight's left it, with what the caller adds (`Own`). The copy gives the objects, the
    /// player's view and lock, the clock's ticks and every effect under its name
    /// (`Drawn.Effects`), so both loops draw a frame from the same inputs
    /// ([#1622](https://github.com/OpenReliant/openreliant/issues/1622)).
    pub fn of(drawn: *Drawn, own: Own) Frame {
        const all = drawn.objects;
        const viewing = &drawn.player.viewing;
        var frame: Frame = .{
            .objects = all,
            .portals = &drawn.portals,
            .seat = if (all.slots[all.player].object.flags.hidden) all.player else null,
            .shown = .of(&drawn.player),
            .space = own.space,
            .sky = own.sky,
            .view = viewing.view,
            .cockpit_mode = viewing.cockpit_mode,
            .last_view = viewing.last,
            .jumping_in = drawn.player.jumping_in,
            .lock = &all.player_states[all.player].weapons.lock,
            .ticks = @intCast(drawn.clock.drawnTicks()),
            .paused = drawn.clock.paused,
            .attachments = .{ .camera = own.camera, .frame_start = drawn.clock.frame_start, .random = own.random },
        };
        inline for (Drawn.Effects.names) |name| {
            @field(frame, name) = if (@field(drawn.effects, name)) |*copied| copied else null;
        }
        inline for (comptime std.meta.fieldNames(Own)) |name| {
            if (comptime !@hasField(Frame, name)) continue;
            // An effect the caller keeps stands in for the copy's; without one, the copy's stays.
            if (comptime @hasField(Drawn.Effects, name)) {
                if (@field(own, name)) |kept| @field(frame, name) = kept;
            } else @field(frame, name) = @field(own, name);
        }
        return frame;
    }

    /// The live objects, each drawn by its model's nodes.
    objects: *create.Objects,
    /// Drawing's portals, which stand in for the game's that cut the objects (`Drawn.portals`).
    /// Those the frame shows go into the scene with the gates' tunnels.
    portals: *xtrabits.Portals,
    /// The object the camera sits in (`camera.Camera.inside`), which is not drawn but still casts
    /// its shadow.
    seat: ?u16 = null,
    /// What the mission's scene shows.
    shown: Shown = .{},
    space: *backdrop.Backdrop,
    sky: *nebula.Sky,
    /// The environment's effects, which go into the background layer with the backdrop.
    environment: ?*const environfx.Environment = null,
    view: camera.View,
    cockpit_mode: camera.CockpitMode,
    /// Whether the player's ship jumps in, which cuts the dust's streaks shorter
    /// (`input.Player.jumping_in`).
    jumping_in: bool = false,
    /// Last frame's view (`camera_view_last`, `0x00539A64`).
    last_view: camera.View,
    /// Whether the camera has switched view since the last frame drawn (`camera.Camera.cut`).
    cut: bool = false,
    /// What the models' own lights and engine glows are drawn by; each object's own offset into
    /// its lights' blinks and its glow come from its record.
    attachments: objects.View = .{},
    /// What is drawn over the scene once its layers are done, which is the head-up display.
    overlay: ?srcore.Overlay = null,
    /// The cockpit's model and the radar's backing, which view 0 draws over the world in cockpit
    /// mode 1.
    cockpit: ?*objects.Model = null,
    backing: ?*RadarBacking = null,
    /// Whether DISPLAY KILLS is held, which leaves the backing out.
    kills_shown: bool = false,
    /// The sparks and the particles, the smoke's among them, which go into the world's layer
    /// after the shots, the explosions' bits, pieces and fireballs, and the shockwaves.
    sparks: ?*const sparks.Sparks = null,
    particles: ?*const particles.Pool = null,
    smoke: ?*const smoke.Pools = null,
    gun_particles: ?*const guns.effects.Pools = null,
    /// How far past the frame's tick the effects are drawn, as a share of a tick
    /// (`objects.pastTick`).
    ahead: f32 = 0,
    explosions: ?*const explode.Explosions = null,
    shockwaves: ?*const shockwave.Shockwaves = null,
    pickup_rings: ?*deathmatch.pickup_rings.Rings = null,
    trails: ?*missiles.trail.Trails = null,
    countermeasures: ?*cloak.Countermeasures = null,
    /// The player's missile lock and its rings, which go into the overlay's layer while it builds,
    /// while the last frame's view is one of the cockpit's or the chase view (`runLock`).
    lock: ?*const lock.Lock = null,
    lock_rings: ?*lock.Rings = null,
    /// The chase view's objects, and what drawing keeps of the display, whose reticle, pointers and
    /// lead point they follow.
    chase: ?*hud.chase.Chase = null,
    display: ?*const hud.Drawing = null,
    /// The shields' bubbles, which go into the world's layer after the objects, then the capital
    /// shields.
    shields: ?*shield.Shields = null,
    capital_shields: ?*const shield.Capital = null,
    /// The gates' tunnels, which go into the world's layer before the shields' bubbles.
    gates: ?*const wgate.Gates = null,
    /// The electric rays, and what drawing keeps of them, which go into the world's layer after the
    /// explosions.
    rays: ?*const erayfx.Rays = null,
    rays_drawing: ?*erayfx.Drawing = null,
    /// The ion cannons' lasers, glows, rings and lights, which go into the world's layer after the
    /// rays.
    ion_cannons: ?*const aiioncan.Cannons = null,
    /// The tractors, and what drawing keeps of them, which go into the world's layer after the
    /// objects.
    tractors: ?*const tractor.Tractors = null,
    tractors_drawing: ?*tractor.Drawing = null,
    /// The Rippers' beams, and what drawing keeps of them, which go into the world's layer after
    /// the objects.
    rippers: ?*const airipper.Rippers = null,
    rippers_drawing: ?*airipper.Drawing = null,
    /// What the jumps show, which goes into the world's layer after the Rippers' beams.
    jump_effects: ?*jump.effect.Effects = null,
    /// The planets' atmospheres, which go into the background layer after the backdrop, lit by its
    /// sun and as bright as its lens flares, their planets turning.
    atmospheres: ?*create.atmosphere.Atmospheres = null,
    /// The escort point's marker, which goes into the world's layer after the backdrop and before
    /// the sky, from the cockpit's views, while the player's ship has an escort point.
    escort_marker: ?*create.escort.Marker = null,
    /// The ticks since the drawn frame before (`Clock.drawnTicks`), which the escort point's marker
    /// pulses by.
    ticks: i32 = 0,
    /// The screen's flash, which goes into the overlay's layer.
    flash: ?*const flash.Flash = null,
    respawns: ?*const @import("deathmatch.zig").respawn.View = null,
    wall: ?Wall = null,
    /// The display's interference as drawing keeps it, which the flash shows red in the view ahead
    /// and then fades.
    interference: ?*hud.Interference.Shown = null,
    /// Whether the game is paused, which holds the bubbles' colours still.
    paused: bool = false,
};

/// What `game_pause` pauses and resumes: the clocks, the voices, and the menu that stands in the
/// display's place while paused.
pub const Pausing = struct {
    gpa: Allocator,
    clock: *Clock,
    sound: *hog_snd.Sound,
    menu: *hudoptions.PauseMenu,
    /// The archive the menu's fonts come from, and the outline fonts that stand in for them.
    archive: bigfile.Hog,
    outlines: ?*hud.outline.Outlines = null,
    /// The game's world, whose cockpit setting (`camera.Viewing.cockpit_setting`) the menu may
    /// change, and whose view resuming then switches to view 0, following the player's ship.
    world: *const gameobj.World,
};

/// `game_pause` (`0x00491E20`): pauses or resumes the mission. Pausing, where it isn't paused yet,
/// sets `paused`, which stops the ticks and the script clock, pauses the 3D voices and the voices,
/// and opens the menu the display gives its place to. Resuming undoes it, and switches to view 0
/// if the cockpit setting changed in the meantime. The music plays on through the pause. Pausing
/// keeps the cockpit setting, even while already paused.
///
/// Not ported, as what they serve isn't: the chat line and the typed keys it empties, the speech
/// sample it stops, the frame timing it holds, the pause it sends the other players, the paused
/// frame's clock (`paused_clock`), the renderer's `sr + 0x78`, the window it restores, and
/// `0x005DD524`. The radar's backing, which it shows again, the sandbox leaves out while paused.
pub fn pause(pausing: Pausing, on: bool) !void {
    const clock = pausing.clock;
    const sound = pausing.sound;
    const menu = pausing.menu;
    if (on) {
        if (!clock.paused) {
            clock.paused = true;
            pauseFlightVoices(sound, true);
            try menu.open(pausing.gpa, pausing.archive, pausing.outlines);
        }
        menu.view_setting = pausing.world.player.viewing.cockpit_setting;
        return;
    }
    if (clock.paused) {
        clock.paused = false;
        pauseFlightVoices(sound, false);
        menu.close();
        if (menu.view_setting != pausing.world.player.viewing.cockpit_setting) {
            const world = pausing.world.*;
            _ = camera.switchView(world, .cockpit, world.objects.player, false, true);
        }
    }
}

/// Pause the 3D and foreground voices while the mission clock stands still.
pub fn pauseFlightVoices(sound: *hog_snd.Sound, on: bool) void {
    sound3d.pause(sound, on);
    if (on) sound.pauseAll() else sound.resumeAll();
}

/// `mission_frame`'s pause keys, which it looks for before its work (`0x0049280B`, `0x00492845`):
/// Escape pauses into the menu's main screen, and F1, KEY CONFIG's binding, straight into its
/// controls (`pause_screen` 2). Whether the game paused.
pub fn pauseKeys(pausing: Pausing, devices: *input.Devices) !bool {
    if (pausing.clock.paused) return false;
    if (devices.keyboard.pressed(input.scan.escape, .none, true) or devices.navigation.pause_pressed) {
        try pause(pausing, true);
        return true;
    }
    if (!devices.active(.key_config, true)) return false;
    try pause(pausing, true);
    pausing.menu.at = .{ .screen = .controls };
    return true;
}

test pauseKeys {
    const gpa = std.testing.allocator;
    var archive = try hudoptions.testing.fontArchive(gpa);
    defer archive.close(gpa);
    var clock: Clock = .{};
    var sound: hog_snd.Sound = .{};
    var menu: hudoptions.PauseMenu = .{};
    defer menu.close();
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const world = mission.world();
    const pausing: Pausing = .{ .gpa = gpa, .clock = &clock, .sound = &sound, .menu = &menu, .archive = archive.hog, .world = &world };
    var devices: input.Devices = .{};
    try std.testing.expect(!try pauseKeys(pausing, &devices));
    // F1 pauses straight into the controls; paused, the keys do nothing more.
    devices.keyboard.down[devices.bindings.get(.key_config).key] = true;
    try std.testing.expect(try pauseKeys(pausing, &devices));
    try std.testing.expect(clock.paused);
    try std.testing.expectEqual(hudoptions.Next{ .screen = .controls }, menu.at);
    devices.keyboard.down[input.scan.escape] = true;
    try std.testing.expect(!try pauseKeys(pausing, &devices));
}

/// `mission_paused_frame` (`0x00491FC0`)'s work before the frame is drawn, each frame while the
/// game is paused: the keyboard and the joystick read, which lets go of the keys that are up, and
/// the frame's sounds played and placed, the music playing on (`hog_snd.Sound.frame`), heard from
/// `hearing` in `world`. OpenReliant's: the controller stops rumbling. The pause menu reads the
/// pointer as it is drawn over the scene as it stood (`menu_mouse_update`), and its choice ends the
/// pause once the frame is drawn.
///
/// Not ported: the paused clock (`paused_clock`) and the radar's backing's flag. A network game's
/// pause, its chat line and the players it drops are in `openreliant/network/graphical.zig`.
pub fn pausedFrame(devices: *input.Devices, hearing: hog_snd.Hearing, world: gameobj.World) void {
    devices.read();
    if (hearing.sound.stdsmp) |bank| hearing.sound.frame(bank, hearing.scene(world));
    devices.joystick.rumble(.{});
}

/// What the drawn frame's camera, trails and sound run with (`viewFrame`).
pub const Drawing = struct {
    /// The world as the drawn frame sees it (`Drawn.world`): the copies of the objects, the
    /// player's record with the view, the display, whose target the target view goes round, the
    /// clock, and the force feedback, whose effects turn the motors.
    world: gameobj.World,
    /// The devices whose motors the effects turn.
    devices: *input.Devices,
    camera: *camera.Camera,
    /// The cockpit's model, where the player's ship has one, which the camera's frame moves.
    cockpit: ?*cockpit.Cockpit.Shown,
    /// **Improvement:** the random numbers of what is only drawn, the camera's shake and the
    /// missiles' trails, apart from the game's, so that how often the screen is drawn leaves the
    /// game's numbers as they are.
    random: *Random,
    /// Whether what moves is drawn between the game's ticks (`objects.pastTick`).
    smooth_motion: bool,
    /// The missiles' and torpedoes' trails, which run here (`missiles.trail.Trails.frame`).
    trails: ?*missiles.trail.Trails = null,
    /// The sound the frame is heard through, and where from; null where nothing is heard.
    hearing: ?hog_snd.Hearing = null,
    /// OpenReliant's, for a network flight: the object the view follows in place of the view's
    /// own, the pilot's ship or a pilot the spectator watches. A network flight's ships are
    /// replaced as the host respawns them, so the view's own object doesn't last there.
    watching: ?u16 = null,
    /// OpenReliant's, for a network flight: where the frame is seen from while the flight has
    /// the camera (a director's shot, a respawn, the pilot's end), in place of the camera's own
    /// frame.
    taken: ?camera.Place = null,
};

/// `frame_controls` (`0x00414060`), once a game frame where there are devices to read and a
/// display: the camera's keys (`camera.Viewing.frameControls`), then the targeting keys
/// (`hud.targetKeys`), then its own (`input.frameKeys`). A key pressed between game frames is read
/// in the next. First, the player's ship takes blind fire's aim from what the player aimed at as
/// the display was last drawn (`hud.State.aim`).
fn controlsFrame(orders: aigeneric.Context) void {
    const devices = orders.devices orelse return;
    const world = orders.world;
    const display = world.display orelse return;
    const all = world.objects;
    if (all.readsLocalPlayerInput()) all.slots[all.player].object.blind_fire_aim = @intFromBool(display.aim.blind_fire);
    const viewing = &world.player.viewing;
    // What the target and external views go round: the display's target, or the player's ship.
    const orbited: ?f32 = switch (viewing.view) {
        .target => if (display.target) |aimed| all.slots[aimed.slot].object.radius else null,
        .external => all.slots[all.player].object.radius,
        else => null,
    };
    if (viewing.frameControls(devices, world.clock.frameTicks(), orbited)) |chosen| _ = camera.switchView(world, chosen, all.player, false, false);
    if (!all.readsLocalPlayerInput()) return;
    hud.targetKeys(display, .{
        .devices = devices,
        .player = world.player,
        .all = all,
        .last_view = world.player.viewing.last,
        .multiplayer = false,
        .world = world,
    });
    input.frameKeys(.{
        .display = display,
        .charges = &all.player_states[all.player].charges,
        .player = world.player,
        .devices = devices,
        .slot = &all.slots[all.player],
        .view = world.view(),
        .game_ticks = world.clock.game_ticks,
        .multiplayer = false,
        .world = world,
        .all = all,
    });
}

/// `mission_frame`'s work on the copy of the objects the drawn frame draws (`Drawn`), once a drawn
/// frame over the ticks it spans (`Clock.drawnTicks`):
/// the missiles' trails, which the game runs at the end of `missiles_update`, each laying its
/// newest ring where its missile is drawn (`missiles.trail.Trails.frame`); the camera's frame, of
/// the view's own object, which the ejection's views show, or else the player's ship, the
/// cockpit's model moved by the ship's rates of turn over its full ones and its speed over its
/// cruise speed; the player's ship left undrawn from its cockpit, as `camera_set_view` sees to;
/// and the frame's sound, heard from where the camera now is: the fades `tick_timer` steps, the
/// music waiting its turn, the positional sounds gathered, and the 3D sounds placed again.
/// OpenReliant's: the effects playing turn the controller's motors (`input.force`).
pub fn viewFrame(drawing: Drawing) void {
    const shown = drawing.world;
    const clock = shown.clock;
    const all = shown.objects;
    const view = drawing.camera;
    const devices = drawing.devices;
    const ticks = clock.drawnTicks();
    const at = clock.viewTime();
    const slot = &all.slots[all.player];
    if (drawing.trails) |trails| {
        var drawn = shown;
        drawn.random = drawing.random;
        trails.frame(drawn);
    }
    const viewing = &shown.player.viewing;
    const cockpit_input = if (drawing.cockpit) |seat| seat.inputFor(slot, viewing.view) else null;
    const subject = camera.Subject.of(slot);
    const followed = drawing.watching orelse viewing.objectIn(all);
    const seen = if (followed) |object| camera.Subject.of(&all.slots[object]) else subject;
    const marker = if (shown.explosions) |explosions| if (explosions.marker) |left| left.position else null else null;
    if (drawing.taken) |place| {
        view.place = place;
    } else view.frame(.{
        .object = seen,
        .object_lost = drawing.watching == null and viewing.object != null and viewing.objectIn(all) == null,
        .player = subject,
        // The target view goes round the player's target.
        .target = if (shown.display) |display| if (display.target) |aimed| if (aimed.resolve(all)) |live| camera.Subject.of(&all.slots[live.slot]) else null else null else null,
        .ticks = ticks,
        .now = at,
        .ahead = objects.pastTick(clock, drawing.smooth_motion),
        .marker = marker,
        .cockpit = cockpit_input,
        .random = drawing.random,
        .dropping = launch.dropping(all, all.player),
        .landing = ailand.seen(all, viewing.objectIn(all) orelse all.player),
        .game = shown,
        .viewing = viewing,
        .shake = shown.shake.*,
    });
    // A network flight's host says which ships show, the pilot's own among them.
    if (!shown.presentation_only) slot.object.flags.hidden = viewing.inside(all, all.player);
    if (drawing.hearing) |hearing| {
        hearing.sound.timerTick(clock.game_ticks);
        hearing.frame(shown);
    }
    if (shown.forces) |forces| devices.joystick.rumble(forces.motors(clock.frame_start));
}

/// `mission_frame` (`0x004924B0`), as far as the objects go: first what the game does after it
/// draws a frame, the radar's rings stepping on where there is a display (`hud.State.zoomRadar`)
/// and the screen's flash counting down (`flash.Flash.countDown`); then the controls
/// (`controlsFrame`), the radio (`radio.Radio.step`) and its remarks (`radio.remarksFrame`), then
/// the player's ship pointed to the flyback marker it has strayed from (`input.nextNavPoint`), then
/// every object's orders, which fly the ships and read the player's controls, then the player's
/// ship sent home where it destroyed a friend (`friendly_fire.sendHome`), then the scanner's beep
/// (`scanner.Scanner.frame`), then the frames they are drawn at, then the missiles
/// (`missiles.frame`) and the shots in flight (`guns.bulletsFrame`), then the sparks
/// (`sparks.Sparks.frame`) and the particles (`particles.Pool.frame`, `smoke.Pools.frame`,
/// `guns.effects.Pools.frame`), which `particles_frame` runs together, the damaged ships' smoke
/// (`smoke.frame`), the explosions (`explode.Explosions.frame`), the countermeasures
/// (`cloak.Countermeasures.frame`) and the shockwaves (`shockwave.Shockwaves.frame`). Between them
/// the frame's hits on the player's ship push its controller (`input.force.Forces.pushFrame`).
/// Last, where there is a display, the missile lock (`runLock`); then the camera's part in the
/// game (`camera.gameFrame`), the view kept as the last frame's (`camera.Viewing.last`,
/// `0x0049346C`), and the display's work on the game, which the game does as it draws the display
/// (`hud.State.gameFrame`). A mission and the sandbox alike run this once a game tick
/// (`gameFrames`), before the drawn frame's camera and anything drawn.
///
/// As the frame begins, mods' scripts take the world as the frame has it, which the orders they
/// give run against (`hooks.Scripts.frame`).
///
/// Before the orders, in a frame that runs ticks while the mission plays on and its scene isn't
/// the landing's, the mission (`loaded`) raises the events waiting (`mission.Loaded.flush`) and its
/// script runs its frame's work (`mission.Loaded.process`), its clock ticking first for the
/// seconds past (`mission.Loaded.tickClock`).
///
/// After the orders, in a frame in which game time passes, mods' scripts run their `on_update`
/// handlers with the seconds of game time the frame covers.
///
/// How the frame ended: the mission over as the camera has it (`missionOver`), which sets the
/// script's `mission_over`, or as the script has it, which ends the mission before the frame's
/// work; or, once the frame's work is done, where the script has ended it (`TerminateMission`), as
/// `mission_run` finds after the frame (`0x004941AF`).
///
/// While the editor pauses the mission, or holds its script with the editor there
/// (`vm.editor.Editor.leavesFrame`), the frame leaves out its work after the check of
/// `mission_over` (`0x0049288E`, `mission.Loaded.leaveFrame`).
pub fn missionFrame(orders: aigeneric.Context, timing: objects.Timing, loaded: ?*Loaded) FrameEnd {
    if (orders.world.objects.scripts) |scripts| scripts.frame(orders);
    const over = missionOver(orders.world);
    const player = orders.world.player;
    if (loaded) |playing| {
        const variables = &playing.script.variables;
        if (over) variables.mission_over = 1;
        if (variables.mission_over != 0) return .over;
        if (playing.script.editor.leavesFrame()) {
            playing.leaveFrame(orders.world);
            // The frame is still drawn, which shapes the gates' tunnels and moves their time on.
            if (orders.world.gates) |gates| {
                gates.frame(orders.world.clock.frame_start);
                gates.endFrame(orders.world.clock.frame_start);
            }
            return .left_out;
        }
    }
    // The radar's rings step on and the screen's flash counts down, which the game does after
    // drawing them. Then `mission_frame` reads the controls, runs the radio, then its remarks.
    presentation.begin(orders.world);
    controlsFrame(orders);
    if (radio_module.onAir(orders.world)) |on_air| {
        const radio, const ctx = on_air;
        radio.step(ctx, orders.world.clock.frameTicks(), orders.world.clock.game_ticks);
    }
    radio_module.remarksFrame(orders.world);
    input.nextNavPoint(orders.world);
    if (loaded) |playing| {
        const running = switch (orders.world.damage_rules) {
            .campaign => player.ending == .playing and player.showing != .landing,
            .cooperative => player.showing != .landing,
            .arena => true,
        };
        if (orders.world.clock.frame_duration != 0 and running) {
            playing.tickClock(orders.world.clock.game_ticks);
            playing.flush(orders);
            playing.process(orders);
        }
    }
    // Nothing an order showed in the last frame shows until the order shows it again.
    if (orders.world.jump_effects) |effects| effects.beginFrame();
    if (orders.world.tractors) |tractors| tractors.beginFrame();
    if (orders.world.rippers) |rippers| rippers.beginFrame();
    if (orders.world.ion_cannons) |cannons| cannons.beginFrame();
    if (orders.world.gates) |gates| gates.beginFrame();
    aigeneric.ordersUpdate(orders);
    if (orders.world.objects.scripts) |scripts| if (orders.world.clock.frameTicks() > 0) {
        scripts.update(@as(f32, @floatFromInt(orders.world.clock.frameTicks())) / ticks_per_second);
    };
    friendly_fire.sendHome(orders);
    player.scanner.frame(orders.world, orders.world.clock.frame_start);
    frameObjects(orders.world.objects, timing, orders.world.clock.frame_start);
    if (orders.world.gates) |gates| for (gates.records) |held| {
        const record = held orelse continue;
        if (record.kind == .warp) @import("wgate/warp.zig").frame(&orders.world.objects.slots[record.slot], record);
    };
    missiles.frame(orders.world, timing.fraction);
    guns.bulletsFrame(orders.world, orders.world.clock, timing.fraction);
    presentation.particles(orders.world);
    objectsPass(orders);
    if (orders.world.damage_rules == .arena) {
        if (orders.world.objects.arena_boundary) |*boundary| boundary.frame(orders.world);
        orders.world.objects.arena_scenario.frame(orders.world);
    }
    keepPlayerTarget(orders.world);
    followCarrier(orders.world);
    presentation.effects(orders.world);
    orders.world.objects.exhaust.burn(orders.world);
    presentation.blasts(orders.world);
    runLock(orders.world);
    camera.gameFrame(orders.world);
    player.viewing.last = player.viewing.view;
    if (orders.world.display) |display| display.beginGameFrame(orders.world, if (loaded) |playing| &playing.script.variables.ready else null);
    runDeviceCharges(orders.world);
    if (orders.world.display) |display| display.finishGameFrame(orders.world);
    if (orders.world.gates) |gates| gates.endFrame(orders.world.clock.frame_start);
    return if (over or player.terminated != 0) .over else .played;
}

/// The parts of `mission_frame` that only show things, in the order it runs them. `missionFrame`
/// runs each between the game's own steps, and a network flight, whose host does the game's steps,
/// runs them one after another (`network.FlightFrame.present`), so both show a frame's effects by
/// the same code ([#1624](https://github.com/OpenReliant/openreliant/issues/1624)).
pub const presentation = struct {
    /// What the game does after it draws a frame: the radar's rings step on where there is a
    /// display (`hud.State.zoomRadar`), and the screen's flash counts down
    /// (`flash.Flash.countDown`).
    pub fn begin(world: gameobj.World) void {
        if (world.display) |display| display.zoomRadar(world);
        if (world.flash) |lit| lit.countDown(world.clock.frame_duration);
    }

    /// The sparks and the particles, which `particles_frame` runs together, then the damaged
    /// ships' smoke (`smoke.frame`).
    pub fn particles(world: gameobj.World) void {
        if (world.sparks) |thrown| thrown.frame(world.clock);
        if (world.particles) |pool| pool.frame(world.clock);
        if (world.smoke) |pools| pools.frame(world.clock);
        if (world.gun_particles) |pools| pools.frame(world.clock);
        smoke.frame(world);
    }

    /// The frame's hits pushing the player's controller, then the rays, the gates' tunnels and
    /// the capital ships' shields.
    pub fn effects(world: gameobj.World) void {
        if (world.forces) |forces| forces.pushFrame(world.clock.frame_start);
        if (world.rays) |rays| rays.frame(world.objects, world.clock.frame_start, world.effectsRandom());
        if (world.gates) |gates| gates.frame(world.clock.frame_start);
        if (world.capital_shields) |capital| capital.frame(world.objects, world.clock.frame_start);
    }

    /// The explosions, the countermeasures and the shockwaves.
    pub fn blasts(world: gameobj.World) void {
        if (world.explosions) |explosions| explosions.frame(world);
        if (world.countermeasures) |dropped| dropped.frame(world);
        if (world.shockwaves) |waves| waves.frame(world);
    }
};

/// How `missionFrame` ended.
pub const FrameEnd = enum {
    /// The frame's work ran, and the mission plays on.
    played,
    /// The mission is over.
    over,
    /// The editor link left the frame's work out.
    left_out,
};

/// `mission_run`'s loop (`0x00494040`) as OpenReliant paces it: for each game tick the loop owes
/// (`Clock.nextTick`), a game frame at that tick: `frame_begin` and the frame's game work
/// (`missionFrame`), with the objects framed by the step's ticks alone. It stops at a frame that
/// ends the mission. While the game is paused no frame runs. In a pass that owes no tick, while the
/// editor leaves the frame out (`vm.editor.Editor.leavesFrame`), the frame still runs once, which
/// holds the script's clock and keeps the editor's ships up to date. Returns how the last frame
/// ended, `played` where none ran.
///
/// **Improvement:** the game runs `mission_frame` once a drawn frame, after all the ticks since the
/// last one, so the orders, the script, the missiles, the shots and the effects run as often as
/// the screen is drawn, and the objects are framed by how far into the step the frame falls. Here
/// the frame's game work runs once a tick, as the game runs it on a screen drawn 100 times a
/// second, whatever the screen's rate; the drawn frame places and draws a copy of the objects
/// (`Drawn`). So the game frames' work plays the same way at any frame rate.
///
/// The game frames read devices of their own (`devices`), which take up what the main thread last
/// read of its devices (`reading`) before each tick (`input.Devices.takeUp`). While the
/// communications window is open, the keys 1 to 8 are its menu's (`hud.State.commsOpen`).
pub fn gameFrames(clock: *Clock, devices: *input.Devices, reading: ?*input.Reading, world: gameobj.World, riders: objects.Riders, loaded: ?*Loaded) FrameEnd {
    const orders: aigeneric.Context = .{ .world = world, .devices = devices };
    var ended: FrameEnd = .played;
    var ran = false;
    while (true) {
        if (clock.owesTick() and !clock.paused) {
            // The shake from hits dies away a tick, as `camera_frame` has it do once each frame is
            // drawn, before the tick's step and its game frame raise it again.
            world.shake.* = camera.Cockpit.faded(world.shake.*);
            if (reading) |handed| devices.takeUp(handed);
            devices.keyboard.numbers_taken = if (world.display) |display| display.commsOpen() else false;
        }
        _ = clock.nextTick(devices, world) orelse break;
        if (clock.paused) continue;
        clock.frameBegin();
        ran = true;
        ended = missionFrame(orders, .atTick(clock, riders), loaded);
        if (ended == .over) return .over;
    }
    if (!ran) if (loaded) |playing| if (playing.script.editor.leavesFrame()) return missionFrame(orders, .atTick(clock, riders), loaded);
    return ended;
}

/// Advances device charges at the same point in the frame as the original HUD update.
fn runDeviceCharges(world: gameobj.World) void {
    const all = world.objects;
    for (0..@min(all.players, all.slots.len)) |at| {
        const index: u16 = @intCast(at);
        const mode: ship_devices.Control = if (all.hasBoundPlayerShip(index))
            .host
        else if (index == all.player and all.readsLocalPlayerInput())
            .local
        else
            continue;
        ship_devices.advance(world, index, world.clock.frame_duration, mode);
    }
}

/// `mission_frame`'s missile lock (`hud_missile_lock`, `0x00491520`), which runs while the last
/// frame's view shows it (`0x004933D7`), whatever the camera has switched to since, but not while
/// the player's ship rides the worm between gates (`wgate.ridingWorm`).
fn runLock(world: gameobj.World) void {
    const all = world.objects;
    for (0..@min(all.players, all.slots.len)) |at| {
        const index: u16 = @intCast(at);
        const object = &all.slots[index].object;
        if (all.commandedWeapons(index)) |weapons| {
            if (object.flags.stand_in or object.flags.disabled or object.flags.outOfFrame() or object.flags.jumping) {
                weapons.lock.reset();
                continue;
            }
            weapons.lock.advance(world, index, &weapons.ring);
        } else if (index == all.player and all.readsLocalPlayerInput() and world.display != null and
            !wgate.ridingWorm(world.gates) and world.player.viewing.last.showsLock())
        {
            const weapons = &all.player_states[index].weapons;
            weapons.lock.advance(world, index, &weapons.ring);
        }
    }
}

/// OpenReliant's: runs the game frames (`gameFrames`) on a thread of their own, and waits for them,
/// where they run in step with the drawn frames rather than at their own pace
/// (`game_thread.GameThread.free`), as for a screenshot. Where `io` can't run them apart, they run
/// on the caller's thread.
pub fn runGameFrames(io: Io, clock: *Clock, devices: *input.Devices, reading: ?*input.Reading, world: gameobj.World, riders: objects.Riders, loaded: ?*Loaded) FrameEnd {
    var frames = io.concurrent(gameFrames, .{ clock, devices, reading, world, riders, loaded }) catch
        return gameFrames(clock, devices, reading, world, riders, loaded);
    return frames.await(io);
}

/// `mission_run`'s work once its loop is over (`0x004941FC`): a mission that its script ended
/// (`TerminateMission`) ends as one the player's ship is destroyed in, unless the mission's rules
/// say it ends well (`gameflow.CampaignMission.Rules.terminate_ends_well`, from mission 28 in the
/// original; `0x00494204`).
pub fn missionRunEnd(player: *input.Player, mission_number: u16) void {
    if (player.terminated != 0 and !gameflow.campaignField(mission_number, .rules).terminate_ends_well) player.ending = .destroyed;
}

test missionRunEnd {
    var player: input.Player = .{ .terminated = 1 };
    missionRunEnd(&player, create.instant_action_mission);
    try std.testing.expectEqual(.playing, player.ending);
    missionRunEnd(&player, 5);
    try std.testing.expectEqual(.destroyed, player.ending);
    // A mission its script leaves running ends as it ends.
    player = .{ .ending = .rescued };
    missionRunEnd(&player, 5);
    try std.testing.expectEqual(.rescued, player.ending);
}

/// `mission_frame`'s care of the ship the player launched from (`0x004932D4`): once that ship
/// explodes, the first Yamato among the objects takes its place, where there is one.
/// **Fix:** a removed carrier also allows this fallback. An unrelated replacement cannot become
/// the player's carrier by taking its slot.
pub fn followCarrier(world: gameobj.World) void {
    const all = world.objects;
    followLaunchCarrier(all, &world.player.carrier);
    if (world.damage_rules == .cooperative) {
        for (all.player_states[0..all.playerSlotCount()]) |*state| followLaunchCarrier(all, &state.carrier);
    }
}

fn followLaunchCarrier(all: *const create.Objects, tracked: *?gameobj.ObjectRef) void {
    const previous = tracked.* orelse return;
    if (previous.resolve(all)) |carrier| if (!all.slots[carrier].object.flags.exploding) return;
    for (all.slots[0..all.count], 0..) |*slot, index| {
        if (slot.object.type.base() != .yamato) continue;
        tracked.* = .of(all, @intCast(index));
        return;
    }
}

test followCarrier {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    _ = try mission.add(.of(.predator), @splat(0));
    const reliant = try mission.add(.of(.reliant), @splat(0));
    const yamato = try mission.add(.of(.yamato), @splat(0));
    mission.player.carrier = .of(mission.objects, reliant);
    // While the Reliant holds, it stays the ship the player launched from.
    followCarrier(mission.world());
    try std.testing.expectEqual(reliant, mission.player.carrierIn(mission.objects).?);
    // Once it explodes, the Yamato takes its place.
    mission.slot(reliant).object.flags.exploding = true;
    followCarrier(mission.world());
    try std.testing.expectEqual(yamato, mission.player.carrierIn(mission.objects).?);
}

/// How long the camera watches the player's ship's end, the pilot's pod picked up, and the pod
/// shot down once it bursts, before the mission is over, in ticks (`0x0049267E`, `0x0049268D`,
/// `0x004926AD`).
pub const end_watched = 600;
const pickup_watched = 1200;
const shot_watched = 500;

/// `mission_frame`'s end of the mission by what the camera watches (`0x00492651`): once the
/// player's ship's end, the pod's pickup or the pod shot down has been watched its time, the
/// mission is over. Watching the pod shot down, the time counts from when it bursts. A watch view
/// that lasts, as `--watch` sets, never ends it (`camera.Viewing.lasting`). It goes by the view the
/// game keeps (`input.Player.viewing`), so a world that draws nothing ends its mission alike.
///
/// In a network game the camera then watches the other pilots' ships instead
/// (`camera.nextWatched`), which the multiplayer client does.
pub fn missionOver(world: gameobj.World) bool {
    if (world.damage_rules == .arena) return false;
    if (world.damage_rules == .cooperative) {
        if (friendly_fire.recallComplete(world.objects)) {
            world.player.ending = .friendly_fire;
            return true;
        }
        return crewLossComplete(world.objects, world.clock.viewTime());
    }
    const viewing = &world.player.viewing;
    const now = world.clock.viewTime();
    const watched: u32 = switch (viewing.view) {
        .watch => if (viewing.lasting) return false else end_watched,
        .pull_back, .watch_marker => end_watched,
        .pickup => pickup_watched,
        .pod_shot => watched: {
            if (world.objects.slots[world.objects.player].object.flags.exploding) break :watched shot_watched;
            viewing.switched = now;
            return false;
        },
        else => return false,
    };
    return now > viewing.switched + watched;
}

/// Whether a co-op mission is over because its crew is lost: every joined pilot's ship is out
/// of action, and the last of them was lost more than `end_watched` ago.
///
/// In the original each machine ends its own mission (`mission_frame`, the views without a
/// watched end): once the camera has left the pilot's own end, the mission is over as soon as
/// every pilot slot is exploding, ejected or sent off. So the last pilot lost watches the end for
/// `end_watched`, and a pilot who was already watching the others leaves the moment the last
/// ship goes. In OpenReliant the host ends the mission for the whole crew at one time, and it
/// waits the last pilot's `end_watched`, so the pilots who watch see that end play out too.
fn crewLossComplete(all: *const create.Objects, now: u32) bool {
    var last_loss: ?u32 = null;
    for (all.player_states[0..all.playerSlotCount()]) |state| {
        if (state.membership != .joined) continue;
        const destroyed = state.membership.joined.lost_at orelse return false;
        last_loss = @max(last_loss orelse destroyed, destroyed);
    }
    return if (last_loss) |at| now -| at > end_watched else false;
}

test "co-op waits for the last pilot's loss before ending the mission" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    all.players = 2;
    const first = all.joinParticipant(0).?;
    const second = all.joinParticipant(1).?;
    all.player_states[first.slot].membership.joined.lost_at = 100;
    try std.testing.expect(!crewLossComplete(all, 1000));
    all.player_states[second.slot].membership.joined.lost_at = 1000;
    try std.testing.expect(!crewLossComplete(all, 1000 + end_watched));
    try std.testing.expect(crewLossComplete(all, 1001 + end_watched));
}

/// `mission_frame`'s pass that draws the objects, beyond drawing them: over each object drawn
/// this frame, whether one fights the player with its missile ready, which lights the display's
/// enemy lock, its cloak's frame (`cloak.frame`), what its destroyed components leave
/// (`objects.loseComponents`, which `object_draw` runs), and each one's avoidance lists
/// (`avoidanceScan`). The damaged ships' smoke is `smoke.frame`'s. While the player's ship rides
/// the worm between gates, the pass passes over every object (`wgate.ridingWorm`), and the enemy
/// lock goes out.
fn objectsPass(orders: aigeneric.Context) void {
    const world = orders.world;
    const all = world.objects;
    const riding = wgate.ridingWorm(world.gates);
    var enemy_lock = false;
    var walk = all.walk();
    while (walk.next()) |index| {
        const slot = &all.slots[index];
        if (slot.object.flags.outOfFrame() or riding) continue;
        if (slot.current()) |entry| {
            if (entry.order == .fight and entry.target.resolve(all).slot() == all.player and slot.state.fight.missile_ready) enemy_lock = true;
        }
        cloak.frame(slot, world.clock.frame_start);
        objects.loseComponents(orders, index);
        avoidanceScan(world, index);
    }
    if (world.display) |display| display.enemy_lock = enemy_lock;
}

/// `mission_frame`'s upkeep of the player's target after the objects' pass (`0x004931AD` to
/// `0x004932C1`), for the player's Player Control order (`player_control_entry`), where it has one:
///
/// - A whole target that is exploding stops MATCH SPEED (`matching_speed`) and moves on to the
///   next hostile one (`input.cycleTarget`).
/// - A subtarget whose component has no part (`ai_target_node`) moves on to the next component
///   (`input.cycleSubtarget`). The game also moves on from a part whose node is flagged
///   destroyed, but it only ever sets that flag on a model's root (`node_holder`, from
///   `component_damage` and `explode_component_init`), never on a component's own node, so the test
///   never passes.
/// - A target more than `hud.pick_reach` from the player's ship, between where the two are next,
///   moves on to the next one within it: the next hostile one for a hostile target, the next
///   friendly one for any other.
///
/// Then, in view 0, where the target or its component is not the one picked out in red, the
/// subtarget's parts are picked out (`hud.subtarget.Subtarget.pick`, `hud_subtarget`): those of the
/// new one, or none.
fn keepPlayerTarget(world: gameobj.World) void {
    for (0..@min(world.objects.players, world.objects.slots.len)) |index| keepPlayerTargetFor(world, @intCast(index));
}

fn keepPlayerTargetFor(world: gameobj.World, owner: u16) void {
    const all = world.objects;
    const display = if (owner == all.player) world.display else null;
    const entry = ai.controlEntry(all, owner) orelse return;
    if (entry.target.slotIn(all)) |index| {
        if (entry.target.part()) |component| {
            if (all.slots[index].component(component) == null) input.cycleSubtargetFor(display, all, owner, .next, false);
        } else if (all.slots[index].object.flags.exploding) {
            all.player_states[owner].controls.matching_speed = false;
            _ = input.cycleTargetFor(display, all, owner, .next, .hostile, false);
        }
    }
    if (entry.target.slotIn(all)) |index| {
        const target = &all.slots[index].object;
        const away = math.distance(all.slots[owner].object.nextPosition(), target.nextPosition());
        if (away > hud.pick_reach) _ = input.cycleTargetFor(display, all, owner, .next, if (target.side == .hostile) .hostile else .friendly, false);
    }
    const shown = display orelse return;
    if (!shown.subtarget.shows(all, entry.target.resolve(all)) and world.view() == .cockpit) shown.subtarget.pick(all);
}

test keepPlayerTarget {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    const player = try mission.add(.of(.predator), @splat(0));
    try std.testing.expect(try aigeneric.push(mission.orders(), player, .player_control, .none));
    const near = try mission.add(.of(.sabre), .{ 0, 0, 5000 });
    const far = try mission.add(.of(.sabre), .{ 0, 0, hud.pick_reach + 1000 });
    for ([_]u16{ near, far }) |index| {
        mission.slot(index).object.flags.targetable = true;
        mission.slot(index).object.side = .hostile;
    }
    const entry = ai.playerControlEntry(all).?;

    // A target past the reach moves on to the next hostile one within it.
    entry.target = .at(all, far, null);
    keepPlayerTarget(mission.world());
    try std.testing.expectEqual(near, entry.target.resolve(all).slot().?);
    // One within it stays.
    keepPlayerTarget(mission.world());
    try std.testing.expectEqual(near, entry.target.resolve(all).slot().?);

    // An exploding one stops MATCH SPEED and moves on too: here to none, the other being past
    // the reach.
    mission.objects.player_states[mission.objects.player].controls.matching_speed = true;
    mission.slot(near).object.flags.exploding = true;
    keepPlayerTarget(mission.world());
    try std.testing.expect(!mission.objects.player_states[mission.objects.player].controls.matching_speed);
    try std.testing.expectEqual(null, entry.target.resolve(all).slot());

    // A subtarget whose component has no part moves on; a ship that lists no components keeps it,
    // as the game's step does.
    mission.slot(near).object.flags.exploding = false;
    entry.target = .at(all, near, 3);
    keepPlayerTarget(mission.world());
    try std.testing.expectEqual(3, entry.target.part().?);
}

/// How much wider than the two objects' spheres an object that lists components is watched for
/// (`0x004DC43C`), and how far ahead, in steps, and how near, the others are
/// (`ai.collisionCourse`).
const avoid_widening: f32 = 10000;
const avoid_steps: f32 = 50;
const avoid_margin: f32 = 2000;

/// `avoidance_scan` (`0x00492190`): for a ship whose current order avoids
/// (`orders.Flags.avoidance`) and that has no `no_avoidance`, the objects it could hit, for the
/// avoidance code (`ai.avoidNear`, `ai.avoidAhead`), up to ten of each: those that list components
/// whose spheres, 10000 wider, overlap its own where the step takes them both; and, where the ship
/// lists none itself, the rest it is on course to hit within 50 steps by 2000. It passes over
/// stand-ins, disabled and jumping objects, planets, the ship itself, what it fights, and what
/// either passes through the other.
///
/// In a multiplayer mission it also passes over a pilot's ship and an object the pilots fly into,
/// whichever of the two is scanning (`create.fliesInto`, `0x00492269`, `0x00492296`).
fn avoidanceScan(world: gameobj.World, index: u16) void {
    const all = world.objects;
    const slot = &all.slots[index];
    const ship = &slot.object;
    if (ship.flags.no_avoidance) return;
    const entry = slot.current() orelse return;
    const info = aigeneric.infoOf(all, entry.order) orelse return;
    if (!info.flags.avoidance) return;
    ship.avoid_near.count = 0;
    ship.avoid_ahead.count = 0;
    for (all.slots[0..all.count], 0..) |*other_slot, other_index| {
        const other: u16 = @intCast(other_index);
        const object = &other_slot.object;
        if (object.flags.outOfFrame() or other == index) continue;
        if (other_slot.combat) |combat| if (combat.class == .planet) continue;
        if (ship.passes_through[0].index() == other or ship.fighting.index() == other) continue;
        if (object.passes_through[0].index() == index) continue;
        if (create.fliesInto(world, index, other)) continue;
        if (object.flags.components) {
            if (ship.overlaps(object, avoid_widening)) ship.avoid_near.add(other);
        } else if (!ship.flags.components and ai.collisionCourse(world, index, other, avoid_steps, avoid_margin)) {
            ship.avoid_ahead.add(other);
        }
    }
}

/// `mission_frame`'s pass over the objects before the camera's frame: each live object, save
/// stand-ins and disabled and jumping ones, has `missile_homing` cleared, stands on the node it
/// rides where it is launching or landing on the Yamato's pad (`holdRider`), and is framed as far
/// through the simulation's step as `timing` says (`frameObject`), one the orders placed going on
/// by its glide for the time past the tick, which the orders set afresh each frame.
///
/// **Improvement:** with `timing.riders` `together`, each ship riding a node stands on it again
/// once every object is framed, and is framed again, so that it keeps with a node framed after it
/// (`objects.Riders`).
pub fn frameObjects(all: *create.Objects, timing: objects.Timing, now: i32) void {
    var walk = all.walk();
    while (walk.next()) |index| {
        const slot = &all.slots[index];
        const object = &slot.object;
        if (object.flags.outOfFrame()) continue;
        object.missile_homing = 0;
        // Gliding, or the frame after, it is drawn from where the orders placed it.
        const gliding = @reduce(.Or, slot.glide != @as(math.Vector, @splat(0)));
        slot.drawn_glide = if (gliding or slot.glided) slot.glide else null;
        slot.glided = gliding;
        slot.glide = @splat(0);
        placeObject(all, index, timing, now);
    }
    holdRiders(all, timing, now);
}

/// Holds the ship in slot `index` on the node it rides (`holdRider`) and frames it as far through
/// the step as `timing` says, going on by the glide the frame kept (`create.Slot.drawn_glide`).
fn placeObject(all: *create.Objects, index: u16, timing: objects.Timing, now: i32) void {
    const slot = &all.slots[index];
    _ = holdRider(all, index);
    const glide: ?math.Vector = if (slot.drawn_glide) |per_tick| per_tick * @as(math.Vector, @splat(timing.ahead)) else null;
    frameObject(slot, timing, glide, now);
}

/// `frameObjects`' second pass, with `timing.riders` `together`: each ship riding a node stands on
/// it again, and is framed again (`objects.Riders`). A network client runs it once more after it
/// moves the drawn objects by their corrections, so that a ship keeps with its drawn carrier.
pub fn holdRiders(all: *create.Objects, timing: objects.Timing, now: i32) void {
    if (timing.riders == .in_turn) return;
    var riders = all.walk();
    while (riders.next()) |index| {
        const slot = &all.slots[index];
        if (slot.object.flags.outOfFrame()) continue;
        if (holdRider(all, index)) frameObject(slot, timing, null, now);
    }
}

/// Places the ship in slot `index` on the node it rides, as a launch holds it in its carrier's bay
/// (`launch.hold`) or the Yamato's landing on its bay's pad (`ailand.yamato.hold`). Returns
/// whether it placed the ship.
fn holdRider(all: *create.Objects, index: u16) bool {
    return launch.hold(all, index) or ailand.yamato.hold(all, index);
}

/// Frames the object in `slot` as far through the simulation's step as `timing` says
/// (`objects.frameTree`), going on by `glide` where the orders placed it; a cloaked one's frame
/// then wobbles as its cloak changes, by the frame's tick `now` (`cloak.wobble`).
fn frameObject(slot: *create.Slot, timing: objects.Timing, glide: ?math.Vector, now: i32) void {
    objects.frameTree(&slot.object.root, if (slot.model) |*model| model else null, &slot.drawn, timing.fraction, glide);
    cloak.wobble(slot, now);
}

/// OpenReliant's: the copy of the game that each drawn frame works on: the objects and the missiles
/// (`create.Objects.copyInto`), the records drawing reads and the effects it draws (`Effects`), so
/// that drawing neither reads nor changes anything the game goes on from. With smooth motion, the
/// copy of the objects is placed as far on as the platform's clock has run past the last tick
/// (`objects.pastTick`), so that what moves moves on every drawn frame. A game frame frames the
/// objects by the step's ticks alone (`gameFrames`).
pub const Drawn = struct {
    gpa: Allocator,
    objects: *create.Objects,
    /// Copies of the game's records that drawing reads besides the objects, as the game frames left
    /// them (`take`): the player's record, with the view, the display's state, the mission's
    /// variables while one runs, the radio, the clock, the shake from hits and the force feedback,
    /// whose effects turn the controller's motors. The drawing side's switches of view switch the
    /// copy of the view at once, and the game's as it next runs (`camera.Camera.ask`).
    player: input.Player = .{},
    display: hud.State = .{},
    variables: ?vm.Variables = null,
    radio: ?radio_module.Radio = null,
    clock: Clock = .{},
    shake: f32 = 0,
    forces: ?input.force.Forces = null,
    tag_bomb: ?@import("dmscenarios/tag_bomb.zig").Hud = null,
    shadow: ?@import("players.zig").ParticipantRef = null,
    vampire_roles: ?@import("dmscenarios/vampires.zig").Roles = null,
    relay_carrier: ?@import("players.zig").ControlRef = null,
    beacon_snapshot: ?@import("dmscenarios/six_beacons.zig").HudSnapshot = null,
    /// Copies of the game's effects, which drawing draws.
    effects: Effects = .{},
    /// What the copies are made in, emptied as each drawn frame takes them (`take`).
    arena: std.heap.ArenaAllocator,
    /// The portals the copy's parts are cut by: drawing's own, which stand in for the game's from
    /// one drawn frame to the next (`xtrabits.Portals`).
    portals: xtrabits.Portals = .{},

    comptime {
        std.debug.assert(xtrabits.Portals.capacity >= 2 * explode.split.Splits.max + wgate.max_records);
    }

    /// The game's effects as a drawn frame copies them, as the game frames left them, each under
    /// its name in the world (`gameobj.World`). An effect's own `copy` copies into the frame's
    /// arena whatever the game frames change in place, and shares the rest with the game, such as
    /// the meshes the game never changes, so drawing reads the copy while the game frames go on
    /// with the effect. A copy owns nothing outside the arena, so nothing ever resets it or lets go
    /// of it. An effect without a `copy` holds nothing the game frames change in place, and is
    /// copied whole.
    pub const Effects = struct {
        particles: ?particles.Pool = null,
        smoke: ?smoke.Pools = null,
        gun_particles: ?guns.effects.Pools = null,
        sparks: ?sparks.Sparks = null,
        shockwaves: ?shockwave.Shockwaves = null,
        rays: ?erayfx.Rays = null,
        tractors: ?tractor.Tractors = null,
        rippers: ?airipper.Rippers = null,
        capital_shields: ?shield.Capital = null,
        explosions: ?explode.Explosions = null,
        countermeasures: ?cloak.Countermeasures = null,
        flash: ?flash.Flash = null,
        ion_cannons: ?aiioncan.Cannons = null,
        jump_effects: ?jump.effect.Effects = null,
        gates: ?wgate.Gates = null,
        environment: ?environfx.Environment = null,

        pub const names = @typeInfo(Effects).@"struct".field_names;

        /// Copies each of `game`'s effects into `arena`.
        fn take(effects: *Effects, game: gameobj.World, arena: Allocator) Allocator.Error!void {
            inline for (names) |name| {
                @field(effects, name) = if (@field(game, name)) |live| try copyOf(live, arena) else null;
            }
        }

        /// The world's fields the effects fill (`show`), for a builder that leaves them to it
        /// (`gameobj.World.from`).
        pub const world_fields: [names.len]gameobj.World.Field = fields: {
            var fields: [names.len]gameobj.World.Field = undefined;
            for (names, &fields) |name, *field| field.* = @field(gameobj.World.Field, name);
            break :fields fields;
        };

        /// Points each effect of `shown`, the world as the drawn frame sees it, at its copy.
        pub fn show(effects: *Effects, shown: *gameobj.World) void {
            inline for (names) |name| {
                @field(shown, name) = if (@field(effects, name)) |*copied| copied else null;
            }
        }

        /// A copy of `live` for the drawn frame: what its own `copy` makes in `arena`, where it has
        /// one, or else the whole record.
        fn copyOf(live: anytype, arena: Allocator) Allocator.Error!@TypeOf(live.*) {
            return if (@hasDecl(@TypeOf(live.*), "copy")) live.copy(arena) else live.*;
        }
    };

    pub fn init(gpa: Allocator) Allocator.Error!Drawn {
        return .{ .gpa = gpa, .objects = try gpa.create(create.Objects), .arena = .init(gpa) };
    }

    /// Lets go of the copy, which owns nothing beyond the arena.
    pub fn deinit(drawn: *Drawn) void {
        drawn.arena.deinit();
        drawn.gpa.destroy(drawn.objects);
    }

    /// Copies the objects of `game`, the game's world, and the records and the effects drawing
    /// reads besides, for the drawn frame, and returns the copy of the objects. Where there is time
    /// past the tick, every object and missile the game frame framed is framed `timing` of the way
    /// through the step in the copy, as the game frame frames them (`frameObjects`,
    /// `missiles.frame`), with nothing else the game frame does to them. Then drawing's portals
    /// stand in for those of the splits and the gates (`explode.split.Splits.standPortals`,
    /// `wgate.Gates.standPortals`), and the copy's parts that the game's cut are pointed at them
    /// (`xtrabits.Portals.cut`).
    pub fn take(drawn: *Drawn, game: gameobj.World, timing: objects.Timing) Allocator.Error!*create.Objects {
        _ = drawn.arena.reset(.retain_capacity);
        drawn.beacon_snapshot = if (game.damage_rules == .arena and game.objects.arena_scenario == .six_beacons)
            game.objects.arena_scenario.six_beacons.snapshot().hudSnapshot()
        else
            null;
        drawn.player = game.player.*;
        drawn.display = if (game.display) |display| display.* else .{};
        drawn.variables = if (game.variables) |variables| variables.* else null;
        drawn.radio = if (game.radio) |radio| radio.* else null;
        drawn.clock = game.clock.*;
        drawn.shake = game.shake.*;
        drawn.forces = if (game.forces) |forces| forces.* else null;
        const arena = drawn.arena.allocator();
        try drawn.effects.take(game, arena);
        const now = game.clock.frame_start;
        const copy = drawn.objects;
        try game.objects.copyInto(copy, arena);
        if (timing.ahead > 0) {
            var walk = copy.walk();
            while (walk.next()) |index| {
                if (!copy.slots[index].object.flags.outOfFrame()) placeObject(copy, index, timing, now);
            }
            holdRiders(copy, timing, now);
            var missiles_walk = copy.missiles.walk();
            while (missiles_walk.next()) |index| {
                const missile = copy.missiles.get(index) orelse continue;
                if (missile.shown) missile.frameAt(timing.fraction);
            }
        }
        drawn.portals.begin();
        if (game.explosions) |explosions| explosions.splits.standPortals(&drawn.portals);
        if (game.gates) |gates| gates.standPortals(&drawn.portals, copy);
        drawn.portals.end();
        var walk = copy.walk();
        while (walk.next()) |index| if (copy.slots[index].model) |*model| drawn.portals.cut(model);
        return copy;
    }

    /// `game`, the game's world, as the drawn frame sees it: the objects, the player's record, the
    /// display's state, the mission's variables, the radio, the clock, the shake, the force
    /// feedback and the effects from the copies (`take`), and the rest as the game keeps it.
    pub fn world(drawn: *Drawn, game: gameobj.World) gameobj.World {
        var shown = game;
        shown.objects = drawn.objects;
        shown.player = &drawn.player;
        if (game.display != null) shown.display = &drawn.display;
        shown.variables = if (drawn.variables) |*variables| variables else null;
        shown.radio = if (drawn.radio) |*radio| radio else null;
        shown.clock = &drawn.clock;
        shown.shake = &drawn.shake;
        shown.forces = if (drawn.forces) |*forces| forces else null;
        shown.hit_feedback = null;
        drawn.effects.show(&shown);
        return shown;
    }
};

/// Frames every object in `all` for a drawn frame: each placed as far through the simulation's
/// step as `timing` says, the riders among them held on their nodes again, and each shown
/// missile framed likewise. A game frame's copy does this on the copy it took (`Drawn.take`);
/// the multiplayer client, whose own simulation runs in its drawn world, does it there.
pub fn frameDrawn(all: *create.Objects, timing: objects.Timing, now: i32) void {
    var walk = all.walk();
    while (walk.next()) |index| {
        if (!all.slots[index].object.flags.outOfFrame()) placeObject(all, index, timing, now);
    }
    holdRiders(all, timing, now);
    var missiles_walk = all.missiles.walk();
    while (missiles_walk.next()) |index| {
        const missile = all.missiles.get(index) orelse continue;
        if (missile.shown) missile.frameAt(timing.fraction);
    }
}

/// OpenReliant's: what drawing hands the game for its next frames, which the game takes up at the
/// start of the next pass and before a mission starts (`takeUp`), so the game finds them just as if
/// drawing had written them into its records at once: the switches of view drawing asked for
/// through the camera (`camera.Camera.ask`), where the camera stood as the last frame was drawn
/// (`camera.Viewing.seen_from`), and what the player aimed at as the display was last drawn
/// (`hud.State.aim`).
pub const Handed = struct {
    camera: *const camera.Camera,
    seen_from: ?camera.Place = null,
    aim: ?hud.Aim = null,

    /// Gives the game, in `world`, what drawing has handed over since the game last took it up.
    pub fn takeUp(handed: *Handed, world: gameobj.World) void {
        camera.takeUp(world, handed.camera);
        if (handed.seen_from) |place| world.player.viewing.seen_from = place;
        if (handed.aim) |aim| if (world.display) |display| {
            display.aim = aim;
        };
        handed.seen_from = null;
        handed.aim = null;
    }
};

/// Puts the frame's scene together and draws it, in `mission_frame`'s order: the objects
/// (`drawObjects`), the environment's effects and the backdrop, the sky; the star streaks are
/// reset when the view has changed since the last frame, or the camera has switched view
/// (`camera_set_view`); then `sr_render`. `arena` holds what the frame needs until it is drawn.
///
/// While the player's ship rides the worm between gates (`wgate.ridingWorm`), the objects are
/// left out, and so are the missile lock's rings and the chase view's marks, which
/// `hud_missile_lock` places.
pub fn drawFrame(gpa: Allocator, arena: Allocator, scene: *srcore.Scene, context: *srapi.Context, frame: Frame, driver: srcore.Driver) Allocator.Error!void {
    scene.clear();
    // How far off an object stops being worth drawing follows the frame's own projection, so the
    // caller does not have to hand it over with the rest.
    var attachments = frame.attachments;
    attachments.scale = context.projection.scale[0];
    attachments.paused = frame.paused;
    const riding = wgate.ridingWorm(frame.gates);
    if (!riding) {
        try drawObjects(gpa, arena, scene, frame.objects, attachments, frame.seat, if (frame.explosions) |explosions| &explosions.splits else null, frame.shown, frame.environment);
        if (frame.pickup_rings) |rings| try rings.draw(gpa, arena, scene, frame.objects, attachments.frame_start);
    }
    if (frame.tractors_drawing) |drawing| if (frame.tractors) |tractors| try drawing.draw(tractors, gpa, scene, frame.objects, frame.shields);
    if (frame.rippers_drawing) |drawing| if (frame.rippers) |rippers| try drawing.draw(rippers, gpa, scene, frame.objects);
    if (frame.jump_effects) |effects| try effects.draw(gpa, arena, scene, frame.objects);
    try missiles.draw(frame.objects, gpa, scene, attachments);
    if (frame.trails) |trails| try trails.draw(gpa, scene);
    if (frame.countermeasures) |dropped| try dropped.draw(gpa, scene, attachments);
    if (frame.lock_rings) |rings| if (frame.lock) |held| if (frame.last_view.showsLock() and !riding) {
        try rings.draw(gpa, scene, held, .{ .position = context.camera.position, .orientation = context.camera.orientation }, context.projection);
    };
    if (frame.chase) |seen_behind| if (frame.display) |display| if (frame.view == .cockpit and frame.cockpit_mode == .chase and !riding) {
        const ship = &frame.objects.slots[frame.objects.player];
        const aim: ?math.Vector = if (display.aim.blind_fire) display.lead_point else null;
        try seen_behind.draw(gpa, scene, ship.drawn, display.reticle_bright, aim, display.chase_pointer, display.chase_nav_roll);
    };
    if (frame.gates) |gates| try gates.draw(gpa, arena, scene, frame.objects);
    try frame.portals.draw(gpa, scene);
    if (frame.respawns) |respawns| try respawns.draw(gpa, arena, scene, frame.objects);
    if (frame.wall) |wall| try wall.flashes.draw(wall.mesh, gpa, arena, scene, attachments.frame_start);
    if (frame.shields) |bubbles| try bubbles.draw(gpa, arena, scene, frame.objects, frame.capital_shields, .{
        .camera = attachments.camera,
        .inside = camera.inCockpit(frame.view, frame.cockpit_mode),
        .frame_start = attachments.frame_start,
        .ahead = frame.ahead,
        .paused = frame.paused,
        .random = attachments.random,
    });
    try guns.drawBullets(gpa, scene, &frame.objects.bullets);
    if (frame.sparks) |thrown| try thrown.draw(gpa, arena, scene, frame.ahead);
    if (frame.particles) |pool| try pool.draw(gpa, arena, scene, frame.ahead);
    if (frame.smoke) |pools| try pools.draw(gpa, arena, scene, frame.ahead);
    if (frame.gun_particles) |pools| try pools.draw(gpa, arena, scene, frame.ahead);
    if (frame.explosions) |explosions| try explosions.draw(gpa, arena, scene, frame.ahead);
    if (frame.rays_drawing) |drawing| if (frame.rays) |rays| if (attachments.random) |random| try drawing.draw(rays, gpa, scene, frame.objects, attachments.frame_start, random);
    if (frame.ion_cannons) |cannons| try cannons.draw(gpa, arena, scene, frame.objects);
    if (frame.flash) |lit| if (!frame.paused) {
        const shaken = frame.interference;
        // In a capital ship's exhaust the flash is white alone (`exhaust_burning`).
        const red = if (shaken != null and frame.view == .cockpit and !frame.objects.exhaust.burning) shaken.?.level else 0;
        try lit.draw(gpa, arena, scene, .{ .position = context.camera.position, .orientation = context.camera.orientation }, context.projection, red);
        if (shaken) |interference| interference.fade(attachments.frame_start);
    };
    if (frame.shockwaves) |waves| try waves.draw(gpa, arena, scene, frame.ahead);
    frame.space.shortenDust(frame.jumping_in);
    if (frame.environment) |environment| try environment.frame(gpa, scene, context.camera, attachments.frame_start);
    context.dust = if (frame.environment) |environment| environment.dust() else 0;
    try frame.space.frame(gpa, scene, context, frame.view, frame.cockpit_mode);
    if (frame.atmospheres) |atmospheres| try atmospheres.frame(gpa, scene, frame.objects, context.camera.position, frame.space.sun_direction, frame.space.flare_brightness, frame.attachments.frame_start);
    if (frame.escort_marker) |marker| try marker.frame(gpa, scene, frame.objects, context.camera.position, frame.view, frame.ticks);
    try frame.sky.frame(gpa, scene, context);
    if (frame.view == .cockpit and frame.cockpit_mode == .cockpit) {
        // The backing, then the hands, then the cockpit, all over the world, sorted by depth.
        if (frame.backing) |backing| if (!frame.kills_shown) try xtrabits.sceneAdd(gpa, scene, .{ .mesh = &backing.object }, .overlay);
        if (frame.cockpit) |model| {
            for ([_]usize{ cockpit.hands, cockpit.frame }) |index| {
                if (index < model.parts.len) try xtrabits.sceneAdd(gpa, scene, .{ .mesh = &model.parts[index].object }, .overlay);
            }
        }
    }
    if (frame.view != frame.last_view or frame.cut) frame.space.resetStreaks();
    try srcore.render(arena, context, scene, driver, frame.overlay);
}

/// The key that saves a screenshot in flight: 0.
pub const screenshot_key: input.Key = .zero;

/// Whether the player asks for a screenshot of the frame just drawn, as `mission_frame` ends
/// (`0x00493480`): 0, once a press, which then saves it (`xtrabits.screenshot`).
pub fn screenshotAsked(keyboard: *input.Keyboard) bool {
    return keyboard.pressed(@backingInt(screenshot_key), .none, true);
}

test screenshotAsked {
    var keyboard: input.Keyboard = .{};
    const key = @backingInt(screenshot_key);
    try std.testing.expect(!screenshotAsked(&keyboard));
    // Once a press, and again once the key has come up.
    keyboard.down[key] = true;
    try std.testing.expect(screenshotAsked(&keyboard));
    try std.testing.expect(!screenshotAsked(&keyboard));
    keyboard.down[key] = false;
    keyboard.read();
    keyboard.down[key] = true;
    try std.testing.expect(screenshotAsked(&keyboard));
}

/// Where `mission_frame` holds `detail_divisor` (`srapi.Context.detail`) at the graphic detail
/// `detail` on a machine that keeps up: it raises it by 0.05 each frame whose timed sections take
/// under 1/60 s, up to a top the detail sets, and lowers it by 0.5 each frame over 1/40 s, down to
/// a bottom (`0x00492550` on): from 0.75 to 1.5 at LOW, 1 to 2 at MEDIUM and 1.5 to 3 at HIGH.
/// OpenReliant holds it at the top.
pub fn detailDivisor(detail: explode.Detail) f32 {
    return detail_tops.get(detail);
}

const detail_tops: std.EnumArray(explode.Detail, f32) = .init(.{ .low = 1.5, .medium = 2, .high = 3 });

test detailDivisor {
    try std.testing.expectEqual(3, detailDivisor(.high));
    try std.testing.expectEqual(1.5, detailDivisor(.low));
}

/// How far the finer levels of detail reach (`srapi.Context.finer`).
pub const DetailReach = enum {
    /// **Improvement:** eight times as far as the original has them, so that a ship keeps its
    /// finest mesh until it is far off and no level change shows up close; its last level still
    /// ends, and the ship leaves sight, where the original's does.
    far,
    /// As far as the original has them.
    original,

    pub fn finer(reach: DetailReach) f32 {
        return switch (reach) {
            .far => 8,
            .original => 1,
        };
    }
};

/// `mission_frame`'s pass that draws the objects: each live object, except stand-ins and disabled
/// and jumping ones, is drawn with `object_draw` (`objects.Model.draw`). It's drawn with its own
/// offset into its lights' blinks, its lights unless `lights_disabled`, and its engine glows
/// burning by the throttle of its last update times the share of its engines left, a Ripper's by
/// which way it goes (`objects.View.ripper`), but none while it is among `splits`. Nothing is drawn
/// while it is `hidden`, as the ship the camera sits in is. That ship, `seat`, still casts its
/// shadow (`objects.Model.castShadows`), cloaked as its hull stands (`cloak.shadeUnseen`). A
/// cloaked object is drawn with neither lights nor glows, its parts as its cloak draws them
/// (`cloak.Drawing`). The game runs each object's cloak frame in this pass too, which OpenReliant
/// runs in the game frame (`objectsPass`).
///
/// After it, each object's extra is drawn (`drawExtra`), and the Titan that Planet Bombard's flashes
/// burst on runs their routine (`environfx.Environment.bombardDrawn`).
///
/// While the player's ship rides the worm between gates, the pass draws nothing (`drawFrame`).
///
/// The pass's smoke is `smoke.frame`.
pub fn drawObjects(gpa: Allocator, arena: Allocator, scene: *srcore.Scene, all: *create.Objects, attachments: objects.View, seat: ?u16, splits: ?*const explode.split.Splits, shown: Shown, environment: ?*const environfx.Environment) Allocator.Error!void {
    var walk = all.walk();
    while (walk.next()) |index| {
        const slot = &all.slots[index];
        const object = &slot.object;
        if (object.flags.outOfFrame()) continue;
        const model = if (slot.model) |*model| model else continue;
        if (object.flags.hidden or shown.leavesOut(all, index)) {
            if (index == seat) {
                if (slot.cloak) |cloaking| cloak.shadeUnseen(model, cloaking.hull);
                try model.castShadows(gpa, scene);
            }
            continue;
        }
        var view = attachments;
        view.blink_offset = object.blink_offset;
        view.lights = !object.flags.lights_disabled;
        view.throttle = object.last_throttle * object.engines_intact;
        view.ripper = ripperWay(slot);
        if (splits) |under_way| view.glows = !under_way.splitting(index);
        // A cloaked object's lights and engine glows are out, and its cloak draws its parts.
        if (slot.cloak) |*cloaking| {
            view.lights = false;
            view.glows = false;
            view.cloak = .{ .cloak = cloaking, .partly = slot.cloaking_parts != null };
        }
        try model.draw(gpa, scene, .world, view);
        if (slot.extra) |extra| try drawExtra(gpa, arena, scene, all, object, extra, attachments.frame_start);
        if (index == all.bombarded and create.bombards(object.type)) if (environment) |effects| if (attachments.random) |random| {
            try effects.bombardDrawn(gpa, scene, slot, random, attachments.frame_start);
        };
    }
}

/// What the objects pass adds to the world's layer for an object's extra (`create.extra`), at tick
/// `now`:
///
/// - The prototype gate's core's glow, pulsing `gate_glow_pulse` either way of `gate_glow_size`
///   (`0x00492DC7`).
/// - The Boridin breakaway's core's glow, `breakaway_glow_size` either way, and sorted as if it
///   stood `breakaway_glow_bias` farther (`0x00492E30`).
/// - The Dark Reign's hat, its band and its star where its `Dark Coil` stands, unless the ship is
///   exploding (`0x00493159`).
///
/// **Improvement:** the pulse's sine comes from `std.math` rather than the engine's table
/// (`sr_sin`).
///
/// **Fix:** the game adds an extra even while it leaves its object out, as the ejection's cutaway
/// leaves out every ship but two, so that the Dark Reign's hat would hang there without its ship.
/// OpenReliant draws an extra only with its object.
fn drawExtra(gpa: Allocator, arena: Allocator, scene: *srcore.Scene, all: *const create.Objects, object: *const gameobj.GameObject, extra: *const create.extra.Extra, now: i32) Allocator.Error!void {
    switch (extra.*) {
        .glow => |*glow| {
            const size: ?create.extra.Glow.Size = switch (object.type.base()) {
                .proto_gate => .{ .half = gatePulse(now) },
                .boridin_breakaway => .{ .half = breakaway_glow_size, .bias = breakaway_glow_bias },
                else => null,
            };
            if (try glow.drawn(arena, all, size)) |set| try xtrabits.sceneAdd(gpa, scene, .{ .sprites = set }, .world);
        },
        .hat => |*hat| {
            if (object.flags.exploding) return;
            const coil = hat.coil.live(all) orelse return;
            for ([_]*const create.extra.Hanging{ &hat.band, &hat.star }) |hanging| {
                try xtrabits.sceneAddCopy(gpa, arena, scene, .{ .mesh = hanging.placed(coil.drawn()) }, .world);
            }
        },
    }
}

/// How far either way the prototype gate's core's glow reaches at tick `now`: `gate_glow_size`, and
/// up to `gate_glow_pulse` either way of it, the sine of a hundredth of the tick
/// (`0x004DC518`, `0x004DC468`, `0x004DC7D0`).
fn gatePulse(now: i32) f32 {
    return @sin(@as(f32, @floatFromInt(now)) * gate_pulse_rate) * gate_glow_pulse + gate_glow_size;
}

const gate_pulse_rate: f32 = 0.01;
const gate_glow_pulse: f32 = 200;
const gate_glow_size: f32 = 2500;

/// How far either way the Boridin breakaway's core's glow reaches, and how much farther it is
/// sorted (`0x00492E32`, `0x00492E54`).
const breakaway_glow_size: f32 = 4500;
const breakaway_glow_bias: f32 = 28000;

/// The way the Ripper in `slot` goes, which its glows are drawn by (`objects.View.ripper`):
/// backing up while `motion_backward` or `motion_follow_backwards` moves it, and forward otherwise
/// (`node_draw`, `0x0049AA9E`); null for any other object.
fn ripperWay(slot: *const create.Slot) ?objects.View.Way {
    if (slot.object.type.base() != .ripper) return null;
    const backing = slot.motion == .backward or slot.motion == .follow_backwards;
    return if (backing) .backward else .forward;
}

test ripperWay {
    const gpa = std.testing.allocator;
    var random: Random = .{};
    const all = try create.Objects.create(gpa, &random);
    defer all.destroy();
    var model: create.testing.Model = undefined;
    try model.init(gpa);
    defer model.deinit(gpa);
    var tables = create.testing.tables();
    const ripper = &all.slots[try create.createObject(all, &tables, model.types(), null, .of(.ripper), 0, @splat(0), &random)];
    const predator = &all.slots[try create.createObject(all, &tables, model.types(), null, .of(.predator), 0, @splat(0), &random)];
    // A Ripper goes forward until it backs up, or follows a path tail first.
    try std.testing.expectEqual(objects.View.Way.forward, ripperWay(ripper).?);
    ripper.motion = .backward;
    try std.testing.expectEqual(objects.View.Way.backward, ripperWay(ripper).?);
    ripper.motion = .follow_backwards;
    try std.testing.expectEqual(objects.View.Way.backward, ripperWay(ripper).?);
    ripper.motion = .follow;
    try std.testing.expectEqual(objects.View.Way.forward, ripperWay(ripper).?);
    // Any other ship burns by its throttle alone.
    predator.motion = .backward;
    try std.testing.expectEqual(null, ripperWay(predator));
}

test "the objects are framed and drawn, save those left out" {
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var random: Random = .{};
    const all = try create.Objects.create(gpa, &random);
    defer all.destroy();
    var model: create.testing.Model = undefined;
    try model.init(gpa);
    defer model.deinit(gpa);
    var tables = create.testing.tables();
    for (0..4) |place| {
        const at: math.Vector = .{ @floatFromInt(place * 100), 0, 0 };
        _ = try create.createObject(all, &tables, model.types(), null, .of(.predator), 0, at, &random);
    }
    // The first is the ship the camera sits in, the second is disabled and the third jumping.
    all.slots[0].object.flags.hidden = true;
    all.slots[1].object.flags.disabled = true;
    all.slots[2].object.flags.jumping = true;
    all.slots[3].object.missile_homing = 1;
    frameObjects(all, .{}, 0);
    // Each framed one stands where it was made, and the pass clears the missile warning.
    try std.testing.expectEqual(math.Vector{ 300, 0, 0 }, all.slots[3].drawn.position);
    try std.testing.expectEqual(0, all.slots[3].object.missile_homing);
    var scene: srcore.Scene = .{};
    defer scene.deinit(gpa);
    try drawObjects(gpa, arena.allocator(), &scene, all, .{}, 0, null, .{}, null);
    // Only the fourth is drawn: its one part. The first, which the camera sits in, casts its
    // shadow without being drawn.
    try std.testing.expectEqual(1, scene.layers.get(.world).items.len);
    try std.testing.expectEqual(math.Vector{ 300, 0, 0 }, scene.layers.get(.world).items[0].mesh.position);
    try std.testing.expectEqual(1, scene.casters.items.len);
    try std.testing.expectEqual(math.Vector{ 0, 0, 0 }, scene.casters.items[0].position);

    // The ejection's cutaway shows the player's pod and the cutaway slot's ship alone.
    all.slots[0].object.flags.hidden = false;
    const seen = try create.createObject(all, &tables, model.types(), create.cutaway_slot, .of(.predator), 0, .{ 0, 0, 500 }, &random);
    frameObjects(all, .{}, 0);
    scene.clear();
    try drawObjects(gpa, arena.allocator(), &scene, all, .{}, null, null, .{ .showing = .ejection }, null);
    const drawn = scene.layers.get(.world).items;
    try std.testing.expectEqual(2, drawn.len);
    for (drawn) |item| try std.testing.expect(std.meta.eql(item.mesh.position, all.slots[0].drawn.position) or std.meta.eql(item.mesh.position, all.slots[seen].drawn.position));

    // A launch's cutaway leaves out the ship the player launches from.
    scene.clear();
    try drawObjects(gpa, arena.allocator(), &scene, all, .{}, null, null, .{ .showing = .launch, .carrier = .of(all, 3) }, null);
    for (scene.layers.get(.world).items) |item| try std.testing.expect(!std.meta.eql(item.mesh.position, all.slots[3].drawn.position));
    try std.testing.expectEqual(2, scene.layers.get(.world).items.len);
}

test "the Dark Reign's hat is drawn where its coil stands, but not as the ship explodes or is left out" {
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var stage: explode.testing.Stage = undefined;
    try stage.init();
    defer stage.deinit();
    var ship: create.extra.testing.DarkReign = undefined;
    _ = try ship.init(gpa, &stage, .{ 0, 0, 5000 });
    defer ship.deinit(gpa);
    const all = stage.mission.objects;
    const hat = ship.hat(&stage).?;
    frameObjects(all, .{}, 0);
    var scene: srcore.Scene = .{};
    defer scene.deinit(gpa);
    try drawObjects(gpa, arena.allocator(), &scene, all, .{}, null, null, .{}, null);
    // The band and the star come after the ship, the band 1800 down the coil. They are drawn as
    // the frame makes them, and the hat's own objects stay as they were.
    const drawn = scene.layers.get(.world).items;
    try std.testing.expectEqual(hat.band.object.levels.ptr, drawn[drawn.len - 2].mesh.levels.ptr);
    try std.testing.expectEqual(hat.star.object.levels.ptr, drawn[drawn.len - 1].mesh.levels.ptr);
    try std.testing.expectEqual(math.Vector{ 0, -1800, 5000 }, drawn[drawn.len - 2].mesh.position);
    try std.testing.expectEqual(math.Vector{ 0, 0, 0 }, hat.band.object.position);

    // Exploding, or left out, it draws no hat.
    const flags = &stage.mission.slot(ship.index).object.flags;
    const kept = flags.*;
    for ([_]gameobj.GameObject.Flags{ kept.with(.{ .exploding = true }), kept.with(.{ .hidden = true }) }) |set| {
        flags.* = set;
        scene.clear();
        try drawObjects(gpa, arena.allocator(), &scene, all, .{}, null, null, .{}, null);
        for (scene.layers.get(.world).items) |item| try std.testing.expect(item != .mesh or item.mesh.levels.ptr != hat.band.object.levels.ptr);
    }
    flags.* = kept;
}

test gatePulse {
    // At tick 0 the glow reaches 2500 either way; a quarter turn of the sine on, 200 more.
    try std.testing.expectEqual(gate_glow_size, gatePulse(0));
    try std.testing.expectApproxEqAbs(gate_glow_size + gate_glow_pulse, gatePulse(157), 0.1);
}

test "a core's glow is drawn as its type sizes it, where it stands" {
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    var model: create.testing.Model = undefined;
    try model.init(gpa);
    defer model.deinit(gpa);
    const ship = try mission.addWith(model.types(), .of(.boridin_breakaway), .{ 0, 0, 5000 });
    const slot = mission.slot(ship);
    slot.extra = try create.extra.makeGlow(gpa, &create.extra.testing.images, null, .{ 100, 0, 0 }, &explode.breakaway_core_sparks);
    const all = mission.objects;
    frameObjects(all, .{}, 0);
    var scene: srcore.Scene = .{};
    defer scene.deinit(gpa);
    try drawObjects(gpa, arena.allocator(), &scene, all, .{}, null, null, .{}, null);
    // The breakaway's glow comes after the ship, 4500 either way, sorted 28000 farther, standing
    // where it was lit. The frame makes it so, and the glow itself stays as it was made.
    const glow = &slot.extra.?.glow;
    const drawn = scene.layers.get(.world).items;
    const set = drawn[drawn.len - 1].sprites;
    try std.testing.expectEqual(breakaway_glow_size, set.sprites[0].half_size[0]);
    try std.testing.expectEqual(breakaway_glow_bias, set.sprites[0].bias);
    try std.testing.expectEqual(math.Vector{ 100, 0, 0 }, set.position);
    try std.testing.expectEqual(0, glow.sprite[0].bias);
    try std.testing.expectEqual(math.Vector{ 0, 0, 0 }, glow.set.position);
}

test "the camera is in a hangar while a launch shows the bay, or a landing the tube, from within" {
    try std.testing.expectEqual(.hangar, Showing.launch.surroundings(.launch_aside));
    try std.testing.expectEqual(.hangar, Showing.landing.surroundings(.landing_tube));
    try std.testing.expectEqual(.space, Showing.landing.surroundings(.landing_aside));
    for ([_]Showing{ .everything, .ejection }) |showing| try std.testing.expectEqual(.space, showing.surroundings(.cockpit));
}

test "a launching ship keeps with the node it rides, though that is framed after it" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const ship = try mission.add(.of(.predator), @splat(0));
    const carrier = try mission.add(.of(.reliant), @splat(0));
    _ = try aigeneric.pushShip(mission.orders(), ship, .launch, carrier, 0);
    const slot = mission.slot(ship);
    slot.riding = .{ .object = .of(mission.objects, carrier) };
    slot.state.launch.attached = true;
    slot.state.launch.orientation = math.identity;
    // The carrier moves on through the step, from where the last frame drew it.
    const root = &mission.slot(carrier).object.root;
    root.flags.committed = true;
    root.next_position = .{ .x = 100, .y = 0, .z = 0 };
    for ([_]objects.Riders{ .in_turn, .together }, [_]f32{ 0, 50 }) |riders, x| {
        mission.slot(carrier).drawn.position = @splat(0);
        frameObjects(mission.objects, .{ .fraction = 0.5, .riders = riders }, 0);
        try std.testing.expectEqual(math.Vector{ 50, 0, 0 }, mission.slot(carrier).drawn.position);
        // The original leaves the ship where the carrier was drawn the frame before.
        try std.testing.expectEqual(math.Vector{ x, 0, 0 }, slot.drawn.position);
    }
}

test "an object the orders place is drawn on by its glide, for the time past the tick" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const index = try mission.add(.of(.predator), .{ 0, 0, 100 });
    const slot = mission.slot(index);
    // Placed at 100 and going 8 a tick, half a tick on it is drawn 4 further along.
    slot.glide = .{ 0, 0, 8 };
    frameObjects(mission.objects, .{ .ahead = 0.5 }, 0);
    try std.testing.expectEqual(math.Vector{ 0, 0, 104 }, slot.drawn.position);
    // Its glide goes once used: placed no more, it is drawn back where it was placed.
    try std.testing.expectEqual(math.Vector{ 0, 0, 0 }, slot.glide);
    frameObjects(mission.objects, .{ .ahead = 0.5 }, 0);
    try std.testing.expectEqual(math.Vector{ 0, 0, 100 }, slot.drawn.position);
    try std.testing.expect(!slot.glided);
    slot.glide = .{ 0, 0, 8 };
    frameObjects(mission.objects, .{ .ahead = 0.25 }, 0);
    try std.testing.expectEqual(math.Vector{ 0, 0, 102 }, slot.drawn.position);
}

/// A driver that draws nothing and counts the frames it is handed, for the tests of what goes into
/// a frame.
const IdleDriver = struct {
    frames: usize = 0,

    const srmesh = @import("../surrender/surrenderlib/srmesh.zig");
    const srbmo = @import("../surrender/surrenderlib/srbmo.zig");
    const srstars = @import("../surrender/surrenderlib/srstars.zig");
    const srlight = @import("../surrender/surrenderlib/srlight.zig");

    fn driver(idle: *IdleDriver) srcore.Driver {
        return .{ .ptr = idle, .vtable = &.{
            .begin = begin,
            .lights = lights,
            .mesh = mesh,
            .sprites = sprites,
            .stars = stars,
            .overlay = mark,
            .flush = flush,
            .end = mark,
        } };
    }

    fn begin(ptr: *anyopaque, _: *srapi.Context) void {
        const idle: *IdleDriver = @ptrCast(@alignCast(ptr));
        idle.frames += 1;
    }

    fn lights(_: *anyopaque, _: []srlight.Light) Allocator.Error!void {}
    fn mesh(_: *anyopaque, _: *const srmesh.Drawn, _: srcore.Layer, _: *srcore.Blended) Allocator.Error!void {}
    fn sprites(_: *anyopaque, _: *const srbmo.Drawn, _: srcore.Layer, _: *srcore.Blended) Allocator.Error!void {}
    fn stars(_: *anyopaque, _: *const srstars.Drawn, _: srcore.Layer, _: *srcore.Blended) Allocator.Error!void {}
    fn mark(_: *anyopaque) void {}
    fn flush(_: *anyopaque, _: []const srcore.Deferred, _: srcore.Layer) void {}
};

test drawFrame {
    const gpa = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    var model: create.testing.Model = undefined;
    try model.init(gpa);
    defer model.deinit(gpa);
    const ship = try mission.addWith(model.types(), .of(.predator), .{ 0, 0, 1000 });
    frameObjects(mission.objects, .{}, 0);

    // The backdrop, the sky, and the radar's backing, from textures of their own names.
    var names: std.ArrayList([]const u8) = .empty;
    defer names.deinit(gpa);
    try names.appendSlice(gpa, backdrop.testing.names);
    try names.append(gpa, RadarBacking.texture_name);
    const textures = try srtexture.testing.Textures.init(gpa, names.items);
    defer textures.deinit(gpa);
    const map = try gpa.alloc(u8, backdrop.star_map_size * backdrop.star_map_size * 3);
    defer gpa.free(map);
    @memset(map, 0);
    const space = try backdrop.Backdrop.create(gpa, &textures.table, .{ .width = backdrop.star_map_size, .height = backdrop.star_map_size, .rgb = map }, &mission.random, 100, .original);
    defer space.destroy(gpa);
    const dome = try gpa.alloc(u8, nebula.dome_image_size * nebula.dome_image_size * 3);
    defer gpa.free(dome);
    @memset(dome, 0);
    const sky = try nebula.Sky.create(gpa, &textures.table, .{ .width = nebula.dome_image_size, .height = nebula.dome_image_size, .rgb = dome });
    defer sky.destroy(gpa);
    const backing = try RadarBacking.create(gpa, &textures.table);
    defer gpa.destroy(backing);
    var cockpit_model = try cockpit.create(arena, &model.source, &model.loaded);

    var context: srapi.Context = .{ .projection = .init(640, 480, srapi.full_screen, camera.factors) };
    backing.place(context.projection, .{}, 1, .{});
    var idle: IdleDriver = .{};
    var scene: srcore.Scene = .{};
    defer scene.deinit(gpa);
    var portals: xtrabits.Portals = .{};
    var frame: Frame = .{
        .objects = mission.objects,
        .portals = &portals,
        .space = space,
        .sky = sky,
        .view = .chase,
        .cockpit_mode = .open,
        .last_view = .chase,
        .cockpit = &cockpit_model,
        .backing = backing,
    };

    // Behind the ship: the ship in the world, the backdrop's stars first in the background and the
    // sky's dome and nebula last, and the frame handed to the driver.
    try drawFrame(gpa, arena, &scene, &context, frame, idle.driver());
    try std.testing.expectEqual(1, idle.frames);
    const world = scene.layers.get(.world).items;
    try std.testing.expectEqual(1, world.len);
    try std.testing.expectEqual(&mission.slot(ship).model.?.parts[0].object, world[0].mesh);
    const background = scene.layers.get(.background).items;
    try std.testing.expectEqual(&space.fields[0], background[0].stars);
    try std.testing.expectEqual(&sky.dome, background[background.len - 2].mesh);
    try std.testing.expectEqual(&sky.patches[sky.shown], background[background.len - 1].mesh);

    // From the cockpit with its model, the radar's backing and then the cockpit go over it all:
    // this cockpit has no hands.
    frame.view = .cockpit;
    frame.cockpit_mode = .cockpit;
    try drawFrame(gpa, arena, &scene, &context, frame, idle.driver());
    var overlay = scene.layers.get(.overlay).items;
    try std.testing.expectEqual(2, overlay.len);
    try std.testing.expectEqual(&backing.object, overlay[0].mesh);
    try std.testing.expectEqual(&cockpit_model.parts[cockpit.frame].object, overlay[1].mesh);
    // DISPLAY KILLS held, the backing is left out.
    frame.kills_shown = true;
    try drawFrame(gpa, arena, &scene, &context, frame, idle.driver());
    overlay = scene.layers.get(.overlay).items;
    try std.testing.expectEqual(1, overlay.len);
    try std.testing.expectEqual(&cockpit_model.parts[cockpit.frame].object, overlay[0].mesh);
}

test "the passes draw a cloaked object through its cloak" {
    const gpa = std.testing.allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var stage: cloak.testing.Cloaked = undefined;
    try stage.init(gpa);
    defer stage.deinit(gpa);
    const part = stage.part();
    cloak.set(stage.mission.world(), stage.index, true);
    var scene: srcore.Scene = .{};
    defer scene.deinit(gpa);

    // Halfway on, the frame wobbles, and the part is drawn see-through, half solid, under its
    // shimmer.
    const halfway = cloak.change_ticks / 2;
    frameObjects(stage.mission.objects, .{}, halfway);
    cloak.frame(stage.slot(), halfway);
    try std.testing.expect(!std.meta.eql(math.identity, stage.slot().drawn.orientation));
    try drawObjects(gpa, arena.allocator(), &scene, stage.mission.objects, .{ .frame_start = halfway }, null, null, .{}, null);
    const drawn = scene.layers.get(.world).items;
    try std.testing.expectEqual(2, drawn.len);
    try std.testing.expectEqual(&part.cloak.?.shimmer, drawn[0].mesh);
    try std.testing.expectEqual(&part.object, drawn[1].mesh);
    try std.testing.expectApproxEqAbs(0.5, part.object.colour[3], 1e-6);

    // Once it has come on and gone again, the part alone, as it was.
    scene.clear();
    cloak.frame(stage.slot(), cloak.change_ticks);
    cloak.toggle(stage.mission.world(), stage.index);
    cloak.frame(stage.slot(), 2 * cloak.change_ticks);
    try drawObjects(gpa, arena.allocator(), &scene, stage.mission.objects, .{ .frame_start = 2 * cloak.change_ticks }, null, null, .{}, null);
    try std.testing.expectEqual(null, stage.slot().cloak);
    try std.testing.expectEqual(1, scene.layers.get(.world).items.len);
}

/// The radar's backing (`0x005883BC`), which the mission's start makes and the cockpit's view
/// draws first: a rectangle across the radar, from 65 left of the middle of the screen to 67
/// right, and 32 either side of the radar's height, `radaralpha`'s disc on it, 75% black. The
/// start unprojects its corners to 1000 in front of the camera, and the object stands in the
/// camera's frame, so it keeps its place on the screen.
///
/// **Improvement:** OpenReliant keeps it on the radar as the display is scaled: its corners are
/// measured in the display's pixels from where the radar stands, and worked out again each frame
/// for the window's size.
pub const RadarBacking = struct {
    positions: [4]math.Vector,
    normals: [4]math.Vector = @splat(@splat(0)),
    polygons: [1]srapiext.Polygon = .{.{ .kind = .triangle, .continues = 0, .first = 0, .count = 4 }},
    indices: [4]u16 = .{ 0, 1, 2, 3 },
    planes: [1]srapiext.Plane = .{.{ .normal = @splat(0), .distance = 0 }},
    biases: [1]f32 = .{0},
    surfaces: [1]srapiext.Surface,
    baked: [4][4]f32 = @splat(colour),
    uv: [4][2]f32 = .{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ 0, 1 } },
    mesh: srapiext.Mesh,
    levels: [1]srapiext.Level,
    object: srapiext.MeshObject,

    /// Its corners across from the middle of the screen, and down from the radar's point.
    pub const across: [2]i32 = .{ -65, 67 };
    pub const down: [2]i32 = .{ -32, 32 };
    /// How far in front of the camera the corners stand.
    pub const depth: f32 = 1000;
    pub const colour: [4]f32 = .{ 0, 0, 0, 0.75 };
    pub const texture_name = "radaralpha";

    /// Makes the backing, with its texture from `textures`, as the start does: lit by its own
    /// colours, textured by its own coordinates and blended by alpha, never culled.
    pub fn create(gpa: Allocator, textures: *srtexture.Table) matmanager.Error!*RadarBacking {
        const texture = try matmanager.textureRequire(textures, texture_name);
        const backing = try gpa.create(RadarBacking);
        backing.* = .{
            .positions = @splat(@splat(0)),
            .surfaces = .{.{ .polygons = 1, .material = .onePass(.{ .coordinates = .generated, .lit = true, .blend = .alpha }), .textures = .{ .{ .image = texture }, .none } }},
            .mesh = undefined,
            .levels = undefined,
            .object = undefined,
        };
        backing.mesh = .{
            .positions = &backing.positions,
            .normals = &backing.normals,
            .polygons = &backing.polygons,
            .indices = &backing.indices,
            .uv = .{ null, null },
            .planes = &backing.planes,
            .biases = &backing.biases,
            .surfaces = &backing.surfaces,
            .baked = &backing.baked,
            .bounds = undefined,
            .radius = undefined,
        };
        backing.levels = .{.{ .mesh = &backing.mesh, .until = std.math.inf(f32) }};
        backing.object = .{
            .flags = .{ .not_culled = true, .baked_mesh = true, .own_first = true },
            .position = @splat(0),
            .radius = 0,
            .levels = &backing.levels,
            .own_uv = .{ &backing.uv, null },
        };
        return backing;
    }

    /// Puts the corners on the radar for this frame's `projection`, as a mod's display places the
    /// radar (`hud.Placement`), and the object at the camera.
    pub fn place(backing: *RadarBacking, projection: srapi.Projection, at: camera.Place, scale: f32, placement: hud.Placement) void {
        backing.positions = corners(projection, scale, placement);
        srapi.findBoundingBox(&backing.mesh);
        backing.object.radius = backing.mesh.radius;
        backing.object.position = at.position;
        backing.object.orientation = at.orientation;
    }

    /// The corners in the camera's frame: across from the middle of the screen and down from the
    /// radar's height, in the display's pixels, unprojected to `depth`. A placement's scale draws
    /// the radar larger from its place, and its offset moves it, as the display draws it.
    pub fn corners(projection: srapi.Projection, scale: f32, placement: hud.Placement) [4]math.Vector {
        const drawn = scale * placement.scale;
        const shift = placement.shift(scale);
        const radar = hud.place(projection.screen, hud.Radar.offset, hud.Radar.across, hud.Radar.down, drawn);
        const around = [4][2]i32{ .{ across[0], down[0] }, .{ across[1], down[0] }, .{ across[1], down[1] }, .{ across[0], down[1] } };
        var out: [4]math.Vector = undefined;
        for (&out, around) |*position, corner| {
            const x = @as(f32, @floatFromInt(corner[0])) * drawn + shift[0];
            const y = @as(f32, @floatFromInt(radar[1])) + @as(f32, @floatFromInt(corner[1])) * drawn - projection.centre[1] + shift[1];
            position.* = .{ x * depth / projection.scale[0], y * depth / projection.scale[1], depth };
        }
        return out;
    }
};

test missionOver {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const index = try mission.add(.of(.predator), @splat(0));
    const world = mission.world();
    const viewing = &mission.player.viewing;
    // In a view of the mission, the mission goes on. Nothing is drawn: the end goes by the view the
    // game keeps.
    mission.clock.mission_ticks = 100_000;
    try std.testing.expect(!missionOver(world));
    // The player's end is watched for six seconds, the pickup for twelve.
    for ([_]struct { camera.View, u32 }{ .{ .pull_back, end_watched }, .{ .pickup, pickup_watched } }) |case| {
        const view, const watched = case;
        mission.clock.mission_ticks = 1000;
        _ = camera.switchView(world, view, index, true, true);
        mission.clock.mission_ticks = @intCast(1000 + watched);
        try std.testing.expect(!missionOver(world));
        mission.clock.mission_ticks += 1;
        try std.testing.expect(missionOver(world));
    }
    // A watch that lasts never ends the mission, but the end's own watch does.
    mission.clock.mission_ticks = 1000;
    _ = camera.switchView(world, .watch, index, true, true);
    viewing.lasting = true;
    mission.clock.mission_ticks = 100_000;
    try std.testing.expect(!missionOver(world));
    mission.clock.mission_ticks = 1000;
    _ = camera.switchView(world, .watch, index, true, true);
    mission.clock.mission_ticks = 100_000;
    try std.testing.expect(missionOver(world));
    // The pod shot down is watched from when it bursts.
    mission.clock.mission_ticks = 0;
    _ = camera.switchView(world, .pod_shot, index, true, true);
    mission.clock.mission_ticks = 5000;
    try std.testing.expect(!missionOver(world));
    try std.testing.expectEqual(5000, viewing.switched);
    mission.slot(index).object.flags.exploding = true;
    mission.clock.mission_ticks = 5001 + shot_watched;
    try std.testing.expect(missionOver(world));
}

test "the radar's backing stands where the radar does" {
    // At 640 by 480 and the game's scale, the corners project back to 65 left of the middle to
    // 67 right, and 32 either side of the radar's height, 68 above the foot.
    const projection = srapi.Projection.init(640, 480, .{ 0, 0, 1, 1 }, camera.factors);
    const corners = RadarBacking.corners(projection, 1, .{});
    for (corners, [4][2]f32{ .{ 320 - 65, 480 - 68 - 32 }, .{ 320 + 67, 480 - 68 - 32 }, .{ 320 + 67, 480 - 68 + 32 }, .{ 320 - 65, 480 - 68 + 32 } }) |corner, expected| {
        const screen = projection.transform(corner);
        try std.testing.expectApproxEqAbs(expected[0], screen.x, 0.01);
        try std.testing.expectApproxEqAbs(expected[1], screen.y, 0.01);
    }
}

// --- The armour ---------------------------------------------------------------------------

/// `object_armor_conditions` (`0x00492370`) updates gun condition, cruise speed and shield recharge
/// using the fraction of armour left in each quadrant. Gun condition uses the fore and sides.
/// Cruise speed uses the aft. Shield recharge uses all four. Creation and armour damage both run
/// this calculation. After a hit, the pilot can also get a warning (`armorWarningDue`).
/// **Unverified:** the function lies after `language.cpp`, near `mission_frame` in `main.cpp`.
pub fn armorConditions(object: *gameobj.GameObject, combat: *const create.ShipCombat) void {
    const full = combat.startingArmor();
    const fore = object.armor.fore / full;
    const aft = object.armor.aft / full;
    const sides = (object.armor.left / full) * quadrant_share + (object.armor.right / full) * quadrant_share;
    object.gun_condition = fore * fore_gun_share + sides;
    object.armor_speed_factor = aft * aft_speed_share + least_speed_share;
    object.shield_condition = fore * quadrant_share + aft * quadrant_share + sides;
}

/// What `armorConditions` weighs each quadrant's share of its armour by: a quarter of each toward
/// the shields, and of each side toward the guns (`0x004DC3D4`); half the fore's toward the guns
/// (`0x004DC408`); and three quarters of the aft's toward the cruise speed (`0x004DC550`), over the
/// quarter it keeps with no aft armour at all (`0x004DC3D4`).
const quadrant_share: f32 = 0.25;
const fore_gun_share: f32 = 0.5;
const aft_speed_share: f32 = 0.75;
const least_speed_share: f32 = 0.25;

/// `object_armor_conditions` (`0x00492415`) checks for a quadrant with no shields and less than
/// half its starting armour. Warn only after more than 500 ticks have passed since the last warning.
pub fn armorWarningDue(object: *const gameobj.GameObject, combat: *const create.ShipCombat, tick: i32, warned_at: i32) bool {
    if (tick -% warned_at <= armor_warning_interval) return false;
    const half = combat.startingArmor() * armor_warning_share;
    for (object.shields.values(), object.armor.values()) |held, armor| {
        if (held > 0 or armor >= half) continue;
        return true;
    }
    return false;
}

/// How long the armour's warning keeps quiet once given, in ticks (`0x00492432`), and the share of
/// a quadrant's armour below which it is given (`0x004DC408`).
const armor_warning_interval = 500;
const armor_warning_share: f32 = 0.5;

test armorWarningDue {
    const combat = std.mem.zeroInit(create.ShipCombat, .{ .armor_class = 5 });
    var object = gameobj.testing.object();
    object.shields = .all(10);
    object.armor = .all(29);

    object.armor.left = 14.5;
    object.shields.left = 0;
    try std.testing.expect(!armorWarningDue(&object, &combat, 501, 0));
    object.armor.left = 14;
    try std.testing.expect(!armorWarningDue(&object, &combat, 500, 0));
    try std.testing.expect(armorWarningDue(&object, &combat, 501, 0));
    object.shields.left = 1;
    try std.testing.expect(!armorWarningDue(&object, &combat, 501, 0));
}

test armorConditions {
    var object = gameobj.testing.object();
    const combat = std.mem.zeroInit(create.ShipCombat, .{ .armor_class = 5 });
    // Whole, everything works fully.
    object.armor = .all(29);
    armorConditions(&object, &combat);
    try std.testing.expectEqual(1, object.gun_condition);
    try std.testing.expectEqual(1, object.armor_speed_factor);
    try std.testing.expectEqual(1, object.shield_condition);
    // With the aft armour gone the ship is down to a quarter of its speed, and its shields to
    // three quarters; the guns, at the fore, are untouched.
    object.armor.aft = 0;
    armorConditions(&object, &combat);
    try std.testing.expectEqual(1, object.gun_condition);
    try std.testing.expectEqual(0.25, object.armor_speed_factor);
    try std.testing.expectEqual(0.75, object.shield_condition);
}

// --- The mission's start -------------------------------------------------------------------

/// A ship the player can fly, as the mission's start (`0x004934F0`) knows it.
pub const PlayerShip = struct {
    /// The model of the cockpit's frame, which the start loads into `0x0057E048`.
    cockpit: []const u8,
    /// The gunnery display's wire frame of the ship, a shape of the display's set, which the start
    /// keeps at `0x005883C0` (`hud.gunnery`); none for a mod's type based on a ship the player
    /// can't fly that gives no wire frame of its own (`ownShip`).
    wire_frame: ?u16,
    /// The shape the wing status window shows the ship by (`GameObject.wing_icon`), which the
    /// start gives each ship of the player's wing from the table at `0x004F8890`; 0 for none.
    wing_icon: u16,
    spectral_shields: bool = false,
    blind_fire: bool = false,
};

/// The twelve ships the player can fly, by ship type.
pub const player_ships = [_]PlayerShip{
    .{ .cockpit = "preg_frm.shp", .wire_frame = 0x116, .wing_icon = 0xFC, .blind_fire = true },
    .{ .cockpit = "nagg_frm.shp", .wire_frame = 0x10E, .wing_icon = 0xFA, .spectral_shields = true },
    .{ .cockpit = "gre2_frm.shp", .wire_frame = 0x108, .wing_icon = 0x101 },
    .{ .cockpit = "cru3_frm.shp", .wire_frame = 0x107, .wing_icon = 0xFF, .spectral_shields = true },
    .{ .cockpit = "coyg_frm.shp", .wire_frame = 0x106, .wing_icon = 0x102, .blind_fire = true },
    .{ .cockpit = "mirg_frm.shp", .wire_frame = 0x10B, .wing_icon = 0xFB },
    .{ .cockpit = "temg_frm.shp", .wire_frame = 0x11B, .wing_icon = 0x100, .spectral_shields = true },
    .{ .cockpit = "pat2_frm.shp", .wire_frame = 0x10F, .wing_icon = 0x103, .blind_fire = true },
    .{ .cockpit = "wolv_frm.shp", .wire_frame = 0x11E, .wing_icon = 0xFE },
    .{ .cockpit = "rea2_frm.shp", .wire_frame = 0x117, .wing_icon = 0x105, .blind_fire = true },
    .{ .cockpit = "shr2_frm.shp", .wire_frame = 0x11A, .wing_icon = 0xFD, .spectral_shields = true, .blind_fire = true },
    .{ .cockpit = "phe2_frm.shp", .wire_frame = 0x112, .wing_icon = 0x104, .blind_fire = true },
};

comptime {
    // One for each ship the player can fly (`gameobj.GameType.playerFlies`).
    std.debug.assert(player_ships.len == gameobj.GameType.player_twins);
}

/// What the start fits in mission 25's first part, where the player's wing flies Kamovs
/// (`create.Objects.kamovPart`), whatever the loadout's ship (`0x00493761`): the Kamov's cockpit,
/// and the Phoenix's wire frame on the gunnery display, with neither spectral shields nor blind
/// fire. A Kamov has no wing icon (`startWing`).
pub const kamov_ship: PlayerShip = .{
    .cockpit = "kamg_frm.shp",
    .wire_frame = player_ships[@backingInt(gameobj.GameType.phoenix)].wire_frame,
    .wing_icon = 0,
};

/// The ship the start fits the cockpit, the devices and the display for, for the player's ship in
/// slot `index`, of `ship_type`: the player's ship of `ship_type` (`playerShip`), with the blind
/// fire and spectral shields its type's record gives the slot's object (`create.Slot.specials`).
/// In mission 25's first part, it is the Kamov (`kamov_ship`), which carries neither.
///
/// **Improvement:** the original fits blind fire and spectral shields to the ships of
/// `player_ships` that carry them. OpenReliant takes them from the type records, which mods can
/// change (`records.ship_types`).
pub fn fittedShip(all: *const create.Objects, index: u16, ship_type: gameobj.Type) ?PlayerShip {
    if (all.kamovPart()) return kamov_ship;
    var ship = playerShip(ship_type) orelse return null;
    const specials = all.slots[index].specials;
    ship.blind_fire = specials.blind_fire;
    ship.spectral_shields = specials.spectral_shields;
    return ship;
}

/// The player's ship of `ship_type`, a twin as the ship it twins (`gameobj.GameType.untwinned`), or
/// null for a type the start has none for. A type a mod adds is its base, or its template where it
/// names no base, with the cockpit, blind fire and spectral shields its manifest gives
/// (`additions.ShipExtra`); without a base it carries no device its manifest doesn't give. A type
/// based on a ship the player can't fly is flown with a cockpit of its own (`ownShip`). Its blind
/// fire and spectral shields are those the type records start from (`create.typeRecords`): the
/// ship the player flies has those of the records (`fittedShip`).
pub fn playerShip(ship_type: gameobj.Type) ?PlayerShip {
    const base = ship_type.base();
    const mod = ship_type.added();
    if (!base.playerFlies()) return ownShip(mod orelse return null);
    var ship = player_ships[base.untwinned().number()];
    const added = mod orelse return ship;
    // A type without a base carries none of its template's devices.
    if (!added.based) {
        ship.blind_fire = false;
        ship.spectral_shields = false;
    }
    giveOwn(&ship, added);
    return ship;
}

/// The ship whose wire frame and wing icon the pictures of a mod's type replace, where the type is
/// based on a ship the player can't fly (`ownShip`): the Predator, as for a type without a base.
const stand_in_ship = player_ships[@backingInt(gameobj.GameType.predator)];

/// The player's ship of `added`, a mod's type based on a ship the player can't fly, such as the
/// Basilisk: null unless its manifest gives a cockpit. Its base has no wire frame, wing icon or
/// devices, so it has only those its manifest gives, and its pictures stand in for the Predator's
/// shapes (`stand_in_ship`).
///
/// **Improvement:** the original has no mods' ship types, and fits a cockpit to the twelve and to
/// mission 25's Kamovs alone ([#1004](https://github.com/OpenReliant/openreliant/issues/1004)).
fn ownShip(added: *const additions.ships.Added) ?PlayerShip {
    var ship: PlayerShip = .{
        .cockpit = added.extra.cockpit orelse return null,
        .wire_frame = if (added.extra.wire_frame != null) stand_in_ship.wire_frame else null,
        .wing_icon = if (added.extra.wing_icon != null) stand_in_ship.wing_icon else 0,
    };
    giveOwn(&ship, added);
    return ship;
}

/// Gives `ship` the cockpit, blind fire and spectral shields that the manifest of `added` gives.
fn giveOwn(ship: *PlayerShip, added: *const additions.ships.Added) void {
    if (added.extra.cockpit) |own| ship.cockpit = own;
    if (added.extra.blind_fire) |own| ship.blind_fire = own;
    if (added.extra.spectral_shields) |own| ship.spectral_shields = own;
}

/// `mission_start`'s part in the player's wing, once the mission has listed it: slot 0 takes the
/// wing's first place, and each ship in the wing the icon of its type (`PlayerShip.wing_icon`), or
/// none for a type the player can't fly. Slot 0 is the player's ship in single player, and the
/// host's in a network game, so every pilot's machine lists the wing in the same order.
pub fn startWing(all: *create.Objects) void {
    all.wing[0] = 0;
    for (all.wing) |listed| {
        const index = listed orelse continue;
        const object = &all.slots[index].object;
        object.wing_icon = if (playerShip(object.type)) |ship| ship.wing_icon else 0;
    }
}

test startWing {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    const player = try mission.add(.of(.reaper), @splat(0));
    const wingman = try mission.add(.of(.predator), .{ 1000, 0, 0 });
    const twin = try mission.add(.of(.t_phoenix), .{ 2000, 0, 0 });
    const capital = try mission.add(.of(.reliant), .{ 0, 0, 9000 });
    all.wing = .{ null, wingman, twin, capital, null, null };
    startWing(all);
    // The player first, and each ship by its type's icon: a twin as the ship it twins, a type the
    // player can't fly none.
    try std.testing.expectEqual(player, all.wing[0].?);
    try std.testing.expectEqual(player_ships[9].wing_icon, all.slots[player].object.wing_icon);
    try std.testing.expectEqual(0xFC, all.slots[wingman].object.wing_icon);
    try std.testing.expectEqual(0x104, all.slots[twin].object.wing_icon);
    try std.testing.expectEqual(0, all.slots[capital].object.wing_icon);
    // A joined pilot's machine lists the wing as the host does: slot 0 first, and its own ship in
    // its place, once.
    all.player = wingman;
    all.wing = .{ player, wingman, twin, null, null, null };
    startWing(all);
    try std.testing.expectEqualSlices(?u16, &.{ player, wingman, twin, null, null, null }, &all.wing);
}

/// What a mission's start readies the mission in, and starts it with.
pub const Start = struct {
    /// What the objects' orders and the mission's script act on: the world, whose pools the start
    /// empties and whose objects it makes afresh, and its clock.
    orders: aigeneric.Context,
    /// The mission's clocks, which the start begins again (`Clock.start`).
    clock: *Clock,
    /// The ship types' stats, and their models, which the objects are made from: the start lets go
    /// of the models no object is of any more, and loads each type the mission places
    /// (`ship_type_load`).
    tables: *create.Stats,
    types: *create.library.TypeCache,
    /// The cockpit and display for a local pilot. A headless host can leave both unset.
    cockpit: ?*cockpit.Cockpit = null,
    display: ?*hud.State = null,
    /// The campaign the mission is flown in, whose variables the attempt starts from
    /// (`gameflow.Campaign.attempt`); none for a mission flown outside one, which starts from a new
    /// campaign's (`gameflow.restartPoint`).
    campaign: ?*const gameflow.Campaign = null,
    /// The pilot's profile, which the start writes last with the pilot's call sign
    /// (`gameflow.ProfileFile.saveWith`); none leaves it.
    profile: ?*gameflow.ProfileFile = null,
    call_sign: []const u8 = "",
    /// OpenReliant's: the number of the file the mission is read from where it is flown as another
    /// number (`main_menu.Flight.file`), which the mods' scripts hear of; its own number where
    /// null.
    file: ?u16 = null,
    /// OpenReliant's: the names a game mode gives the mission's objectives
    /// (`hud.Objectives.reset`); null where it gives none.
    objectives: ?*const hud.Objectives.Names = null,
    /// OpenReliant's: the pilots a game mode seats in the player's wing, from Alpha 2
    /// (`pilots.Wingmen.seat`).
    wing: []const pilots.Number = &.{},
    /// The seed the game's random numbers start again from as the mission starts, where the game
    /// takes the time (`srand(time(NULL))`, `0x004936AE`): the driver gives the clock's, or a
    /// fixed one for a run that comes out the same each time.
    seed: u64 = Random.default_seed,
    /// OpenReliant's: the editor link's session, which works on the mission from its script's start
    /// (`mission.editor.Session.begin`); null where no editor can link.
    editor: ?*@import("mission/editor.zig").Session = null,
};

/// Where the mission's start makes the camera's marker (`create.Objects.camera_marker`), which the
/// flyby and target views move about (`frame_controls`, `camera_set_view`) and the Yamato's launch
/// moves beside the player's bay: an immediate of `mission_start`. OpenReliant's camera keeps its
/// own place for those views, and nothing reads the marker.
const camera_marker_at: math.Vector = .{ 0, 0, -8000 };

/// A mission's start: the loading before it (`mission_load`, `0x004AD0A0`) and `mission_start`
/// (`0x004934F0`), for the mission `image`, made in `gpa`, which the mission then owns, played as
/// mission `number`. Returns the mission loaded for play, which the caller destroys once it ends.
///
/// The loading sets the display up again (`hud.State.reset`) and empties the shield reserves, as
/// `hud_init` does, readies the display's objectives for the mission, clears the subtitle, drops
/// the flyback markers, and empties the radio's queue, its reports and its remarks, the script's
/// switches among them (`radio_reset`), and Moose's warnings of the player's hits on friends
/// (`mission_run`, `0x00474B20`), empties the effects' pools and the missiles in flight,
/// puts a stand-in in every object's slot (`create.Objects.reset`), loads the Turret Flak's
/// shell and the debris (`guns_load_shell`, `explosions_init`), and clears the mark of the player's
/// ship jumping in (`jump_init`). Then the start:
/// 1. ends the 3D sounds, has the mission play with everything shown, no ship the player launched
///    from, no primary target, the camera free in view 0 on the player's ship, in the cockpit mode
///    the options' setting picks, and the ejected pilot always picked up, puts back the pilot's
///    kills (`winmain.startMission`), and starts the game's random numbers again from the start's
///    seed (`Start.seed`);
/// 2. binds the mission, whose records the orders then reach (`gameobj.World.mission`), gives its
///    script the game's variables an attempt starts with (`Start.campaign`) and the number
///    of players, which WinMain sets before the mission loads (`script_set_players`,
///    `0x004124D0`, `vm.Variables.players`), and starts the script (`mission.Loaded.start`),
///    whose start part makes the mission's first ships and gives them their orders, a launch
///    among them. The mods' scripts for the mission start just before that
///    (`hooks.Scripts.begin`), and the editor link's session takes the mission
///    (`mission.editor.Session.begin`);
/// 3. lists the player's wing's icons (`startWing`), and makes the camera's marker in the next
///    slot;
/// 4. lets go of the types no object is of any more, and loads the model of each type the mission
///    places;
/// 5. resets the frame's clock (`frame_reset`), loads the cockpit of the player's ship, or of the
///    Kamov in mission 25's first part (`fittedShip`), and readies the display for it as
///    the start has it: its devices fitted (`fitDevices`), its missiles in the missile display, and
///    no missile lock;
/// 6. **Fix:** starts the player's engine's sound where its ship has no launch to start it, so that
///    a ship that starts in space is heard (`sound3d.hearEngine`);
/// 7. writes the pilot's profile with the pilot's call sign (`Start.profile`, `profile_save`,
///    `0x00493F8E`).
///
/// Last, mods' scripts run their `on_mission_start` handlers (`hooks.Scripts.started`).
///
/// The start clears the keyboard's state (`0x004BD7E0`), which the next read of the keyboard fills
/// again; OpenReliant's keeps what the device reports.
///
/// The caller shows the loading screen that goes before it (`xtrabits.loading.missionFrames`).
/// Not ported: the renderer's and the textures' setting up, which OpenReliant does once as it
/// starts. A network game's side of it, with its chat line, is in
/// `openreliant/network/flight_frame.zig`.
pub fn startMission(gpa: Allocator, start: Start, image: []u8, number: u16) !*Loaded {
    const types = start.types.types();
    var orders = start.orders;
    orders.world.spawn = .{ .tables = start.tables, .types = types };
    const world = orders.world;
    const all = world.objects;
    // `mission_start` zeroes `mission_ticks` first (`0x004934F0`), and `mission_run` the play time,
    // so a restart counts from zero too.
    start.clock.start(start.clock.timer_at);
    if (world.explosions) |explosions| explosions.reset();
    if (world.shockwaves) |waves| waves.reset();
    if (world.sparks) |thrown| thrown.reset();
    if (world.particles) |pool| pool.reset();
    if (world.smoke) |pools| pools.reset();
    if (world.gun_particles) |pools| pools.reset();
    all.missiles.reset(all.gpa);
    // Drawing lets go of the last mission's trails and atmospheres, and starts the escort marker's
    // pulse and Planet Bombard's flashes again.
    if (world.cues) |told| told.add(.mission_started);
    if (world.rays) |rays| rays.reset();
    if (world.tractors) |tractors| tractors.reset();
    if (world.rippers) |rippers| rippers.reset();
    if (world.jump_effects) |effects| effects.reset();
    if (world.radio) |radio| radio.reset(world.sounds);
    world.player.remarks = .{};
    if (world.flash) |lit| lit.* = .{};
    if (start.display) |display| {
        display.reset(world.clock.game_ticks);
        display.interference = .{};
        display.subtitle = .{};
        display.objectives.reset(number, all.mission25_second_part, start.objectives);
    }
    if (world.countermeasures) |dropped| dropped.reset();
    // The subtarget's parts picked out in red are put back before the objects go, which the game
    // does as the mission before ends (`mission_run`, at `0x00494260`).
    if (start.display) |display| display.subtarget.clear(all);
    all.reset(world.random);
    // The shell and the debris, which the sweep below keeps.
    var drawn_types: create.TypeSet = .empty;
    if (all.bullets.looks) |looks| looks.loadShell(types, &drawn_types);
    if (explode.drawnIn(world)) |explosions| explosions.debris = .load(types, &drawn_types);

    if (world.sounds) |asked| asked.add(.effects_ended);
    world.player.ending = .playing;
    world.player.terminated = 0;
    if (world.environment) |environment| environment.resetEffects();
    if (world.gates) |gates| gates.reset();
    if (world.ion_cannons) |cannons| cannons.reset();
    world.player.showing = .everything;
    world.player.rescue_odds = .{};
    world.player.carrier = null;
    world.player.cutaway = .none;
    world.player.yamato_launch = .{};
    world.player.jumping_in = false;
    world.player.flyback = .{};
    world.player.primary_target = null;
    world.player.scanner = .{};
    // `mission_start` (`0x00493522` on) puts the view, and the last frame's, in the player's
    // cockpit, unlocked.
    const viewing = &world.player.viewing;
    viewing.view = .cockpit;
    // The player's mission slot is filled after this setup. Explicit camera switches capture
    // the particular object present when they happen.
    viewing.object = .{ .slot = all.player };
    viewing.last = .cockpit;
    viewing.locked = false;
    viewing.cockpit_mode = viewing.cockpit_setting.mode();
    winmain.startMission(world.player, if (start.campaign) |campaign| campaign.kept(number).kills else 0);
    world.random.* = .init(start.seed);
    all.mission_number = number;
    var file_buffer: [winmain.mission_path_size]u8 = undefined;
    const mission = scriptMission(&file_buffer, all, number, start.file orelse number);
    const loaded = try Loaded.create(gpa, image, world.random);
    errdefer loaded.destroy();
    loaded.script.variables = if (start.campaign) |campaign| campaign.attempt() else gameflow.restartPoint();
    loaded.script.variables.players = if (world.damage_rules == .cooperative) count: {
        var joined: u16 = 0;
        for (all.player_states[0..all.playerSlotCount()]) |*state| {
            if (state.membership == .joined) joined += 1;
        }
        break :count joined;
    } else all.players;
    orders.world.mission = &loaded.bound;
    orders.world.events = &loaded.events;
    orders.world.variables = &loaded.script.variables;
    if (all.scripts) |scripts| scripts.begin(orders, mission, scriptSeed(world.random, number));
    if (start.editor) |session| session.begin(loaded, mission);
    try loaded.start(orders);

    givePilots(all, number, start.wing);
    startWing(all);
    all.camera_marker = create.createObject(all, start.tables, types, null, .of(.marker), 0, camera_marker_at, world.random) catch |err| marker: {
        std.log.warn("the camera's marker is left out: {s}", .{@errorName(err)});
        break :marker null;
    };
    start.types.sweep(&all.types, &drawn_types);
    for (try loaded.bound.ships()) |ship| {
        const kind: gameobj.Type = @fromBackingInt(ship.kind);
        if (kind.hasStats()) _ = types.load(types.context, @intCast(kind.number()));
    }
    start.clock.frameReset();

    const player = &all.slots[all.player];
    const player_type = all.slotType(all.player, if (try loaded.bound.file.player()) |record| @fromBackingInt(record.kind) else player.object.type);
    const ship = fittedShip(all, all.player, player_type);
    if (start.cockpit) |shown| try shown.load(start.types.resources, start.types.textures, ship, start.types.models);
    if (start.display) |display| fitDevices(&all.player_states[all.player].charges, display, ship, if (player.type) |loaded_type| loaded_type.model.header.flags.cloak else false);
    all.fitPlayerWeapons(all.player);
    if (player.firstOrder(.launch) == null) sound3d.hearEngine(world);
    if (start.profile) |profile| profile.saveWith(start.call_sign);
    if (all.scripts) |scripts| scripts.started(mission);
    return loaded;
}

/// What the start does for the player's wing's pilots once the mission's script has started
/// (`0x00493DCC` to `0x00493E0A`): the wing's pilots brought up to date for mission `number`
/// (`pilots.Wingmen.update`), with the pilots a game mode lists in `wing` seated
/// (`pilots.Wingmen.seat`); then, in a mission of the campaign out of the simulator, each of the
/// player's wingmen given the pilot of its place, Alpha 2 to 6 (`object_set_pilot`), in place of
/// the one the mission's records name, such as 45TH VOLUNTEERS.
///
/// **Fix:** a place of the wing no ship fills, the game gives a pilot to the object before the
/// first, writing through the pointer in front of the objects' table; OpenReliant gives none.
fn givePilots(all: *create.Objects, number: u16, wing: []const pilots.Number) void {
    all.wingmen.update(number);
    all.wingmen.seat(wing);
    // The campaign's missions (`0x00493DE6` to `0x00493DED`).
    if (all.simulator.simulated() or number < gameflow.first_mission or number > gameflow.last_mission) return;
    for (all.wing[1..], all.wingmen.pilots()) |place, pilot| {
        const index = place orelse continue;
        pilots.setPilot(&all.slots[index].object, pilot);
    }
}

/// The seed of the mods' scripts' random numbers for mission `number`: a number made from the state
/// of the game's random number generator (`Random.fingerprint`, which reads the state without
/// drawing a number), combined with the mission's number. The mission's start seeds that
/// generator first (`Start.seed`), so the scripts' numbers follow its seed.
pub fn scriptSeed(random: *const Random, number: u16) u64 {
    return random.fingerprint() << 16 | number;
}

/// OpenReliant's: ends the mission `loaded` and lets it go. First the mods' scripts hear how it
/// ended (`hooks.Scripts.ended`): for the player (`player.ending`), and as the mission's script
/// rated it.
pub fn endMission(all: *create.Objects, player: *const input.Player, loaded: *Loaded) void {
    if (all.scripts) |scripts| scripts.ended(scriptOutcome(player.ending, loaded));
    loaded.destroy();
}

/// OpenReliant's: mission `number` as the mods' scripts hear of it, read from the file of mission
/// `file`, whose name is written in `buffer`: mission 25's second part where `all` has it flown.
pub fn scriptMission(buffer: *[winmain.mission_path_size]u8, all: *const create.Objects, number: u16, file: u16) hooks.Mission {
    return .{ .number = number, .file = winmain.missionFileName(buffer, file, all.mission25_second_part) };
}

/// The displayed pilot's own outcome takes precedence over the shared mission ending.
pub fn displayedEnding(all: *const create.Objects, player: *const input.Player) Ending {
    const membership = all.player_states[all.player].membership;
    if (membership == .joined and membership.joined.ending != .playing) return membership.joined.ending;
    return player.ending;
}

/// The pilot or session ending and the mission script's rating, as reported to mods.
pub fn scriptOutcome(ending: Ending, loaded: *const Loaded) hooks.Outcome {
    return .{ .ending = ending, .rating = loaded.script.variables.mission_success };
}

/// Fits the ship's devices as the mission starts. The HUD also takes the ship's blind fire and
/// wire frame. Blind fire starts on where fitted.
pub fn fitDevices(charges: *ship_devices.Charges, display: *hud.State, ship: ?PlayerShip, can_cloak: bool) void {
    charges.* = ship_devices.fitted(if (ship) |known| known.spectral_shields else false, can_cloak);
    display.blind_fire_fitted = if (ship) |known| known.blind_fire else false;
    display.wire_frame = if (ship) |known| known.wire_frame else null;
    if (display.blind_fire_fitted) display.blind_fire = true;
}

test fitDevices {
    // The Shroud carries all three, and a cloak where its model has one.
    const shroud: gameobj.Type = .of(.shroud);
    var display: hud.State = .{ .blind_fire = false };
    var charges = ship_devices.full;
    fitDevices(&charges, &display, playerShip(shroud), true);
    try std.testing.expectEqual(.off, charges.get(.spectral_shields).setting);
    try std.testing.expectEqual(.off, charges.get(.cloak).setting);
    try std.testing.expect(display.blind_fire_fitted and display.blind_fire);
    // Its twin is the same ship.
    try std.testing.expectEqual(playerShip(shroud), playerShip(.of(.t_shroud)));
    // The Grendel carries only the ECM.
    fitDevices(&charges, &display, playerShip(.of(.grendel)), false);
    try std.testing.expectEqual(.off, charges.get(.ecm).setting);
    try std.testing.expectEqual(.absent, charges.get(.spectral_shields).setting);
    try std.testing.expectEqual(.absent, charges.get(.cloak).setting);
    try std.testing.expect(!display.blind_fire_fitted);
    // A capital ship is none of the player's.
    try std.testing.expectEqual(null, playerShip(.of(.yamato)));
}

test fittedShip {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    // The ship's specials come from its object, which takes them from its type's record, so a mod
    // can fit blind fire to the Naginata and spectral shields to the Predator, or take them off.
    all.slots[0].specials = .{ .blind_fire = true, .spectral_shields = false };
    const naginata = fittedShip(all, 0, .of(.naginata)).?;
    try std.testing.expect(naginata.blind_fire and !naginata.spectral_shields);
    try std.testing.expectEqualStrings(playerShip(.of(.naginata)).?.cockpit, naginata.cockpit);
    all.slots[0].specials = .{ .blind_fire = false, .spectral_shields = true };
    const predator = fittedShip(all, 0, .of(.predator)).?;
    try std.testing.expect(!predator.blind_fire and predator.spectral_shields);
    try std.testing.expectEqual(null, fittedShip(all, 0, .of(.yamato)));
    // Mission 25's first part fits the Kamov's cockpit with the Phoenix's wire frame, and neither
    // spectral shields nor blind fire, whatever the records give.
    all.mission_number = 25;
    all.slots[0].specials = .{ .blind_fire = true, .spectral_shields = true };
    try std.testing.expectEqualDeep(kamov_ship, fittedShip(all, 0, .of(.kamov)).?);
    var display: hud.State = .{ .blind_fire = false };
    var charges = ship_devices.full;
    fitDevices(&charges, &display, fittedShip(all, 0, .of(.kamov)), false);
    try std.testing.expectEqual(playerShip(.of(.phoenix)).?.wire_frame, display.wire_frame.?);
    try std.testing.expect(!display.blind_fire_fitted);
    try std.testing.expectEqual(.absent, charges.get(.spectral_shields).setting);
    // Its second part fits the ship's own, and a Kamov there has none.
    all.mission25_second_part = true;
    all.slots[0].specials = .original(.phoenix);
    try std.testing.expectEqualDeep(playerShip(.of(.phoenix)).?, fittedShip(all, 0, .of(.phoenix)).?);
    try std.testing.expectEqual(null, fittedShip(all, 0, .of(.kamov)));
}

test "a mod's ship type has its own cockpit and devices" {
    var list = [_]additions.ships.Added{
        .{ .name = "a:pot", .mod = "a", .base = .predator, .extra = .{ .model = "pot.shp", .cockpit = "pot_frm.shp" } },
        .{ .name = "a:plain", .mod = "a", .base = .predator, .extra = .{ .model = "plain.shp" } },
        // The Phoenix without its blind fire.
        .{ .name = "a:dim", .mod = "a", .base = .phoenix, .extra = .{ .model = "dim.shp", .blind_fire = false } },
        // Without a base: no device but those it gives.
        .{ .name = "a:bare", .mod = "a", .base = .predator, .based = false, .extra = .{ .model = "bare.shp", .blind_fire = true } },
        // Based on the Basilisk, which the player can't fly: with a cockpit and a wire frame of its
        // own, and without a cockpit.
        .{ .name = "a:red", .mod = "a", .base = .basilisk, .extra = .{ .model = "red.shp", .cockpit = "kamg_frm.shp", .wire_frame = "redwire", .spectral_shields = true } },
        .{ .name = "a:grey", .mod = "a", .base = .basilisk, .extra = .{ .model = "grey.shp", .wire_frame = "greywire" } },
    };
    additions.ships.install(&list);
    defer additions.ships.reset();
    const own = playerShip(@fromBackingInt(additions.ships.first)).?;
    try std.testing.expectEqualStrings("pot_frm.shp", own.cockpit);
    // The rest is its base's, as is all of a type that gives no cockpit.
    try std.testing.expectEqual(player_ships[0].wire_frame, own.wire_frame);
    try std.testing.expectEqualDeep(player_ships[0], playerShip(@fromBackingInt(additions.ships.first + 1)).?);
    // Its own devices, where it gives them.
    const dim = playerShip(@fromBackingInt(additions.ships.first + 2)).?;
    try std.testing.expect(!dim.blind_fire and player_ships[11].blind_fire);
    const bare = playerShip(@fromBackingInt(additions.ships.first + 3)).?;
    try std.testing.expect(bare.blind_fire and !bare.spectral_shields);
    // A type based on a ship the player can't fly is flown with its own cockpit, its wire frame
    // standing in for the Predator's, no wing icon, and only the devices it gives.
    try std.testing.expectEqualDeep(PlayerShip{
        .cockpit = "kamg_frm.shp",
        .wire_frame = player_ships[0].wire_frame,
        .wing_icon = 0,
        .spectral_shields = true,
    }, playerShip(@fromBackingInt(additions.ships.first + 4)).?);
    try std.testing.expectEqual(null, playerShip(@fromBackingInt(additions.ships.first + 5)));
    try std.testing.expectEqual(null, playerShip(.of(.basilisk)));
}

test startMission {
    const gpa = std.testing.allocator;
    const dte = @import("../../formats/dte.zig");
    // The start part: the player's flight group, then the other ship's, which fights the player.
    var routine: vm.machine.testing.Routine = .init(gpa);
    defer routine.deinit();
    for (0..2) |group| {
        try routine.op(.push_flight_group, &.{@intCast(group)});
        try routine.command("CreateFlightGroup");
    }
    try routine.op(.push_flight_group, &.{1});
    try routine.op(.push_byte, &.{@intCast(@backingInt(ai.orders.Order.fight))});
    try routine.op(.push_byte, &.{1});
    try routine.op(.push_ship, &.{0});
    try routine.command("SetAI");
    try routine.op(.push_byte, &.{1});
    try routine.op(.@"return", &.{});
    const code = try routine.finish();
    defer gpa.free(code);
    // The player flies a torpedo, a type with a model but no schematic nor cockpit, and the other
    // is of a type the game names no model for.
    const torpedo: gameobj.Type = .of(.torpedo);
    const modelless: gameobj.Type = .of(.alsace);
    var ships: [2]dte.Ship = undefined;
    for (&ships, [_]gameobj.Type{ torpedo, modelless }, 0..) |*ship, kind, index| {
        ship.* = dte.testing.ship(@intCast(index), @intCast(index), @intCast(kind.number()));
        ship.position = .{ 0, 0, @floatFromInt(index * 5000) };
    }
    const groups = [_]dte.FlightGroup{ dte.testing.flightGroup(0, .player), dte.testing.flightGroup(0, .none) };
    var part = std.mem.zeroes(dte.Part);
    part.flags.start = true;
    part.length = @intCast(code.len / @sizeOf(u16));
    var sections: dte.write.Sections = @splat(.{});
    dte.write.set(&sections, .ships, ships.len, std.mem.sliceAsBytes(&ships));
    dte.write.set(&sections, .flight_groups, groups.len, std.mem.sliceAsBytes(&groups));
    dte.write.set(&sections, .script, code.len / @sizeOf(u16), code);
    dte.write.set(&sections, .parts, 1, std.mem.asBytes(&part));
    const image = try dte.write.write(gpa, &sections, .{});

    // The game's files: the torpedo's model alone.
    var files: create.library.testing.Files = try .init(gpa, create.models.ship_types[torpedo.number()].model.?);
    defer files.deinit(gpa);
    var types: create.library.TypeCache = .{ .gpa = gpa, .resources = &files.resources, .textures = &files.textures.table, .looks = .{}, .global_palette = null };
    defer types.deinit();
    var shown: cockpit.Cockpit = .init(gpa);
    defer shown.deinit();
    var state: hud.State = .{ .ejected = true };
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    mission.player.rescue_odds = .{ .rescued = 1, .captured = 1, .killed = 1 };
    const start: Start = .{
        .orders = mission.orders(),
        .clock = &mission.clock,
        .tables = &mission.tables,
        .types = &types,
        .cockpit = &shown,
        .display = &state,
    };
    // A stand-in for the scripts, which keeps the world the mission's start gives them.
    const Watcher = struct {
        scripts: hooks.Scripts,
        world: ?gameobj.World = null,

        const vtable: hooks.Scripts.VTable = .{ .call = undefined, .begin = begin, .started = started, .ended = undefined, .update = undefined, .step = undefined };

        fn begin(context: *anyopaque, ctx: aigeneric.Context, _: hooks.Mission, _: u64) void {
            const watcher: *@This() = @ptrCast(@alignCast(context));
            watcher.world = ctx.world;
        }

        fn started(_: *anyopaque, _: hooks.Mission) void {}
    };
    var watcher: Watcher = .{ .scripts = .{ .context = undefined, .vtable = &Watcher.vtable } };
    watcher.scripts.context = &watcher;
    {
        mission.objects.scripts = &watcher.scripts;
        const loaded = try startMission(gpa, start, image, 0);
        defer loaded.destroy();
        mission.objects.scripts = null;
        // The scripts' orders run against the mission's records, events and variables.
        try std.testing.expectEqual(&loaded.bound, watcher.world.?.mission.?);
        try std.testing.expectEqual(&loaded.events, watcher.world.?.events.?);
        try std.testing.expectEqual(&loaded.script.variables, watcher.world.?.variables.?);

        // The mission's ships in the first slots, the player's with its model, then the camera's marker.
        const all = mission.objects;
        try std.testing.expectEqual(3, all.count);
        // The script knows the mission is flown by one player, and has a new campaign's variables.
        try std.testing.expectEqual(all.players, loaded.script.variables.players);
        try std.testing.expectEqual(1, loaded.script.variables.players);
        try std.testing.expectEqual(1, loaded.script.variables.ghost_alive);
        try std.testing.expect(all.slots[0].type != null);
        try std.testing.expectEqual(2, all.camera_marker.?);
        try std.testing.expectEqual(gameobj.Type.of(.marker), all.slots[2].object.type);
        try std.testing.expectEqual(camera_marker_at[2], all.slots[2].object.root.position.z);
        // The player's ship on its controls, and the other under the order the script gave it.
        try std.testing.expectEqual(ai.orders.Order.player_control, all.slots[0].orders[0].order);
        try std.testing.expectEqual(ai.orders.Order.fight, all.slots[1].orders[0].order);
        // The player first in the wing, the pilot always picked up, and the display readied.
        try std.testing.expectEqual(0, all.wing[0].?);
        try std.testing.expectEqual(100, mission.player.rescue_odds.rescued);
        try std.testing.expect(!state.ejected);
    }

    // Each start seeds the game's random numbers afresh: the same seed gives the same numbers
    // whatever was drawn before, and another seed others.
    const started = mission.random.fingerprint();
    _ = mission.random.rand();
    // Each start begins the mission's clocks again, as RESTART does, and the timer's runs on.
    mission.clock.advanceTimer(250);
    mission.clock.mission_ticks = 250;
    mission.clock.frameBegin();
    try std.testing.expect(mission.clock.play.seconds > 0);
    const timer_ticks = mission.clock.timer_ticks;
    for ([_]u64{ Random.default_seed, 99 }) |seed| {
        var reseeded = start;
        reseeded.seed = seed;
        const again = try startMission(gpa, reseeded, try dte.write.write(gpa, &sections, .{}), 0);
        defer again.destroy();
        try std.testing.expectEqual(PlayTime{}, mission.clock.play);
        try std.testing.expectEqual(0, mission.clock.mission_ticks);
        try std.testing.expectEqual(0, mission.clock.frame_start);
        try std.testing.expectEqual(timer_ticks, mission.clock.timer_ticks);
        try std.testing.expect(!mission.clock.owesTick());
        try std.testing.expectEqual(seed == Random.default_seed, mission.random.fingerprint() == started);
    }

    // A headless co-op mission counts admissions rather than reserved slots.
    const all = mission.objects;
    all.players = 3;
    const crew = .{ all.joinParticipant(0).?, all.joinParticipant(1).? };
    var headless = start;
    headless.orders.world.damage_rules = .cooperative;
    headless.cockpit = null;
    headless.display = null;
    const loaded = try startMission(gpa, headless, try dte.write.write(gpa, &sections, .{}), 0);
    defer loaded.destroy();
    try std.testing.expectEqual(2, loaded.script.variables.players);
    inline for (crew) |pilot| {
        const binding = all.playerBinding(pilot.slot).?;
        try std.testing.expectEqual(pilot, binding.participant);
        try std.testing.expectEqual(pilot.slot, binding.ship.resolve(all).?);
    }
}

test missionFrame {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    // The player's slot, then a ship that turns on the spot under an order of its own.
    for (0..2) |_| _ = try mission.add(.of(.predator), @splat(0));
    const orders = mission.orders();
    try std.testing.expect(try aigeneric.push(orders, 1, .slow_rotate, .none));

    _ = missionFrame(orders, .{}, null);
    // The frame ran the ship's order, and framed every object where it is drawn.
    try std.testing.expect(mission.objects.slots[1].object.yaw_input > 0);
    try std.testing.expect(!mission.objects.slots[1].object.root.flags.unframed);
}

test "the controls are read in the game frame" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    _ = try mission.add(.of(.predator), @splat(0));
    var display: hud.State = .{};
    var devices: input.Devices = .{};
    var world = mission.world();
    world.display = &display;
    const orders: aigeneric.Context = .{ .world = world, .devices = &devices };
    // SMART TARGET, pressed between game frames, is read in the next, with no camera.
    const keyboard = &devices.keyboard;
    keyboard.down[input.controls.binding(.smart_target).key] = true;
    keyboard.down[input.scan.left_control] = true;
    _ = missionFrame(orders, .{}, null);
    try std.testing.expect(display.smart_targeting);
    keyboard.* = .{};
    // The external camera's key switches the game's view.
    keyboard.down[input.controls.binding(.external_camera).key] = true;
    _ = missionFrame(orders, .{}, null);
    try std.testing.expectEqual(camera.View.external, mission.player.viewing.view);
    keyboard.* = .{};
    // Blind fire aims as the player aimed when the display was last drawn.
    display.aim.blind_fire = true;
    _ = missionFrame(orders, .{}, null);
    try std.testing.expectEqual(1, mission.objects.slots[0].object.blind_fire_aim);
    display.aim.blind_fire = false;
    _ = missionFrame(orders, .{}, null);
    try std.testing.expectEqual(0, mission.objects.slots[0].object.blind_fire_aim);
}

test gameFrames {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    for (0..2) |_| _ = try mission.add(.of(.predator), @splat(0));
    try std.testing.expect(try aigeneric.push(mission.orders(), 1, .slow_rotate, .none));
    var devices: input.Devices = .{};
    const clock = &mission.clock;

    // Three ticks owed: a game frame at each, a tick long. The shake from hits dies away a tick
    // before each.
    mission.shake = 1;
    clock.advanceTimer(3);
    try std.testing.expectEqual(.played, gameFrames(clock, &devices, null, mission.world(), .together, null));
    try std.testing.expectEqual(3, clock.frame_start);
    try std.testing.expectEqual(1, clock.frame_duration);
    try std.testing.expectApproxEqAbs(1 - 3 * camera.Cockpit.shake_fade, mission.shake, 1e-6);
    // The drawn frame after them spans all three.
    clock.drawBegin();
    try std.testing.expectEqual(3, clock.drawnTicks());
    // A pass that owes no tick runs no game frame, and its drawn frame spans none.
    try std.testing.expectEqual(.played, gameFrames(clock, &devices, null, mission.world(), .together, null));
    try std.testing.expectEqual(3, clock.frame_start);
    clock.drawBegin();
    try std.testing.expectEqual(0, clock.drawnTicks());
    // While the game is paused, no game frame runs, and the shake holds.
    clock.paused = true;
    clock.advanceTimer(2);
    _ = gameFrames(clock, &devices, null, mission.world(), .together, null);
    try std.testing.expectEqual(3, clock.frame_start);
    try std.testing.expectApproxEqAbs(1 - 3 * camera.Cockpit.shake_fade, mission.shake, 1e-6);

    // The game frames' devices take up what the main thread handed over as each tick runs, and
    // not while the game is paused.
    var reading: input.Reading = .{};
    reading.keyboard.down[input.scan.up] = true;
    clock.advanceTimer(1);
    _ = gameFrames(clock, &devices, &reading, mission.world(), .together, null);
    try std.testing.expect(!devices.keyboard.down[input.scan.up]);
    clock.paused = false;
    _ = gameFrames(clock, &devices, &reading, mission.world(), .together, null);
    try std.testing.expect(!devices.keyboard.down[input.scan.up]);
    clock.advanceTimer(1);
    _ = gameFrames(clock, &devices, &reading, mission.world(), .together, null);
    try std.testing.expect(devices.keyboard.down[input.scan.up]);
}

test Drawn {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    var model: create.testing.Model = undefined;
    try model.init(gpa);
    defer model.deinit(gpa);
    const ship = try mission.addWith(model.types(), .of(.predator), @splat(0));
    const slot = mission.slot(ship);
    // Halfway through a step that takes the ship from 0 to 100, the game frame frames it at 50.
    slot.object.root.flags.committed = true;
    slot.object.root.next_position = .{ .x = 100, .y = 0, .z = 0 };
    mission.clock.simulation_counter = gameobj.ticks_per_step / 2;
    frameObjects(mission.objects, .atTick(&mission.clock, .together), 0);
    try std.testing.expectEqual(math.Vector{ 50, 0, 0 }, slot.drawn.position);
    const framed = slot.object;
    const drawn = slot.drawn;

    var copies: Drawn = try .init(gpa);
    defer copies.deinit();
    // Half a tick past the tick, the drawn frame draws it half a tick's share of the step further on, and
    // the game's ship stays where the game frame framed it. The frame reads copies of the game's
    // records too: the player's, with the view, and the clock.
    mission.clock.past_tick = 0.5;
    mission.player.viewing.view = .chase;
    const copy = try copies.take(mission.world(), .of(&mission.clock, true, .together));
    try std.testing.expectEqual(math.Vector{ 50 + 100 * 0.5 / @as(f32, gameobj.ticks_per_step), 0, 0 }, copy.slots[ship].drawn.position);
    try std.testing.expectEqual(camera.View.chase, copies.player.viewing.view);
    try std.testing.expectEqual(0.5, copies.clock.past_tick);
    mission.player.viewing.view = .cockpit;
    try std.testing.expectEqual(camera.View.chase, copies.world(mission.world()).player.viewing.view);
    try std.testing.expectEqual(drawn, slot.drawn);
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&framed), std.mem.asBytes(&slot.object));
    // The copy's model is its own: drawing it moves none of the game's parts.
    const part = &copy.slots[ship].model.?.parts[0];
    try std.testing.expect(part != &slot.model.?.parts[0]);
    part.object.position = .{ 1, 2, 3 };
    try std.testing.expect(!std.meta.eql(part.object.position, slot.model.?.parts[0].object.position));
    // With no time past the tick, the copy stands where the game frame framed it.
    mission.clock.past_tick = 0;
    try std.testing.expectEqual(drawn, (try copies.take(mission.world(), .of(&mission.clock, true, .together))).slots[ship].drawn);
    // The game's effects are copied too, and the drawn frame's world draws the copies, which stay
    // as they were while the game's go on.
    var image: srtexture.Image = undefined;
    var pool: particles.Pool = try .init(gpa, 4, &image, .add);
    defer pool.deinit();
    pool.used = 1;
    pool.particles[0].at = .{ 1, 2, 3 };
    var world = mission.world();
    world.particles = &pool;
    var capital: shield.Capital = .{};
    capital.next = 3;
    world.capital_shields = &capital;
    _ = try copies.take(world, .of(&mission.clock, true, .together));
    const drawn_world = copies.world(world);
    const shown = drawn_world.particles.?;
    try std.testing.expect(shown != &pool);
    pool.particles[0].at = .{ 4, 5, 6 };
    try std.testing.expectEqual(math.Vector{ 1, 2, 3 }, shown.particles[0].at);
    try std.testing.expect(drawn_world.capital_shields.? != &capital);
    capital.next = 4;
    try std.testing.expectEqual(3, drawn_world.capital_shields.?.next);
}

test Handed {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    var display: hud.State = .{};
    var world = mission.world();
    world.display = &display;
    const view: camera.Camera = .{};
    var handed: Handed = .{ .camera = &view };
    // What drawing handed over becomes the game's as the game takes it up.
    const place: camera.Place = .{ .position = .{ 1, 2, 3 }, .orientation = math.identity };
    handed.seen_from = place;
    handed.aim = .{ .under_reticle = 4, .blind_fire = true };
    handed.takeUp(world);
    try std.testing.expectEqual(place.position, mission.player.viewing.seen_from.?.position);
    try std.testing.expectEqual(hud.Aim{ .under_reticle = 4, .blind_fire = true }, display.aim);
    // It is taken up once: with nothing handed over since, the game's records stay as they are,
    // just as they would if drawing had written into them itself.
    display.aim = .{};
    handed.takeUp(world);
    try std.testing.expectEqual(hud.Aim{}, display.aim);
}

test runGameFrames {
    const gpa = std.testing.allocator;
    var missions: [2]gameobj.testing.Mission = undefined;
    for (&missions) |*mission| {
        try mission.init(gpa);
        for (0..2) |_| _ = try mission.add(.of(.predator), @splat(0));
        try std.testing.expect(try aigeneric.push(mission.orders(), 1, .slow_rotate, .none));
    }
    defer for (&missions) |*mission| mission.deinit();
    var devices: [2]input.Devices = .{ .{}, .{} };
    // The game frames play the same way on a thread of their own as on the caller's.
    for (0..40) |_| for (&missions, &devices, 0..) |*mission, *mission_devices, which| {
        mission.clock.advanceTimer(1);
        const ended = if (which == 0)
            runGameFrames(std.testing.io, &mission.clock, mission_devices, null, mission.world(), .together, null)
        else
            gameFrames(&mission.clock, mission_devices, null, mission.world(), .together, null);
        try std.testing.expectEqual(.played, ended);
    };
    const apart = missions[0].slot(1);
    const together = missions[1].slot(1);
    try std.testing.expectEqual(together.drawn, apart.drawn);
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&together.object), std.mem.asBytes(&apart.object));
}

test "a mission plays the same way however often it is drawn" {
    const gpa = std.testing.allocator;
    var missions: [2]gameobj.testing.Mission = undefined;
    for (&missions) |*mission| {
        try mission.init(gpa);
        for (0..2) |_| _ = try mission.add(.of(.predator), @splat(0));
        try std.testing.expect(try aigeneric.push(mission.orders(), 1, .slow_rotate, .none));
    }
    defer for (&missions) |*mission| mission.deinit();
    var devices: input.Devices = .{};
    var copies: Drawn = try .init(gpa);
    defer copies.deinit();
    // The first is drawn after each tick, part of a tick past it; the second is never drawn.
    for (0..40) |_| for (&missions, 0..) |*mission, which| {
        mission.clock.advanceTimer(1);
        _ = gameFrames(&mission.clock, &devices, null, mission.world(), .together, null);
        if (which > 0) continue;
        mission.clock.past_tick = 0.6;
        _ = try copies.take(mission.world(), .of(&mission.clock, true, .together));
    };
    const drawn = missions[0].slot(1);
    const undrawn = missions[1].slot(1);
    try std.testing.expectEqual(undrawn.drawn, drawn.drawn);
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&undrawn.object), std.mem.asBytes(&drawn.object));
}

test runLock {
    var stage: lock.testing.Stage = undefined;
    try stage.init(20000);
    defer stage.deinit();
    var display: hud.State = .{};
    var world = stage.armed.mission.world();
    world.display = &display;
    const weapons = &world.objects.player_states[world.objects.player].weapons;
    weapons.ring = stage.ring;
    // Switched from the cockpit to a view without it this frame, the lock still starts.
    world.player.viewing.view = .target;
    world.player.viewing.last = .cockpit;
    runLock(world);
    try std.testing.expectEqual(lock.Phase.closing, weapons.lock.phase);
    // Switched the other way, it doesn't run yet.
    weapons.lock = .{};
    world.player.viewing.view = .cockpit;
    world.player.viewing.last = .target;
    runLock(world);
    try std.testing.expectEqual(lock.Phase.idle, weapons.lock.phase);
}

test "the simulation steps on every second tick" {
    var devices: input.Devices = .{};
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    // The world's clock is the one that ticks.
    const clock = &mission.clock;
    // A second of the timer: 100 ticks, 100 game ticks, 50 steps.
    clock.advanceTimer(100);
    try std.testing.expectEqual(100, clock.game_ticks);
    try std.testing.expectEqual(100 / gameobj.ticks_per_step, clock.runTicks(&devices, mission.world()));
    try std.testing.expectEqual(100, clock.mission_ticks);
    // The ticks already run are not run again.
    try std.testing.expectEqual(0, clock.runTicks(&devices, mission.world()));
}

test "a paused game stops its clocks but not the timer" {
    var clock: Clock = .{};
    var devices: input.Devices = .{};
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    clock.advanceTimer(8);
    _ = clock.runTicks(&devices, mission.world());
    clock.paused = true;
    clock.advanceTimer(100);
    // The timer counts the paused ticks; the mission's clocks do not move.
    try std.testing.expectEqual(108, clock.timer_ticks);
    try std.testing.expectEqual(8, clock.game_ticks);
    try std.testing.expectEqual(8, clock.mission_ticks);
    try std.testing.expectEqual(0, clock.runTicks(&devices, mission.world()));
    // Paused ticks are counted only for the game ticks the loop asks for.
    clock.paused = false;
    clock.advanceTimer(4);
    try std.testing.expectEqual(4 / gameobj.ticks_per_step, clock.runTicks(&devices, mission.world()));
    try std.testing.expectEqual(12, clock.mission_ticks);
}

test "the step reads the keyboard, and the latches it clears" {
    var clock: Clock = .{};
    var devices: input.Devices = .{};
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const keyboard = &devices.keyboard;
    keyboard.down[scan_test_key] = true;
    keyboard.latched[scan_test_key] = true;
    // Three ticks do no work, so the latch stands; the fourth reads and keeps it while held.
    clock.advanceTimer(3);
    _ = clock.runTicks(&devices, mission.world());
    try std.testing.expect(keyboard.latched[scan_test_key]);
    clock.advanceTimer(1);
    try std.testing.expectEqual(1, clock.runTicks(&devices, mission.world()));
    try std.testing.expect(keyboard.latched[scan_test_key]);
    // Released, the next read clears it.
    keyboard.down[scan_test_key] = false;
    clock.advanceTimer(4);
    _ = clock.runTicks(&devices, mission.world());
    try std.testing.expect(!keyboard.latched[scan_test_key]);
}

const scan_test_key: u8 = 0x10;

test "play time rolls a second over after 101 ticks" {
    var clock: Clock = .{};
    clock.advanceTimer(101);
    try std.testing.expectEqual(0, clock.play.ticks);
    try std.testing.expectEqual(1, clock.play.seconds);
    // A minute takes 60 of those seconds, and an hour 60 minutes.
    clock.advanceTimer(101 * 59);
    try std.testing.expectEqual(0, clock.play.seconds);
    try std.testing.expectEqual(1, clock.play.minutes);
    clock.advanceTimer(101 * 60 * 59);
    try std.testing.expectEqual(0, clock.play.minutes);
    try std.testing.expectEqual(1, clock.play.hours);
}

test "a frame measures the ticks since the last one" {
    var clock: Clock = .{};
    var devices: input.Devices = .{};
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    clock.advanceTimer(10);
    _ = clock.runTicks(&devices, mission.world());
    clock.frameBegin();
    try std.testing.expectEqual(10, clock.frame_duration);
    try std.testing.expectEqual(10, clock.frameTicks());
    try std.testing.expectEqual(10, clock.frame_start);
    // A frame with no tick between takes no time.
    clock.frameBegin();
    try std.testing.expectEqual(0, clock.frame_duration);
    clock.advanceTimer(3);
    _ = clock.runTicks(&devices, mission.world());
    clock.frameReset();
    try std.testing.expectEqual(13, clock.frame_start);
    try std.testing.expectEqual(0, clock.frame_duration);
}

test "the clocks keep to the platform's count however the frames fall" {
    var clock: Clock = .{};
    var devices: input.Devices = .{};
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const began: u64 = 12_345;
    clock.start(began);
    // Frames of uneven length: several shorter than a tick, one spanning many, one long stall.
    const frames = [_]u64{ 1, 0, 3, 1, 0, 0, 7, 2, 500, 1, 4, 0, 1 };
    var steps: u32 = 0;
    var now = began;
    for (frames) |frame| {
        now += frame;
        clock.advanceTo(now);
        steps += clock.runTicks(&devices, mission.world());
    }
    // Every hundredth between the first count and the last is a tick, and every second a step.
    const elapsed: u32 = @intCast(now - began);
    try std.testing.expectEqual(520, elapsed);
    try std.testing.expectEqual(elapsed, clock.timer_ticks);
    try std.testing.expectEqual(elapsed, clock.game_ticks);
    try std.testing.expectEqual(@as(i32, @intCast(elapsed)), clock.mission_ticks);
    try std.testing.expectEqual(elapsed / gameobj.ticks_per_step, steps);
    // Frames shorter than a tick neither run one nor lose one: the count rules.
    try std.testing.expectEqual(now, clock.timer_at);
}

test "Clock.pastTickAt" {
    var clock: Clock = .{};
    // How far the finer count has run past the tick the timer last reached, as a share of a tick:
    // half of one, then a whole tick at most where the timer has yet to run the next.
    clock.advanceToFine(1000, 10);
    clock.pastTickAt(1005, 10);
    try std.testing.expectEqual(0.5, clock.past_tick);
    clock.pastTickAt(1025, 10);
    try std.testing.expectEqual(1, clock.past_tick);
}

test "starting the clocks again keeps the timer's counts running" {
    var clock: Clock = .{};
    var devices: input.Devices = .{};
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    clock.start(0);
    clock.advanceTo(300);
    _ = clock.runTicks(&devices, mission.world());
    // A new loop starts the clocks again: the mission's from zero, the timer's running on, and the
    // loop owing no ticks.
    clock.start(5_000);
    try std.testing.expectEqual(300, clock.timer_ticks);
    try std.testing.expectEqual(300, clock.game_ticks);
    try std.testing.expectEqual(0, clock.mission_ticks);
    try std.testing.expectEqual(0, clock.runTicks(&devices, mission.world()));
    // From there, the ticks count on from both.
    clock.advanceTo(5_004);
    _ = clock.runTicks(&devices, mission.world());
    try std.testing.expectEqual(304, clock.game_ticks);
    try std.testing.expectEqual(4, clock.mission_ticks);
}

test "the frame rate is decoupled from the tick rate" {
    var devices: input.Devices = .{};
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    // The same second of play, drawn at three very different frame rates.
    const rates = [_]u64{ 4, 60, 240 };
    for (rates) |frames| {
        var clock: Clock = .{};
        clock.start(1_000);
        var steps: u32 = 0;
        var drawn: u32 = 0;
        for (1..frames + 1) |frame| {
            // Frame `frame` of `frames` ends this far into the second, in hundredths.
            clock.advanceTo(1_000 + @as(u64, @intCast(frame)) * 100 / frames);
            steps += clock.runTicks(&devices, mission.world());
            clock.frameBegin();
            drawn += 1;
        }
        // However often it drew, a second of play is 100 ticks and 50 simulation steps.
        try std.testing.expectEqual(frames, drawn);
        try std.testing.expectEqual(100, clock.game_ticks);
        try std.testing.expectEqual(100, clock.mission_ticks);
        try std.testing.expectEqual(100 / gameobj.ticks_per_step, steps);
    }
}

test "a frame faster than the tick runs none, and a slow one runs the lot" {
    var clock: Clock = .{};
    var devices: input.Devices = .{};
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    clock.start(0);
    // Four frames inside one hundredth: no tick falls in them, so the simulation stands still.
    for (0..4) |_| {
        clock.advanceTo(0);
        try std.testing.expectEqual(0, clock.runTicks(&devices, mission.world()));
        clock.frameBegin();
        try std.testing.expectEqual(0, clock.frame_duration);
    }
    // One frame that took a quarter of a second catches up all 25 ticks at once.
    clock.advanceTo(25);
    try std.testing.expectEqual(25 / gameobj.ticks_per_step, clock.runTicks(&devices, mission.world()));
    clock.frameBegin();
    try std.testing.expectEqual(25, clock.frame_duration);
}

test avoidanceScan {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const world = mission.world();
    const ship = try mission.addOther(@splat(0));
    const hull = try mission.addOther(.{ 0, 0, 10000 });
    const ahead = try mission.addOther(.{ 0, 0, 3000 });
    const far = try mission.addOther(.{ 0, 0, 900000 });
    // The player's ship, which `addOther` puts first, out of the way.
    objects.setPosition(&mission.slot(0).object, &mission.slot(0).drawn, .{ 500000, 0, 0 });
    mission.slot(hull).object.flags.components = true;
    mission.slot(hull).object.radius = 1000;
    mission.slot(ship).object.velocity = .{ .x = 0, .y = 0, .z = 50 };
    // Without an order that avoids, nothing is listed.
    avoidanceScan(world, ship);
    try std.testing.expectEqual(0, mission.slot(ship).object.avoid_near.count);
    // Flying, the hull within its widened reach and the ship ahead it would meet are, but not the
    // far one.
    _ = try aigeneric.pushShip(mission.orders(), ship, .fly, far, null);
    avoidanceScan(world, ship);
    try std.testing.expectEqualSlices(i32, &.{hull}, mission.slot(ship).object.avoid_near.list());
    try std.testing.expectEqualSlices(i32, &.{ahead}, mission.slot(ship).object.avoid_ahead.list());
    // In an arena a beacon passes over a pilot's ship, in slot 0 here. Outside an arena it
    // doesn't.
    objects.setPosition(&mission.slot(0).object, &mission.slot(0).drawn, .{ 0, 0, 3500 });
    mission.slot(ship).object.pilots_fly_into = 1;
    avoidanceScan(world, ship);
    try std.testing.expect(std.mem.indexOfScalar(i32, mission.slot(ship).object.avoid_ahead.list(), 0) != null);
    var arena = world;
    arena.damage_rules = .{ .arena = null };
    avoidanceScan(arena, ship);
    try std.testing.expect(std.mem.indexOfScalar(i32, mission.slot(ship).object.avoid_ahead.list(), 0) == null);
}

test givePilots {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    _ = try mission.add(.of(.predator), .{ 0, 0, 0 });
    const wingman = try mission.add(.of(.predator), .{ 0, 0, 100 });
    all.wing = @splat(null);
    all.wing[0] = 0;
    all.wing[1] = wingman;
    // In mission 2, Alpha 2 takes the wing's pilot of its place, Frenchy, unless a game mode seats
    // another there.
    givePilots(all, 2, &.{});
    try std.testing.expectEqual(pilots.new_wing[1], all.slots[wingman].object.pilot);
    givePilots(all, 2, &.{.named(.ronin_leader)});
    try std.testing.expectEqual(pilots.GamePilot.ronin_leader.number(), all.slots[wingman].object.pilot);
    // In the simulator, the ships keep the pilots their records name.
    all.slots[wingman].object.pilot = 0;
    all.simulator.mode = .training;
    givePilots(all, 2, &.{});
    try std.testing.expectEqual(0, all.slots[wingman].object.pilot);
}

test "a removed carrier does not become the replacement in its slot" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const carrier = try mission.add(.of(.reliant), @splat(0));
    mission.player.carrier = .of(mission.objects, carrier);
    create.resetSlot(mission.orders(), carrier);
    _ = try create.createObject(mission.objects, &mission.tables, create.testing.no_models, carrier, .of(.reliant), 0, @splat(0), &mission.random);
    try std.testing.expectEqual(null, mission.player.carrierIn(mission.objects));
    followCarrier(mission.world());
    try std.testing.expectEqual(null, mission.player.carrierIn(mission.objects));
    const yamato = try mission.add(.of(.yamato), @splat(0));
    followCarrier(mission.world());
    try std.testing.expectEqual(yamato, mission.player.carrierIn(mission.objects).?);
}

test "selecting the same component on a replacement refreshes its highlight" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    var model: create.testing.Model = undefined;
    try model.init(gpa);
    defer model.deinit(gpa);
    model.withComponent();
    const all = mission.objects;
    mission.player.viewing.view = .cockpit;
    const player = try mission.add(.of(.predator), @splat(0));
    _ = try aigeneric.push(mission.orders(), player, .player_control, .none);
    const index = try mission.addWith(model.types(), .of(.kamov), .{ 0, 0, 5000 });
    all.slots[index].object.flags.targetable = true;
    ai.playerControlEntry(all).?.target = .at(all, index, 0);
    var display: hud.State = .{};
    defer display.subtarget.clear(all);
    display.subtarget.pick(all);
    try std.testing.expect(display.subtarget.target != null);
    create.resetSlot(mission.orders(), index);
    _ = try create.createObject(all, &mission.tables, model.types(), index, .of(.kamov), 0, .{ 0, 0, 5000 }, &mission.random);
    all.slots[index].object.flags.targetable = true;
    ai.playerControlEntry(all).?.target = .at(all, index, 0);
    try std.testing.expectEqual(index, display.subtarget.target.?.object.slot);
    try std.testing.expectEqual(0, display.subtarget.target.?.component);
    try std.testing.expect(!display.subtarget.shows(all, .at(index, 0)));
    var world = mission.world();
    world.display = &display;
    keepPlayerTarget(world);
    try std.testing.expect(display.subtarget.target.?.object.valid(all));
    try std.testing.expectEqual(hud.subtarget.red, all.slots[index].model.?.parts[0].object.colour);
}

test "target upkeep searches from each participant's ship" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const all = mission.objects;
    const local = try mission.add(.of(.predator), @splat(0));
    const remote = try mission.add(.of(.predator), .{ 0, 0, hud.pick_reach * 3 });
    const near_local = try mission.add(.of(.sabre), .{ 0, 0, 5000 });
    const near_remote = try mission.add(.of(.sabre), .{ 0, 0, hud.pick_reach * 3 + 5000 });
    all.players = 2;
    for ([_]u16{ near_local, near_remote }) |index| {
        all.slots[index].object.flags.targetable = true;
        all.slots[index].object.side = .hostile;
    }
    try std.testing.expect(try aigeneric.push(mission.orders(), local, .player_control, .at(near_local, null)));
    try std.testing.expect(try aigeneric.push(mission.orders(), remote, .multiplayer_control, .at(near_local, null)));
    all.playerState(local).?.controls.matching_speed = true;
    all.playerState(remote).?.controls.matching_speed = true;
    keepPlayerTarget(mission.world());
    try std.testing.expectEqual(near_local, ai.controlEntry(all, local).?.target.slotIn(all));
    try std.testing.expectEqual(near_remote, ai.controlEntry(all, remote).?.target.slotIn(all));
    all.slots[near_remote].object.flags.exploding = true;
    keepPlayerTarget(mission.world());
    try std.testing.expectEqual(null, ai.controlEntry(all, remote).?.target.slotIn(all));
    try std.testing.expect(!all.playerState(remote).?.controls.matching_speed);
    try std.testing.expect(all.playerState(local).?.controls.matching_speed);
}

test "a headless host builds a lock for the requesting pilot and launches only with a current lock" {
    var stage: lock.testing.Stage = undefined;
    try stage.init(20000);
    defer stage.deinit();
    const world = stage.armed.mission.world();
    const all = world.objects;
    // Keep slot zero as the displayed player, with no command. The shooter in slot one controls
    // its own lock and racks, with no local HUD and a camera view that normally suspends locks.
    const shooter = stage.enemy;
    const other = try stage.armed.add(.hostile, .{ 0, 0, 25000 });
    const target = try stage.armed.add(.hostile, .{ 0, 0, 40000 });
    const ctx = stage.armed.mission.orders();
    _ = try aigeneric.push(ctx, shooter, .multiplayer_control, .at(target, null));
    all.players = 2;
    world.player.viewing.last = .target;
    const participant = all.joinParticipant(shooter).?;
    const source = all.bindParticipant(participant, .of(all, shooter)).?;
    const state = all.playerState(shooter).?;
    const launch_missile: @import("players.zig").WeaponCommand = .{ .launch_missile = true };

    try std.testing.expect(all.submitPlayerCommand(source, .{ .weapons = launch_missile }));
    input.multiplayerControlOrder(ctx.inStep(), shooter);
    try std.testing.expectEqual(0, stage.armed.live());
    for (0..21) |_| runLock(world);
    try std.testing.expect(state.weapons.lock.locked());
    try std.testing.expectEqual(lock.Phase.idle, all.playerState(stage.player).?.weapons.lock.phase);

    // Changing targets and launching in one command cannot spend the old lock on the new target.
    try std.testing.expect(all.submitPlayerCommand(source, .{ .weapons = launch_missile, .target = .{ .aim = .{ .object = .of(all, other) } } }));
    input.multiplayerControlOrder(ctx.inStep(), shooter);
    try std.testing.expectEqual(0, stage.armed.live());
    try std.testing.expectEqual(1, state.weapons.ring.armedEntry().count);

    for (0..40) |_| runLock(world);
    try std.testing.expect(state.weapons.lock.locked());
    try std.testing.expect(all.submitPlayerCommand(source, .{ .weapons = launch_missile }));
    input.multiplayerControlOrder(ctx.inStep(), shooter);
    try std.testing.expectEqual(1, stage.armed.live());
    const missile = stage.armed.missile(0);
    try std.testing.expectEqual(shooter, missile.launcherIn(all));
    try std.testing.expectEqual(other, missile.target.slotIn(all));
    try std.testing.expectEqual(0, state.weapons.ring.armedEntry().count);
    try std.testing.expect(!state.command.?.weapons.launch_missile);
    try std.testing.expectEqual(1, all.slots[stage.player].object.fittedRacks()[1].count);

    // Rotation is a single press, and a changed selection cannot use the previous type's lock.
    try std.testing.expect(all.submitPlayerCommand(source, .{ .weapons = .{ .rotate_missiles = .anticlockwise, .launch_missile = true } }));
    input.multiplayerControlOrder(ctx.inStep(), shooter);
    try std.testing.expectEqual(missiles.Type.of(.raptor), state.weapons.ring.armedEntry().type);
    try std.testing.expectEqual(1, stage.armed.live());
    try std.testing.expectEqual(null, state.command.?.weapons.rotate_missiles);
}

test "a headless host fits and drains devices independently for two pilots" {
    const gpa = std.testing.allocator;
    var stage: cloak.testing.Cloaked = undefined;
    try stage.init(gpa);
    defer stage.deinit(gpa);
    const mission = &stage.mission;
    const all = mission.objects;
    const first = stage.index;
    const second = try mission.add(.of(.shroud), .{ 0, 0, 1000 });
    all.players = 2;
    var sources: [2]@import("players.zig").ControlRef = undefined;
    for ([_]u16{ first, second }, &sources) |index, *source| {
        try std.testing.expect(try aigeneric.push(mission.orders(), index, .multiplayer_control, .none));
        const participant = all.joinParticipant(index).?;
        source.* = all.bindParticipant(participant, .of(all, index)).?;
        try std.testing.expect(all.submitPlayerCommand(source.*, .{ .devices = .full }));
        input.multiplayerControlOrder(mission.orders().inStep(), index);
    }

    const cloaked = &all.slots[first];
    const shielded = &all.slots[second];
    const first_charges = &all.player_states[first].charges;
    const second_charges = &all.player_states[second].charges;
    try std.testing.expect(cloaked.object.flags.cloaked and cloaked.object.flags.ecm);
    try std.testing.expect(!cloaked.object.flags.spectral_shields);
    try std.testing.expect(!shielded.object.flags.cloaked and shielded.object.flags.ecm);
    try std.testing.expect(shielded.object.flags.spectral_shields);
    try std.testing.expectEqual(.absent, first_charges.get(.spectral_shields).setting);
    try std.testing.expectEqual(.absent, second_charges.get(.cloak).setting);

    // The press is consumed even if the same order runs again at the next physical step.
    input.multiplayerControlOrder(mission.orders().inStep(), second);
    try std.testing.expect(shielded.object.flags.spectral_shields and shielded.object.flags.ecm);

    first_charges.getPtr(.cloak).ticks = 1;
    first_charges.getPtr(.ecm).ticks = 1;
    second_charges.getPtr(.spectral_shields).ticks = 1;
    mission.clock.frame_duration = 2;
    runDeviceCharges(mission.world());
    try std.testing.expect(cloaked.cloak.?.going);
    try std.testing.expect(!cloaked.object.flags.ecm);
    try std.testing.expect(!shielded.object.flags.spectral_shields);
    try std.testing.expect(shielded.object.flags.ecm);
    try std.testing.expectEqual(0, first_charges.get(.cloak).ticks);

    // A further press cannot turn an empty device back on before it has recharged.
    const spectral: ship_devices.Requests = .init(.{ .spectral_shields = true });
    try std.testing.expect(all.submitPlayerCommand(sources[1], .{ .devices = spectral }));
    input.multiplayerControlOrder(mission.orders().inStep(), second);
    try std.testing.expect(!shielded.object.flags.spectral_shields);
    runDeviceCharges(mission.world());
    try std.testing.expect(all.submitPlayerCommand(sources[1], .{ .devices = spectral }));
    input.multiplayerControlOrder(mission.orders().inStep(), second);
    try std.testing.expect(shielded.object.flags.spectral_shields);

    // A press acts once, though an update's pass sees it before the step's pass takes it.
    const ecm: ship_devices.Requests = .init(.{ .ecm = true });
    const ecm_was = shielded.object.flags.ecm;
    try std.testing.expect(all.submitPlayerCommand(sources[1], .{ .devices = ecm, .cockpit = .{ .sync_guns = true } }));
    const synchronised = shielded.object.gun_mode.synchronised;
    input.multiplayerControlOrder(mission.orders(), second);
    try std.testing.expectEqual(ecm_was, shielded.object.flags.ecm);
    try std.testing.expectEqual(synchronised, shielded.object.gun_mode.synchronised);
    input.multiplayerControlOrder(mission.orders().inStep(), second);
    try std.testing.expectEqual(!ecm_was, shielded.object.flags.ecm);
    try std.testing.expectEqual(!synchronised, shielded.object.gun_mode.synchronised);
    input.multiplayerControlOrder(mission.orders().inStep(), second);
    try std.testing.expectEqual(!ecm_was, shielded.object.flags.ecm);

    // In an arena the cloak's and the spectral shields' keys do nothing, and ECM's still works.
    var arena = mission.orders();
    arena.world.damage_rules = .{ .arena = null };
    const ecm_before = shielded.object.flags.ecm;
    try std.testing.expect(all.submitPlayerCommand(sources[1], .{ .devices = .full }));
    input.multiplayerControlOrder(arena.inStep(), second);
    try std.testing.expect(shielded.object.flags.spectral_shields);
    try std.testing.expect(!shielded.object.flags.cloaked);
    try std.testing.expect(shielded.object.flags.ecm != ecm_before);
}

test "a view frame is seen from where a network flight takes it, and follows the ship it is given" {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const own = try mission.add(.of(.predator), @splat(0));
    const other = try mission.add(.of(.predator), .{ 0, 0, 50000 });
    var devices: input.Devices = .{};
    var view: camera.Camera = .{};
    var drawing: Drawing = .{ .world = mission.world(), .devices = &devices, .camera = &view, .cockpit = null, .random = &mission.random, .smooth_motion = false };
    // While the flight has the camera, the frame is seen from its place.
    drawing.taken = .{ .position = .{ 1, 2, 3 } };
    viewFrame(drawing);
    try std.testing.expectEqual(math.Vector{ 1, 2, 3 }, view.place.position);
    // The view follows the ship it is given, in place of the view's own object.
    drawing.taken = null;
    mission.player.viewing.view = .chase;
    drawing.watching = other;
    for (0..50) |_| viewFrame(drawing);
    const to_other = math.distance(view.place.position, mission.slot(other).drawn.position);
    const to_own = math.distance(view.place.position, mission.slot(own).drawn.position);
    try std.testing.expect(to_other < to_own);
}

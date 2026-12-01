//! A flight the main loop shows: single player's, which the loop's own game frames fly, or a
//! network game's, which a host flies (`network.FlightFrame`). Both give the loop the same calls,
//! so it draws either without asking which it is.

const std = @import("std");

const openreliant = @import("openreliant");
const engine = openreliant.engine;
const game = engine.game;
const camera = game.camera;
const NetworkPilot = @import("network/graphical.zig");
const staging = @import("stage.zig");
const Stage = staging.Stage;
const Shot = staging.Shot;

pub const Flight = union(enum) {
    single: Single.Frame,
    network: Network,

    /// Single player's flight, as drawing keeps it: the copy it takes of the game
    /// (`game.main.Drawn.take`), the camera its view frame runs, what it hands back to the game,
    /// the display's state, the game frames' cues, and what it draws the missiles' trails, the
    /// rays and the Rippers' tethers with. It stays where it is made, as `handed` points at its
    /// camera.
    pub const Single = struct {
        drawn: game.main.Drawn,
        camera: camera.Camera,
        handed: game.main.Handed,
        display: game.hud.State,
        cues: game.main.cues.Cues,
        trails: game.missiles.trail.Trails,
        rays_drawing: game.erayfx.Drawing,
        rippers_drawing: game.airipper.Drawing,

        /// The flight for one drawn frame, with what the frame goes by.
        pub const Frame = struct {
            flight: *Single,
            /// Planet Bombard's flashes, where the mission has them.
            flashes: ?*game.environfx.bombard.Bombard,
            /// Whether what moves is drawn between the game's ticks.
            smooth_motion: bool,
            /// Whether the mission is a multiplayer arena's, flown alone.
            arena: bool,
            /// The world as the drawn frame sees it (`game.main.Drawn.world`).
            world: game.gameobj.World,
            /// Whether the frame runs its view: not while the player's launch plays through
            /// undrawn.
            viewed: bool,
            /// The sound the frame is heard through; null where nothing is heard.
            hearing: ?game.hog_snd.Hearing,
        };
    };

    /// A network game's flight, as the pilot's client keeps it.
    pub const Network = struct {
        pilot: *NetworkPilot,
        drawn: *game.main.Drawn,
        sound: *game.hog_snd.Sound,
        /// The main loop's clock, which times the sound and the music's cues.
        clock: *game.main.Clock,
        /// The window's tick counter.
        ticks: u64,
        /// Whether a shared pause holds the flight's voices.
        voices_paused: bool,
    };

    /// The copy of the game the flight's frame draws.
    pub fn drawn(flight: Flight) *game.main.Drawn {
        return switch (flight) {
            .single => |single| &single.flight.drawn,
            .network => |network| network.drawn,
        };
    }

    /// Drawing takes up what the flight's game frames asked of it (`Stage.takeUp`). A network
    /// flight's missiles keep their own trails (`network.Projectiles`).
    pub fn takeUp(flight: Flight, stage: *const Stage) void {
        switch (flight) {
            .single => |single| stage.takeUp(&single.flight.cues, single.flight.drawn.objects, .{ .trails = &single.flight.trails, .flashes = single.flashes }),
            .network => |network| stage.takeUp(&network.pilot.flight.?.cues, network.drawn.objects, .{}),
        }
    }

    /// The flight's view for this frame: the camera, the sound heard from it and the controller's
    /// motors. Single player's is the game's view frame (`game.main.viewFrame`), with the
    /// missiles' trails; a network flight's runs the same view frame from its own state
    /// (`NetworkPilot.cameraPlace`), then plays what the host sent to be heard.
    pub fn view(flight: Flight, stage: *const Stage) void {
        const seat = if (stage.cockpit.shown) |*shown| shown else null;
        switch (flight) {
            .single => |single| if (single.viewed) game.main.viewFrame(.{
                .world = single.world,
                .devices = stage.devices,
                .camera = &single.flight.camera,
                .cockpit = seat,
                .random = stage.random,
                .smooth_motion = single.smooth_motion,
                .trails = &single.flight.trails,
                .hearing = single.hearing,
            }),
            .network => |network| {
                const place = network.pilot.cameraPlace(network.drawn, seat, stage.devices);
                const online = network.pilot.flight.?;
                if (online.audio == null) return;
                network.sound.runTimer(network.clock, network.ticks);
                const music = if (network.pilot.client) |*client| client.music.take() else &.{};
                online.playAudio(place, music, network.clock.game_ticks, network.voices_paused);
            },
        }
    }

    /// Where the flight's frame is seen from goes back to the game, for the effects that depend
    /// on the camera as the game next runs (`camera.Viewing.seen_from`). Single player hands it
    /// over (`game.main.Handed`); a network flight's client keeps its own view.
    pub fn seenFrom(flight: Flight) void {
        switch (flight) {
            .single => |single| single.flight.handed.seen_from = single.flight.camera.place,
            .network => |network| network.drawn.player.viewing.seen_from = network.pilot.flight.?.camera.place,
        }
    }

    /// The flight's frame for a window of `size`, at `field_of_view`.
    pub fn shot(flight: Flight, size: [2]u32, field_of_view: f32) Shot {
        switch (flight) {
            .single => |single| {
                const own = single.flight;
                return .{
                    .drawn = &own.drawn,
                    .camera = &own.camera,
                    .projection = own.camera.projection(own.drawn.player.viewing.view, size[0], size[1], field_of_view),
                    .ahead = game.objects.pastTick(&own.drawn.clock, single.smooth_motion),
                    .pickup_rings = single.arena,
                    .trails = &own.trails,
                    .rays_drawing = &own.rays_drawing,
                    .rippers_drawing = &own.rippers_drawing,
                };
            },
            .network => |network| {
                const online = network.pilot.flight.?;
                // The host's director says how tall the bars of its shots are.
                const projecting: camera.Camera = .{ .bars = if (online.director) |director| director.bars else 0 };
                const projectiles = if (online.projectiles) |*visuals| visuals else null;
                return .{
                    .drawn = network.drawn,
                    .camera = &online.camera,
                    .projection = projecting.projection(network.drawn.player.viewing.view, size[0], size[1], field_of_view),
                    .ahead = game.objects.pastTick(&network.drawn.clock, true),
                    .pickup_rings = true,
                    .trails = if (projectiles) |visuals| &visuals.trails else null,
                    .countermeasures = if (projectiles) |visuals| &visuals.decoys else null,
                    .environment = &online.environment,
                    .rays_drawing = &online.rays_drawing,
                    .rippers_drawing = &online.rippers_drawing,
                    .respawns = &online.respawns,
                    .wall = if (online.wall_mesh) |*mesh| .{ .flashes = &online.wall, .mesh = mesh } else null,
                };
            },
        }
    }
};

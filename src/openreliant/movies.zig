//! The movies as `openreliant` plays them (`game.xtrabits.movie`): each in a loop of its own, as
//! the game plays them, each frame drawn over an empty scene and put on the window, with the
//! window's messages read as the message pump reads them. Around each mission `WinMain` flies, the
//! hangar's movie before it (`launch`) and what `play_landing_movie` plays after it (`land`).

const std = @import("std");
const Allocator = std.mem.Allocator;

const openreliant = @import("openreliant");
const platform = @import("platform");
const engine = openreliant.engine;
const srcore = engine.surrender.surrenderlib.srcore;
const game = engine.game;
const hog_snd = game.hog_snd;
const movie = game.xtrabits.movie;
const landing = game.xtrabits.landing;
const ending = game.xtrabits.ending;
const Pacing = @import("options.zig").Pacing;
const Presenter = @import("presenter.zig").Presenter;
const ScriptFrames = @import("script_frames.zig").ScriptFrames;

pub const Movies = struct {
    gpa: Allocator,
    codec: engine.bink.Codec,
    /// The Miles driver the movies' sound plays through, where there is sound.
    sound: ?engine.mss.Driver,
    presenter: *Presenter,
    devices: *engine.input.Devices,
    pacer: *platform.window.Pacer,
    /// How the loop's frames are paced, as the settings have it.
    pacing: *const Pacing,
    size: movie.Size,
    look: engine.bink.Look,
    /// The video settings' `Transitions`, which decides whether a movie plays (`movie.Kind.plays`).
    transitions: bool,
    /// The disc's archive open, which the movies of a mission's flight come from, and whose folder,
    /// the game's, holds the others.
    disc: *game.interface.disc.Disc,
    /// The same connection as the main loop, absent for screenshots.
    controllers: ?*@import("joysticks.zig").Connection = null,
    /// Set when Alt and Enter switched to full screen (true) or back to a window (false) while a
    /// movie played. The game's loop then saves it (`settings.keepFullscreen`).
    fullscreen_changed: ?bool = null,
    /// The characters typed into the window, which a screen with a line to type into takes.
    typed: *game.winmain.Typed,
    /// The game's clock and sound, whose timer keeps running while a movie plays, as the
    /// original's does (`hog_snd.Sound.runTimer`), so a music fade continues over a movie; null
    /// until the game has its clock.
    timer: ?Timer = null,
    /// The player and menu scripts, which hear the keys the movies' and the rooms' loops read, and
    /// draw over their screens; null without them.
    scripts: ?*ScriptFrames = null,
    /// The fonts and strings the subtitles of the movies are written with, once the game has read
    /// them (`Subtitles`); null until then, and the movies show none.
    subtitles: ?Subtitles = null,
    /// A co-op briefing keeps its connection running while rooms and movies own the UI loop.
    service: ?Service = null,

    pub const Timer = struct { clock: *game.main.Clock, sound: *hog_snd.Sound };
    pub const Subtitles = struct { fonts: game.interface.canvas.Fonts, strings: *const game.language.Language };
    pub const Service = struct {
        context: *anyopaque,
        tick: *const fn (*anyopaque) bool,
    };

    /// Plays the movie `name` names as `kind` has it, until it ends or is skipped; null where the
    /// window was closed meanwhile, which quits the game, as it quits the game's loop
    /// (`game_exit`). A movie that is missing, or that cannot be decoded, is left out.
    pub fn play(movies: *Movies, name: []const u8, kind: movie.Kind) !?movie.End {
        if (!kind.plays(movies.transitions)) return .finished;
        var player = movies.open(name, kind) orelse return .finished;
        defer player.close();
        return movies.run(&player, name);
    }

    /// The movie `name` names, read from where `kind` reads it and opened to play as it has it;
    /// null where it is left out.
    fn open(movies: *Movies, name: []const u8, kind: movie.Kind) ?movie.Player {
        return .load(movies.gpa, movies.codec, movies.disc, name, kind, movies.sound, movies.look);
    }

    /// The window's messages since the last pass, as the message pump reads them: the keys, the
    /// pointer, its buttons and its wheel into the devices, the wheel's notches no screen took
    /// last pass let go, and the controller updated on a connection change. Null where the window was
    /// closed, which quits the game (`game_exit`).
    pub fn pump(movies: *Movies) ?Pumped {
        if (movies.service) |service| if (!service.tick(service.context)) return null;
        const devices = movies.devices;
        var pumped: Pumped = .{};
        _ = devices.mouse.notches();
        while (movies.presenter.window.poll()) |event| switch (event) {
            .quit => return null,
            .key => |key| {
                devices.keyboard.down[@backingInt(key.scan)] = key.down;
                if (movies.scripts) |scripts| scripts.key(key.scan, key.down);
            },
            .pointer => |pointer| {
                if (devices.mouse.track(pointer.at, pointer.moved)) pumped.pointer_moved = true;
            },
            .button => |button| switch (button.which) {
                .left => devices.mouse.buttons.left = button.down,
                .right => devices.mouse.buttons.right = button.down,
            },
            .wheel => |turned| devices.mouse.wheel += turned,
            .active => |active| pumped.active = active,
            .controllers => if (movies.controllers) |live| live.refresh(devices),
            .fullscreen => |on| movies.fullscreen_changed = on,
            .keymap => platform.keyboard.nameKeys(&devices.key_names),
            .typed => |character| movies.typed.push(game.language.fromUnicode(character)),
        };
        return pumped;
    }

    /// What the messages told besides the input: whether the window went inactive or active
    /// again, where it did.
    pub const Pumped = struct { active: ?bool = null, pointer_moved: bool = false };

    /// Runs the loop of `player`, which plays the movie `name`, until it ends; null if the window
    /// was closed meanwhile.
    fn run(movies: *Movies, player: *movie.Player, name: []const u8) !?movie.End {
        const devices = movies.devices;
        devices.navigation.leavePage();
        defer devices.navigation.leavePage();
        var active = true;
        while (true) {
            const pumped = movies.pump() orelse return null;
            // The message pump pauses the movie while the window is away (`BinkPause`).
            const now = platform.window.nanoseconds();
            if (pumped.active) |on| {
                active = on;
                player.bink.pause(!active, now);
            }
            devices.readNavigation(if (active) .menu else .suspended, now / std.time.ns_per_ms, pumped.pointer_moved);
            // The player handles Escape and the movie's right-click policy.
            if (devices.navigation.owner == .pad and devices.navigation.action == .back) return .skipped;
            if (movies.timer) |timer| timer.sound.runTimer(timer.clock, platform.window.ticks());
            devices.keyboard.read();
            const end = player.pass(&devices.keyboard, devices.mouse.buttons.right, platform.window.nanoseconds()) catch |err| end: {
                std.log.warn("the movie {s} stops short: {s}", .{ name, @errorName(err) });
                break :end .finished;
            };
            if (end) |how| return how;
            const pixels = movies.presenter.size();
            if (movies.scripts) |scripts| scripts.screenFrame(pixels, null);
            var shown: Shown = .{ .movies = movies, .player = player, .name = name, .window = pixels };
            try movies.presenter.present(shown.overlay());
            movies.pace();
        }
    }

    /// Holds the loop to the frames a second the settings ask for, where the display does not.
    pub fn pace(movies: *Movies) void {
        if (movies.pacing.rate(movies.presenter.window.*)) |rate| movies.pacer.wait(rate);
    }

    /// A frame's overlay: the movie's frame, over the cleared frame, and what the scripts drew.
    const Shown = struct {
        movies: *Movies,
        player: *movie.Player,
        name: []const u8,
        window: [2]u32,

        fn overlay(shown: *Shown) srcore.Overlay {
            return .{ .context = shown, .draw = draw };
        }

        fn draw(context: *anyopaque) Allocator.Error!void {
            const shown: *Shown = @ptrCast(@alignCast(context));
            const target = shown.movies.presenter.gpu.interface();
            shown.player.draw(target, shown.window, shown.movies.size);
            try shown.drawSubtitle(target);
            if (shown.movies.scripts) |scripts| try scripts.drawUi(target);
        }

        /// Draws the subtitle a mod gives for the movie's current frame along the bottom of the
        /// screen (`game.language.text_files.Subtitles.cue`).
        fn drawSubtitle(shown: *Shown, target: engine.surrender.srd3d.device.Device) Allocator.Error!void {
            const with = shown.movies.subtitles orelse return;
            const at = shown.player.bink.shownAt() / std.time.ns_per_ms;
            const words = game.language.text_files.subtitles.cue(shown.name, at) orelse return;
            const on: game.interface.canvas.Canvas = .{ .gpa = shown.movies.gpa, .target = target, .window = shown.window, .fonts = with.fonts, .strings = with.strings };
            try on.subtitle(words);
        }
    };

    /// Before mission `mission`, which `WinMain` flies: the hangar's movie, the next of `hangar`'s,
    /// from its disc, which the game opens for it (`0x004ABD40`). False where the window was closed
    /// meanwhile.
    pub fn launch(movies: *Movies, hangar: *movie.Hangar, mission: u16) !bool {
        const next = hangar.next(mission);
        movies.disc.open(next.disc);
        return try movies.play(next.name, .cleared_from_disc) != null;
    }

    /// The movie a step that scripts can hook chose (`game.xtrabits.movie.Name`), where it chose
    /// one, on a cleared screen: a mod's, or one of the discs' archives'. Where the archive open
    /// doesn't hold it, the other disc's opens for it, and the one open before opens again after
    /// it. False where the window was closed meanwhile.
    pub fn playChosen(movies: *Movies, chosen: ?movie.Name) !bool {
        const held = chosen orelse return true;
        const name = std.mem.sliceTo(&held, 0);
        const before = movies.disc.number;
        defer if (movies.disc.number != before) {
            if (before) |number| movies.disc.open(number) else movies.disc.close();
        };
        if (!movies.disc.has(name)) for (std.enums.values(game.interface.disc.Number)) |number| {
            if (number == before) continue;
            movies.disc.open(number);
            if (movies.disc.has(name)) break;
        };
        return try movies.play(name, .cleared_from_disc) != null;
    }

    /// In mission `mission`, Foster's last stand (`game.hud.fosters_last_stand_movie`), from the
    /// disc's archive open, with the game on `clock`, its sound and the radio's line (`line`) held
    /// still around it (`game.hud.MovieHold`). Opens the carrier's disc if the current archive
    /// lacks the movie. False if the window closes during playback.
    pub fn fostersLastStand(movies: *Movies, mission: u16, clock: *game.main.Clock, sound: *hog_snd.Sound, line: *game.cbox.Player) !bool {
        if (!movies.disc.has(game.hud.fosters_last_stand_movie)) movies.disc.open(game.interface.rooms.Carrier.of(mission).disc());
        const hold: game.hud.MovieHold = .begin(clock, sound, line);
        defer hold.end(clock, sound, line);
        return try movies.play(game.hud.fosters_last_stand_movie, .cleared_from_disc) != null;
    }

    /// After the mission: what `play_landing_movie` plays (`landing.landing`), the banks read from
    /// `resources` and played through `sound`. False where the window was closed meanwhile.
    pub fn land(movies: *Movies, what: landing.Landing, resources: *const game.bigfile.Hog, sound: *hog_snd.Sound) !bool {
        switch (what) {
            .touchdown => |touchdown| {
                var opened = movies.open(touchdown.movie, .landing);
                defer if (opened) |*player| player.close();
                // The bank's sound starts once the landing's movie is open, and the voices stop as
                // the landing ends (`sound_pause_all`).
                const bank: ?Bank = if (touchdown.bank) |name| .start(movies.gpa, resources, movies.codec, sound, name, hog_snd.loudest, hog_snd.once) else null;
                defer {
                    sound.pauseAll();
                    if (bank) |started| started.stop(movies.gpa, sound);
                }
                const landed: movie.End = if (opened) |*player| try movies.run(player, touchdown.movie) orelse return false else .finished;
                if (landed == .finished) if (touchdown.thread) |thread| {
                    _ = try movies.play(thread, .thread) orelse return false;
                };
            },
            .chapter => |chapter| {
                movies.disc.open(chapter.disc);
                _ = try movies.play(chapter.zoom, .cleared_from_disc) orelse return false;
                const news: ?Bank = .start(movies.gpa, resources, movies.codec, sound, landing.news_loop, landing.news_loop_volume, hog_snd.forever);
                defer if (news) |started| started.stop(movies.gpa, sound);
                _ = try movies.play(chapter.movie, .over_screen_from_disc) orelse return false;
                return movies.newsReports(chapter.reports.slice());
            },
        }
        return true;
    }

    /// The story's end (`ending_movies_play`, `ending.movies`), from the first disc's archive.
    /// False where the window was closed meanwhile.
    pub fn storyEnd(movies: *Movies, played: ending.Movies) !bool {
        movies.disc.open(ending.Movies.source);
        _ = try movies.play(ending.Movies.first, .cleared_from_disc) orelse return false;
        if (!try movies.newsReports(played.reports.slice())) return false;
        return movies.afterTransition(ending.Movies.last);
    }

    /// News reports, each after the news' transition (`afterTransition`). False where the window
    /// was closed meanwhile.
    fn newsReports(movies: *Movies, reports: []const []const u8) !bool {
        for (reports) |report| if (!try movies.afterTransition(report)) return false;
        return true;
    }

    /// The news' transition, then the movie `name`, both over the screen from the disc's archive
    /// open. False where the window was closed meanwhile.
    fn afterTransition(movies: *Movies, name: []const u8) !bool {
        _ = try movies.play(landing.news_transition, .over_screen_from_disc) orelse return false;
        return try movies.play(name, .over_screen_from_disc) != null;
    }
};

/// A bank of `resource.hog` whose first sound plays over the landing's movies, or a chapter's.
const Bank = struct {
    file: hog_snd.BankFile,
    voice: ?u8,

    /// Reads the bank `name` from `resources` (`hog_load`), with the sounds that mods replace
    /// decoded by `codec`, and plays its first sound through `sound` at `volume`, `loops` times,
    /// centred and at its own pitch (`sound_play`). Returns null if the bank can't be read.
    fn start(gpa: Allocator, resources: *const game.bigfile.Hog, codec: engine.bink.Codec, sound: *hog_snd.Sound, name: []const u8, volume: i32, loops: u32) ?Bank {
        const file = hog_snd.BankFile.read(gpa, resources, name, codec) orelse return null;
        return .{ .file = file, .voice = sound.play(file.bank, 0, volume, loops, hog_snd.centre, hog_snd.own_pitch) };
    }

    /// Ends its voice (`sound_voice_end`), then frees the bank.
    fn stop(bank: Bank, gpa: Allocator, sound: *hog_snd.Sound) void {
        if (bank.voice) |v| sound.endVoice(v);
        bank.file.deinit(gpa);
    }
};

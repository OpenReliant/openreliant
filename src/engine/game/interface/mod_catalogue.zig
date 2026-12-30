//! The GET MODS screen (`ModCatalogue`), opened by the GET MODS button of the mods screen. It lists
//! the mods of the catalogue on the web (`bigfile.catalogue`), read from the repositories that
//! `starlancer.ini` names, in a list like the mods screen's, grouped by top category (SHIPS,
//! MISSIONS, ...) under headings that fold and unfold, with the chosen mod's thumbnail, version,
//! author, category, repository, size and description in the panel next to it. INSTALL downloads
//! the chosen mod's archive into the `mods` folder, checks it against the catalogue's digest and
//! records in `starlancer.ini` which repository it came from, showing the progress in the panel.
//! UPDATE does the same for a mod that is installed in an older version. RELOAD reads the
//! repositories again. The indexes and the downloads run on other threads, so the screen keeps
//! running while they come in. The repositories are read one after another, and one download
//! runs at a time: INSTALL and RELOAD wait for it. While the chosen mod downloads, the INSTALL
//! button reads CANCEL and stops the download, which deletes its part file; the panel says
//! CANCELING until the download's thread has stopped. Leaving the screen lets a download go on.
//!
//! The screen uses the mods screen's layout and shapes: the framed list with its arrows, the
//! panel, and the settings screen's buttons. OK goes back to the mods screen, which rereads the
//! `mods` folder if a mod was installed. MAIN MENU leaves. A mod that needs a newer OpenReliant is
//! listed in red and can't be installed, and a folder mod of the same name, copied in by hand, is
//! left as it is: the loader would load both it and the archive.
//!
//! The mods screen uses the catalogue too, to say which of its mods have an update: as it opens,
//! with CHECK FOR UPDATES on, it has this screen read the repositories in the background
//! (`readInBackground`, `continueReading`), and asks it which version the catalogue offers for
//! each mod (`updateFor`). The catalogue read once serves both screens until RELOAD.
//!
//! **Improvement:** the original has no mods, and never reads the web.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const input = @import("../../input.zig");
const profile = @import("../../profile.zig");
const bigfile = @import("../bigfile.zig");
const checksums = @import("../../../formats/checksums.zig");
const catalogue = bigfile.catalogue;
const Repositories = catalogue.Repositories;
const Order = bigfile.mods.Order;
const hog = @import("../../../formats/hog.zig");
const hud = @import("../hud.zig");
const canvas_module = @import("canvas.zig");
const language = @import("../language.zig");
const Canvas = canvas_module.Canvas;
const Pointer = canvas_module.Pointer;
const Arrow = canvas_module.Arrow;
const settings = @import("settings.zig");
const skin = @import("skin.zig");
const ui = @import("../../ui.zig");
const mod_manager = @import("mod_manager.zig");
const mod_options = @import("mod_options.zig");

/// The screen's own text, by the names a translation replaces it by.
pub const named = struct {
    pub const choose: ui.text.Ref = .of("mods.choose", "CHOOSE A MOD");
    pub const reading: ui.text.Ref = .of("mods.get.reading", "READING THE CATALOG");
    pub const unreadable: ui.text.Ref = .of("mods.get.unreadable", "CAN'T READ THE CATALOG");
    pub const empty: ui.text.Ref = .of("mods.get.empty", "THE CATALOG OFFERS NO MODS");
    pub const title: ui.text.Ref = .of("mods.get.title", "GET MODS");
    pub const install: ui.text.Ref = .of("mods.install", "INSTALL");
    pub const update: ui.text.Ref = .of("mods.update", "UPDATE");
    pub const cancel: ui.text.Ref = .of("mods.cancel", "CANCEL");
    pub const reload: ui.text.Ref = .of("mods.reload", "RELOAD");
    /// The heading of the mods that have no category.
    pub const other: ui.text.Ref = .of("mods.get.other", "OTHER MODS");
    /// The panel's facts about a mod: `{1}` is its category, its repository, the version of
    /// OpenReliant it needs and its size. Its version and author are the mods screen's.
    pub const in: ui.text.Ref = .of("mods.get.in", "IN {1}");
    pub const from: ui.text.Ref = .of("mods.get.from", "FROM {1}");
    pub const needs: ui.text.Ref = .of("mods.get.needs", "NEEDS OPENRELIANT {1}");
    pub const size: ui.text.Ref = .of("mods.get.size", "SIZE {1}");
    /// A download: `{1}` is how much of it is done, as a percentage.
    pub const canceling: ui.text.Ref = .of("mods.get.canceling", "CANCELING");
    pub const downloading: ui.text.Ref = .of("mods.get.downloading", "DOWNLOADING");
    pub const downloading_part: ui.text.Ref = .of("mods.get.downloading_part", "DOWNLOADING {1}%");
    pub const installed_restart: ui.text.Ref = .of("mods.get.installed_restart", "INSTALLED: RESTART TO APPLY");
    /// An installed mod: `{1}` is the version installed and `{2}` the catalogue's newer one. BY
    /// HAND is for an install the settings file doesn't record, and AS A FOLDER for a folder mod,
    /// which INSTALL leaves alone.
    pub const installed: ui.text.Ref = .of("mods.get.installed", "INSTALLED");
    pub const installed_by_hand: ui.text.Ref = .of("mods.get.installed_by_hand", "INSTALLED BY HAND");
    pub const installed_version: ui.text.Ref = .of("mods.get.installed_version", "INSTALLED {1}");
    pub const installed_version_by_hand: ui.text.Ref = .of("mods.get.installed_version_by_hand", "INSTALLED {1} BY HAND");
    pub const installed_update: ui.text.Ref = .of("mods.get.installed_update", "INSTALLED {1}, UPDATE TO {2}");
    pub const installed_update_by_hand: ui.text.Ref = .of("mods.get.installed_update_by_hand", "INSTALLED {1} BY HAND, UPDATE TO {2}");
    pub const folder: ui.text.Ref = .of("mods.get.folder", "INSTALLED BY HAND AS A FOLDER: INSTALL WON'T REPLACE IT");
    pub const folder_version: ui.text.Ref = .of("mods.get.folder_version", "INSTALLED {1} BY HAND AS A FOLDER: INSTALL WON'T REPLACE IT");
    /// A repository that can't be read: `{1}` is its name and `{2}` why.
    pub const cant_read: ui.text.Ref = .of("mods.get.cant_read", "CAN'T READ {1}: {2}");
};

/// Why a download failed, as the screen says it: the text `mods.failure.` and the failure's name,
/// with the catalogue's own words as its English.
pub const failure_text: [std.enums.values(catalogue.Failure).len]ui.text.Ref = blk: {
    var refs: [std.enums.values(catalogue.Failure).len]ui.text.Ref = undefined;
    for (std.enums.values(catalogue.Failure), &refs) |failure, *ref| ref.* = .of("mods.failure." ++ @tagName(failure), failure.words());
    break :blk refs;
};

fn failureRef(failure: catalogue.Failure) ui.text.Ref {
    return failure_text[std.mem.findScalar(catalogue.Failure, std.enums.values(catalogue.Failure), failure).?];
}

const Entry = catalogue.Entry;
const Mod = bigfile.mods.Mod;

const log = std.log.scoped(.interface);

/// The most rows the list holds, as on the mods screen, and the most mods it lists. Each mod takes
/// a row and each group a heading row, so at most half the rows are mods.
const capacity = std.math.maxInt(u8);
const most_mods = capacity / 2;

/// How far a mod's name is indented under its group's heading.
const indent = 14;

/// What a heading starts with: `+` while the group is folded, `-` while it is open.
const folded_mark = "+ ";
const open_mark = "- ";

/// What separates the folders of a category's path when the screen writes it, as in
/// `SHIPS / FIGHTERS / ALLIANCE`.
const path_separator = " / ";

/// The list and the panel, in the same places as the mods screen's, and laid out as it is on a
/// large window (`Layout`).
const Layout = mod_manager.Layout;
const arrows = mod_manager.arrows;
const shown_rows = mod_manager.shown_rows;
const row_spacing = mod_manager.row_spacing;
/// How far before the list's arrows a row's text ends.
const name_margin = 8;
const details_inside = mod_manager.details_inside;
const name_buffer = mod_manager.name_buffer;

/// The title, where the settings screen has its tabs.
const title: ui.sheet.Label = .{ .ref = named.title, .at = .{ 320, settings.title_y }, .alignment = .centre, .font = .large, .colour = .bright };

/// The notes the list shows in its middle while the catalogue downloads, when it can't be read,
/// and when it is empty. The reason the catalogue can't be read goes a row below. Words
/// OpenReliant adds to the screens use American spelling.
/// The note the panel shows in its middle when no mod is chosen.
/// The gap under the chosen mod's thumbnail, the same as the mods screen's.
const thumbnail_gap = mod_manager.thumbnail_gap;

/// The progress bar at the bottom of the panel: its height, and the gap between its frame and its
/// fill.
const bar_height = 8;
const bar_inside = 2;

/// The buttons, in the settings screen's places: INSTALL (or UPDATE, or CANCEL while the chosen
/// mod downloads) where RESET DEFAULTS is, and RELOAD where CANCEL CHANGES is.
pub const Button = enum {
    ok,
    leave,
    install,
    reload,

    fn settingsButton(button: Button) settings.Button {
        return switch (button) {
            .ok => .ok,
            .leave => .leave,
            .install => .reset_defaults,
            .reload => .cancel_changes,
        };
    }

    fn rect(button: Button) ui.layout.Area {
        return button.settingsButton().rect();
    }

    fn shown(button: Button, action: Action) ui.sheet.Item {
        return switch (button) {
            .install => button.settingsButton().labelled(switch (action) {
                .install, .none => named.install,
                .update => named.update,
                .cancel => named.cancel,
            }),
            .reload => button.settingsButton().labelled(named.reload),
            .ok, .leave => button.settingsButton().shown(.game_options),
        };
    }
};

/// What the INSTALL button does for the chosen mod: install it, update an older copy, cancel its
/// download, or nothing.
const Action = enum { install, update, cancel, none };

/// Whether a mod of the catalogue is in the `mods` folder.
const Status = union(enum) {
    /// Not in the folder.
    absent,
    installed: Installed,
};

/// A mod of the catalogue that is in the `mods` folder.
const Installed = struct {
    /// Its version as its manifest writes it; null when the manifest gives none.
    version: ?[]const u8,
    /// Whether it is a folder mod, which was copied in by hand. INSTALL and UPDATE leave it alone,
    /// since the loader would load both it and the archive.
    folder: bool,
    /// The repository GET MODS installed it from, as the settings file records it; null for a mod
    /// copied in by hand.
    repository: ?[]const u8,
};

/// A repository that couldn't be read: its name, copied with `gpa`, and why.
const Failed = struct { gpa: Allocator, name: []u8, failure: catalogue.Failure };

/// What the pointer finds on the screen.
pub const Item = union(enum) {
    button: Button,
    scroll: Arrow,
    /// A mod's name, which selects the mod, by its index in the catalogue.
    choose: u8,
    /// A group's heading, which folds or unfolds the group, by its index in `groups`.
    fold: u8,
};

/// A row of the list: a group's heading, by its index in `groups`, or a mod's name, by its index
/// in the catalogue.
const Row = union(enum) {
    heading: u8,
    mod: u8,
};

/// The mod whose thumbnail is downloading: its id, copied with `gpa`.
const ThumbnailOf = struct { gpa: Allocator, id: []u8 };

/// What one pass of the screen reads and changes.
pub const Context = struct {
    focus: ?input.navigation.Focus = null,
    pointer: Pointer,
    keyboard: *input.Keyboard,
    /// `starlancer.ini`, which names the repositories to read, gives the order of the installed
    /// mods, and records the ones GET MODS installed.
    settings_file: *profile.File,
    /// The timer's ticks (`game_ticks`), used to scroll the list while an arrow is held.
    ticks: u32,
    /// The loaded mods, and how to reread them.
    source: mod_manager.Source,
    /// The window's size in pixels, which the screen is laid out for (`Layout.forWindow`).
    window: [2]u32 = canvas_module.size,
};

/// How the screen ends.
pub const Leave = union(enum) {
    /// OK or Escape: back to the mods screen. `installed` says whether a mod was installed since the
    /// mods screen was left, so it rereads the `mods` folder.
    mods: struct { installed: bool },
    /// MAIN MENU.
    main_menu,
};

/// The screen's state.
pub const ModCatalogue = struct {
    /// The download of the repositories' indexes, one after another: the index of the repository
    /// being read, by its place in the settings file's list, and the catalogue the indexes are
    /// gathered into. Null while nothing is read.
    fetch: catalogue.Fetch = .{},
    reading: ?usize = null,
    gathering: ?catalogue.Catalogue = null,
    /// The catalogue once every repository has been read. It is kept while the screen is left and
    /// opened again, until RELOAD.
    loaded: ?catalogue.Catalogue = null,
    /// The last repository that couldn't be read, and why; shown with the list.
    failed: ?Failed = null,
    /// The selected mod, by its index in the catalogue; the panel shows it.
    chosen: ?u8 = null,
    /// The rows of the list: a heading for each group, then the mods in it unless the group is
    /// folded. A group is a top category, the first folder of the mods' category paths, such as
    /// `ships`. The groups are in the order of their names, and the mods in the order of their
    /// full paths and then of their names. Rebuilt when the catalogue arrives and when a group is
    /// folded or unfolded.
    rows: [capacity]Row = undefined,
    row_count: u8 = 0,
    /// The groups' names, in the order of the headings, and which groups are folded.
    groups: [capacity][]const u8 = undefined,
    group_count: u8 = 0,
    folded: std.StaticBitSet(capacity) = .empty,
    list: ui.list.Held = skin.list(0, shown_rows, 0),
    /// The item under the pointer, highlighted while the button is up.
    lit: ?Item = null,
    focused_row: ?u8 = null,
    /// Whether the button press that selected an item is still held. Nothing else is selected until
    /// it is released.
    held: bool = false,
    /// The download of the mod being installed, and the mod's index in the catalogue. The
    /// catalogue can't be reloaded while it runs, so the index stays valid.
    install: catalogue.Install = .{},
    installing: ?u8 = null,
    /// The result of the last install, shown in the panel of its mod: the mod's id and, if it
    /// failed, why.
    outcome: ?struct { gpa: Allocator, id: []u8, failure: ?catalogue.Failure } = null,
    /// Whether a mod was installed since the mods screen was left. The mods screen then rereads the
    /// `mods` folder.
    installed_any: bool = false,
    /// The mods in the `mods` folder, read when the screen opens and after each install, and what
    /// the settings file said of them then. They say which catalogue mods are installed, in which
    /// version, and from which repository.
    present: ?struct { gpa: Allocator, mods: bigfile.Mods, order: Order } = null,
    /// The thumbnails downloaded so far, by mod id, the download in progress, and the id of the
    /// mod it is for.
    thumbnails: mod_manager.Thumbnails = .{},
    thumbnail_fetch: catalogue.Fetch = .{},
    thumbnail_of: ?ThumbnailOf = null,
    /// The OpenReliant version that runs, as the last pass gave it, which says whether a mod needs
    /// a newer one. Null until the screen is entered, or when the version isn't known.
    running: ?std.SemanticVersion = null,

    /// Opens the screen: reads the `mods` folder, and starts reading the repositories if the
    /// catalogue hasn't been read yet.
    pub fn enter(screen: *ModCatalogue, context: Context) void {
        const source = context.source;
        screen.running = source.version;
        screen.lit = null;
        screen.focused_row = null;
        screen.held = false;
        screen.installed_any = false;
        screen.makeRows();
        screen.list = skin.list(screen.row_count, Layout.forWindow(context.window).shown_rows, context.ticks);
        if (screen.chosen == null) screen.chosen = screen.firstMod();
        screen.scan(context);
        if (screen.loaded == null and screen.reading == null) screen.startReading(context);
    }

    /// Frees everything the screen holds, when the front end closes. The downloads are let go of
    /// without waiting for them, and end on their own threads (`web.Download.abandon`).
    pub fn deinit(screen: *ModCatalogue) void {
        screen.fetch.deinit();
        screen.thumbnail_fetch.deinit();
        screen.install.deinit();
        if (screen.gathering) |*gathering| gathering.deinit();
        screen.gathering = null;
        screen.reading = null;
        if (screen.loaded) |*loaded| loaded.deinit();
        screen.loaded = null;
        screen.forgetFailure();
        screen.forgetOutcome();
        if (screen.thumbnail_of) |pending| pending.gpa.free(pending.id);
        screen.thumbnail_of = null;
        screen.thumbnails.deinit();
        if (screen.present) |*present| present.mods.close(present.gpa);
        screen.present = null;
    }

    /// The catalogue's mods, at most `most_mods` of them.
    fn entries(screen: ModCatalogue) []const Entry {
        const loaded = screen.loaded orelse return &.{};
        const all = loaded.entries();
        return all[0..@min(all.len, most_mods)];
    }

    fn count(screen: ModCatalogue) u8 {
        return @intCast(screen.entries().len);
    }

    /// Makes the rows and the groups from the catalogue's mods: the mods sorted by their category's
    /// path and then by their name, a heading row where the top category changes, and the mods'
    /// rows after it unless the group is folded. Mods without a category come last, under
    /// `named.other`.
    fn makeRows(screen: *ModCatalogue) void {
        const all = screen.entries();
        var order: [most_mods]u8 = undefined;
        for (order[0..all.len], 0..) |*at, index| at.* = @intCast(index);
        std.mem.sort(u8, order[0..all.len], all, entryBefore);
        screen.focused_row = null;
        screen.row_count = 0;
        screen.group_count = 0;
        var current: ?u8 = null;
        for (order[0..all.len]) |index| {
            const group = groupOf(all[index]);
            if (current == null or !std.ascii.eqlIgnoreCase(screen.groups[current.?], group)) {
                screen.groups[screen.group_count] = group;
                current = screen.group_count;
                screen.group_count += 1;
                screen.rows[screen.row_count] = .{ .heading = current.? };
                screen.row_count += 1;
            }
            if (screen.folded.isSet(current.?)) continue;
            screen.rows[screen.row_count] = .{ .mod = index };
            screen.row_count += 1;
        }
    }

    /// The group of `entry`: the first folder of its category's path, such as `ships` for
    /// `ships/fighters/alliance`; empty without a category.
    fn groupOf(entry: Entry) []const u8 {
        const path = entry.category orelse "";
        return path[0 .. std.mem.findScalar(u8, path, '/') orelse path.len];
    }

    /// Whether the mod `a` is listed before the mod `b`: by their categories' paths, a mod without
    /// a category last, then by their names, ignoring case.
    fn entryBefore(all: []const Entry, a: u8, b: u8) bool {
        const path_a = all[a].category orelse "";
        const path_b = all[b].category orelse "";
        if ((path_a.len == 0) != (path_b.len == 0)) return path_b.len == 0;
        return switch (std.ascii.orderIgnoreCase(path_a, path_b)) {
            .lt => true,
            .gt => false,
            .eq => std.ascii.lessThanIgnoreCase(all[a].title(), all[b].title()),
        };
    }

    /// The first mod in the list's order, if there is one.
    fn firstMod(screen: ModCatalogue) ?u8 {
        for (screen.rows[0..screen.row_count]) |row| switch (row) {
            .mod => |index| return index,
            .heading => {},
        };
        return null;
    }

    /// Folds the group if it is open, or unfolds it, and remakes the rows. The list keeps its scroll
    /// position, moved up if fewer rows are left.
    fn fold(screen: *ModCatalogue, group: u8) void {
        screen.folded.toggle(group);
        screen.makeRows();
        screen.list.rows.count = screen.row_count;
        const shown = screen.list.rows.shown;
        if (screen.list.rows.first + shown > screen.row_count) screen.list.rows.first = screen.row_count -| shown;
    }

    /// A group's heading, written into `buffer`: its mark, then its name in capitals, such as
    /// `- SHIPS`, or `- OTHER MODS` in `source`'s words for the mods without a category.
    fn headingOf(screen: ModCatalogue, source: ui.text.Source, buffer: *[name_buffer]u8, group: u8) []const u8 {
        var writer: Io.Writer = .fixed(buffer);
        writer.writeAll(if (screen.folded.isSet(group)) folded_mark else open_mark) catch {};
        const name = screen.groups[group];
        writePath(&writer, if (name.len == 0) source.words(named.other) else name);
        return writer.buffered();
    }

    /// Starts reading the repositories for the mods screen, while this screen isn't shown, unless
    /// the catalogue is read already or being read. The mods screen then calls `continueReading`
    /// each pass, as this screen's own passes do.
    pub fn readInBackground(screen: *ModCatalogue, context: Context) void {
        screen.running = context.source.version;
        if (screen.loaded == null and screen.reading == null) screen.startReading(context);
    }

    /// Starts reading the repositories the settings file names, the first one first (`readNext`),
    /// into a new catalogue. Without a repository, nothing is read: GET MODS is hidden then.
    fn startReading(screen: *ModCatalogue, context: Context) void {
        if (!Repositories.of(context.settings_file.profile).any()) return;
        screen.forgetFailure();
        if (screen.gathering) |*gathering| gathering.deinit();
        screen.gathering = .init(context.source.gpa);
        screen.reading = 0;
        screen.readNext(context);
    }

    /// Starts downloading the index of the repository being read, skipping one whose download
    /// can't start, or, past the last repository, lists the catalogue gathered so far.
    fn readNext(screen: *ModCatalogue, context: Context) void {
        const source = context.source;
        while (screen.reading) |index| {
            const repository = Repositories.of(context.settings_file.profile).at(index) orelse break;
            screen.fetch.start(source.gpa, .{ .url = repository.url, .most_bytes = catalogue.most_index_bytes, .loopback = .of(repository.url) }) catch |err| {
                log.warn("{s}: the catalogue can't be read: {s}", .{ repository.name, @errorName(err) });
                screen.recordFailure(source.gpa, repository.name, catalogue.Failure.ofStart(err));
                screen.reading = index + 1;
                continue;
            };
            return;
        }
        screen.finishReading(context);
    }

    /// Lists the catalogue gathered from every repository, in place of the one listed before.
    fn finishReading(screen: *ModCatalogue, context: Context) void {
        screen.reading = null;
        const gathered = screen.gathering orelse return;
        screen.gathering = null;
        if (screen.loaded) |*old| old.deinit();
        screen.loaded = gathered;
        // A highlighted Install belonged to the previous listing.
        screen.lit = null;
        screen.folded = .empty;
        screen.makeRows();
        screen.list = skin.list(screen.row_count, Layout.forWindow(context.window).shown_rows, context.ticks);
        screen.chosen = screen.firstMod();
        const listed = gathered.entries().len;
        log.info("the catalogue lists {d} mods", .{listed});
        if (listed > most_mods) log.warn("the GET MODS screen lists {d} mods; the rest are left out", .{most_mods});
    }

    /// Keeps the repository `name` as the one that couldn't be read, and why. A copy of the name
    /// that can't be made is logged and left out.
    fn recordFailure(screen: *ModCatalogue, gpa: Allocator, name: []const u8, failure: catalogue.Failure) void {
        screen.forgetFailure();
        const copied = gpa.dupe(u8, name) catch {
            log.warn("the failure to read {s} can't be kept for the screen: out of memory", .{name});
            return;
        };
        screen.failed = .{ .gpa = gpa, .name = copied, .failure = failure };
    }

    fn forgetFailure(screen: *ModCatalogue) void {
        if (screen.failed) |failed| failed.gpa.free(failed.name);
        screen.failed = null;
    }

    /// Reads the `mods` folder, to know which mods are installed. The OpenReliant version isn't
    /// checked: every mod found counts as installed, whichever list it lands in.
    fn scan(screen: *ModCatalogue, context: Context) void {
        const source = context.source;
        const order: Order = .{ .profile = context.settings_file.profile };
        const found: bigfile.Mods = bigfile.Mods.installed(source.gpa, source.io, source.game, null, order) catch |err| {
            log.warn("the mods folder can't be read: {s}", .{@errorName(err)});
            return;
        };
        if (screen.present) |*present| present.mods.close(present.gpa);
        screen.present = .{ .gpa = source.gpa, .mods = found, .order = order };
    }

    /// Whether the mod `entry` is in the `mods` folder, in which version, as a folder or an
    /// archive, and from which repository GET MODS installed it.
    fn statusOf(screen: ModCatalogue, entry: Entry) Status {
        const present = screen.present orelse return .absent;
        for ([_][]const Mod{ present.mods.list, present.mods.off, present.mods.damaged, present.mods.unmet }) |each| for (each) |mod| {
            if (!std.ascii.eqlIgnoreCase(mod.qualifier(), entry.id)) continue;
            return .{ .installed = .{ .version = mod.about(.version), .folder = mod.source == .folder, .repository = present.order.installedFrom(mod.name) } };
        };
        return .absent;
    }

    /// What the INSTALL button does for the mod at `index` in the catalogue. While a download runs,
    /// it cancels the download if it is this mod's and hasn't been cancelled yet, and nothing
    /// otherwise. Nothing either when the mod needs a newer OpenReliant, when a folder mod of its
    /// name is installed, or when the installed version is the catalogue's or newer.
    fn actionFor(screen: ModCatalogue, index: u8) Action {
        if (screen.installing) |downloading| return if (downloading == index and !screen.install.cancelling()) .cancel else .none;
        const entry = screen.entries()[index];
        if (entry.needsLater(screen.running) != null) return .none;
        return switch (screen.statusOf(entry)) {
            .absent => .install,
            .installed => |installed| if (installed.folder) .none else offeredFor(entry, installed.version),
        };
    }

    /// What INSTALL does for the catalogue's `entry` where the mod is installed as an archive in the
    /// version `installed`: update it where the catalogue's version is newer, install it again where
    /// either version can't be read, and nothing otherwise.
    fn offeredFor(entry: Entry, installed: ?[]const u8) Action {
        const have = bigfile.mods.parseVersion(installed orelse return .install) orelse return .install;
        const offered = entry.semantic() orelse return .install;
        return if (offered.order(have) == .gt) .update else .none;
    }

    /// The version the catalogue offers for `mod`, a mod in the `mods` folder, where UPDATE would
    /// install it: the catalogue lists the mod's id in a newer version that this OpenReliant can
    /// run, and the mod is an archive, not a folder copied in by hand. Null otherwise, and until
    /// the catalogue is read. The mods screen shows it.
    pub fn updateFor(screen: ModCatalogue, mod: *const Mod) ?[]const u8 {
        if (mod.source == .folder) return null;
        for (screen.entries()) |entry| {
            if (!std.ascii.eqlIgnoreCase(entry.id, mod.qualifier())) continue;
            if (entry.needsLater(screen.running) != null) return null;
            return if (offeredFor(entry, mod.about(.version)) == .update) entry.version else null;
        }
        return null;
    }

    /// Chooses the mod whose id is `qualifier`, unfolding its group and scrolling the list to it,
    /// where the catalogue lists it; otherwise the choice stays. The mods screen asks for the mod
    /// it had chosen as GET MODS opens.
    pub fn chooseMod(screen: *ModCatalogue, qualifier: []const u8) void {
        const index: u8 = for (screen.entries(), 0..) |entry, index| {
            if (std.ascii.eqlIgnoreCase(entry.id, qualifier)) break @intCast(index);
        } else return;
        screen.chosen = index;
        const group = groupOf(screen.entries()[index]);
        for (screen.groups[0..screen.group_count], 0..) |name, at| {
            if (std.ascii.eqlIgnoreCase(name, group)) screen.folded.unset(at);
        }
        screen.makeRows();
        screen.list.rows.count = screen.row_count;
        const row: u8 = for (screen.rows[0..screen.row_count], 0..) |row, at| {
            if (row == .mod and row.mod == index) break @intCast(at);
        } else return;
        screen.list.rows.reveal(row);
    }

    /// What INSTALL does for the selected mod; nothing when no mod is selected.
    fn action(screen: ModCatalogue) Action {
        const index = screen.chosen orelse return .none;
        return screen.actionFor(index);
    }

    /// Whether RELOAD can read the repositories again: not while they are being read, and not
    /// while a mod downloads, since the download's mod is known by its place in the catalogue.
    fn canReload(screen: ModCatalogue) bool {
        return screen.installing == null and screen.reading == null;
    }

    fn update(screen: *ModCatalogue, context: Context) void {
        screen.running = context.source.version;
        screen.continueReading(context);
        screen.takeInstall(context);
    }

    pub fn presentMenu(screen: *ModCatalogue, p: *input.menu.Panel, context: Context, source: ui.text.Source) ?Leave {
        screen.update(context);
        const note = if (screen.reading != null)
            "Loading mods..."
        else if (screen.failed != null)
            "Repository could not be read"
        else if (screen.row_count == 0)
            "No mods found"
        else
            "";
        p.begin("catalogue", "Get Mods", note);
        var key: [input.menu.id_room]u8 = undefined;
        for (screen.rows[0..screen.row_count]) |row| switch (row) {
            .heading => |group| {
                const id = std.mem.print(&key, "category-{d}", .{group}) catch unreachable;
                const category = screen.groups[group];
                _ = p.row(id, if (category.len == 0) source.words(named.other) else category, "", "", .heading);
            },
            .mod => |idx| {
                const entry = screen.entries()[idx];
                const id = std.mem.print(&key, "entry-{s}", .{entry.id}) catch unreachable;
                var buf: [name_buffer]u8 = undefined;
                const status = if (screen.statusLine(source, &buf, idx)) |line|
                    line.text
                else if (entry.version) |version|
                    std.mem.print(&buf, "Version {s}", .{version}) catch version
                else
                    "";
                if (p.row(id, entry.title(), status, entry.description orelse "", .action)) screen.chosen = idx;
                if (screen.chosen == idx) p.selection = @intCast(p.count);
            },
        };

        // Look up the current selection after applying the command. An older
        // request may have just finished for a different mod.
        screen.takeThumbnail(context.source, screen.chosen);
        const offer = screen.action();
        if (screen.chosen) |idx| {
            const entry = screen.entries()[idx];
            screen.publishThumbnail(p, entry, true);
            // A reload or a completed download can change the target or the
            // operation between the input frame and this pass.
            if (offer != .none) {
                const id = std.mem.print(&key, "offer-{t}-{s}", .{ offer, entry.id }) catch unreachable;
                const label = switch (offer) {
                    .install => "Install",
                    .update => "Update",
                    .cancel => "Cancel download",
                    .none => unreachable,
                };
                if (p.button(id, label, entry.title())) _ = screen.activate(.{ .button = .install }, context);
            }
        }
        if (offer == .none) _ = p.row("unavailable", "Install", "", "", .disabled);
        const reload_kind: input.menu.Kind = if (screen.canReload()) .action else .disabled;
        if (p.row("reload", "Reload", "", "Check for new mods and updates", reload_kind))
            _ = screen.activate(.{ .button = .reload }, context);
        if (p.button("back", "Back", "Return to mods") or p.back) return screen.activate(.{ .button = .ok }, context);
        if (p.button("main", "Main Menu", "Return to main menu")) return screen.activate(.{ .button = .leave }, context);
        return null;
    }

    /// One pass of the screen's loop. Collects the catalogue, the install and the thumbnail when their
    /// downloads finish, then handles the input. Returns how the screen ends, once it does.
    pub fn frame(screen: *ModCatalogue, context: Context) ?Leave {
        screen.update(context);
        screen.takeThumbnail(context.source, screen.chosen);
        if (context.keyboard.pressed(input.scan.escape, .none, true)) return .{ .mods = .{ .installed = screen.installed_any } };
        const layout: Layout = .forWindow(context.window);
        layout.fit(&screen.list);
        if (context.focus) |nav| {
            screen.held = false;
            if (nav.action == .back) return screen.activate(.{ .button = .ok }, context);
            return screen.activate(screen.navigate(nav) orelse return null, context);
        }
        screen.focused_row = null;
        var pointer = context.pointer;
        if (pointer.down and screen.held) pointer.down = false else screen.held = false;
        screen.list.scrollBy(pointer.wheel, canvas_module.heldArrow(context.keyboard), context.ticks);
        screen.lit = screen.itemIn(layout, pointer.at);
        if (!pointer.down) return null;
        const item = screen.lit orelse return null;
        screen.held = true;
        screen.lit = null;
        return screen.activate(item, context);
    }

    fn navigate(screen: *ModCatalogue, nav: input.navigation.Focus) ?Item {
        var actions: [std.enums.values(Button).len]Item = undefined;
        var length: usize = 0;
        for ([_]Button{ .install, .reload, .ok, .leave }) |button| {
            if (!screen.usable(button)) continue;
            actions[length] = .{ .button = button };
            length += 1;
        }
        if (nav.toolbar(Item, screen.lit, actions[0..length], screen.row_count != 0)) |item| {
            const activate_now = nav.action == .accept and std.meta.eql(screen.lit, @as(?Item, item));
            screen.lit = item;
            return if (activate_now) item else null;
        }
        screen.lit = null;
        if (screen.row_count == 0) return null;
        const rows = screen.rows[0..screen.row_count];
        const current = screen.focused_row orelse for (rows, 0..) |row, at| {
            if (row == .mod and row.mod == screen.chosen) break @as(u8, @intCast(at));
        } else 0;
        const at: u8 = if (nav.action == .up or nav.action == .down) @intCast(nav.index(current, rows.len)) else current;
        screen.focused_row = at;
        screen.list.rows.reveal(at);
        switch (rows[at]) {
            .heading => |group| {
                const heading = Item{ .fold = group };
                screen.lit = heading;
                if (nav.action == .accept) return heading;
            },
            .mod => |index| {
                screen.chosen = index;
                // Enter the action bar first. Selecting a row never downloads a file.
                if (nav.action == .accept) screen.lit = actions[0];
            },
        }
        return null;
    }

    fn activate(screen: *ModCatalogue, under: Item, context: Context) ?Leave {
        switch (under) {
            .button => |button| switch (button) {
                .ok => return .{ .mods = .{ .installed = screen.installed_any } },
                .leave => return .main_menu,
                .install => screen.pressInstall(context),
                .reload => screen.reload(context),
            },
            .scroll => |way| {
                screen.list.scrollHeld(way, context.ticks);
                screen.held = false;
            },
            .choose => |index| screen.chosen = index,
            .fold => |group| {
                const focused = screen.focused_row;
                screen.fold(group);
                screen.focused_row = focused;
            },
        }
        return null;
    }

    /// Once the index of the repository being read has downloaded, or has failed to, adds its mods
    /// to the catalogue being gathered, and goes on to the next repository. Nothing happens while
    /// no repository is being read. The mods screen calls it too, each pass, while it reads the
    /// catalogue in the background.
    pub fn continueReading(screen: *ModCatalogue, context: Context) void {
        const index = screen.reading orelse return;
        const gpa = context.source.gpa;
        switch (screen.fetch.state()) {
            // Only an install is ever cancelled.
            .idle, .running, .cancelled => return,
            .failed => {
                const name = if (Repositories.of(context.settings_file.profile).at(index)) |repository| repository.name else "";
                screen.recordFailure(gpa, name, screen.fetch.failure.?);
                screen.fetch.deinit();
            },
            .done => screen.gather(context, index),
        }
        screen.reading = index + 1;
        screen.readNext(context);
    }

    /// Adds the mods of the index that has downloaded, of the repository at `index` in the settings
    /// file's list, to the catalogue being gathered. The fetch is idle afterwards.
    fn gather(screen: *ModCatalogue, context: Context, index: usize) void {
        const gpa = context.source.gpa;
        const repository = Repositories.of(context.settings_file.profile).at(index) orelse catalogue.Repository{ .name = "", .url = "" };
        const bytes = screen.fetch.finish() orelse {
            screen.recordFailure(gpa, repository.name, .out_of_memory);
            return;
        };
        defer gpa.free(bytes);
        const gathering = &(screen.gathering orelse return);
        gathering.add(repository, bytes) catch |err| {
            log.warn("{s}: the catalogue can't be read: {s}", .{ repository.name, @errorName(err) });
            screen.recordFailure(gpa, repository.name, .of(err));
        };
    }

    /// RELOAD: reads the repositories again, when it can (`canReload`), and the thumbnails as
    /// their mods are chosen, so that one that couldn't be downloaded is tried again.
    fn reload(screen: *ModCatalogue, context: Context) void {
        if (!screen.canReload()) return;
        screen.scan(context);
        screen.thumbnails.listing += 1;
        screen.startReading(context);
    }

    /// The INSTALL button: starts downloading the selected mod (INSTALL, UPDATE), or stops its
    /// download (CANCEL), if there is something to do.
    fn pressInstall(screen: *ModCatalogue, context: Context) void {
        const index = screen.chosen orelse return;
        switch (screen.actionFor(index)) {
            .none => {},
            .cancel => screen.install.cancel(),
            .install, .update => screen.startInstall(context, index),
        }
    }

    /// Starts downloading the mod at `index` in the catalogue.
    fn startInstall(screen: *ModCatalogue, context: Context, index: u8) void {
        const source = context.source;
        const entry = screen.entries()[index];
        screen.forgetOutcome();
        screen.install.start(source.gpa, source.game, entry) catch |err| {
            log.warn("the mod {s} can't be installed: {s}", .{ entry.id, @errorName(err) });
            screen.recordOutcome(source.gpa, entry.id, catalogue.Failure.ofStart(err));
            return;
        };
        screen.installing = index;
    }

    /// Once the install is done or has failed, rereads the `mods` folder and keeps the result for the
    /// panel. Once a cancelled install has stopped, forgets it: the panel shows the mod as before.
    fn takeInstall(screen: *ModCatalogue, context: Context) void {
        const index = screen.installing orelse return;
        const failure: ?catalogue.Failure = switch (screen.install.state()) {
            .idle, .running => return,
            .done => null,
            .failed => screen.install.failure,
            .cancelled => {
                screen.install.finish();
                screen.installing = null;
                return;
            },
        };
        screen.install.finish();
        screen.installing = null;
        const entry = screen.entries()[index];
        if (failure == null) {
            screen.installed_any = true;
            recordInstalled(context, entry);
            screen.scan(context);
        }
        screen.forgetOutcome();
        screen.recordOutcome(context.source.gpa, entry.id, failure);
    }

    /// Records in the settings file that GET MODS installed `entry`, and from which repository, so
    /// that the loader checks the archive against its checksum file from now on
    /// (`bigfile.order.installed_section`). A record that can't be written is logged.
    fn recordInstalled(context: Context, entry: Entry) void {
        var buffer: [name_buffer]u8 = undefined;
        const archive = entry.archiveName(&buffer) catch return;
        Order.recordInstall(context.settings_file, archive, entry.repository) catch |err| {
            log.warn("{s}: the install isn't recorded in the settings file: {s}", .{ entry.id, @errorName(err) });
        };
    }

    /// Keeps the result of the install of the mod `id` for the panel; a copy that can't be made is
    /// logged and left out.
    fn recordOutcome(screen: *ModCatalogue, gpa: Allocator, id: []const u8, failure: ?catalogue.Failure) void {
        const copied = gpa.dupe(u8, id) catch {
            log.warn("the result of installing {s} can't be kept for the screen: out of memory", .{id});
            return;
        };
        screen.outcome = .{ .gpa = gpa, .id = copied, .failure = failure };
    }

    fn forgetOutcome(screen: *ModCatalogue) void {
        if (screen.outcome) |outcome| outcome.gpa.free(outcome.id);
        screen.outcome = null;
    }

    /// Borrow the catalogue image only if the installed mod has no local
    /// preview. Keep the browser selection intact. With update checks off,
    /// collect outstanding requests but do not start a background download.
    pub fn installedPreview(screen: *ModCatalogue, panel: *input.menu.Panel, context: mod_manager.Context, mod: *const Mod) void {
        if (panel.preview != null) return;
        const qualifier = mod.qualifier();
        for (screen.entries(), 0..) |entry, index| {
            if (!std.ascii.eqlIgnoreCase(entry.id, qualifier)) continue;
            const order: Order = .{ .profile = context.settings_file.profile };
            if (order.installedFrom(mod.name)) |repo| {
                if (!std.ascii.eqlIgnoreCase(entry.repository, repo)) return;
            }
            screen.takeThumbnail(context.source, if (context.update_check) @intCast(index) else null);
            screen.publishThumbnail(panel, entry, context.update_check);
            return;
        }
    }

    fn publishThumbnail(screen: *const ModCatalogue, panel: *input.menu.Panel, entry: Entry, can_fetch: bool) void {
        if (screen.thumbnails.kept(entry.id)) |kept| {
            panel.preview = kept.image;
        } else if (screen.thumbnail_of) |pending| {
            panel.preview_pending = entry.thumbnail != null and (can_fetch or std.mem.eql(u8, pending.id, entry.id));
        }
    }

    /// Collect the previous download before starting another. A null target
    /// only collects the result.
    fn takeThumbnail(screen: *ModCatalogue, source: mod_manager.Source, target: ?u8) void {
        const gpa = source.gpa;
        switch (screen.thumbnail_fetch.state()) {
            // Only an install is ever cancelled.
            .running, .cancelled => return,
            .idle => {},
            .done, .failed => screen.keepThumbnail(gpa),
        }
        const index = target orelse return;
        const entry = screen.entries()[index];
        const url = entry.thumbnail orelse return;
        if (screen.thumbnails.kept(entry.id) != null) return;
        const id = gpa.dupe(u8, entry.id) catch return;
        screen.thumbnail_fetch.start(gpa, .{ .url = url, .most_bytes = catalogue.most_thumbnail_bytes, .loopback = entry.loopback() }) catch |err| {
            log.warn("{s}: can't download the thumbnail: {s}", .{ entry.id, @errorName(err) });
            gpa.free(id);
            _ = screen.thumbnails.keep(gpa, entry.id, null);
            return;
        };
        screen.thumbnail_of = .{ .gpa = gpa, .id = id };
    }

    /// Keeps the thumbnail whose download has ended, decoded if it came, or none if it failed, so
    /// that it isn't downloaded again. The fetch is idle afterwards.
    fn keepThumbnail(screen: *ModCatalogue, gpa: Allocator) void {
        const bytes = screen.thumbnail_fetch.finish();
        if (bytes == null) screen.thumbnail_fetch.deinit();
        defer if (bytes) |downloaded| gpa.free(downloaded);
        const pending = screen.thumbnail_of orelse return;
        const id = pending.id;
        defer {
            pending.gpa.free(id);
            screen.thumbnail_of = null;
        }
        // A download that failed was logged by the fetch.
        const image = if (bytes) |downloaded| mod_manager.decodeThumbnail(gpa, downloaded, id) else null;
        _ = screen.thumbnails.keep(gpa, id, image);
    }

    /// The item under the pointer at `at` on the full size screen (`Layout.backdrop`).
    pub fn itemAt(screen: ModCatalogue, at: [2]i32) ?Item {
        return screen.itemIn(.backdrop, at);
    }

    /// The item under the pointer at `at` with the screen laid out as `layout`: a button, a list
    /// arrow, or a visible row, which is a mod's name or a group's heading. INSTALL is found only
    /// when it has something to do, and RELOAD only when it can reload. `at` is on the full size
    /// screen, where the buttons stand; the list is found on the layout's canvas.
    fn itemIn(screen: ModCatalogue, layout: Layout, at: [2]i32) ?Item {
        for (std.enums.values(Button)) |button| {
            if (!screen.usable(button)) continue;
            if (button.rect().holds(at)) return .{ .button = button };
        }
        const inside = layout.point(at);
        if (layout.arrows.itemAt(inside)) |arrow| return .{ .scroll = arrow };
        for (screen.list.rows.first..screen.list.rows.end(), 0..) |row, place| {
            if (!nameRect(layout, place).holds(inside)) continue;
            return switch (screen.rows[row]) {
                .mod => |index| .{ .choose = index },
                .heading => |group| .{ .fold = group },
            };
        }
        return null;
    }

    /// Whether `button` does something now: INSTALL when there is a mod to install or update, RELOAD
    /// when the catalogue can be read again, and the others always.
    fn usable(screen: ModCatalogue, button: Button) bool {
        return switch (button) {
            .install => screen.action() != .none,
            .reload => screen.canReload(),
            .ok, .leave => true,
        };
    }

    /// Draws the screen over the background: the title, the list, the panel, the buttons with the
    /// one under the pointer highlighted and the ones that do nothing dimmed, and OpenReliant's
    /// version. The pointer goes over it all, after what scripts draw
    /// (`canvas.Canvas.drawPointer`).
    pub fn draw(screen: ModCatalogue, canvas: Canvas, art: *hud.Art) canvas_module.Error!void {
        const layout: Layout = .forWindow(canvas.window);
        const inner = layout.inner(canvas);
        try skin.with(canvas, art, ui.sheet.Label.paint, title, .{ canvas.strings.source(), false });
        inner.frame(layout.list_frame);
        inner.frame(layout.details_frame);
        try screen.drawList(inner, layout, art);
        try screen.drawDetails(inner, layout);
        const doing = screen.action();
        for (std.enums.values(Button)) |button| {
            try skin.paintItem(canvas.dimmedUnless(screen.usable(button)), art, button.shown(doing), std.meta.eql(screen.lit, Item{ .button = button }));
        }
        try canvas.drawVersion();
    }

    /// Draws the visible rows: a group's heading in the large font, in blue, like the controls tab's
    /// headings, or a mod's name and version in the small font, indented. A mod that needs a newer
    /// OpenReliant is red, else the selected mod is white, a mod with an update available is gold,
    /// and an installed mod is dimmed. Then draws the arrows, with the one under the pointer
    /// highlighted.
    fn drawList(screen: ModCatalogue, canvas: Canvas, layout: Layout, art: *hud.Art) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        const surface = painter.surface();
        const middle = layout.listMiddle();
        const below: [2]i32 = .{ middle[0], middle[1] + row_spacing };
        if (screen.loaded == null) {
            if (screen.reading != null) {
                try surface.text(.small, middle, canvas.strings.source().words(named.reading), .plain, .centre);
            } else if (screen.failed) |failed| {
                try surface.text(.small, middle, canvas.strings.source().words(named.unreadable), .failure, .centre);
                try surface.text(.small, below, canvas.strings.source().words(failureRef(failed.failure)), .failure, .centre);
            }
        } else if (screen.count() == 0) {
            if (screen.failed) |failed| {
                try surface.text(.small, middle, canvas.strings.source().words(named.unreadable), .failure, .centre);
                try surface.text(.small, below, canvas.strings.source().words(failureRef(failed.failure)), .failure, .centre);
            } else {
                try surface.text(.small, middle, canvas.strings.source().words(named.empty), .plain, .centre);
            }
        } else if (screen.failed) |failed| {
            // The other repositories' mods are listed; the one that can't be read is named above.
            var note: [name_buffer]u8 = undefined;
            try surface.text(.small, layout.noteAt(), repositoryNote(canvas.strings.source(), &note, failed), .failure, .right);
        }
        for (screen.list.rows.first..screen.list.rows.end(), 0..) |row, place| {
            var name_text: [name_buffer]u8 = undefined;
            var encoded: [name_buffer]u8 = undefined;
            const lines: ui.draw.Lines = .{ .width = nameWidth(layout), .height = row_spacing, .most = 1 };
            switch (screen.rows[row]) {
                .heading => |group| {
                    const highlighted = std.meta.eql(screen.lit, Item{ .fold = group });
                    const heading = screen.headingOf(canvas.strings.source(), &name_text, group);
                    try surface.wrapped(.large, nameAt(layout, place), language.encodeOrKeep(&encoded, heading), if (highlighted) .bright else .plain, .left, lines);
                },
                .mod => |index| {
                    const entry = screen.entries()[index];
                    const is_chosen = screen.chosen == index;
                    const too_new = entry.needsLater(screen.running) != null;
                    const updatable = screen.actionFor(index) == .update;
                    const colour: ui.draw.Colour = if (too_new) .failure else if (is_chosen) .bright else if (updatable) .notice else .plain;
                    const bright = is_chosen or too_new or updatable or screen.statusOf(entry) == .absent;
                    const at = nameAt(layout, place);
                    try surface.dimmedUnless(bright).wrapped(.small, .{ at[0] + indent, at[1] }, language.encodeOrKeep(&encoded, nameOf(&name_text, entry)), colour, .left, lines);
                },
            }
        }
        const lit_arrow: ?Arrow = if (screen.lit) |lit| switch (lit) {
            .scroll => |arrow| arrow,
            .button, .choose, .fold => null,
        } else null;
        try skin.with(canvas, art, ui.widgets.ListArrows.paint, layout.arrows, .{lit_arrow});
    }

    /// Draws the panel: the selected mod's thumbnail if it has downloaded, its name, then its status
    /// line right under the name so that it stands out (installed and in which version, downloading,
    /// or the result of its install), then what the catalogue says about it (version, author,
    /// category, the OpenReliant it needs, size, description), and the progress bar at the bottom
    /// during a download.
    fn drawDetails(screen: ModCatalogue, canvas: Canvas, layout: Layout) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = null };
        const surface = painter.surface();
        const chosen = screen.chosen orelse return surface.text(.small, layout.detailsMiddle(), canvas.strings.source().words(named.choose), .plain, .centre);
        const entry = screen.entries()[chosen];
        const x = layout.details_frame.x + details_inside;
        var y = layout.details_frame.y + details_inside;
        if (screen.thumbnails.kept(entry.id)) |kept| if (kept.image) |picture| {
            const size = layout.thumbnailSize(picture);
            canvas.imageOver(picture, .{ x + @divTrunc(layout.details_lines.width - size[0], 2), y }, size);
            y += size[1] + thumbnail_gap;
        };
        var title_buffer: [name_buffer]u8 = undefined;
        try surface.wrapped(.small, .{ x, y }, language.encodeOrKeep(&title_buffer, entry.title()), .bright, .left, layout.details_lines);
        y += layout.details_lines.height;
        var status_buffer: [name_buffer]u8 = undefined;
        if (screen.statusLine(canvas.strings.source(), &status_buffer, chosen)) |line| {
            try surface.wrapped(.small, .{ x, y }, line.text, line.colour, .left, layout.note_lines);
            y += layout.note_lines.height * @as(i32, @intCast(surface.lineCount(.small, line.text, layout.note_lines)));
        }
        var size_buffer: [name_buffer]u8 = undefined;
        var category_buffer: [name_buffer]u8 = undefined;
        const too_new = entry.needsLater(screen.running) != null;
        const source = canvas.strings.source();
        const facts = [_]Fact{
            .{ .text = mod_manager.named.version, .value = entry.version, .colour = .plain },
            .{ .text = mod_manager.named.by, .value = entry.author, .colour = .plain },
            .{ .text = named.in, .value = if (entry.category) |path| pathText(&category_buffer, path) else null, .colour = .plain },
            .{ .text = named.from, .value = entry.repository, .colour = .plain },
            .{ .text = named.needs, .value = entry.openreliant, .colour = if (too_new) .failure else .plain },
            .{ .text = named.size, .value = sizeText(&size_buffer, entry.size), .colour = .plain },
        };
        for (facts) |fact| if (fact.value) |value| {
            var line_buffer: [name_buffer]u8 = undefined;
            var encoded: [name_buffer]u8 = undefined;
            const line = source.filled(&line_buffer, fact.text, &.{value});
            try surface.wrapped(.small, .{ x, y }, language.encodeOrKeep(&encoded, line), fact.colour, .left, layout.details_lines);
            y += layout.details_lines.height;
        };
        // The description takes the lines left above the bottom, or above the progress bar during
        // a download.
        const downloading = screen.installing == chosen;
        const bottom = if (downloading) barAt(layout)[1] - thumbnail_gap else layout.details_frame.y + layout.details_frame.height - details_inside;
        if (entry.description) |text| {
            var described: [mod_manager.description_buffer]u8 = undefined;
            const description = language.encodeOrKeep(&described, text);
            const room = @divTrunc(bottom - y, layout.details_lines.height);
            var shown = layout.description_lines;
            shown.most = @min(layout.description_lines.most, @as(usize, @intCast(@max(room, 1))));
            try surface.wrapped(.small, .{ x, y }, description, .plain, .left, shown);
        }
        if (downloading) bar(layout).paint(surface, screen.install.fraction());
    }

    /// The status line of the mod at `index` in the catalogue, written into `buffer`: the download's
    /// progress, or CANCELING once it is cancelled, the result of its install, that it needs a newer
    /// OpenReliant, that a folder mod of its name was installed by hand, or the installed version,
    /// BY HAND where the settings file doesn't record the install, and, if the catalogue's is
    /// newer, the update. Null when there is nothing to say. The versions are shown as the manifest
    /// and the catalogue write them.
    fn statusLine(screen: ModCatalogue, source: ui.text.Source, buffer: *[name_buffer]u8, index: u8) ?Note {
        const entry = screen.entries()[index];
        if (screen.installing == index) {
            if (screen.install.cancelling()) return .{ .text = source.words(named.canceling), .colour = .notice };
            const fraction = screen.install.fraction() orelse return .{ .text = source.words(named.downloading), .colour = .notice };
            var number: [8]u8 = undefined;
            const part = std.mem.print(&number, "{d}", .{@as(u32, @intFromFloat(fraction * 100))}) catch unreachable;
            return .{ .text = source.filled(buffer, named.downloading_part, &.{part}), .colour = .notice };
        }
        if (screen.outcome) |outcome| if (std.mem.eql(u8, outcome.id, entry.id)) {
            if (outcome.failure) |failure| return .{ .text = source.words(failureRef(failure)), .colour = .failure };
            return .{ .text = source.words(named.installed_restart), .colour = .notice };
        };
        if (entry.needsLater(screen.running) != null) {
            return .{ .text = source.filled(buffer, named.needs, &.{entry.openreliant.?}), .colour = .failure };
        }
        // Installed, in gold as the mods screen's RESTART TO APPLY note is, so that it stands out.
        return switch (screen.statusOf(entry)) {
            .absent => null,
            .installed => |installed| {
                if (installed.folder) {
                    const have = installed.version orelse return .{ .text = source.words(named.folder), .colour = .notice };
                    return .{ .text = source.filled(buffer, named.folder_version, &.{have}), .colour = .notice };
                }
                // An archive the settings file doesn't record was copied in by hand.
                const by_hand = installed.repository == null;
                const have = installed.version orelse return .{ .text = source.words(if (by_hand) named.installed_by_hand else named.installed), .colour = .notice };
                if (screen.actionFor(index) == .update) {
                    return .{ .text = source.filled(buffer, if (by_hand) named.installed_update_by_hand else named.installed_update, &.{ have, entry.version.? }), .colour = .notice };
                }
                return .{ .text = source.filled(buffer, if (by_hand) named.installed_version_by_hand else named.installed_version, &.{have}), .colour = .notice };
            },
        };
    }

    /// The progress bar at the bottom of the panel.
    fn bar(layout: Layout) ui.widgets.Bar {
        const at = barAt(layout);
        return .{ .area = .{ .x = at[0], .y = at[1], .width = layout.details_lines.width, .height = bar_height }, .inside = bar_inside };
    }
};

/// A line of the panel's status, with its colour.
const Note = struct { text: []const u8, colour: ui.draw.Colour };

/// The note about the repository `failed`, which couldn't be read, in `source`'s words, written
/// into `buffer`: its name and why, such as `CAN'T READ MINE: NOT FOUND ON THE SERVER`.
fn repositoryNote(source: ui.text.Source, buffer: *[name_buffer]u8, failed: Failed) []const u8 {
    var name: [name_buffer]u8 = undefined;
    const shown = std.ascii.upperString(&name, failed.name[0..@min(failed.name.len, name.len)]);
    return source.filled(buffer, named.cant_read, &.{ shown, source.words(failureRef(failed.failure)) });
}

/// A line of the panel's facts about a mod: its text, such as `VERSION {1}`, the value that goes
/// in its place where the catalogue gives one, and its colour.
const Fact = struct { text: ui.text.Ref, value: ?[]const u8, colour: ui.draw.Colour };

/// Writes a category's `path` in capitals, with its folders separated by `path_separator`:
/// `SHIPS / FIGHTERS / ALLIANCE` for `ships/fighters/alliance`. Stops where `writer` is full.
fn writePath(writer: *Io.Writer, path: []const u8) void {
    var folders = std.mem.splitScalar(u8, path, '/');
    var first = true;
    while (folders.next()) |folder| {
        if (!first) writer.writeAll(path_separator) catch return;
        first = false;
        for (folder) |byte| writer.writeByte(std.ascii.toUpper(byte)) catch return;
    }
}

/// A category's `path` as the panel shows it (`writePath`), written into `buffer`.
fn pathText(buffer: *[name_buffer]u8, path: []const u8) []const u8 {
    var writer: Io.Writer = .fixed(buffer);
    writePath(&writer, path);
    return writer.buffered();
}

/// A row's text, the mod's name followed by its version, written into `buffer`.
fn nameOf(buffer: *[name_buffer]u8, entry: Entry) []const u8 {
    const version = entry.version orelse return entry.title();
    return std.mem.print(buffer, "{s} {s}", .{ entry.title(), version }) catch entry.title();
}

/// The units a size is shown in.
const kilobyte = 1024;
const megabyte = 1024 * kilobyte;

/// A size in bytes as the panel shows it, written into `buffer`: in megabytes with one decimal,
/// or in kilobytes below one megabyte, each rounded to the nearest.
fn sizeText(buffer: []u8, bytes: u64) []const u8 {
    if (bytes >= megabyte) {
        const tenths = (bytes * 10 + megabyte / 2) / megabyte;
        return std.mem.print(buffer, "{d}.{d} MB", .{ tenths / 10, tenths % 10 }) catch "";
    }
    return std.mem.print(buffer, "{d} KB", .{(bytes + kilobyte / 2) / kilobyte}) catch "";
}

/// Where the name of the `place`th visible row starts, with the screen laid out as `layout`.
fn nameAt(layout: Layout, place: usize) [2]i32 {
    return .{ layout.boxX(), layout.rowTop(place) };
}

/// How wide a row's text can be: up to the list's frame, less a margin before the arrows.
fn nameWidth(layout: Layout) i32 {
    return layout.list_frame.right() - layout.boxX() - name_margin;
}

/// The area of the name of the `place`th visible row, for the pointer: the row's height, and the
/// text's width plus a little on each side, as on the mods screen.
fn nameRect(layout: Layout, place: usize) ui.layout.Area {
    const at = nameAt(layout, place);
    return .{ .x = at[0] - name_reach, .y = at[1], .width = nameWidth(layout) + 2 * name_reach, .height = skin.settings.check.size };
}

/// Where the progress bar stands, at the bottom of the panel.
fn barAt(layout: Layout) [2]i32 {
    const details = layout.details_frame;
    return .{ details.x + details_inside, details.y + details.height - details_inside - bar_height };
}

/// How far past a name's text the pointer still finds it, on each side.
const name_reach = 2;

fn nameCentre(place: usize) [2]i32 {
    return nameRect(.backdrop, place).middle();
}

/// The test setup: a catalogue of three mods, two under `ships` and one without a category, a `mods`
/// folder where two of them are installed, Alpha as an archive in an older version and Gamma as a
/// folder copied in by hand, and no web access unless a test serves the files itself. The rows are
/// the heading SHIPS, Alpha, Beta, the heading OTHER MODS, and Gamma.
const Fixture = struct {
    tmp: std.testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    mods: bigfile.Mods,
    file: profile.File,
    keyboard: input.Keyboard = .{},
    screen: ModCatalogue = .{},
    /// No mod offers options.
    options: mod_options.Recorder = .{ .mod = "", .kept = .{ .page = .{ .title = .{ .words = "" }, .rows = &.{} } } },

    /// A digest for the mods whose archives are nowhere.
    const some_digest = "abababababababababababababababababababababababababababababababab";

    /// The catalogue, with Alpha's archive at `archive`, of `size` bytes and with the digest
    /// `digest`, which `index` fills in. Gamma is offered in a newer version than the folder's.
    const index_template =
        \\{{"format": 1, "mods": [
        \\  {{"id": "alpha", "name": "Alpha mod", "category": "ships/fighters", "version": "1.3", "author": "Someone", "openreliant": "0.7",
        \\   "size": {d}, "description": "Changes the alpha.", "archive": "{s}", "sha256": "{s}"}},
        \\  {{"id": "beta", "name": "Beta mod", "category": "ships/fighters/alliance", "version": "4.0.3", "openreliant": "99.0",
        \\   "size": 1, "archive": "https://example.invalid/beta.hog", "sha256": "
    ++ some_digest ++
        \\"}},
        \\  {{"id": "gamma", "version": "2.0", "size": 1, "archive": "https://example.invalid/gamma.hog", "sha256": "
    ++ some_digest ++
        \\"}}
        \\]}}
    ;

    /// The index with Alpha's archive at `archive`, of `size` bytes and with the digest `digest`.
    fn index(buffer: []u8, archive: []const u8, size: usize, digest: []const u8) []const u8 {
        return std.mem.print(buffer, index_template, .{ size, archive, digest }) catch unreachable;
    }

    /// The settings file with an empty section of repositories, so that the screen reads nothing.
    const no_repositories = "[OpenReliantModRepositories]\n";

    /// Opens the screen on the catalogue `text`, as if it had been downloaded from the repository
    /// `test`, with `no_repositories` to read.
    fn init(fixture: *Fixture, text: []const u8) !void {
        try fixture.initWith(text, no_repositories);
    }

    /// Opens the screen with `settings_text` as the settings file, and the catalogue `text`
    /// already read, or none to read the repositories the settings file names.
    fn initWith(fixture: *Fixture, text: ?[]const u8, settings_text: []const u8) !void {
        const gpa = std.testing.allocator;
        const io = std.testing.io;
        fixture.tmp = std.testing.tmpDir(.{ .iterate = true });
        fixture.arena = .init(gpa);
        try fixture.tmp.dir.createDirPath(io, "mods/gamma");
        try hog.testing.write(gpa, io, fixture.tmp.dir, "mods/alpha.hog", &.{.{ .name = "mod.ini", .data = "[Mod]\nName=Alpha mod\nVersion=1.2\n" }});
        try fixture.tmp.dir.writeFile(io, .{ .sub_path = "mods/gamma/mod.ini", .data = "[Mod]\nName=Gamma mod\nVersion=1.0\n" });
        fixture.file = .{ .arena = fixture.arena.allocator(), .profile = .{ .text = settings_text } };
        fixture.mods = try .openOrdered(gpa, io, fixture.tmp.dir, null, .{ .profile = fixture.file.profile });
        fixture.keyboard = .{};
        fixture.screen = .{};
        if (text) |given| {
            fixture.screen.loaded = .init(gpa);
            try fixture.screen.loaded.?.add(.{ .name = "test", .url = "http://127.0.0.1/mods.json" }, given);
        }
        fixture.screen.enter(fixture.context(.{}));
    }

    /// The index with Alpha's archive nowhere.
    fn initOffline(fixture: *Fixture) !void {
        var buffer: [1024]u8 = undefined;
        try fixture.init(index(&buffer, "https://example.invalid/alpha.hog", 5624773, some_digest));
    }

    fn deinit(fixture: *Fixture) void {
        fixture.screen.deinit();
        fixture.mods.close(std.testing.allocator);
        fixture.arena.deinit();
        fixture.tmp.cleanup();
    }

    fn source(fixture: *Fixture) mod_manager.Source {
        return .{
            .loaded = &fixture.mods,
            .gpa = std.testing.allocator,
            .io = std.testing.io,
            .game = fixture.tmp.dir,
            .version = .{ .major = 0, .minor = 9, .patch = 0 },
            .pages = fixture.options.pages(),
        };
    }

    fn context(fixture: *Fixture, pointer: Pointer) Context {
        return .{ .pointer = pointer, .keyboard = &fixture.keyboard, .settings_file = &fixture.file, .ticks = 0, .source = fixture.source() };
    }

    /// A click at `at`: a frame with the pointer there and its button up, then one with it down.
    fn click(fixture: *Fixture, at: [2]i32) ?Leave {
        _ = fixture.screen.frame(fixture.context(.{ .at = at }));
        return fixture.screen.frame(fixture.context(.{ .at = at, .down = true }));
    }
};

test "installed previews prefer local art, reuse matching catalogue images and leave browser focus alone" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;
    try fixture.initOffline();
    defer fixture.deinit();
    const screen = &fixture.screen;
    screen.chosen = 1;
    const context: mod_manager.Context = .{
        .pointer = .{},
        .keyboard = &fixture.keyboard,
        .settings_file = &fixture.file,
        .ticks = 0,
        .source = fixture.source(),
        .catalogue = screen,
    };
    var bytes: std.Io.Writer.Allocating = .init(gpa);
    defer bytes.deinit();
    try @import("../../../formats/png.zig").writeRgba(gpa, &bytes.writer, 4, 2, &@as([4 * 2 * 4]u8, @splat(200)));
    const picture = mod_manager.decodeThumbnail(gpa, bytes.written(), "alpha") orelse return error.TestUnexpectedResult;
    try std.testing.expect(screen.thumbnails.keep(gpa, "alpha", picture));
    var panel: input.menu.Panel = .{ .allocator = gpa };
    defer panel.reset();
    var manager: mod_manager.ModManager = .{};
    defer manager.deinit();
    manager.enter(context);
    _ = manager.presentMenu(&panel, context);
    try std.testing.expectEqual(picture, panel.preview.?);
    try std.testing.expectEqual(1, screen.chosen.?);
    try std.testing.expect(panel.select("mod-gamma", .accept, null));
    _ = manager.presentMenu(&panel, context);
    try std.testing.expectEqual(null, panel.preview);
    try std.testing.expectEqual(null, screen.thumbnail_of);
    const other = mod_manager.decodeThumbnail(gpa, bytes.written(), "gamma") orelse return error.TestUnexpectedResult;
    try std.testing.expect(screen.thumbnails.keep(gpa, "gamma", other));
    try fixture.tmp.dir.writeFile(std.testing.io, .{ .sub_path = "mods/gamma/mod.png", .data = bytes.written() });
    try manager.refresh(context);
    _ = manager.presentMenu(&panel, context);
    try std.testing.expectEqual(manager.thumbnail.?, panel.preview.?);
    try std.testing.expect(panel.preview.? != screen.thumbnails.kept("gamma").?.image.?);
}

test "the catalogue publishes categories and rejects an offer for a different selection" {
    var fixture: Fixture = undefined;
    try fixture.initOffline();
    defer fixture.deinit();
    const screen = &fixture.screen;
    var panel: input.menu.Panel = .{ .allocator = std.testing.allocator };
    defer panel.reset();
    _ = screen.presentMenu(&panel, fixture.context(.{}), .english);
    try std.testing.expectEqual(.heading, panel.view(1).?.kind);
    try std.testing.expectEqual(2, panel.selection.?);
    try std.testing.expect(panel.select("offer-update-alpha", .accept, null));
    screen.chosen = 1;
    _ = screen.presentMenu(&panel, fixture.context(.{}), .english);
    try std.testing.expectEqual(null, screen.installing);
    try std.testing.expect(!panel.select("unavailable", .accept, null));
    try std.testing.expect(panel.select("entry-gamma", .accept, null));
    _ = screen.presentMenu(&panel, fixture.context(.{}), .english);
    try std.testing.expectEqual(5, panel.selection.?);
    try std.testing.expectEqual(null, panel.preview);
}

test "the rows are the catalogue's mods under their categories, and the panel says which are installed" {
    var fixture: Fixture = undefined;
    try fixture.initOffline();
    defer fixture.deinit();
    const screen = &fixture.screen;
    try std.testing.expectEqual(3, screen.count());
    try std.testing.expectEqual(5, screen.row_count);
    try std.testing.expectEqualDeep(&[_]Row{ .{ .heading = 0 }, .{ .mod = 0 }, .{ .mod = 1 }, .{ .heading = 1 }, .{ .mod = 2 } }, screen.rows[0..5]);
    var heading: [name_buffer]u8 = undefined;
    try std.testing.expectEqualStrings("- SHIPS", screen.headingOf(.english, &heading, 0));
    try std.testing.expectEqualStrings("- OTHER MODS", screen.headingOf(.english, &heading, 1));
    try std.testing.expectEqualStrings("SHIPS / FIGHTERS / ALLIANCE", pathText(&heading, "ships/fighters/alliance"));
    try std.testing.expectEqual(0, screen.chosen.?);
    // Alpha is installed in 1.2 as an archive copied in by hand, and the catalogue offers 1.3: an
    // update. Beta needs OpenReliant 99: nothing can be done. Gamma is installed as a folder, so
    // the newer version the catalogue offers is left alone.
    try std.testing.expectEqual(.update, screen.actionFor(0));
    try std.testing.expectEqual(.none, screen.actionFor(1));
    try std.testing.expectEqual(.none, screen.actionFor(2));
    const alpha = screen.statusOf(screen.entries()[0]).installed;
    try std.testing.expectEqualStrings("1.2", alpha.version.?);
    try std.testing.expect(!alpha.folder);
    try std.testing.expectEqual(null, alpha.repository);
    try std.testing.expectEqual(.absent, screen.statusOf(screen.entries()[1]));
    try std.testing.expect(screen.statusOf(screen.entries()[2]).installed.folder);
    var buffer: [name_buffer]u8 = undefined;
    // The versions are shown as the manifest and the catalogue write them.
    try std.testing.expectEqualStrings("INSTALLED 1.2 BY HAND, UPDATE TO 1.3", screen.statusLine(.english, &buffer, 0).?.text);
    try std.testing.expectEqualStrings("NEEDS OPENRELIANT 99.0", screen.statusLine(.english, &buffer, 1).?.text);
    try std.testing.expectEqualStrings("INSTALLED 1.0 BY HAND AS A FOLDER: INSTALL WON'T REPLACE IT", screen.statusLine(.english, &buffer, 2).?.text);
    // The repository that can't be read is named above the list, in capitals.
    try std.testing.expectEqualStrings("CAN'T READ MINE: NOT FOUND ON THE SERVER", repositoryNote(.english, &buffer, .{ .gpa = std.testing.allocator, .name = @constCast("mine"), .failure = .not_found }));
    try std.testing.expectEqualStrings("Alpha mod 1.3", nameOf(&buffer, screen.entries()[0]));
    try std.testing.expectEqualStrings("gamma 2.0", nameOf(&buffer, screen.entries()[2]));
}

test "clicking a name selects the mod, and INSTALL is active only when it does something" {
    var fixture: Fixture = undefined;
    try fixture.initOffline();
    defer fixture.deinit();
    const screen = &fixture.screen;
    try std.testing.expectEqual(Item{ .button = .install }, screen.itemAt(Button.install.rect().middle()).?);
    try std.testing.expectEqual(Item{ .button = .reload }, screen.itemAt(Button.reload.rect().middle()).?);
    // Beta is in the third row, after Alpha under SHIPS.
    _ = fixture.click(nameCentre(2));
    try std.testing.expectEqual(1, screen.chosen.?);
    try std.testing.expectEqual(null, screen.itemAt(Button.install.rect().middle()));
    try std.testing.expectEqual(null, fixture.click(Button.install.rect().middle()));
    try std.testing.expectEqual(null, screen.installing);
    try std.testing.expectEqual(Item{ .scroll = .down }, screen.itemAt(arrows.area(.down).middle()).?);
    try std.testing.expectEqual(null, screen.itemAt(.{ 500, 300 }));
}

test "clicking a heading folds its group and unfolds it, keeping the selected mod" {
    var fixture: Fixture = undefined;
    try fixture.initOffline();
    defer fixture.deinit();
    const screen = &fixture.screen;
    try std.testing.expectEqual(Item{ .fold = 0 }, screen.itemAt(nameCentre(0)).?);
    // Folding SHIPS hides Alpha and Beta; Alpha stays selected, and OTHER MODS stays open.
    _ = fixture.click(nameCentre(0));
    try std.testing.expectEqual(3, screen.row_count);
    try std.testing.expectEqualDeep(&[_]Row{ .{ .heading = 0 }, .{ .heading = 1 }, .{ .mod = 2 } }, screen.rows[0..3]);
    try std.testing.expectEqual(0, screen.chosen.?);
    var heading: [name_buffer]u8 = undefined;
    try std.testing.expectEqualStrings("+ SHIPS", screen.headingOf(.english, &heading, 0));
    try std.testing.expectEqual(3, screen.list.rows.count);
    // Unfolding it brings them back.
    _ = fixture.click(nameCentre(0));
    try std.testing.expectEqual(5, screen.row_count);
    try std.testing.expectEqual(Row{ .mod = 0 }, screen.rows[1]);
    // A catalogue read again starts with every group open.
    screen.folded.set(1);
    screen.makeRows();
    try std.testing.expectEqual(4, screen.row_count);
    screen.folded = .empty;
    screen.makeRows();
    try std.testing.expectEqual(5, screen.row_count);
}

test "OK, MAIN MENU and Escape end the screen, saying whether a mod was installed" {
    var fixture: Fixture = undefined;
    try fixture.initOffline();
    defer fixture.deinit();
    try std.testing.expectEqual(Leave{ .mods = .{ .installed = false } }, fixture.click(Button.ok.rect().middle()).?);
    try std.testing.expectEqual(Leave.main_menu, fixture.click(Button.leave.rect().middle()).?);
    fixture.screen.installed_any = true;
    fixture.keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(Leave{ .mods = .{ .installed = true } }, fixture.screen.frame(fixture.context(.{})).?);
    // Opening the screen again resets the flag.
    fixture.keyboard = .{};
    fixture.screen.enter(fixture.context(.{}));
    try std.testing.expectEqual(Leave{ .mods = .{ .installed = false } }, fixture.click(Button.ok.rect().middle()).?);
}

test "a screen without repositories lists nothing" {
    var fixture: Fixture = undefined;
    try fixture.initOffline();
    defer fixture.deinit();
    var empty: ModCatalogue = .{};
    defer empty.deinit();
    // The settings file names no repository: nothing is read, and nothing is wrong.
    empty.enter(fixture.context(.{}));
    try std.testing.expectEqual(null, empty.loaded);
    try std.testing.expectEqual(null, empty.reading);
    try std.testing.expectEqual(null, empty.failed);
    try std.testing.expectEqual(0, empty.count());
    try std.testing.expectEqual(0, empty.row_count);
    try std.testing.expectEqual(null, empty.chosen);
    try std.testing.expectEqual(null, empty.frame(fixture.context(.{})));
    try std.testing.expectEqual(.none, empty.action());
}

test "UPDATE downloads the mod into the mods folder, and the mods screen is told to read it" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    // The archive is a real one, so that the mods folder lists it once it is installed.
    const archive = try hog.build(gpa, &.{.{ .name = "mod.ini", .data = "[Mod]\nName=Alpha mod\nVersion=1.3\n" }});
    defer gpa.free(archive);
    const digest = std.fmt.bytesToHex(checksums.digest(archive), .lower);
    var fixture: Fixture = undefined;
    var server: catalogue.testing.Server = undefined;
    try server.start(io, &.{.{ .path = "/alpha.hog", .body = archive }});
    var archive_url: [128]u8 = undefined;
    var text: [1024]u8 = undefined;
    try fixture.init(Fixture.index(&text, server.url(&archive_url, "/alpha.hog"), archive.len, &digest));
    defer fixture.deinit();
    defer server.stop(gpa);
    const screen = &fixture.screen;
    // Alpha is selected, with an update to get. UPDATE starts the download; INSTALL and RELOAD then
    // do nothing until it ends.
    try std.testing.expectEqual(null, fixture.click(Button.install.rect().middle()));
    try std.testing.expectEqual(0, screen.installing.?);
    try std.testing.expect(!screen.canReload());
    try std.testing.expectEqual(null, screen.itemAt(Button.reload.rect().middle()));
    _ = try catalogue.testing.wait(&screen.install);
    // The next pass takes the install in: the archive is in the mods folder with its checksum file,
    // the panel says so, and OK tells the mods screen.
    try std.testing.expectEqual(null, screen.frame(fixture.context(.{})));
    try std.testing.expectEqual(null, screen.installing);
    try std.testing.expect(screen.installed_any);
    try std.testing.expect(screen.canReload());
    var buffer: [name_buffer]u8 = undefined;
    try std.testing.expectEqualStrings("INSTALLED: RESTART TO APPLY", screen.statusLine(.english, &buffer, 0).?.text);
    const written = try fixture.tmp.dir.readFileAlloc(io, "mods/alpha.hog", gpa, .limited(1024));
    defer gpa.free(written);
    try std.testing.expectEqualSlices(u8, archive, written);
    try fixture.tmp.dir.access(io, "mods/alpha.hog.sha256", .{});
    // The install is recorded with its repository, and the panel knows the new version and the
    // repository from then on: nothing is left to update.
    try std.testing.expectEqualStrings("[OpenReliantModRepositories]\n[OpenReliantInstalledMods]\nalpha.hog=test\n", fixture.file.profile.text);
    const installed = screen.statusOf(screen.entries()[0]).installed;
    try std.testing.expectEqualStrings("1.3", installed.version.?);
    try std.testing.expectEqualStrings("test", installed.repository.?);
    try std.testing.expectEqual(.none, screen.actionFor(0));
    try std.testing.expectEqual(Leave{ .mods = .{ .installed = true } }, fixture.click(Button.ok.rect().middle()).?);
}

test "CANCEL stops the download of the chosen mod, and nothing is left of it" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const archive = try hog.build(gpa, &.{.{ .name = "mod.ini", .data = "[Mod]\nName=Alpha mod\nVersion=1.3\n" }});
    defer gpa.free(archive);
    const digest = std.fmt.bytesToHex(checksums.digest(archive), .lower);
    var fixture: Fixture = undefined;
    var server: catalogue.testing.Server = undefined;
    // The server sends one byte of the archive, then holds the rest.
    try server.start(io, &.{.{ .path = "/alpha.hog", .body = archive, .held = true }});
    var archive_url: [128]u8 = undefined;
    var text: [1024]u8 = undefined;
    try fixture.init(Fixture.index(&text, server.url(&archive_url, "/alpha.hog"), archive.len, &digest));
    defer fixture.deinit();
    defer server.stop(gpa);
    const screen = &fixture.screen;
    // UPDATE starts the download. The button then reads CANCEL while Alpha is chosen, and does
    // nothing while another mod is.
    try std.testing.expectEqual(null, fixture.click(Button.install.rect().middle()));
    try std.testing.expectEqual(0, screen.installing.?);
    try std.testing.expectEqual(.cancel, screen.action());
    try std.testing.expect(screen.usable(.install));
    try std.testing.expectEqual(null, fixture.click(nameCentre(2)));
    try std.testing.expectEqual(1, screen.chosen.?);
    try std.testing.expectEqual(.none, screen.action());
    try std.testing.expect(!screen.usable(.install));
    try std.testing.expectEqual(null, fixture.click(nameCentre(1)));
    try std.testing.expectEqual(0, screen.chosen.?);
    try catalogue.testing.waitForFile(fixture.tmp.dir, "mods/alpha.hog.part");
    // CANCEL asks the download to stop. Until its thread has stopped, the panel says CANCELING and
    // the button does nothing.
    try std.testing.expectEqual(null, fixture.click(Button.install.rect().middle()));
    try std.testing.expect(screen.install.cancelling());
    try std.testing.expectEqual(0, screen.installing.?);
    try std.testing.expectEqual(.none, screen.action());
    var buffer: [name_buffer]u8 = undefined;
    try std.testing.expectEqualStrings("CANCELING", screen.statusLine(.english, &buffer, 0).?.text);
    try std.testing.expectEqual(.cancelled, try catalogue.testing.wait(&screen.install));
    // The next pass forgets the download: nothing was installed, the part file is gone, and the
    // panel shows Alpha as before, with its update to get.
    try std.testing.expectEqual(null, screen.frame(fixture.context(.{})));
    try std.testing.expectEqual(null, screen.installing);
    try std.testing.expect(!screen.installed_any);
    try std.testing.expect(screen.outcome == null);
    try std.testing.expect(screen.canReload());
    try std.testing.expectEqual(.update, screen.action());
    try std.testing.expectEqualStrings("INSTALLED 1.2 BY HAND, UPDATE TO 1.3", screen.statusLine(.english, &buffer, 0).?.text);
    try std.testing.expectError(error.FileNotFound, fixture.tmp.dir.access(io, "mods/alpha.hog.part", .{}));
    try std.testing.expectEqual(Leave{ .mods = .{ .installed = false } }, fixture.click(Button.ok.rect().middle()).?);
}

test "the mods screen asks which version the catalogue offers for a mod, and GET MODS opens on it" {
    var fixture: Fixture = undefined;
    try fixture.initOffline();
    defer fixture.deinit();
    const screen = &fixture.screen;
    // Alpha, an archive in 1.2, has 1.3 in the catalogue. Gamma is a folder copied in by hand, so
    // it has none, though the catalogue offers 2.0.
    var alpha: ?*const Mod = null;
    var gamma: ?*const Mod = null;
    for ([_][]const Mod{ fixture.mods.list, fixture.mods.off, fixture.mods.damaged, fixture.mods.unmet }) |each| for (each) |*mod| {
        if (std.mem.eql(u8, mod.name, "alpha.hog")) alpha = mod;
        if (std.mem.eql(u8, mod.name, "gamma")) gamma = mod;
    };
    try std.testing.expectEqualStrings("1.3", screen.updateFor(alpha.?).?);
    try std.testing.expectEqual(null, screen.updateFor(gamma.?));
    // Opened on Beta, in the folded SHIPS group, the screen chooses it and unfolds the group.
    screen.fold(0);
    try std.testing.expectEqual(3, screen.row_count);
    screen.chooseMod("BETA");
    try std.testing.expectEqual(1, screen.chosen.?);
    try std.testing.expectEqual(5, screen.row_count);
    try std.testing.expect(!screen.folded.isSet(0));
    // An id the catalogue doesn't list changes nothing.
    screen.chooseMod("nothing");
    try std.testing.expectEqual(1, screen.chosen.?);
}

test sizeText {
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("30.8 MB", sizeText(&buffer, 32297124));
    try std.testing.expectEqualStrings("1.0 MB", sizeText(&buffer, 1024 * 1024));
    try std.testing.expectEqualStrings("73 KB", sizeText(&buffer, 74285));
    try std.testing.expectEqualStrings("0 KB", sizeText(&buffer, 0));
}

test "the repositories are read one after another, and one that can't be read is named" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    const first_index = "{\"mods\": [{\"id\": \"alpha\", \"size\": 1, \"archive\": \"/alpha.hog\", \"sha256\": \"" ++ Fixture.some_digest ++ "\"}]}";
    const second_index = "{\"mods\": [{\"id\": \"alpha\", \"size\": 2, \"archive\": \"/other.hog\", \"sha256\": \"" ++ Fixture.some_digest ++ "\"}, {\"id\": \"beta\", \"size\": 1, \"archive\": \"/beta.hog\", \"sha256\": \"" ++ Fixture.some_digest ++ "\"}]}";
    var server: catalogue.testing.Server = undefined;
    try server.start(io, &.{
        .{ .path = "/first.json", .body = first_index },
        .{ .path = "/second.json", .body = second_index },
    });
    var first_url: [128]u8 = undefined;
    var missing_url: [128]u8 = undefined;
    var second_url: [128]u8 = undefined;
    var text: [512]u8 = undefined;
    const settings_text = try std.mem.print(&text, "[OpenReliantModRepositories]\nfirst={s}\nmissing={s}\nsecond={s}\n", .{ server.url(&first_url, "/first.json"), server.url(&missing_url, "/missing.json"), server.url(&second_url, "/second.json") });
    var fixture: Fixture = undefined;
    try fixture.initWith(null, settings_text);
    defer fixture.deinit();
    defer server.stop(gpa);
    const screen = &fixture.screen;
    // Entering the screen starts reading the first repository. Each pass takes one in and starts
    // the next, until all three have been tried.
    try std.testing.expectEqual(0, screen.reading.?);
    try std.testing.expect(!screen.canReload());
    var passes: usize = 0;
    while (screen.reading != null) : (passes += 1) {
        try std.testing.expect(passes < 3);
        _ = try catalogue.testing.wait(&screen.fetch);
        try std.testing.expectEqual(null, screen.frame(fixture.context(.{})));
    }
    try std.testing.expectEqual(3, passes);
    // The second repository's alpha is left out, since the first lists it, and its beta is added.
    try std.testing.expectEqual(2, screen.count());
    try std.testing.expectEqualStrings("alpha", screen.entries()[0].id);
    try std.testing.expectEqualStrings("first", screen.entries()[0].repository);
    try std.testing.expectEqual(1, screen.entries()[0].size);
    try std.testing.expectEqualStrings("beta", screen.entries()[1].id);
    try std.testing.expectEqualStrings("second", screen.entries()[1].repository);
    try std.testing.expectEqualStrings("missing", screen.failed.?.name);
    try std.testing.expectEqual(.not_found, screen.failed.?.failure);
    try std.testing.expect(screen.canReload());
    try std.testing.expectEqual(0, screen.chosen.?);
    // RELOAD reads them again, forgetting the failure until it happens again.
    try std.testing.expectEqual(null, fixture.click(Button.reload.rect().middle()));
    try std.testing.expectEqual(0, screen.reading.?);
    try std.testing.expectEqual(null, screen.failed);
    try std.testing.expect(screen.loaded != null);
}

test "controller browses the catalogue and folds groups without starting an install" {
    var fixture: Fixture = undefined;
    try fixture.initOffline();
    defer fixture.deinit();
    const screen = &fixture.screen;
    var ctx = fixture.context(.{});
    ctx.focus = .{ .action = .up };
    _ = screen.frame(ctx);
    try std.testing.expect(screen.lit.? == .fold);
    const before = screen.row_count;
    ctx.focus = .{ .action = .accept };
    _ = screen.frame(ctx);
    try std.testing.expect(screen.row_count < before);
    _ = screen.frame(ctx);
    try std.testing.expectEqual(before, screen.row_count);
    ctx.focus = .{ .action = .down };
    _ = screen.frame(ctx);
    ctx.focus = .{ .action = .accept };
    _ = screen.frame(ctx);
    try std.testing.expect(screen.lit.? == .button);
    try std.testing.expectEqual(null, screen.installing);
    ctx.focus = .{ .action = .back };
    try std.testing.expect(screen.frame(ctx).? == .mods);
}

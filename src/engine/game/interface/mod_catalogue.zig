//! The GET MODS screen (`ModCatalogue`), opened by the GET MODS button of the mods screen. It lists
//! the mods of the catalogue on the web (`bigfile.catalogue`), read from the repositories that
//! `starlancer.ini` names, in a list like the mods screen's, grouped by top category (SHIPS,
//! MISSIONS, ...) under headings that fold and unfold, with the chosen mod's thumbnail, version,
//! author, category, repository, size and description in the panel next to it. INSTALL downloads
//! the chosen mod's archive into the `mods` folder, checks it against the catalogue's digest and
//! records in `starlancer.ini` which repository it came from. The panel shows the download's
//! progress, speed and time left.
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
const Canvas = canvas_module.Canvas;
const Pointer = canvas_module.Pointer;
const Rect = canvas_module.Rect;
const Label = canvas_module.Label;
const Arrow = canvas_module.Arrow;
const settings = @import("settings.zig");
const widgets = settings.widgets;
const mod_manager = @import("mod_manager.zig");
const mod_options = @import("mod_options.zig");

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

/// The heading of the mods that have no category.
const no_category_heading = "OTHER MODS";

/// What separates the folders of a category's path when the screen writes it, as in
/// `SHIPS / FIGHTERS / ALLIANCE`.
const path_separator = " / ";

/// The list and the panel, in the same places as the mods screen's.
const list_frame = mod_manager.list_frame;
const details_frame = mod_manager.details_frame;
const arrows = mod_manager.arrows;
const shown_rows = mod_manager.shown_rows;
const row_spacing = mod_manager.row_spacing;
const first_row = mod_manager.first_row;
const name_x = mod_manager.box_x;
/// How wide a row's text can be: up to the list's frame, less a margin before the arrows.
const name_width = list_frame.at[0] + list_frame.extent[0] - name_x - name_margin;
const name_margin = 8;
const list_middle = mod_manager.list_middle;
const details_middle = mod_manager.details_middle;
const details_inside = mod_manager.details_inside;
const details_lines = mod_manager.details_lines;
const description_lines = mod_manager.description_lines;
const frame_height = mod_manager.frame_height;
const name_buffer = mod_manager.name_buffer;

/// The title, where the settings screen has its tabs.
const title: Label = .{ .text = .{ .words = "GET MODS" }, .at = .{ 320, settings.title_y }, .alignment = .centre };

/// The notes the list shows while the catalogue downloads, when it can't be read, and when it is
/// empty. Words OpenReliant adds to the screens use American spelling.
const reading_note: Label = .{ .text = .{ .words = "READING THE CATALOG" }, .at = list_middle, .alignment = .centre };
const unreadable_note: Label = .{ .text = .{ .words = "CAN'T READ THE CATALOG" }, .at = list_middle, .alignment = .centre };
const empty_note: Label = .{ .text = .{ .words = "THE CATALOG OFFERS NO MODS" }, .at = list_middle, .alignment = .centre };
/// Where the second line of the list's note goes: the reason the catalogue can't be read.
const note_below: [2]i32 = .{ list_middle[0], list_middle[1] + row_spacing };
/// Where the note about a repository that can't be read goes, while the others' mods are listed:
/// above the list, ending at the panel's right edge like the mods screen's RESTART TO APPLY.
const repository_note_at: [2]i32 = .{ details_frame.at[0] + details_frame.extent[0], list_frame.at[1] - mod_manager.restart_note_above };
/// The note the panel shows for a folder mod copied in by hand, which INSTALL leaves alone.
const by_hand_note = "INSTALLED BY HAND AS A FOLDER: INSTALL WON'T REPLACE IT";

/// The note the panel shows when no mod is chosen.
const choose_note: Label = .{ .text = .{ .words = "CHOOSE A MOD" }, .at = details_middle, .alignment = .centre };

/// The gap under the chosen mod's thumbnail, the same as the mods screen's.
const thumbnail_gap = mod_manager.thumbnail_gap;

/// The progress bar at the bottom of the panel: its height, and the gap between its frame and its
/// fill.
const bar_height = 8;
const bar_inside = 2;
const bar_at: [2]i32 = .{ details_frame.at[0] + details_inside, details_frame.at[1] + frame_height - details_inside - bar_height };
const bar_width = details_lines.width;
/// Where the download's two lines start, under the panel, so that they never cover the mod's
/// details: how much has arrived, then the speed and the time left. They end above the buttons.
const transfer_at: [2]i32 = .{ details_frame.at[0], details_frame.at[1] + frame_height + transfer_gap };
const transfer_gap = 4;

comptime {
    const transfer_end = transfer_at[1] + 2 * details_lines.height;
    std.debug.assert(transfer_end <= settings.Button.reset_defaults.rect().y);
}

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

    fn rect(button: Button) Rect {
        return button.settingsButton().rect();
    }

    fn shown(button: Button, action: Action) canvas_module.Button {
        return switch (button) {
            .install => button.settingsButton().labelled(.{ .words = switch (action) {
                .install, .none => "INSTALL",
                .update => "UPDATE",
                .cancel => "CANCEL",
            } }),
            .reload => button.settingsButton().labelled(.{ .words = "RELOAD" }),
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
    pointer: Pointer,
    keyboard: *input.Keyboard,
    /// `starlancer.ini`, which names the repositories to read, gives the order of the installed
    /// mods, and records the ones GET MODS installed.
    settings_file: *profile.File,
    /// The timer's ticks (`game_ticks`), used to scroll the list while an arrow is held.
    ticks: u32,
    /// The loaded mods, and how to reread them.
    source: mod_manager.Source,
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
    list: widgets.List = .of(0, shown_rows, 0),
    /// The item under the pointer, highlighted while the button is up.
    lit: ?Item = null,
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
        screen.held = false;
        screen.installed_any = false;
        screen.makeRows();
        screen.list = .of(screen.row_count, shown_rows, context.ticks);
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
    /// `no_category_heading`.
    fn makeRows(screen: *ModCatalogue) void {
        const all = screen.entries();
        var order: [most_mods]u8 = undefined;
        for (order[0..all.len], 0..) |*at, index| at.* = @intCast(index);
        std.mem.sort(u8, order[0..all.len], all, entryBefore);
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
        if (screen.list.rows.first + shown_rows > screen.row_count) screen.list.rows.first = screen.row_count -| shown_rows;
    }

    /// A group's heading, written into `buffer`: its mark, then its name in capitals, such as
    /// `- SHIPS`, or `- OTHER MODS` for the mods without a category.
    fn headingOf(screen: ModCatalogue, buffer: *[name_buffer]u8, group: u8) []const u8 {
        var writer: Io.Writer = .fixed(buffer);
        writer.writeAll(if (screen.folded.isSet(group)) folded_mark else open_mark) catch {};
        const name = screen.groups[group];
        writePath(&writer, if (name.len == 0) no_category_heading else name);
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
        screen.folded = .empty;
        screen.makeRows();
        screen.list = .of(screen.row_count, shown_rows, context.ticks);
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
        while (screen.list.place(row) == null) screen.list.rows.scroll(if (row < screen.list.rows.first) .up else .down);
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

    /// One pass of the screen's loop. Collects the catalogue, the install and the thumbnail when their
    /// downloads finish, then handles the input. Returns how the screen ends, once it does.
    pub fn frame(screen: *ModCatalogue, context: Context) ?Leave {
        screen.running = context.source.version;
        screen.continueReading(context);
        screen.takeInstall(context);
        screen.takeThumbnail(context.source);
        if (context.keyboard.pressed(input.scan.escape, .none, true)) return .{ .mods = .{ .installed = screen.installed_any } };
        var pointer = context.pointer;
        if (pointer.down and screen.held) pointer.down = false else screen.held = false;
        screen.lit = null;
        screen.list.scrollBy(pointer.wheel, context.keyboard, context.ticks);
        const under = screen.itemAt(pointer.at) orelse return null;
        if (!pointer.down) {
            screen.lit = under;
            return null;
        }
        screen.held = true;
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
            .fold => |group| screen.fold(group),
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

    /// Stores the thumbnail whose download has finished, then starts downloading the selected mod's
    /// thumbnail if it has one that isn't downloaded yet. One thumbnail downloads at a time.
    fn takeThumbnail(screen: *ModCatalogue, source: mod_manager.Source) void {
        const gpa = source.gpa;
        switch (screen.thumbnail_fetch.state()) {
            // Only an install is ever cancelled.
            .running, .cancelled => return,
            .idle => {},
            .done, .failed => screen.keepThumbnail(gpa),
        }
        const index = screen.chosen orelse return;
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

    /// The item under the pointer at `at`: a button, a list arrow, or a visible row, which is a mod's
    /// name or a group's heading. INSTALL is found only when it has something to do, and RELOAD
    /// only when it can reload.
    pub fn itemAt(screen: ModCatalogue, at: [2]i32) ?Item {
        for (std.enums.values(Button)) |button| {
            if (!screen.usable(button)) continue;
            if (button.rect().holds(at)) return .{ .button = button };
        }
        if (arrows.itemAt(at)) |arrow| return .{ .scroll = arrow };
        for (screen.list.rows.first..screen.list.rows.end(), 0..) |row, place| {
            if (!nameRect(place).holds(at)) continue;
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
        try title.write(canvas, canvas.fonts.large, canvas_module.white);
        list_frame.draw(canvas);
        details_frame.draw(canvas);
        try screen.drawList(canvas, art);
        try screen.drawDetails(canvas);
        const doing = screen.action();
        for (std.enums.values(Button)) |button| {
            try button.shown(doing).draw(canvas.dimmedUnless(screen.usable(button)), art, settings.button_shapes, std.meta.eql(screen.lit, Item{ .button = button }));
        }
        try canvas.drawVersion();
    }

    /// Draws the visible rows: a group's heading in the large font, in blue, like the controls tab's
    /// headings, or a mod's name and version in the small font, indented. A mod that needs a newer
    /// OpenReliant is red, else the selected mod is white, a mod with an update available is gold,
    /// and an installed mod is dimmed. Then draws the arrows, with the one under the pointer
    /// highlighted.
    fn drawList(screen: ModCatalogue, canvas: Canvas, art: *hud.Art) canvas_module.Error!void {
        const font = canvas.fonts.small;
        if (screen.loaded == null) {
            if (screen.reading != null) {
                try reading_note.write(canvas, font, canvas_module.blue);
            } else if (screen.failed) |failed| {
                try unreadable_note.write(canvas, font, canvas_module.red);
                try canvas.text(font, note_below, failed.failure.words(), canvas_module.red, .centre);
            }
        } else if (screen.count() == 0) {
            if (screen.failed) |failed| {
                try unreadable_note.write(canvas, font, canvas_module.red);
                try canvas.text(font, note_below, failed.failure.words(), canvas_module.red, .centre);
            } else {
                try empty_note.write(canvas, font, canvas_module.blue);
            }
        } else if (screen.failed) |failed| {
            // The other repositories' mods are listed; the one that can't be read is named above.
            var note: [name_buffer]u8 = undefined;
            try canvas.text(font, repository_note_at, repositoryNote(&note, failed), canvas_module.red, .right);
        }
        for (screen.list.rows.first..screen.list.rows.end(), 0..) |row, place| {
            var named: [name_buffer]u8 = undefined;
            const lines: Canvas.Lines = .{ .width = name_width, .height = row_spacing, .most = 1 };
            switch (screen.rows[row]) {
                .heading => |group| try canvas.wrapped(canvas.fonts.large, nameAt(place), screen.headingOf(&named, group), canvas_module.blue, .left, lines),
                .mod => |index| {
                    const entry = screen.entries()[index];
                    const is_chosen = screen.chosen == index;
                    const too_new = entry.needsLater(screen.running) != null;
                    const updatable = screen.actionFor(index) == .update;
                    const colour = if (too_new) canvas_module.red else if (is_chosen) canvas_module.white else if (updatable) canvas_module.gold else canvas_module.blue;
                    const bright = is_chosen or too_new or updatable or screen.statusOf(entry) == .absent;
                    const at = nameAt(place);
                    try canvas.dimmedUnless(bright).wrapped(font, .{ at[0] + indent, at[1] }, nameOf(&named, entry), colour, .left, lines);
                },
            }
        }
        const lit_arrow: ?Arrow = if (screen.lit) |lit| switch (lit) {
            .scroll => |arrow| arrow,
            .button, .choose, .fold => null,
        } else null;
        try arrows.draw(canvas, art, lit_arrow);
    }

    /// Draws the panel: the selected mod's thumbnail if it has downloaded, its name, then its status
    /// line right under the name so that it stands out (installed and in which version, downloading,
    /// or the result of its install), then what the catalogue says about it (version, author,
    /// category, the OpenReliant it needs, size, description), and the progress bar at the bottom
    /// during a download.
    fn drawDetails(screen: ModCatalogue, canvas: Canvas) canvas_module.Error!void {
        const chosen = screen.chosen orelse return choose_note.write(canvas, canvas.fonts.small, canvas_module.blue);
        const entry = screen.entries()[chosen];
        const font = canvas.fonts.small;
        const x = details_frame.at[0] + details_inside;
        var y = details_frame.at[1] + details_inside;
        if (screen.thumbnails.kept(entry.id)) |kept| if (kept.image) |picture| {
            const size = mod_manager.thumbnailSize(picture);
            canvas.imageOver(picture, .{ x + @divTrunc(details_lines.width - size[0], 2), y }, size);
            y += size[1] + thumbnail_gap;
        };
        try canvas.wrapped(font, .{ x, y }, entry.title(), canvas_module.white, .left, details_lines);
        y += details_lines.height;
        var status_buffer: [name_buffer]u8 = undefined;
        if (screen.statusLine(&status_buffer, chosen)) |line| {
            try canvas.wrapped(font, .{ x, y }, line.text, line.colour, .left, status_lines);
            y += status_lines.height * @as(i32, @intCast(status_lines.count(font, line.text)));
        }
        var size_buffer: [name_buffer]u8 = undefined;
        var category_buffer: [name_buffer]u8 = undefined;
        const too_new = entry.needsLater(screen.running) != null;
        const facts = [_]Fact{
            .{ .prefix = "VERSION ", .value = entry.version, .colour = canvas_module.blue },
            .{ .prefix = "BY ", .value = entry.author, .colour = canvas_module.blue },
            .{ .prefix = "IN ", .value = if (entry.category) |path| pathText(&category_buffer, path) else null, .colour = canvas_module.blue },
            .{ .prefix = "FROM ", .value = entry.repository, .colour = canvas_module.blue },
            .{ .prefix = "NEEDS OPENRELIANT ", .value = entry.openreliant, .colour = if (too_new) canvas_module.red else canvas_module.blue },
            .{ .prefix = "SIZE ", .value = sizeText(&size_buffer, entry.size), .colour = canvas_module.blue },
        };
        for (facts) |fact| if (fact.value) |value| {
            var line_buffer: [name_buffer]u8 = undefined;
            const line = std.mem.print(&line_buffer, "{s}{s}", .{ fact.prefix, value }) catch value;
            try canvas.wrapped(font, .{ x, y }, line, fact.colour, .left, details_lines);
            y += details_lines.height;
        };
        // The description takes the lines left above the bottom, or above the progress bar during
        // a download.
        const downloading = screen.installing == chosen;
        const bottom = if (downloading) bar_at[1] - thumbnail_gap else details_frame.at[1] + frame_height - details_inside;
        if (entry.description) |description| {
            const room = @divTrunc(bottom - y, details_lines.height);
            var shown = description_lines;
            shown.most = @min(description_lines.most, @as(usize, @intCast(@max(room, 1))));
            try canvas.wrapped(font, .{ x, y }, description, canvas_module.blue, .left, shown);
        }
        if (downloading) {
            try screen.drawTransfer(canvas);
            screen.drawBar(canvas);
        }
    }

    /// Draws the download's lines under the panel: how much has arrived of how much, then the
    /// recent speed and the time left, once they are known.
    fn drawTransfer(screen: ModCatalogue, canvas: Canvas) canvas_module.Error!void {
        if (screen.install.cancelling()) return;
        const progress = screen.install.transfer() orelse return;
        const font = canvas.fonts.small;
        var buffer: [name_buffer]u8 = undefined;
        const received = progress.received.load(.monotonic);
        try canvas.wrapped(font, transfer_at, receivedText(&buffer, received, progress.total.load(.monotonic)), canvas_module.blue, .left, details_lines);
        const speed = progress.speed.load(.monotonic);
        if (speed == 0) return;
        const below: [2]i32 = .{ transfer_at[0], transfer_at[1] + details_lines.height };
        try canvas.wrapped(font, below, speedText(&buffer, speed, progress.secondsLeft()), canvas_module.blue, .left, details_lines);
    }

    /// The status line of the mod at `index` in the catalogue, written into `buffer`: the download's
    /// progress, or CANCELING once it is cancelled, the result of its install, that it needs a newer
    /// OpenReliant, that a folder mod of its name was installed by hand, or the installed version,
    /// BY HAND where the settings file doesn't record the install, and, if the catalogue's is
    /// newer, the update. Null when there is nothing to say. The versions are shown as the manifest
    /// and the catalogue write them.
    fn statusLine(screen: ModCatalogue, buffer: *[name_buffer]u8, index: u8) ?Note {
        const entry = screen.entries()[index];
        if (screen.installing == index) {
            if (screen.install.cancelling()) return .{ .text = "CANCELING", .colour = canvas_module.gold };
            const fraction = if (screen.install.transfer()) |progress| progress.fraction() else null;
            const text = if (fraction) |share|
                std.mem.print(buffer, "DOWNLOADING {d}%", .{@as(u32, @intFromFloat(share * 100))}) catch "DOWNLOADING"
            else
                "DOWNLOADING";
            return .{ .text = text, .colour = canvas_module.gold };
        }
        if (screen.outcome) |outcome| if (std.mem.eql(u8, outcome.id, entry.id)) {
            if (outcome.failure) |failure| return .{ .text = failure.words(), .colour = canvas_module.red };
            return .{ .text = "INSTALLED: RESTART TO APPLY", .colour = canvas_module.gold };
        };
        if (entry.needsLater(screen.running) != null) {
            return .{ .text = std.mem.print(buffer, "NEEDS OPENRELIANT {s}", .{entry.openreliant.?}) catch "NEEDS A NEWER OPENRELIANT", .colour = canvas_module.red };
        }
        // Installed, in gold as the mods screen's RESTART TO APPLY note is, so that it stands out.
        return switch (screen.statusOf(entry)) {
            .absent => null,
            .installed => |installed| {
                if (installed.folder) {
                    const have = installed.version orelse return .{ .text = by_hand_note, .colour = canvas_module.gold };
                    return .{ .text = std.mem.print(buffer, "INSTALLED {s} BY HAND AS A FOLDER: INSTALL WON'T REPLACE IT", .{have}) catch by_hand_note, .colour = canvas_module.gold };
                }
                // An archive the settings file doesn't record was copied in by hand.
                const how: []const u8 = if (installed.repository == null) " BY HAND" else "";
                const have = installed.version orelse return .{ .text = if (installed.repository == null) "INSTALLED BY HAND" else "INSTALLED", .colour = canvas_module.gold };
                if (screen.actionFor(index) == .update) {
                    return .{ .text = std.mem.print(buffer, "INSTALLED {s}{s}, UPDATE TO {s}", .{ have, how, entry.version.? }) catch "UPDATE AVAILABLE", .colour = canvas_module.gold };
                }
                return .{ .text = std.mem.print(buffer, "INSTALLED {s}{s}", .{ have, how }) catch "INSTALLED", .colour = canvas_module.gold };
            },
        };
    }

    /// Draws the progress bar at the bottom of the panel, filled to the download's progress.
    fn drawBar(screen: ModCatalogue, canvas: Canvas) void {
        canvas.box(bar_at, .{ bar_width, bar_height });
        const progress = screen.install.transfer() orelse return;
        const fraction = progress.fraction() orelse return;
        const filled: i32 = @intFromFloat(@round(fraction * @as(f32, @floatFromInt(bar_width - 2 * bar_inside))));
        if (filled <= 0) return;
        canvas.wipe(.{ bar_at[0] + bar_inside, bar_at[1] + bar_inside }, .{ bar_at[0] + bar_inside + filled - 1, bar_at[1] + bar_height - bar_inside - 1 }, canvas_module.gold);
    }
};

/// A line of the panel's status, with its colour.
const Note = struct { text: []const u8, colour: [3]f32 };

/// The note about the repository `failed`, which couldn't be read, written into `buffer`: its
/// name and why, such as `CAN'T READ MINE: NOT FOUND ON THE SERVER`.
fn repositoryNote(buffer: *[name_buffer]u8, failed: Failed) []const u8 {
    var writer: Io.Writer = .fixed(buffer);
    writer.writeAll("CAN'T READ ") catch {};
    for (failed.name) |byte| writer.writeByte(std.ascii.toUpper(byte)) catch break;
    writer.print(": {s}", .{failed.failure.words()}) catch {};
    return writer.buffered();
}

/// The layout of the status line: up to two lines.
const status_lines: Canvas.Lines = .{ .width = details_lines.width, .height = details_lines.height, .most = 2 };

/// A line of the panel's facts about a mod: its prefix, such as `VERSION `, its value where the
/// catalogue gives one, and its colour.
const Fact = struct { prefix: []const u8, value: ?[]const u8, colour: [3]f32 };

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

/// How much of a download has arrived, written into `buffer`: `64.3 MB OF 153.7 MB`, or only
/// what has arrived where the size is unknown (`total` is 0).
fn receivedText(buffer: *[name_buffer]u8, received: u64, total: u64) []const u8 {
    var have: [name_buffer]u8 = undefined;
    const arrived = sizeText(&have, received);
    if (total == 0) return std.mem.print(buffer, "{s}", .{arrived}) catch arrived;
    var whole: [name_buffer]u8 = undefined;
    return std.mem.print(buffer, "{s} OF {s}", .{ arrived, sizeText(&whole, total) }) catch arrived;
}

/// A download's speed in bytes per second and the seconds left, where they are known, written
/// into `buffer`: `6.1 MB/S, 2 MIN LEFT`.
fn speedText(buffer: *[name_buffer]u8, speed: u64, seconds_left: ?u64) []const u8 {
    var size: [name_buffer]u8 = undefined;
    const per_second = sizeText(&size, speed);
    const seconds = seconds_left orelse return std.mem.print(buffer, "{s}/S", .{per_second}) catch "";
    var time: [name_buffer]u8 = undefined;
    return std.mem.print(buffer, "{s}/S, {s} LEFT", .{ per_second, timeText(&time, seconds) }) catch "";
}

/// A time left as the panel shows it, written into `buffer`: in seconds under a minute, else in
/// minutes, rounded up, with the hours from an hour on: `45 S`, `2 MIN`, `1 H 5 MIN`.
fn timeText(buffer: []u8, seconds: u64) []const u8 {
    if (seconds < std.time.s_per_min) return std.mem.print(buffer, "{d} S", .{seconds}) catch "";
    const minutes = std.math.divCeil(u64, seconds, std.time.s_per_min) catch unreachable;
    if (minutes < 60) return std.mem.print(buffer, "{d} MIN", .{minutes}) catch "";
    return std.mem.print(buffer, "{d} H {d} MIN", .{ minutes / 60, minutes % 60 }) catch "";
}

/// Where the name of the `place`th visible row starts.
fn nameAt(place: usize) [2]i32 {
    return .{ name_x, first_row + @as(i32, @intCast(place)) * row_spacing };
}

/// The area of the name of the `place`th visible row, for the pointer: the row's height, and the
/// text's width plus a little on each side, as on the mods screen.
fn nameRect(place: usize) Rect {
    const at = nameAt(place);
    return .{ .x = @intCast(at[0] - name_reach), .y = @intCast(at[1]), .width = name_width + 2 * name_reach, .height = widgets.Box.size };
}

/// How far past a name's text the pointer still finds it, on each side.
const name_reach = 2;

fn nameCentre(place: usize) [2]i32 {
    return nameRect(place).centre();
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
    options: mod_options.Recorder = .{ .mod = "", .page = .{ .title = "", .options = &.{} } },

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

test "the rows are the catalogue's mods under their categories, and the panel says which are installed" {
    var fixture: Fixture = undefined;
    try fixture.initOffline();
    defer fixture.deinit();
    const screen = &fixture.screen;
    try std.testing.expectEqual(3, screen.count());
    try std.testing.expectEqual(5, screen.row_count);
    try std.testing.expectEqualDeep(&[_]Row{ .{ .heading = 0 }, .{ .mod = 0 }, .{ .mod = 1 }, .{ .heading = 1 }, .{ .mod = 2 } }, screen.rows[0..5]);
    var heading: [name_buffer]u8 = undefined;
    try std.testing.expectEqualStrings("- SHIPS", screen.headingOf(&heading, 0));
    try std.testing.expectEqualStrings("- OTHER MODS", screen.headingOf(&heading, 1));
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
    try std.testing.expectEqualStrings("INSTALLED 1.2 BY HAND, UPDATE TO 1.3", screen.statusLine(&buffer, 0).?.text);
    try std.testing.expectEqualStrings("NEEDS OPENRELIANT 99.0", screen.statusLine(&buffer, 1).?.text);
    try std.testing.expectEqualStrings("INSTALLED 1.0 BY HAND AS A FOLDER: INSTALL WON'T REPLACE IT", screen.statusLine(&buffer, 2).?.text);
    // The repository that can't be read is named above the list, in capitals.
    try std.testing.expectEqualStrings("CAN'T READ MINE: NOT FOUND ON THE SERVER", repositoryNote(&buffer, .{ .gpa = std.testing.allocator, .name = @constCast("mine"), .failure = .not_found }));
    try std.testing.expectEqualStrings("Alpha mod 1.3", nameOf(&buffer, screen.entries()[0]));
    try std.testing.expectEqualStrings("gamma 2.0", nameOf(&buffer, screen.entries()[2]));
}

test "clicking a name selects the mod, and INSTALL is active only when it does something" {
    var fixture: Fixture = undefined;
    try fixture.initOffline();
    defer fixture.deinit();
    const screen = &fixture.screen;
    try std.testing.expectEqual(Item{ .button = .install }, screen.itemAt(Button.install.rect().centre()).?);
    try std.testing.expectEqual(Item{ .button = .reload }, screen.itemAt(Button.reload.rect().centre()).?);
    // Beta is in the third row, after Alpha under SHIPS.
    _ = fixture.click(nameCentre(2));
    try std.testing.expectEqual(1, screen.chosen.?);
    try std.testing.expectEqual(null, screen.itemAt(Button.install.rect().centre()));
    try std.testing.expectEqual(null, fixture.click(Button.install.rect().centre()));
    try std.testing.expectEqual(null, screen.installing);
    try std.testing.expectEqual(Item{ .scroll = .down }, screen.itemAt(arrows.rect(.down).centre()).?);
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
    try std.testing.expectEqualStrings("+ SHIPS", screen.headingOf(&heading, 0));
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
    try std.testing.expectEqual(Leave{ .mods = .{ .installed = false } }, fixture.click(Button.ok.rect().centre()).?);
    try std.testing.expectEqual(Leave.main_menu, fixture.click(Button.leave.rect().centre()).?);
    fixture.screen.installed_any = true;
    fixture.keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(Leave{ .mods = .{ .installed = true } }, fixture.screen.frame(fixture.context(.{})).?);
    // Opening the screen again resets the flag.
    fixture.keyboard = .{};
    fixture.screen.enter(fixture.context(.{}));
    try std.testing.expectEqual(Leave{ .mods = .{ .installed = false } }, fixture.click(Button.ok.rect().centre()).?);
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
    try std.testing.expectEqual(null, fixture.click(Button.install.rect().centre()));
    try std.testing.expectEqual(0, screen.installing.?);
    try std.testing.expect(!screen.canReload());
    try std.testing.expectEqual(null, screen.itemAt(Button.reload.rect().centre()));
    _ = try catalogue.testing.wait(&screen.install);
    // The next pass takes the install in: the archive is in the mods folder with its checksum file,
    // the panel says so, and OK tells the mods screen.
    try std.testing.expectEqual(null, screen.frame(fixture.context(.{})));
    try std.testing.expectEqual(null, screen.installing);
    try std.testing.expect(screen.installed_any);
    try std.testing.expect(screen.canReload());
    var buffer: [name_buffer]u8 = undefined;
    try std.testing.expectEqualStrings("INSTALLED: RESTART TO APPLY", screen.statusLine(&buffer, 0).?.text);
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
    try std.testing.expectEqual(Leave{ .mods = .{ .installed = true } }, fixture.click(Button.ok.rect().centre()).?);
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
    try std.testing.expectEqual(null, fixture.click(Button.install.rect().centre()));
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
    try std.testing.expectEqual(null, fixture.click(Button.install.rect().centre()));
    try std.testing.expect(screen.install.cancelling());
    try std.testing.expectEqual(0, screen.installing.?);
    try std.testing.expectEqual(.none, screen.action());
    var buffer: [name_buffer]u8 = undefined;
    try std.testing.expectEqualStrings("CANCELING", screen.statusLine(&buffer, 0).?.text);
    try std.testing.expectEqual(.cancelled, try catalogue.testing.wait(&screen.install));
    // The next pass forgets the download: nothing was installed, the part file is gone, and the
    // panel shows Alpha as before, with its update to get.
    try std.testing.expectEqual(null, screen.frame(fixture.context(.{})));
    try std.testing.expectEqual(null, screen.installing);
    try std.testing.expect(!screen.installed_any);
    try std.testing.expect(screen.outcome == null);
    try std.testing.expect(screen.canReload());
    try std.testing.expectEqual(.update, screen.action());
    try std.testing.expectEqualStrings("INSTALLED 1.2 BY HAND, UPDATE TO 1.3", screen.statusLine(&buffer, 0).?.text);
    try std.testing.expectError(error.FileNotFound, fixture.tmp.dir.access(io, "mods/alpha.hog.part", .{}));
    try std.testing.expectEqual(Leave{ .mods = .{ .installed = false } }, fixture.click(Button.ok.rect().centre()).?);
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

test "the download's lines" {
    var buffer: [name_buffer]u8 = undefined;
    try std.testing.expectEqualStrings("64.3 MB OF 153.7 MB", receivedText(&buffer, 67_423_436, 161_166_131));
    try std.testing.expectEqualStrings("512 KB", receivedText(&buffer, 512 * 1024, 0));
    try std.testing.expectEqualStrings("6.1 MB/S, 2 MIN LEFT", speedText(&buffer, 6_396_314, 95));
    try std.testing.expectEqualStrings("850 KB/S", speedText(&buffer, 850 * 1024, null));
    try std.testing.expectEqualStrings("45 S", timeText(&buffer, 45));
    try std.testing.expectEqualStrings("1 MIN", timeText(&buffer, 60));
    try std.testing.expectEqualStrings("2 MIN", timeText(&buffer, 61));
    try std.testing.expectEqualStrings("1 H 5 MIN", timeText(&buffer, 3900));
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
    try std.testing.expectEqual(null, fixture.click(Button.reload.rect().centre()));
    try std.testing.expectEqual(0, screen.reading.?);
    try std.testing.expectEqual(null, screen.failed);
    try std.testing.expect(screen.loaded != null);
}

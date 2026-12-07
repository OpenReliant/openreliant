//! The mods screen (`ModManager`), which GAME OPTIONS' MODS button opens: a list of the mods in the
//! game's `mods` folder ([#497](https://github.com/OpenReliant/openreliant/issues/497)). A check box
//! turns each mod on or off, a box of up and down arrows sets the order the mods load in, and the
//! panel on the right shows the chosen mod's thumbnail, what its manifest says of it, the mods whose
//! files it replaces or that replace its, and why it doesn't load where it doesn't. The order
//! and the state are kept in `starlancer.ini`'s `[OpenReliantMods]` section (`bigfile.mods.Order`)
//! as they change, and take effect the next time OpenReliant starts, which the screen says while
//! they differ from what is loaded.
//!
//! It is laid out as the settings screen's controls tab is, on the same shapes
//! (`settings.shapes_name`): a framed list with the lists' arrows, a second frame beside it, and the
//! buttons of the settings screen. OK and MAIN MENU leave. REFRESH, where RESET DEFAULTS stands on the
//! settings screen, reads the `mods` folder again, to find the mods added or removed since OpenReliant
//! started. CANCEL CHANGES puts the mods back as they were when the screen opened. OPTIONS, in the
//! panel, opens the page of options the chosen mod's scripts offer, where it has one
//! (`mod_options`). GET MODS, above the list, opens the catalogue of mods on the web
//! (`mod_catalogue`) on the chosen mod. The filter button next to it limits the list to the mods
//! that are on, the ones that are off, or the ones with an update (`Filter`).
//!
//! The screen says which of its mods have an update in the catalogue
//! ([#1041](https://github.com/OpenReliant/openreliant/issues/1041)): with CHECK FOR UPDATES on, it
//! has the GET MODS screen read the repositories in the background as it opens, once per run,
//! and a mod the catalogue lists in a newer version is gold in the list, with UPDATE AVAILABLE in
//! its panel. With CHECK FOR UPDATES off, nothing is read, but a catalogue GET MODS has read serves
//! all the same.
//!
//! **Improvement:** the original can't load mods.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

/// The screen's own text, by the names a translation replaces it by.
pub const named = struct {
    pub const choose: ui.text.Ref = .of("mods.choose", "CHOOSE A MOD");
    pub const empty: ui.text.Ref = .of("mods.empty", "NO MODS FOUND");
    pub const empty_hint: ui.text.Ref = .of("mods.empty_hint", "PUT MODS IN THE MODS FOLDER");
    pub const title: ui.text.Ref = .of("mods.title", "MODS");
    pub const refresh: ui.text.Ref = .of("mods.refresh", "REFRESH");
    pub const get_mods: ui.text.Ref = .of("mods.get_mods", "GET MODS");
    /// The panel's facts about a mod: `{1}` is its version and its author.
    pub const version: ui.text.Ref = .of("mods.version", "VERSION {1}");
    pub const by: ui.text.Ref = .of("mods.by", "BY {1}");
    /// The update the catalogue offers: `{1}` is its version.
    pub const update_available: ui.text.Ref = .of("mods.update_available", "UPDATE {1} AVAILABLE IN GET MODS");
    /// The mods a mod shares files with: `{1}` is their names.
    pub const replaces: ui.text.Ref = .of("mods.replaces", "REPLACES FILES OF {1}");
    pub const replaced_by: ui.text.Ref = .of("mods.replaced_by", "FILES REPLACED BY {1}");
    /// Why a mod doesn't load: `{1}` is the mod it needs.
    pub const damaged: ui.text.Ref = .of("mods.damaged", "DAMAGED: NOT LOADED");
    pub const needs: ui.text.Ref = .of("mods.needs", "NEEDS {1}: NOT LOADED");
    pub const needs_above: ui.text.Ref = .of("mods.needs_above", "NEEDS {1} ABOVE IT: NOT LOADED");
    /// The filter button's labels (`Filter`).
    pub const show_all: ui.text.Ref = .of("mods.show_all", "SHOW ALL");
    pub const show_on: ui.text.Ref = .of("mods.show_on", "SHOW ON");
    pub const show_off: ui.text.Ref = .of("mods.show_off", "SHOW OFF");
    pub const show_updates: ui.text.Ref = .of("mods.show_updates", "SHOW UPDATES");
    /// What the list says when the filter leaves no mod in it.
    pub const none_on: ui.text.Ref = .of("mods.none_on", "NO MODS ON");
    pub const none_off: ui.text.Ref = .of("mods.none_off", "NO MODS OFF");
    pub const no_updates: ui.text.Ref = .of("mods.no_updates", "NO UPDATES");
};

const input = @import("../../input.zig");
const profile = @import("../../profile.zig");
const bigfile = @import("../bigfile.zig");
const hud = @import("../hud.zig");
const png = @import("../../../formats/png.zig");
const srtexture = @import("../../surrender/surrenderlib/srtexture.zig");
const canvas_module = @import("canvas.zig");
const language = @import("../language.zig");
const Canvas = canvas_module.Canvas;
const Pointer = canvas_module.Pointer;
const Arrow = canvas_module.Arrow;
const settings = @import("settings.zig");
const skin = @import("skin.zig");
const ui = @import("../../ui.zig");
const mod_options = @import("mod_options.zig");
const mod_catalogue = @import("mod_catalogue.zig");
const menus = @import("menus.zig");
const templates = @import("../../ui.zig").layout;

const Mod = bigfile.mods.Mod;
const Order = bigfile.mods.Order;
const FileSet = bigfile.mods.FileSet;

const log = std.log.scoped(.interface);

/// The movie that leads into the screen from GAME OPTIONS and the background it shows: the settings
/// screen's.
pub const opening = settings.opening(.game_options, .controls).?;

/// The most mods the list holds; a screen counts its rows in a byte, as the game's lists do.
const capacity = std.math.maxInt(u8);

/// The list's frame and the frame beside it that the chosen mod's manifest is written in, which
/// are the `list` and `details` panels of the screen's template (`menus.lists`) at full size: where
/// the controls tab has its panes (`0x0042CFC0`), but taller, down to the buttons. The lists'
/// arrows stand in the middle of the gap between the frames, at the frames' top.
pub const list_frame = Layout.frames(full_size)[0];
pub const details_frame = Layout.frames(full_size)[1];
pub const arrows = Layout.backdrop.arrows;

/// How wide the shapes of the lists' arrows are.
const arrows_width = 24;

/// The template solved at full size, as it is in the smallest window (`menus.smallest_window`).
const full_size = solved: {
    @setEvalBranchQuota(10_000);
    break :solved menus.templateOf(.lists).solveAt(canvas_module.size, 1, &.{});
};

/// The rows the list shows at once, and where they stand: the first row's check box, and how far
/// apart the rows are.
pub const shown_rows = 9;
pub const box_x = list_frame.x + menus.inset;
pub const first_row = list_frame.y + menus.inset;
pub const row_spacing = 26;

comptime {
    std.debug.assert(row_spacing >= menus.least_target);
}

/// How far right of its check box a row's name starts (`skin.check_gap`), and how far
/// before the list's arrows it ends.
const name_gap = skin.check_gap;
const name_margin = 8;

/// The note above the frames that says the changes need a restart, in gold. It ends where the
/// frames do, as the video tab's note ends where its pane does.
const restart_note = ui.page_screen.restart_to_apply;
pub const restart_note_above = 4 * menus.grid;

/// The title, in the place of the settings screen's tabs.
const title: ui.sheet.Label = .{ .ref = named.title, .at = .{ 320, settings.title_y }, .alignment = .centre, .font = .large, .colour = .bright };

/// What the list says in its middle when the `mods` folder holds no mods: two lines, a row apart.
const empty_notes = [_]ui.text.Ref{ named.empty, named.empty_hint };

/// Which mods the list shows. The filter button above the list moves to the next choice on each
/// click: all the mods, the mods that are on, the mods that are off, and the mods with an update in
/// the catalogue. The arrows that set the load order show only with all the mods listed, the one
/// view where the list's order is the load order.
pub const Filter = enum {
    all,
    on,
    off,
    updates,

    /// The button's label.
    fn label(filter: Filter) ui.text.Ref {
        return switch (filter) {
            .all => named.show_all,
            .on => named.show_on,
            .off => named.show_off,
            .updates => named.show_updates,
        };
    }

    /// What the list says in its middle when the filter leaves no mod in it.
    fn emptyNote(filter: Filter) ui.text.Ref {
        return switch (filter) {
            .all => named.empty,
            .on => named.none_on,
            .off => named.none_off,
            .updates => named.no_updates,
        };
    }

    /// The filter after this one, back to `all` after the last.
    fn next(filter: Filter) Filter {
        const values = std.enums.values(Filter);
        return values[(@as(usize, @backingInt(filter)) + 1) % values.len];
    }
};

/// What the panel says in its middle when no mod is chosen.
/// How the panel lays out the chosen mod's manifest, from the frame's corner.
pub const details_inside = menus.inset;
pub const details_lines: ui.draw.Lines = .{ .width = details_frame.width - 2 * details_inside, .height = 15, .most = 1 };
pub const description_lines: ui.draw.Lines = .{ .width = details_lines.width, .height = 15, .most = 9 };

/// The box the chosen mod's thumbnail fits in, at the panel's top, keeping its proportions, and the
/// gap below it. The description takes the lines left below it.
pub const thumbnail_box: [2]i32 = .{ details_lines.width, 70 };
pub const thumbnail_gap = 6;
/// The most pixels' bytes a thumbnail is read to, far more than the panel shows.
const most_thumbnail_bytes = std.fmt.parseIntSizeSuffix("16MiB", 10) catch unreachable;

/// The box of up and down arrows that moves the chosen mod up or down the order. It is gold, unlike
/// the list's arrows that scroll the list, and stands under them in the middle of the gap between
/// the frames, at the frames' foot.
/// The buttons, which are the settings screen's, REFRESH standing where its RESET DEFAULTS does.
const Button = enum {
    ok,
    leave,
    refresh,
    cancel_changes,

    fn settingsButton(button: Button) settings.Button {
        return switch (button) {
            .ok => .ok,
            .leave => .leave,
            .refresh => .reset_defaults,
            .cancel_changes => .cancel_changes,
        };
    }

    fn rect(button: Button) ui.layout.Area {
        return button.settingsButton().rect();
    }

    fn shown(button: Button) ui.sheet.Item {
        return switch (button) {
            .refresh => button.settingsButton().labelled(named.refresh),
            .ok, .leave, .cancel_changes => button.settingsButton().shown(.game_options),
        };
    }
};

/// OPTIONS, at the foot of the panel, and GET MODS, above the list on the left, opposite the
/// restart note: buttons of the settings screen's shapes, 25 by 16, with their labels to the right
/// as the right column's buttons have theirs, and found 100 by 15 as they are. GET MODS opens the
/// GET MODS screen (`mod_catalogue`), and shows only when the settings file names a repository
/// (`bigfile.catalogue.Repositories`). The filter button (`Filter`) stands right of GET MODS,
/// `filter_from` from the list's left edge.
const button_height = 16;
const options_label_from = 33;
const filter_from = 110;
/// The game's own OPTIONS, which the button to a mod's options is labelled with.
const options_string = 0xC1;

/// Where the list, the panel and their controls stand in a window, and how large they are drawn.
///
/// **Improvement:** on a large window the frames stay where they are on the background, but what
/// they hold is drawn smaller (`share`), as the screen's template says (`menus.lists`), and as in
/// the multiplayer browser. The list then shows more rows and the panel holds longer lines. The
/// title and the settings screen's buttons keep their size. In an 800 by 600 window the layout is
/// the screen's constants above (`backdrop`).
pub const Layout = struct {
    /// How large the frames' contents are drawn, as a share of the size that fits the window
    /// (`Canvas.share`). The fields below are positions on a canvas drawn at this share.
    share: f32,
    list_frame: templates.Area,
    details_frame: templates.Area,
    arrows: ui.widgets.ListArrows,
    movers: ui.widgets.BoxedPair(Arrow),
    shown_rows: u8,
    /// How far the last row shown stands below the first.
    rows_span: i32,
    details_lines: ui.draw.Lines,
    description_lines: ui.draw.Lines,
    note_lines: ui.draw.Lines,
    thumbnail_box: [2]i32,

    /// The layout at full size, the screen's constants.
    pub const backdrop: Layout = .of(1);

    /// The layout in a window of `window`.
    pub fn forWindow(window: [2]u32) Layout {
        return .from(menus.templateOf(.lists).solve(window, &.{}));
    }

    /// The layout with the frames' contents drawn at `share`.
    pub fn of(share: f32) Layout {
        return .from(menus.templateOf(.lists).solveAt(canvas_module.size, share, &.{}));
    }

    /// The list's frame and the panel's, as the template is solved.
    fn frames(solved: templates.Solved) [2]templates.Area {
        return .{ solved.areas[menus.panel(menus.lists, "list")], solved.areas[menus.panel(menus.lists, "details")] };
    }

    /// The layout of the template as it is solved.
    fn from(solved: templates.Solved) Layout {
        const share = solved.share;
        const list, const details = frames(solved);
        const height = list.height;
        const span = height - 2 * menus.inset - skin.settings.check.size;
        const rows = @divTrunc(span, row_spacing) + 1;
        const width = details.width - 2 * details_inside;
        return .{
            .share = share,
            .list_frame = list,
            .details_frame = details,
            .arrows = skin.listArrows(.{ @divTrunc(list.right() + details.x - arrows_width, 2), list.y }),
            .movers = skin.moveArrows(.{ @divTrunc(list.right() + details.x - skin.move_arrows_size[0], 2), list.y + height - skin.move_arrows_size[1] }),
            .shown_rows = @intCast(std.math.clamp(rows, 1, capacity)),
            .rows_span = span,
            .details_lines = .{ .width = width, .height = details_lines.height, .most = 1 },
            .description_lines = .{ .width = width, .height = description_lines.height, .most = @intFromFloat(@round(@as(f32, @floatFromInt(description_lines.most)) / share)) },
            .note_lines = .{ .width = width, .height = note_lines.height, .most = note_lines.most },
            .thumbnail_box = .{ width, @intFromFloat(@round(@as(f32, @floatFromInt(thumbnail_box[1])) / share)) },
        };
    }

    /// The point `at` of the full size screen, where the pointer is found, on a canvas drawn at
    /// the layout's share. Both canvases are centred in the window.
    pub fn point(layout: Layout, at: [2]i32) [2]i32 {
        return templates.pointAt(canvas_module.size, at, layout.share);
    }

    /// The canvas the frames' contents are drawn on.
    pub fn inner(layout: Layout, canvas: Canvas) Canvas {
        return canvas.drawnAt(layout.share);
    }

    /// The check box of the row shown `place`th from the top, with its name beside it.
    fn checkBox(layout: Layout, place: usize) ui.widgets.Check {
        return skin.check(.{ layout.boxX(), layout.rowTop(place) }, name_gap, 4);
    }

    /// The top of the row shown `place`th from the top. The rows are spread over the whole frame,
    /// the first and the last `menus.inset` inside it, so they stand `row_spacing` apart or a
    /// little more, and no room is left under the last.
    pub fn rowTop(layout: Layout, place: usize) i32 {
        const gaps: i32 = @max(1, @as(i32, layout.shown_rows) - 1);
        const below = @divTrunc(@as(i32, @intCast(place)) * layout.rows_span + @divTrunc(gaps, 2), gaps);
        return layout.list_frame.y + menus.inset + below;
    }

    /// `list` shows as many rows as the layout has room for, as the window's size changes. It
    /// scrolls back where the rows below the first shown no longer fill it.
    pub fn fit(layout: Layout, list: *ui.list.Held) void {
        const rows = &list.rows;
        if (rows.shown == layout.shown_rows) return;
        rows.shown = layout.shown_rows;
        rows.first = @min(rows.first, rows.count -| rows.shown);
    }

    /// Where a note above the frames ends: at the panel's right edge, as RESTART TO APPLY does.
    pub fn noteAt(layout: Layout) [2]i32 {
        return .{ layout.details_frame.right(), layout.list_frame.y - restart_note_above };
    }

    /// Where the rows start: their check boxes on the mods screen, their names on the others.
    pub fn boxX(layout: Layout) i32 {
        return layout.list_frame.x + box_x - list_frame.x;
    }

    /// How wide a row's name can be, from where it starts to before the list's arrows.
    fn nameWidth(layout: Layout) i32 {
        return layout.list_frame.right() - layout.boxX() - name_gap - name_margin;
    }

    /// Where the pointer finds the name of the row shown `place`th from the top.
    fn nameRect(layout: Layout, place: usize) templates.Area {
        const box = layout.checkBox(place);
        return .{ .x = box.at[0] + name_gap - 2, .y = box.at[1], .width = layout.nameWidth() + 4, .height = skin.settings.check.size };
    }

    /// The middle of each frame, where the notes about an empty list or no choice are centred.
    pub fn listMiddle(layout: Layout) [2]i32 {
        return layout.list_frame.middle();
    }

    pub fn detailsMiddle(layout: Layout) [2]i32 {
        return layout.details_frame.middle();
    }

    fn optionsAt(layout: Layout) [2]i32 {
        const details = layout.details_frame;
        return .{ details.x + details_inside, details.y + details.height - details_inside - button_height };
    }

    fn catalogueAt(layout: Layout) [2]i32 {
        return .{ layout.list_frame.x, layout.list_frame.y - restart_note_above - 2 };
    }

    fn filterAt(layout: Layout) [2]i32 {
        const catalogue = layout.catalogueAt();
        return .{ catalogue[0] + filter_from, catalogue[1] };
    }

    fn optionsButton(layout: Layout) ui.sheet.Item {
        return buttonAt(layout.optionsAt(), .{ .string = options_string });
    }

    fn catalogueButton(layout: Layout) ui.sheet.Item {
        return buttonAt(layout.catalogueAt(), named.get_mods);
    }

    fn filterButton(layout: Layout, filter: Filter) ui.sheet.Item {
        return buttonAt(layout.filterAt(), filter.label());
    }

    fn optionsRect(layout: Layout) templates.Area {
        return buttonRect(layout.optionsAt());
    }

    fn catalogueRect(layout: Layout) templates.Area {
        return buttonRect(layout.catalogueAt());
    }

    fn filterRect(layout: Layout) templates.Area {
        return buttonRect(layout.filterAt());
    }

    fn restartNote(layout: Layout) ui.sheet.Label {
        return .{ .ref = restart_note, .at = layout.noteAt(), .alignment = .right, .colour = .notice };
    }

    /// The bottom of the room the description can take: above OPTIONS where it is shown.
    fn descriptionBottom(layout: Layout, has_options: bool) i32 {
        const details = layout.details_frame;
        return if (has_options) layout.optionsAt()[1] else details.y + details.height - details_inside;
    }

    /// The size `picture` is drawn at in the thumbnail's box (`thumbnailIn`).
    pub fn thumbnailSize(layout: Layout, picture: *const srtexture.Image) [2]i32 {
        return thumbnailIn(picture, layout.thumbnail_box);
    }

    fn buttonAt(at: [2]i32, words: ui.text.Ref) ui.sheet.Item {
        return .button(settings.button_shapes, buttonRect(at), at, .{ .ref = words, .at = .{ at[0] + options_label_from, at[1] - 1 }, .lit = .bright });
    }

    fn buttonRect(at: [2]i32) templates.Area {
        return .{ .x = at[0], .y = at[1], .width = 100, .height = 15 };
    }
};

/// A mod in the list and whether it is on.
const Row = struct {
    mod: *const Mod,
    on: bool,

    /// Its name on the screen: the manifest's, or its name in the `mods` folder.
    fn title(row: Row) []const u8 {
        return row.mod.about(.name) orelse row.mod.name;
    }

    /// Whether the settings file can keep it (`Order.listable`). A mod that can't be is on, and
    /// stays where the mods the list lacks load.
    fn listable(row: Row) bool {
        return Order.listable(row.mod.name);
    }

    /// Whether it is an archive that doesn't match its checksum file, which doesn't load.
    fn damaged(row: Row) bool {
        return row.mod.checksum == .mismatch;
    }
};

/// The thumbnails of the mods chosen so far, by their names, each read once and kept until the
/// front end closes (`deinit`), as the device keeps a picture it draws for good. The GET MODS
/// screen keeps the catalogue's thumbnails in one too, by the mods' ids.
pub const Thumbnails = struct {
    gpa: ?Allocator = null,
    entries: std.ArrayList(Entry) = .empty,
    /// How many times REFRESH has read the `mods` folder again; only the thumbnails read since
    /// the last time are used, as a mod's thumbnail may have changed.
    listing: u32 = 0,

    /// A thumbnail kept: the mod's name, the listing it was read in, and its picture, or null for
    /// a mod without one.
    pub const Entry = struct { name: []u8, listing: u32, image: ?*srtexture.Image };

    /// `mod`'s thumbnail, read the first time it is asked for in this listing; null if it has
    /// none, or it can't be read, which the log says.
    fn of(thumbnails: *Thumbnails, gpa: Allocator, mod: *const Mod) ?*srtexture.Image {
        if (thumbnails.kept(mod.name)) |entry| return entry.image;
        const image = read(gpa, mod);
        return if (thumbnails.keep(gpa, mod.name, image)) image else null;
    }

    /// The thumbnail kept for the mod `name` in this listing, if there is one.
    pub fn kept(thumbnails: Thumbnails, name: []const u8) ?Entry {
        for (thumbnails.entries.items) |entry| {
            if (entry.listing == thumbnails.listing and std.mem.eql(u8, entry.name, name)) return entry;
        }
        return null;
    }

    /// Keeps `image`, or none, as the thumbnail of the mod `name` in this listing. Returns false
    /// when there is no memory to keep it; the image is freed then.
    pub fn keep(thumbnails: *Thumbnails, gpa: Allocator, name: []const u8, image: ?*srtexture.Image) bool {
        thumbnails.gpa = gpa;
        const copied = gpa.dupe(u8, name) catch {
            forgetThumbnail(gpa, image);
            return false;
        };
        thumbnails.entries.append(gpa, .{ .name = copied, .listing = thumbnails.listing, .image = image }) catch {
            gpa.free(copied);
            forgetThumbnail(gpa, image);
            return false;
        };
        return true;
    }

    /// `mod`'s thumbnail decoded, with its mipmaps; null if it has none, or it can't be read.
    fn read(gpa: Allocator, mod: *const Mod) ?*srtexture.Image {
        const bytes = (mod.thumbnail(gpa) catch |err| {
            log.warn("{s}: can't read {s}: {s}", .{ mod.name, bigfile.mods.thumbnail_name, @errorName(err) });
            return null;
        }) orelse return null;
        defer gpa.free(bytes);
        return decodeThumbnail(gpa, bytes, mod.name);
    }

    /// Frees every thumbnail kept.
    pub fn deinit(thumbnails: *Thumbnails) void {
        const gpa = thumbnails.gpa orelse return;
        for (thumbnails.entries.items) |entry| {
            forgetThumbnail(gpa, entry.image);
            gpa.free(entry.name);
        }
        thumbnails.entries.deinit(gpa);
        thumbnails.* = .{};
    }
};

/// Decodes the thumbnail of the mod `name` from the PNG `bytes`, with its mipmaps. Returns null if
/// it can't be decoded, with a warning in the log. The GET MODS screen uses it for the catalogue's
/// thumbnails too.
pub fn decodeThumbnail(gpa: Allocator, bytes: []const u8, name: []const u8) ?*srtexture.Image {
    const picture = png.readLimited(gpa, bytes, most_thumbnail_bytes) catch |err| {
        log.warn("{s}: the thumbnail is left out: {s}", .{ name, @errorName(err) });
        return null;
    };
    const image = gpa.create(srtexture.Image) catch {
        picture.deinit(gpa);
        return null;
    };
    image.* = srtexture.mipmapped(gpa, picture) catch {
        gpa.destroy(image);
        return null;
    };
    return image;
}

/// Frees a thumbnail made by `decodeThumbnail`, if there is one.
pub fn forgetThumbnail(gpa: Allocator, image: ?*srtexture.Image) void {
    const held = image orelse return;
    held.deinit(gpa);
    gpa.destroy(held);
}

/// The size `picture` is drawn at in the thumbnail's box: as large as fits, keeping its
/// proportions.
pub fn thumbnailSize(picture: *const srtexture.Image) [2]i32 {
    return thumbnailIn(picture, thumbnail_box);
}

/// The size `picture` is drawn at in `box`: as large as fits, keeping its proportions.
fn thumbnailIn(picture: *const srtexture.Image, box: [2]i32) [2]i32 {
    const width: f32 = @floatFromInt(picture.width());
    const height: f32 = @floatFromInt(picture.height());
    const fit = @min(@as(f32, @floatFromInt(box[0])) / width, @as(f32, @floatFromInt(box[1])) / height);
    return .{ @max(1, @as(i32, @intFromFloat(@round(width * fit)))), @max(1, @as(i32, @intFromFloat(@round(height * fit)))) };
}

/// What the pointer finds on the screen.
pub const Item = union(enum) {
    button: Button,
    options,
    /// GET MODS.
    catalogue,
    /// The filter button, which changes the mods the list shows.
    filter,
    /// An arrow that moves the chosen mod up or down the order.
    move: Arrow,
    scroll: Arrow,
    /// A row's check box, and a row's name, which chooses it, by the row's index in `rows`.
    check: u8,
    choose: u8,
};

/// What a pass of the screen reads, and changes.
pub const Context = struct {
    pointer: Pointer,
    keyboard: *input.Keyboard,
    /// `starlancer.ini`, which the order and the state of the mods are written to.
    settings_file: *profile.File,
    /// The timer's ticks (`game_ticks`), which a held arrow scrolls the list by.
    ticks: u32,
    /// The mods, and where to read them again.
    source: Source,
    /// The GET MODS screen, whose catalogue says which mods have an update; none says nothing.
    catalogue: ?*mod_catalogue.ModCatalogue = null,
    /// CHECK FOR UPDATES: whether the screen may have the catalogue read from the web.
    update_check: bool = false,
    /// The window's size in pixels, which the screen is laid out for (`Layout.forWindow`).
    window: [2]u32 = canvas_module.size,
};

/// How the screen ends.
pub const Leave = union(enum) {
    /// OK, MAIN MENU or Escape.
    end: settings.End,
    /// OPTIONS: on to the options of the mod of this name.
    options: []const u8,
    /// GET MODS: on to the GET MODS screen, on the mod of this id (`Mod.qualifier`) where one is
    /// chosen.
    catalogue: ?[]const u8,
};

/// The mods, and where to find them again.
pub const Source = struct {
    /// The mods OpenReliant started with.
    loaded: *const bigfile.Mods,
    /// What REFRESH opens the mods with: its allocator, the game's folder, and the OpenReliant
    /// version, which mods that need a later one are left out by (`bigfile.mods.Mods.installed`).
    gpa: Allocator,
    io: Io,
    game: Io.Dir,
    version: ?std.SemanticVersion,
    /// The pages of options the mods' scripts offer.
    pages: mod_options.Pages,
};

/// The screen's state.
pub const ModManager = struct {
    /// The mods in the order the list shows them, the first `count` of them.
    rows: [capacity]Row = undefined,
    count: u8 = 0,
    /// The rows as the screen opened, which CANCEL CHANGES puts back.
    kept: [capacity]Row = undefined,
    /// The mods OpenReliant started with, in load order.
    loaded: []const Mod = &.{},
    /// The row chosen, whose manifest the panel shows.
    chosen: ?u8 = null,
    /// Which mods the list shows. It stays the same when the screen is closed and opened again.
    filter: Filter = .all,
    /// The rows the list shows, by their indexes in `rows`, the first `shown_count` of them. They
    /// are picked again when the filter changes and when the rows are made or put back, but not
    /// when a mod is turned on or off: a mod turned off under SHOW ON stays in the list until the
    /// filter changes, so a second click can turn it back on. Under SHOW UPDATES they are picked
    /// again on each pass, since the catalogue can arrive while the screen is open.
    shown: [capacity]u8 = undefined,
    shown_count: u8 = 0,
    /// The list's scrolling, over the rows shown.
    list: ui.list.Held = skin.list(0, shown_rows, 0),
    /// The item under the pointer, lit while its button is up.
    lit: ?Item = null,
    /// Whether the press that chose an item is still down, which chooses nothing more until it
    /// comes up.
    held: bool = false,
    /// Whether the chosen mod's scripts offer a page of options, which OPTIONS opens; kept up to date
    /// as each pass begins.
    has_options: bool = false,
    /// Whether the settings file names a repository of mods, so GET MODS is shown.
    has_catalogue: bool = false,
    /// The mods REFRESH opened, which the rows are of from then on, until the screen is left
    /// (`release`).
    scanned: ?struct { gpa: Allocator, mods: bigfile.Mods } = null,
    /// The thumbnails read so far, which stay as the screen is left and opened again.
    thumbnails: Thumbnails = .{},
    /// The chosen mod's thumbnail, if it has one; kept up to date after each pass.
    thumbnail: ?*srtexture.Image = null,
    /// The rows whose mods hold files of the chosen mod's names; kept up to date after each pass.
    conflicts: Conflicts = .{},
    /// The GET MODS screen, whose catalogue the list and the panel show the updates from; kept up
    /// to date as the screen opens and each pass begins.
    catalogue: ?*const mod_catalogue.ModCatalogue = null,

    /// Opens the screen: the mods OpenReliant found, in the order the settings file gives them, and
    /// has the catalogue read where CHECK FOR UPDATES allows it.
    pub fn enter(screen: *ModManager, context: Context) void {
        screen.release();
        screen.* = .{ .loaded = context.source.loaded.list, .thumbnails = screen.thumbnails, .filter = screen.filter };
        screen.fill(context.source.loaded, .{ .profile = context.settings_file.profile });
        screen.kept = screen.rows;
        screen.catalogue = context.catalogue;
        screen.pick();
        screen.list = skin.list(screen.shown_count, Layout.forWindow(context.window).shown_rows, context.ticks);
        screen.chosen = screen.firstShown();
        screen.has_options = screen.optionsOf(context.source) != null;
        screen.has_catalogue = bigfile.catalogue.Repositories.of(context.settings_file.profile).any();
        screen.showThumbnail(context.source);
        screen.readCatalogue(context, .start);
    }

    /// Keeps the GET MODS screen for the updates, and has it read the catalogue in the background
    /// (`mod_catalogue.readInBackground`), where the screen opens (`.start`) with CHECK FOR UPDATES
    /// on and a repository to read. Each pass then takes in what has arrived
    /// (`mod_catalogue.continueReading`), so a reading GET MODS left behind goes on too.
    fn readCatalogue(screen: *ModManager, context: Context, step: enum { start, go_on }) void {
        const catalogue = context.catalogue orelse return;
        screen.catalogue = catalogue;
        const catalogue_context = catalogueContext(context);
        if (step == .start and context.update_check and screen.has_catalogue) catalogue.readInBackground(catalogue_context);
        catalogue.continueReading(catalogue_context);
    }

    /// What the GET MODS screen reads of a pass of this screen: the same.
    fn catalogueContext(context: Context) mod_catalogue.Context {
        return .{ .pointer = context.pointer, .keyboard = context.keyboard, .settings_file = context.settings_file, .ticks = context.ticks, .source = context.source, .window = context.window };
    }

    /// The version the catalogue offers for the mod of `row`, where it is newer than the mod's
    /// (`mod_catalogue.updateFor`); null without a catalogue.
    fn updateFor(screen: ModManager, row: Row) ?[]const u8 {
        const catalogue = screen.catalogue orelse return null;
        return catalogue.updateFor(row.mod);
    }

    /// The id of the chosen mod (`Mod.qualifier`), which GET MODS opens on; null when none is
    /// chosen.
    fn chosenQualifier(screen: ModManager) ?[]const u8 {
        const row = screen.chosen orelse return null;
        return screen.rows[row].mod.qualifier();
    }

    /// Lets go of the thumbnails, and what REFRESH opened, as the front end closes.
    pub fn deinit(screen: *ModManager) void {
        screen.release();
        screen.thumbnails.deinit();
        screen.thumbnail = null;
    }

    /// Takes the chosen mod's thumbnail for the panel (`Thumbnails.of`).
    fn showThumbnail(screen: *ModManager, source: Source) void {
        const row = screen.chosen orelse {
            screen.thumbnail = null;
            return;
        };
        screen.thumbnail = screen.thumbnails.of(source.gpa, screen.rows[row].mod);
    }

    /// Frees what REFRESH opened, as the screen is left.
    pub fn release(screen: *ModManager) void {
        if (screen.scanned) |*scanned| scanned.mods.close(scanned.gpa);
        screen.scanned = null;
    }

    /// Makes the rows of the mods of `mods`, the ones on and the ones off, in the order `order`
    /// gives. Beyond `capacity` they are left out, and stay as the settings file has them.
    fn fill(screen: *ModManager, mods: *const bigfile.Mods, order: Order) void {
        screen.count = 0;
        for ([_][]const Mod{ mods.list, mods.off, mods.damaged, mods.unmet }) |each| for (each) |*mod| {
            if (screen.count == capacity) {
                log.warn("the mods screen lists {d} mods; {s} and the rest are left out", .{ capacity, mod.name });
                return;
            }
            // Where it goes, among the rows before it, by the order.
            var at: u8 = screen.count;
            while (at > 0 and order.before(mod.name, screen.rows[at - 1].mod.name)) : (at -= 1) screen.rows[at] = screen.rows[at - 1];
            screen.rows[at] = .{ .mod = mod, .on = order.isOn(mod.name) };
            screen.count += 1;
        };
    }

    /// REFRESH: reads the `mods` folder again, so that the list has the mods added since, and not
    /// the ones removed, with the state and the order the settings file has. The list goes back to
    /// the top, with the mod that was chosen still chosen where it remains. The mods as they now
    /// stand are the ones CANCEL CHANGES puts back.
    pub fn refresh(screen: *ModManager, context: Context) Allocator.Error!void {
        const source = context.source;
        const order: Order = .{ .profile = context.settings_file.profile };
        var found: bigfile.Mods = try .installed(source.gpa, source.io, source.game, source.version, order);
        errdefer found.close(source.gpa);
        // The mods the rows are of now stay until the new rows are made, which find the chosen mod
        // by its name.
        var previous = screen.scanned;
        const chosen = screen.chosenName();
        screen.scanned = .{ .gpa = source.gpa, .mods = found };
        screen.thumbnails.listing +%= 1;
        screen.fill(&found, order);
        screen.kept = screen.rows;
        screen.pick();
        screen.list = skin.list(screen.shown_count, Layout.forWindow(context.window).shown_rows, context.ticks);
        screen.chooseNamed(chosen);
        if (previous) |*old| old.mods.close(old.gpa);
    }

    /// Chooses the row of the mod called `name`, ignoring case, and scrolls the list to it, if the
    /// list shows it. Otherwise it chooses the first row shown, or none.
    fn chooseNamed(screen: *ModManager, name: ?[]const u8) void {
        screen.chosen = screen.firstShown();
        const wanted = name orelse return;
        for (screen.shown[0..screen.shown_count]) |at| if (std.ascii.eqlIgnoreCase(screen.rows[at].mod.name, wanted)) {
            screen.chosen = at;
            screen.show(at);
        };
    }

    /// Whether the filter keeps `row` in the list.
    fn keeps(screen: ModManager, row: Row) bool {
        return switch (screen.filter) {
            .all => true,
            .on => row.on,
            .off => !row.on,
            .updates => screen.updateFor(row) != null,
        };
    }

    /// Picks the rows the list shows (`shown`), in the order of `rows`.
    fn pick(screen: *ModManager) void {
        screen.shown_count = 0;
        for (screen.rows[0..screen.count], 0..) |row, at| if (screen.keeps(row)) {
            screen.shown[screen.shown_count] = @intCast(at);
            screen.shown_count += 1;
        };
    }

    /// Picks the rows shown again and keeps the list's scrolling inside them. The mod called
    /// `chosen` is chosen if the list still shows it; otherwise the first row shown is chosen.
    fn repick(screen: *ModManager, chosen: ?[]const u8) void {
        screen.pick();
        const rows = &screen.list.rows;
        rows.count = screen.shown_count;
        rows.first = @min(rows.first, rows.count -| rows.shown);
        screen.chooseNamed(chosen);
    }

    /// The filter button: on to the next filter, with the list from the top.
    fn changeFilter(screen: *ModManager) void {
        screen.filter = screen.filter.next();
        screen.list.rows.first = 0;
        screen.repick(screen.chosenName());
    }

    /// The name of the chosen mod in the `mods` folder; null when none is chosen.
    fn chosenName(screen: ModManager) ?[]const u8 {
        const row = screen.chosen orelse return null;
        return screen.rows[row].mod.name;
    }

    /// The first row the list shows; null when it shows none.
    fn firstShown(screen: ModManager) ?u8 {
        return if (screen.shown_count > 0) screen.shown[0] else null;
    }

    /// Where the list shows `row` among the rows shown; null if the filter hides it.
    fn placeOf(screen: ModManager, row: u8) ?u8 {
        for (screen.shown[0..screen.shown_count], 0..) |at, place| if (at == row) return @intCast(place);
        return null;
    }

    /// Whether the arrows that set the load order are shown: only with every mod listed, where
    /// the list's order is the load order.
    fn ordering(screen: ModManager) bool {
        return screen.filter == .all;
    }

    /// A pass of the screen's loop: how it ends, once it does. What it can't write to the settings
    /// file is logged.
    pub fn frame(screen: *ModManager, context: Context) ?Leave {
        defer screen.showThumbnail(context.source);
        defer screen.conflicts.update(context.source.gpa, screen.*);
        return screen.pass(context) catch |err| {
            log.warn("the mods are not kept: {s}", .{@errorName(err)});
            return null;
        };
    }

    /// Escape ends the screen, as OK does: the changes are kept as they are made. The wheel and the
    /// keys scroll the list, then the item under the pointer is chosen as the pointer's button goes
    /// down, and lit while it is up.
    fn pass(screen: *ModManager, context: Context) Allocator.Error!?Leave {
        if (context.keyboard.pressed(input.scan.escape, .none, true)) return .{ .end = .back };
        var pointer = context.pointer;
        if (pointer.down and screen.held) pointer.down = false else screen.held = false;
        screen.lit = null;
        const layout: Layout = .forWindow(context.window);
        layout.fit(&screen.list);
        screen.list.scrollBy(pointer.wheel, canvas_module.heldArrow(context.keyboard), context.ticks);
        screen.has_options = screen.optionsOf(context.source) != null;
        screen.has_catalogue = bigfile.catalogue.Repositories.of(context.settings_file.profile).any();
        screen.readCatalogue(context, .go_on);
        if (screen.filter == .updates) screen.repick(screen.chosenName());
        const under = screen.itemIn(layout, pointer.at) orelse return null;
        if (!pointer.down) {
            screen.lit = under;
            return null;
        }
        screen.held = true;
        switch (under) {
            .button => |button| switch (button) {
                .ok => return .{ .end = .back },
                .leave => return .{ .end = .main_menu },
                .refresh => try screen.refresh(context),
                .cancel_changes => try screen.cancel(context),
            },
            .options => if (screen.optionsOf(context.source)) |mod| return .{ .options = mod },
            .catalogue => return .{ .catalogue = screen.chosenQualifier() },
            .filter => screen.changeFilter(),
            .move => |way| try screen.move(way, context),
            .scroll => |way| {
                screen.list.scrollHeld(way, context.ticks);
                screen.held = false;
            },
            .check => |row| try screen.toggle(row, context),
            .choose => |row| screen.chosen = row,
        }
        return null;
    }

    /// What the pointer finds at `at` on the full size screen (`Layout.backdrop`).
    pub fn itemAt(screen: ModManager, at: [2]i32) ?Item {
        return screen.itemIn(.backdrop, at);
    }

    /// What the pointer finds at `at` with the screen laid out as `layout`: the buttons, then the
    /// list's arrows, then the rows shown. `at` is on the full size screen, where the buttons
    /// stand; the rest is found on the layout's canvas. The arrows that set the load order are
    /// found only where they are shown (`ordering`).
    fn itemIn(screen: ModManager, layout: Layout, at: [2]i32) ?Item {
        for (std.enums.values(Button)) |button| if (button.rect().holds(at)) return .{ .button = button };
        const inside = layout.point(at);
        if (screen.has_options and layout.optionsRect().holds(inside)) return .options;
        if (screen.has_catalogue and layout.catalogueRect().holds(inside)) return .catalogue;
        if (layout.filterRect().holds(inside)) return .filter;
        if (layout.arrows.itemAt(inside)) |arrow| return .{ .scroll = arrow };
        if (screen.ordering()) if (layout.movers.itemAt(inside)) |arrow| return .{ .move = arrow };
        for (screen.shown[screen.list.rows.first..screen.list.rows.end()], 0..) |row, place| {
            if (layout.checkBox(place).area().holds(inside)) return .{ .check = row };
            if (layout.nameRect(place).holds(inside)) return .{ .choose = row };
        }
        return null;
    }

    /// The name of the chosen mod, if its scripts offer a page of options the OPTIONS button
    /// opens: one that isn't a tab of another screen.
    fn optionsOf(screen: ModManager, source: Source) ?[]const u8 {
        const row = screen.chosen orelse return null;
        const name = screen.rows[row].mod.name;
        const page = source.pages.page(name) orelse return null;
        return if (page.parent.len == 0) name else null;
    }

    /// Turns the row's mod on or off, where the settings file can keep that.
    fn toggle(screen: *ModManager, row: u8, context: Context) Allocator.Error!void {
        const chosen = &screen.rows[row];
        if (!chosen.listable()) return;
        chosen.on = !chosen.on;
        screen.chosen = row;
        try screen.save(context);
    }

    /// Moves the chosen mod a place up or down the order, past a mod the settings file can keep.
    /// It does nothing while a filter hides some of the mods (`ordering`).
    fn move(screen: *ModManager, way: Arrow, context: Context) Allocator.Error!void {
        if (!screen.ordering()) return;
        const from = screen.chosen orelse return;
        const to = switch (way) {
            .up => if (from == 0) return else from - 1,
            .down => if (from + 1 == screen.count) return else from + 1,
        };
        if (!screen.rows[from].listable() or !screen.rows[to].listable()) return;
        std.mem.swap(Row, &screen.rows[from], &screen.rows[to]);
        screen.chosen = to;
        screen.show(to);
        try screen.save(context);
    }

    /// Scrolls the list to show `row`, if the filter keeps it.
    fn show(screen: *ModManager, row: u8) void {
        const place = screen.placeOf(row) orelse return;
        while (screen.list.place(place) == null) screen.list.rows.scroll(if (place < screen.list.rows.first) .up else .down);
    }

    /// CANCEL CHANGES: the mods as the screen opened, with the rows shown picked again.
    fn cancel(screen: *ModManager, context: Context) Allocator.Error!void {
        const chosen = screen.chosenName();
        screen.rows = screen.kept;
        screen.repick(chosen);
        try screen.save(context);
    }

    /// Writes the mods' order and state to the settings file.
    fn save(screen: ModManager, context: Context) Allocator.Error!void {
        var listed: [capacity]bigfile.mods.Listed = undefined;
        for (screen.rows[0..screen.count], listed[0..screen.count]) |row, *each| each.* = .{ .name = row.mod.name, .on = row.on };
        try Order.write(context.settings_file, listed[0..screen.count]);
    }

    /// Whether the mods that load, in their order, differ from the ones OpenReliant started with. A
    /// damaged archive never loads, nor a mod whose needs aren't met, so they count for neither.
    pub fn waits(screen: ModManager) bool {
        const loading = screen.loads();
        var at: usize = 0;
        for (screen.rows[0..screen.count], 0..) |row, place| {
            if (!loading.isSet(place)) continue;
            if (at == screen.loaded.len or !std.mem.eql(u8, row.mod.name, screen.loaded[at].name)) return true;
            at += 1;
        }
        return at != screen.loaded.len;
    }

    /// The screen's drawing, over the background: the title, the note while the mods wait for the
    /// next start, the list and the panel, the buttons, the one under the pointer lit, and
    /// OpenReliant's version. The pointer goes over it all, after what scripts draw
    /// (`canvas.Canvas.drawPointer`).
    pub fn draw(screen: ModManager, canvas: Canvas, art: *hud.Art) canvas_module.Error!void {
        const layout: Layout = .forWindow(canvas.window);
        const inner = layout.inner(canvas);
        try skin.with(canvas, art, ui.sheet.Label.paint, title, .{ canvas.strings.source(), false });
        if (screen.waits()) try skin.with(inner, art, ui.sheet.Label.paint, layout.restartNote(), .{ canvas.strings.source(), false });
        inner.frame(layout.list_frame);
        inner.frame(layout.details_frame);
        try screen.drawList(inner, layout, art);
        try screen.drawDetails(inner, layout);
        if (screen.has_options) try skin.paintItem(inner, art, layout.optionsButton(), std.meta.eql(screen.lit, Item.options));
        if (screen.has_catalogue) try skin.paintItem(inner, art, layout.catalogueButton(), std.meta.eql(screen.lit, Item.catalogue));
        try skin.paintItem(inner, art, layout.filterButton(screen.filter), std.meta.eql(screen.lit, Item.filter));
        for (std.enums.values(Button)) |button| {
            try skin.paintItem(canvas, art, button.shown(), std.meta.eql(screen.lit, Item{ .button = button }));
        }
        if (screen.ordering()) try skin.with(inner, art, ui.widgets.BoxedPair(Arrow).paint, layout.movers, .{screen.litArrow(.move)});
        try canvas.drawVersion();
    }

    /// The rows whose mods load, as the rows stand: the mods that are on, aren't damaged, and have
    /// each mod they need (`Mod.missing`) loading above them.
    fn loads(screen: ModManager) Rows {
        var loading: Rows = .empty;
        for (screen.rows[0..screen.count], 0..) |row, at| {
            if (!row.on or row.damaged()) continue;
            if (row.mod.missing(Loading{ .rows = screen.rows[0..at], .loads = &loading }) != null) continue;
            loading.set(at);
        }
        return loading;
    }

    /// The rows shown, each a check box and the mod's name, the chosen one white, one that is on but
    /// doesn't load red, one with an update in the catalogue gold, a mod that is off dim, and the
    /// arrows, the one under the pointer lit. With mods, but none the filter keeps, the list says
    /// so in its middle.
    fn drawList(screen: ModManager, canvas: Canvas, layout: Layout, art: *hud.Art) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = art };
        const surface = painter.surface();
        const source = canvas.strings.source();
        const middle = layout.listMiddle();
        if (screen.count == 0) {
            for (empty_notes, 0..) |note, line| {
                try surface.text(.small, .{ middle[0], middle[1] + @as(i32, @intCast(line)) * row_spacing }, source.words(note), .plain, .centre);
            }
        } else if (screen.shown_count == 0) {
            try surface.text(.small, middle, source.words(screen.filter.emptyNote()), .plain, .centre);
        }
        const loading = screen.loads();
        for (screen.shown[screen.list.rows.first..screen.list.rows.end()], 0..) |at, place| {
            const row = screen.rows[at];
            const box = layout.checkBox(place);
            try skin.with(canvas.dimmedUnless(row.listable()), art, ui.widgets.Check.paintBox, box, .{row.on});
            var name_text: [name_buffer]u8 = undefined;
            var encoded_name: [name_buffer]u8 = undefined;
            const is_chosen = if (screen.chosen) |chosen| chosen == at else false;
            const fails = row.damaged() or (row.on and !loading.isSet(at));
            const updatable = screen.updateFor(row) != null;
            const colour: ui.draw.Colour = if (fails) .failure else if (is_chosen) .bright else if (updatable) .notice else .plain;
            try surface.dimmedUnless(row.on).wrapped(.small, box.labelAt(), language.encodeOrKeep(&encoded_name, nameOf(&name_text, row)), colour, .left, .{ .width = layout.nameWidth(), .height = row_spacing, .most = 1 });
        }
        try skin.with(canvas, art, ui.widgets.ListArrows.paint, layout.arrows, .{screen.litArrow(.scroll)});
    }

    /// The arrow of the list's arrows (`.scroll`) or of the box that moves a mod (`.move`) that is
    /// lit.
    fn litArrow(screen: ModManager, comptime pair: enum { scroll, move }) ?Arrow {
        return switch (screen.lit orelse return null) {
            .scroll => |arrow| if (pair == .scroll) arrow else null,
            .move => |arrow| if (pair == .move) arrow else null,
            .button, .options, .catalogue, .filter, .check, .choose => null,
        };
    }

    /// The chosen mod's thumbnail, if it has one, then its manifest: its name, version and author,
    /// its description and its page; then the mods whose files it replaces, the mods that replace
    /// its, and why it isn't loaded where it isn't: an archive that doesn't match its checksum file,
    /// or a mod it needs that doesn't load above it.
    fn drawDetails(screen: ModManager, canvas: Canvas, layout: Layout) canvas_module.Error!void {
        const painter: skin.Painter = .{ .canvas = canvas, .art = null };
        const surface = painter.surface();
        const chosen = screen.chosen orelse return surface.text(.small, layout.detailsMiddle(), canvas.strings.source().words(named.choose), .plain, .centre);
        const row = screen.rows[chosen];
        const x = layout.details_frame.x + details_inside;
        var y = layout.details_frame.y + details_inside;
        if (screen.thumbnail) |picture| {
            const size = layout.thumbnailSize(picture);
            canvas.imageOver(picture, .{ x + @divTrunc(layout.details_lines.width - size[0], 2), y }, size);
            y += size[1] + thumbnail_gap;
        }
        var buffer: [name_buffer]u8 = undefined;
        try surface.wrapped(.small, .{ x, y }, language.encodeOrKeep(&buffer, row.title()), .bright, .left, layout.details_lines);
        y += layout.details_lines.height;
        const source = canvas.strings.source();
        const facts = [_]struct { ui.text.Ref, ?[]const u8 }{ .{ named.version, row.mod.about(.version) }, .{ named.by, row.mod.about(.author) } };
        for (facts) |fact| if (fact[1]) |value| {
            var encoded: [name_buffer]u8 = undefined;
            const line = source.filled(&buffer, fact[0], &.{value});
            try surface.wrapped(.small, .{ x, y }, language.encodeOrKeep(&encoded, line), .plain, .left, layout.details_lines);
            y += layout.details_lines.height;
        };
        // The update the catalogue offers, in gold like RESTART TO APPLY, so that it stands out.
        if (screen.updateFor(row)) |version| {
            const line = source.filled(&buffer, named.update_available, &.{version});
            try surface.wrapped(.small, .{ x, y }, line, .notice, .left, layout.note_lines);
            y += layout.note_lines.height * @as(i32, @intCast(surface.lineCount(.small, line, layout.note_lines)));
        }
        // What goes below the description: its page, its conflicts and why it doesn't load.
        var texts: [4][name_buffer]u8 = undefined;
        var encoded: [4][name_buffer]u8 = undefined;
        var notes: [4]Note = undefined;
        var count: usize = 0;
        if (row.mod.about(.url)) |url| {
            notes[count] = .{ .text = url, .colour = .notice };
            count += 1;
        }
        const conflicts = [_]struct { ui.text.Ref, *const Rows }{ .{ named.replaces, &screen.conflicts.before }, .{ named.replaced_by, &screen.conflicts.after } };
        for (conflicts) |conflict| if (conflict[1].count() > 0) {
            notes[count] = .{ .text = language.encodeOrKeep(&encoded[count], screen.listOf(source, &texts[count], conflict[0], conflict[1].*)), .colour = .plain };
            count += 1;
        };
        if (screen.failure(source, &texts[count], chosen)) |why| {
            notes[count] = .{ .text = language.encodeOrKeep(&encoded[count], why), .colour = .failure };
            count += 1;
        }
        var lines_below: i32 = 0;
        for (notes[0..count]) |note| lines_below += @intCast(surface.lineCount(.small, note.text, layout.note_lines));
        if (row.mod.about(.description)) |text| {
            var described: [description_buffer]u8 = undefined;
            const description = language.encodeOrKeep(&described, text);
            // As many lines as fit above the notes below it and the OPTIONS button.
            const bottom = layout.descriptionBottom(screen.has_options);
            const room = @divTrunc(bottom - y, layout.details_lines.height) - lines_below;
            var shown = layout.description_lines;
            shown.most = @min(layout.description_lines.most, @as(usize, @intCast(@max(room, 1))));
            try surface.wrapped(.small, .{ x, y }, description, .plain, .left, shown);
            y += shown.height * @as(i32, @intCast(surface.lineCount(.small, description, shown)));
        }
        for (notes[0..count]) |note| {
            try surface.wrapped(.small, .{ x, y }, note.text, note.colour, .left, layout.note_lines);
            y += layout.note_lines.height * @as(i32, @intCast(surface.lineCount(.small, note.text, layout.note_lines)));
        }
    }

    /// `text` in `source`'s words, with the names of the mods of `listed` in its place, separated
    /// by commas, written in `buffer`; cut short where they don't fit.
    fn listOf(screen: ModManager, source: ui.text.Source, buffer: *[name_buffer]u8, text: ui.text.Ref, listed: Rows) []const u8 {
        var names: [name_buffer]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&names);
        var each = listed.iterator(.{});
        var first = true;
        while (each.next()) |at| {
            writer.print("{s}{s}", .{ if (first) "" else ", ", screen.rows[at].title() }) catch break;
            first = false;
        }
        return source.filled(buffer, text, &.{writer.buffered()});
    }

    /// Why the mod of row `at` doesn't load, in `source`'s words, written in `buffer`; null where
    /// it does, or is off.
    fn failure(screen: ModManager, source: ui.text.Source, buffer: *[name_buffer]u8, at: u8) ?[]const u8 {
        const row = screen.rows[at];
        if (row.damaged()) return source.words(named.damaged);
        if (!row.on) return null;
        const loading = screen.loads();
        const needed = row.mod.missing(Loading{ .rows = screen.rows[0..at], .loads = &loading }) orelse return null;
        // A mod it needs that loads, but below it, is to be moved above it.
        for (screen.rows[0..screen.count], 0..) |other, place| {
            if (!std.ascii.eqlIgnoreCase(other.mod.qualifier(), needed)) continue;
            const above = place > at and loading.isSet(place);
            return source.filled(buffer, if (above) named.needs_above else named.needs, &.{other.title()});
        }
        return source.filled(buffer, named.needs, &.{needed});
    }
};

/// A set of rows, by their places in the list.
const Rows = std.StaticBitSet(capacity);

/// The rows above a mod's, whose mods load, which its needs are looked up in (`Mod.missing`).
const Loading = struct {
    rows: []const Row,
    loads: *const Rows,

    pub fn has(loading: Loading, name: []const u8) bool {
        for (loading.rows, 0..) |row, at| {
            if (loading.loads.isSet(at) and std.ascii.eqlIgnoreCase(row.mod.qualifier(), name)) return true;
        }
        return false;
    }
};

/// A line below a mod's description, in its colour.
const Note = struct { text: []const u8, colour: ui.draw.Colour };

/// How the lines below the description are laid out: up to two lines each.
const note_lines: ui.draw.Lines = .{ .width = details_lines.width, .height = details_lines.height, .most = 2 };

/// The rows whose mods hold files of the chosen mod's names, above it, whose files it replaces, and
/// below it, which replace its, among the mods that load. They are worked out again only when the
/// chosen mod or the rows change (`fingerprint`), since each mod's files are read through.
const Conflicts = struct {
    before: Rows = .empty,
    after: Rows = .empty,
    fingerprint: ?u64 = null,

    fn update(conflicts: *Conflicts, gpa: Allocator, screen: ModManager) void {
        var hash: std.hash.Wyhash = .init(0);
        hash.update(std.mem.asBytes(&screen.chosen));
        for (screen.rows[0..screen.count]) |row| {
            hash.update(std.mem.asBytes(&row.mod));
            hash.update(std.mem.asBytes(&row.on));
        }
        const fingerprint = hash.final();
        if (conflicts.fingerprint == fingerprint) return;
        conflicts.* = .{ .fingerprint = fingerprint };
        const chosen = screen.chosen orelse return;
        const loading = screen.loads();
        if (!loading.isSet(chosen)) return;
        var set: FileSet = FileSet.of(gpa, screen.rows[chosen].mod) catch |err| {
            log.warn("the mods' conflicts can't be found: {s}", .{@errorName(err)});
            return;
        };
        defer set.deinit(gpa);
        for (screen.rows[0..screen.count], 0..) |row, at| {
            if (at == chosen or !loading.isSet(at) or !set.sharedWith(row.mod)) continue;
            if (at < chosen) conflicts.before.set(at) else conflicts.after.set(at);
        }
    }
};

/// How long a name on the screen can be, in bytes.
pub const name_buffer = 256;

/// How long a description on the screen can be, in bytes. Every character is at least a pixel
/// wide, so a buffer of one byte per pixel of the description's lines holds more than they can
/// show, even on a large window, where they are the most and the widest.
pub const description_buffer = 8192;

test description_buffer {
    const lines = Layout.forWindow(.{ 7680, 4320 }).description_lines;
    try std.testing.expect(lines.most * @as(usize, @intCast(lines.width)) <= description_buffer);
}

/// A row's name and, after it, its version, written in `buffer`.
fn nameOf(buffer: *[name_buffer]u8, row: Row) []const u8 {
    const title_text = row.title();
    const version = row.mod.about(.version) orelse return title_text;
    return std.mem.print(buffer, "{s} {s}", .{ title_text, version }) catch title_text;
}

/// Where the tests click: the centres of the row shown `place`th from the top's check box and
/// name, and of OPTIONS, GET MODS and the box that moves a mod, on the full size screen.
fn boxCentre(place: usize) [2]i32 {
    return Layout.backdrop.checkBox(place).area().middle();
}

fn nameCentre(place: usize) [2]i32 {
    return Layout.backdrop.nameRect(place).middle();
}

const options_rect = Layout.backdrop.optionsRect();
const catalogue_rect = Layout.backdrop.catalogueRect();
const movers = Layout.backdrop.movers;

/// What the tests stand a screen in with: three folder mods in a `mods` folder, and a settings file.
const hog = @import("../../../formats/hog.zig");
const checksums = @import("../../../formats/checksums.zig");

const Fixture = struct {
    tmp: std.testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    mods: bigfile.Mods,
    file: profile.File,
    keyboard: input.Keyboard = .{},
    screen: ModManager = .{},
    /// The options of the mod `beta`.
    options: mod_options.Recorder,
    /// The GET MODS screen, and whether CHECK FOR UPDATES is on, which is off unless a test turns
    /// it on, so that nothing is read from the web.
    catalogue: mod_catalogue.ModCatalogue = .{},
    update_check: bool = false,

    fn init(fixture: *Fixture, text: []const u8) !void {
        const gpa = std.testing.allocator;
        const io = std.testing.io;
        fixture.tmp = std.testing.tmpDir(.{ .iterate = true });
        fixture.arena = .init(gpa);
        for ([_][]const u8{ "alpha", "beta", "gamma" }) |name| {
            const folder = try gpa.print("mods/{s}", .{name});
            defer gpa.free(folder);
            try fixture.tmp.dir.createDirPath(io, folder);
            const manifest = try gpa.print("{s}/mod.ini", .{folder});
            defer gpa.free(manifest);
            const contents = try gpa.print("[Mod]\nName={c}{s} mod\nVersion=1.0\nAuthor=Someone\nDescription=Changes the {s}.\n", .{ std.ascii.toUpper(name[0]), name[1..], name });
            defer gpa.free(contents);
            try fixture.tmp.dir.writeFile(io, .{ .sub_path = manifest, .data = contents });
            const scripted = try gpa.print("{s}/{s}.luau", .{ folder, name });
            defer gpa.free(scripted);
            try fixture.tmp.dir.writeFile(io, .{ .sub_path = scripted, .data = "return {}" });
        }
        fixture.file = .{ .arena = fixture.arena.allocator(), .profile = .{ .text = text } };
        fixture.mods = try .openOrdered(gpa, io, fixture.tmp.dir, null, .{ .profile = fixture.file.profile });
        fixture.keyboard = .{};
        fixture.options = .{ .mod = "beta", .kept = .{ .page = .{ .title = .{ .words = "BETA" }, .rows = &mod_options.test_options } } };
        fixture.catalogue = .{};
        fixture.update_check = false;
        fixture.screen = .{};
        fixture.screen.enter(fixture.context(.{}));
    }

    fn deinit(fixture: *Fixture) void {
        fixture.screen.deinit();
        fixture.catalogue.deinit();
        fixture.mods.close(std.testing.allocator);
        fixture.arena.deinit();
        fixture.tmp.cleanup();
    }

    fn context(fixture: *Fixture, pointer: Pointer) Context {
        return .{ .pointer = pointer, .keyboard = &fixture.keyboard, .settings_file = &fixture.file, .ticks = 0, .source = .{
            .loaded = &fixture.mods,
            .gpa = std.testing.allocator,
            .io = std.testing.io,
            .game = fixture.tmp.dir,
            .version = null,
            .pages = fixture.options.pages(),
        }, .catalogue = &fixture.catalogue, .update_check = fixture.update_check };
    }

    /// A click at `at`: the pointer there with its button up, then down.
    fn click(fixture: *Fixture, at: [2]i32) ?Leave {
        _ = fixture.screen.frame(fixture.context(.{ .at = at }));
        return fixture.screen.frame(fixture.context(.{ .at = at, .down = true }));
    }

    fn names(fixture: *const Fixture, buffer: *[capacity][]const u8) []const []const u8 {
        const listed = buffer[0..fixture.screen.count];
        for (fixture.screen.rows[0..fixture.screen.count], listed) |row, *name| name.* = row.mod.name;
        return listed;
    }
};

test "the rows are the mods in the order the settings file gives, the first chosen" {
    var fixture: Fixture = undefined;
    try fixture.init("[OpenReliantMods]\ngamma=1\nalpha=0\n");
    defer fixture.deinit();
    var buffer: [capacity][]const u8 = undefined;
    // The mods the file lists, in its order, then the others by name; alpha is off.
    try std.testing.expectEqualDeep(&[_][]const u8{ "gamma", "alpha", "beta" }, fixture.names(&buffer));
    try std.testing.expect(!fixture.screen.rows[1].on and fixture.screen.rows[2].on);
    try std.testing.expectEqual(0, fixture.screen.chosen.?);
    // What it started with has no alpha, and gamma before beta: the screen has nothing to apply.
    try std.testing.expectEqualStrings("gamma", fixture.mods.list[0].name);
    try std.testing.expect(!fixture.screen.waits());
}

test "a check box turns a mod on or off and the file keeps it" {
    var fixture: Fixture = undefined;
    try fixture.init("");
    defer fixture.deinit();
    try std.testing.expect(!fixture.screen.waits());
    // The second row's box.
    try std.testing.expectEqual(null, fixture.click(boxCentre(1)));
    try std.testing.expect(!fixture.screen.rows[1].on);
    try std.testing.expectEqualStrings("0", fixture.file.profile.value("OpenReliantMods", "beta").?);
    try std.testing.expectEqualStrings("1", fixture.file.profile.value("OpenReliantMods", "alpha").?);
    try std.testing.expect(fixture.screen.waits());
    // The press that did it, held, does it no more; coming up and down again turns it on.
    _ = fixture.screen.frame(fixture.context(.{ .at = boxCentre(1), .down = true }));
    try std.testing.expect(!fixture.screen.rows[1].on);
    _ = fixture.click(boxCentre(1));
    try std.testing.expect(fixture.screen.rows[1].on);
    try std.testing.expect(!fixture.screen.waits());
    // The order the file now gives is the one the mods load in.
    const order: Order = .{ .profile = fixture.file.profile };
    try std.testing.expect(order.isOn("beta") and order.before("alpha", "beta"));
}

test "a name chooses the mod, and the lower arrows set the order" {
    var fixture: Fixture = undefined;
    try fixture.init("");
    defer fixture.deinit();
    var buffer: [capacity][]const u8 = undefined;
    _ = fixture.click(nameCentre(2));
    try std.testing.expectEqual(2, fixture.screen.chosen.?);
    // The up arrow takes gamma past beta, the down arrow back; the first can't go up, nor the last down.
    _ = fixture.click(movers.area(.up).middle());
    try std.testing.expectEqualDeep(&[_][]const u8{ "alpha", "gamma", "beta" }, fixture.names(&buffer));
    try std.testing.expectEqual(1, fixture.screen.chosen.?);
    try std.testing.expect(fixture.screen.waits());
    const order: Order = .{ .profile = fixture.file.profile };
    try std.testing.expectEqual(1, order.position("gamma"));
    try std.testing.expectEqual(2, order.position("beta"));
    // The down arrow puts it back, as far as the list goes.
    _ = fixture.click(movers.area(.down).middle());
    try std.testing.expectEqualDeep(&[_][]const u8{ "alpha", "beta", "gamma" }, fixture.names(&buffer));
    try std.testing.expect(!fixture.screen.waits());
    _ = fixture.click(movers.area(.down).middle());
    try std.testing.expectEqual(2, fixture.screen.chosen.?);
    fixture.screen.chosen = 0;
    _ = fixture.click(movers.area(.up).middle());
    try std.testing.expectEqualDeep(&[_][]const u8{ "alpha", "beta", "gamma" }, fixture.names(&buffer));
}

test "CANCEL CHANGES puts the mods back as the screen opened them" {
    var fixture: Fixture = undefined;
    try fixture.init("[OpenReliantMods]\ngamma=1\nbeta=0\nalpha=1\n");
    defer fixture.deinit();
    var buffer: [capacity][]const u8 = undefined;
    try std.testing.expectEqualDeep(&[_][]const u8{ "gamma", "beta", "alpha" }, fixture.names(&buffer));
    // A change, then CANCEL CHANGES: the screen as it opened, and the file says so.
    _ = fixture.click(boxCentre(0));
    try std.testing.expect(!fixture.screen.rows[0].on);
    _ = fixture.click(Button.cancel_changes.rect().middle());
    try std.testing.expect(fixture.screen.rows[0].on);
    try std.testing.expectEqualStrings("1", fixture.file.profile.value("OpenReliantMods", "gamma").?);
    try std.testing.expectEqualStrings("0", fixture.file.profile.value("OpenReliantMods", "beta").?);
    // A move, then CANCEL CHANGES, with the moved mod still chosen where it goes back to.
    fixture.screen.chosen = 2;
    _ = fixture.click(movers.area(.up).middle());
    try std.testing.expectEqualDeep(&[_][]const u8{ "gamma", "alpha", "beta" }, fixture.names(&buffer));
    _ = fixture.click(Button.cancel_changes.rect().middle());
    try std.testing.expectEqualDeep(&[_][]const u8{ "gamma", "beta", "alpha" }, fixture.names(&buffer));
    try std.testing.expectEqual(2, fixture.screen.chosen.?);
}

test "REFRESH reads the mods folder again" {
    var fixture: Fixture = undefined;
    try fixture.init("");
    defer fixture.deinit();
    const io = std.testing.io;
    // Beta turned off and chosen; a mod added and one removed since the screen opened.
    _ = fixture.click(boxCentre(1));
    fixture.screen.chosen = 1;
    try fixture.tmp.dir.createDirPath(io, "mods/delta");
    try fixture.tmp.dir.deleteTree(io, "mods/alpha");
    var buffer: [capacity][]const u8 = undefined;
    try std.testing.expectEqualDeep(&[_][]const u8{ "alpha", "beta", "gamma" }, fixture.names(&buffer));
    try std.testing.expectEqual(null, fixture.click(Button.refresh.rect().middle()));
    // The list has the new mod, after the ones the file lists, and not the removed one; beta is
    // still off and still chosen.
    try std.testing.expectEqualDeep(&[_][]const u8{ "beta", "gamma", "delta" }, fixture.names(&buffer));
    try std.testing.expect(!fixture.screen.rows[0].on and fixture.screen.rows[1].on);
    try std.testing.expectEqual(0, fixture.screen.chosen.?);
    try std.testing.expect(fixture.screen.scanned != null);
    // What OpenReliant started with is unchanged, so the screen says the mods wait: beta is off, and
    // alpha is gone.
    try std.testing.expect(fixture.screen.waits());
    // Beta turned on, then refreshing again, which frees the mods it opened before; CANCEL CHANGES
    // puts back the mods as they stood at the last refresh.
    _ = fixture.click(boxCentre(0));
    try std.testing.expect(fixture.screen.rows[0].on);
    _ = fixture.click(Button.refresh.rect().middle());
    try std.testing.expect(fixture.screen.rows[0].on);
    _ = fixture.click(boxCentre(0));
    _ = fixture.click(Button.cancel_changes.rect().middle());
    try std.testing.expect(fixture.screen.rows[0].on);
}

test "the panel takes a mod's thumbnail, and a damaged archive is listed but doesn't wait" {
    var fixture: Fixture = undefined;
    try fixture.init("");
    defer fixture.deinit();
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    // Alpha gets a thumbnail, 4 by 2 pixels; delta.hog is an archive that doesn't match its
    // checksum file.
    var written: std.Io.Writer.Allocating = .init(gpa);
    defer written.deinit();
    try png.writeRgba(gpa, &written.writer, 4, 2, &@as([4 * 2 * 4]u8, @splat(200)));
    try fixture.tmp.dir.writeFile(io, .{ .sub_path = "mods/alpha/mod.png", .data = written.written() });
    try hog.testing.write(gpa, io, fixture.tmp.dir, "mods/delta.hog", &.{.{ .name = "ship.shp", .data = "a ship" }});
    var line_buffer: [128]u8 = undefined;
    var line: std.Io.Writer = .fixed(&line_buffer);
    try checksums.writeLine(&line, checksums.digest("another archive"), "delta.hog");
    try fixture.tmp.dir.writeFile(io, .{ .sub_path = "mods/delta.hog.sha256", .data = line.buffered() });
    _ = fixture.click(Button.refresh.rect().middle());
    var buffer: [capacity][]const u8 = undefined;
    try std.testing.expectEqualDeep(&[_][]const u8{ "alpha", "beta", "delta.hog", "gamma" }, fixture.names(&buffer));

    // Alpha's thumbnail fits the box as high as it is; beta has none, and the panel shows none.
    fixture.screen.chosen = 0;
    fixture.screen.showThumbnail(fixture.context(.{}).source);
    const thumbnail = fixture.screen.thumbnail.?;
    try std.testing.expectEqual([2]i32{ thumbnail_box[1] * 2, thumbnail_box[1] }, thumbnailSize(thumbnail));
    fixture.screen.chosen = 1;
    fixture.screen.showThumbnail(fixture.context(.{}).source);
    try std.testing.expectEqual(null, fixture.screen.thumbnail);
    // The damaged archive is on, but never loads, so the mods don't wait for a restart.
    try std.testing.expect(fixture.screen.rows[2].damaged() and fixture.screen.rows[2].on);
    try std.testing.expect(!fixture.screen.waits());
    // Thumbnails are read once for each listing, and kept as the screen opens again; alpha's from
    // before REFRESH, which had none, stays unused.
    fixture.screen.enter(fixture.context(.{}));
    try std.testing.expectEqual(thumbnail, fixture.screen.thumbnails.of(gpa, fixture.screen.rows[0].mod).?);
    try std.testing.expectEqual(3, fixture.screen.thumbnails.entries.items.len);
}

test "a mod that needs another loads only below it, and the panel tells the mods whose files it replaces" {
    var fixture: Fixture = undefined;
    try fixture.init("");
    defer fixture.deinit();
    const io = std.testing.io;
    // Alpha and gamma both hold the sky. Beta needs gamma, which loads below it; delta needs beta;
    // zeta needs a mod that isn't there.
    for ([_]struct { []const u8, []const u8 }{
        .{ "mods/alpha/sky.tga", "a" },
        .{ "mods/gamma/SKY.TGA", "g" },
        .{ "mods/beta/mod.ini", "[Mod]\nName=Beta mod\nRequires=gamma\n" },
        .{ "mods/delta/mod.ini", "[Mod]\nName=Delta mod\nRequires=beta\n" },
        .{ "mods/zeta/mod.ini", "[Mod]\nName=Zeta mod\nRequires=omega\n" },
    }) |file| {
        try fixture.tmp.dir.createDirPath(io, std.fs.path.dirname(file[0]).?);
        try fixture.tmp.dir.writeFile(io, .{ .sub_path = file[0], .data = file[1] });
    }
    try fixture.screen.refresh(fixture.context(.{}));
    var buffer: [capacity][]const u8 = undefined;
    const order = [_][]const u8{ "alpha", "beta", "delta", "gamma", "zeta" };
    for (order, fixture.names(&buffer)) |name, listed| try std.testing.expectEqualStrings(name, listed);
    // Only alpha and gamma load, and the panel says why the others don't.
    var loading = fixture.screen.loads();
    try std.testing.expectEqual(2, loading.count());
    try std.testing.expect(loading.isSet(0) and loading.isSet(3));
    var why: [name_buffer]u8 = undefined;
    try std.testing.expectEqualStrings("NEEDS Gamma mod ABOVE IT: NOT LOADED", fixture.screen.failure(.english, &why, 1).?);
    try std.testing.expectEqualStrings("NEEDS Beta mod: NOT LOADED", fixture.screen.failure(.english, &why, 2).?);
    try std.testing.expectEqualStrings("NEEDS omega: NOT LOADED", fixture.screen.failure(.english, &why, 4).?);
    try std.testing.expectEqual(null, fixture.screen.failure(.english, &why, 0));
    // Alpha's sky is replaced by gamma's.
    fixture.screen.chosen = 0;
    fixture.screen.conflicts.update(std.testing.allocator, fixture.screen);
    try std.testing.expect(fixture.screen.conflicts.after.isSet(3) and fixture.screen.conflicts.before.count() == 0);
    try std.testing.expectEqualStrings("FILES REPLACED BY Gamma mod", fixture.screen.listOf(.english, &why, named.replaced_by, fixture.screen.conflicts.after));
    // With gamma moved above beta, beta and delta load too.
    fixture.screen.chosen = 3;
    try fixture.screen.move(.up, fixture.context(.{}));
    try fixture.screen.move(.up, fixture.context(.{}));
    loading = fixture.screen.loads();
    try std.testing.expectEqual(4, loading.count());
    try std.testing.expectEqual(null, fixture.screen.failure(.english, &why, 2));
    fixture.screen.conflicts.update(std.testing.allocator, fixture.screen);
    try std.testing.expect(fixture.screen.conflicts.before.isSet(0));
}

test "OPTIONS opens the page of the mod that has one" {
    var fixture: Fixture = undefined;
    try fixture.init("");
    defer fixture.deinit();
    // Alpha is chosen and offers nothing: the panel has no button.
    try std.testing.expectEqual(null, fixture.screen.itemAt(options_rect.middle()));
    try std.testing.expectEqual(null, fixture.click(options_rect.middle()));
    // Beta offers a page.
    _ = fixture.click(nameCentre(1));
    _ = fixture.screen.frame(fixture.context(.{}));
    try std.testing.expectEqual(Item.options, fixture.screen.itemAt(options_rect.middle()).?);
    const left = fixture.click(options_rect.middle()).?;
    try std.testing.expectEqualStrings("beta", left.options);
}

test "the list scrolls, and OK, MAIN MENU and Escape end the screen" {
    var fixture: Fixture = undefined;
    try fixture.init("");
    defer fixture.deinit();
    // Three mods fit in the list: nothing scrolls.
    _ = fixture.screen.frame(fixture.context(.{ .wheel = -1 }));
    try std.testing.expectEqual(0, fixture.screen.list.rows.first);
    try std.testing.expectEqual(null, fixture.screen.itemAt(.{ 500, 300 }));
    try std.testing.expectEqual(Item{ .scroll = .down }, fixture.screen.itemAt(arrows.area(.down).middle()).?);
    try std.testing.expectEqual(Item{ .move = .up }, fixture.screen.itemAt(movers.area(.up).middle()).?);
    try std.testing.expectEqual(Item{ .move = .down }, fixture.screen.itemAt(movers.area(.down).middle()).?);
    try std.testing.expectEqual(Leave{ .end = .back }, fixture.click(Button.ok.rect().middle()).?);
    try std.testing.expectEqual(Leave{ .end = .main_menu }, fixture.click(Button.leave.rect().middle()).?);
    fixture.keyboard.down[input.scan.escape] = true;
    try std.testing.expectEqual(Leave{ .end = .back }, fixture.screen.frame(fixture.context(.{})).?);
}

test "GET MODS opens the catalogue screen when the settings file names a repository" {
    var fixture: Fixture = undefined;
    // With an empty section of repositories, there is no button.
    try fixture.init("[OpenReliantModRepositories]\n");
    defer fixture.deinit();
    try std.testing.expectEqual(null, fixture.screen.itemAt(catalogue_rect.middle()));
    try std.testing.expectEqual(null, fixture.click(catalogue_rect.middle()));
    // Without the section, the default repository stands, and the button with it.
    fixture.file.profile = .{ .text = "" };
    fixture.screen.enter(fixture.context(.{}));
    try std.testing.expectEqual(Item.catalogue, fixture.screen.itemAt(catalogue_rect.middle()).?);
    // It opens on the chosen mod.
    try std.testing.expectEqualStrings("alpha", fixture.click(catalogue_rect.middle()).?.catalogue.?);
    // Entered with CHECK FOR UPDATES off, the screen reads nothing from the web.
    try std.testing.expectEqual(null, fixture.catalogue.reading);
    try std.testing.expectEqual(null, fixture.catalogue.loaded);
}

test "the mods screen says which mods the catalogue offers an update for" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    // The catalogue offers delta, an archive, in a newer version, and alpha, a folder, too. The
    // server answers after a while, so that the read is still going on as the screen is entered.
    const digest = "abababababababababababababababababababababababababababababababab";
    const index = "{\"mods\": [{\"id\": \"delta\", \"version\": \"2.0\", \"size\": 1, \"archive\": \"/delta.hog\", \"sha256\": \"" ++ digest ++ "\"}, {\"id\": \"alpha\", \"version\": \"2.0\", \"size\": 1, \"archive\": \"/alpha.hog\", \"sha256\": \"" ++ digest ++ "\"}]}";
    var server: bigfile.catalogue.testing.Server = undefined;
    try server.start(io, &.{.{ .path = "/mods.json", .body = index, .stall = .fromMilliseconds(500) }});
    defer server.stop(gpa);
    var url: [128]u8 = undefined;
    var text: [256]u8 = undefined;
    var fixture: Fixture = undefined;
    try fixture.init(try std.mem.print(&text, "[OpenReliantModRepositories]\ntest={s}\n", .{server.url(&url, "/mods.json")}));
    defer fixture.deinit();
    const screen = &fixture.screen;
    try hog.testing.write(gpa, io, fixture.tmp.dir, "mods/delta.hog", &.{.{ .name = "mod.ini", .data = "[Mod]\nName=Delta mod\nVersion=1.0\n" }});
    // REFRESH lists the archive, after alpha and beta by name.
    try screen.refresh(fixture.context(.{}));
    try std.testing.expectEqualStrings("delta.hog", screen.rows[2].mod.name);
    // With CHECK FOR UPDATES off, nothing is read, and no update is known.
    try std.testing.expectEqual(null, fixture.catalogue.reading);
    try std.testing.expectEqual(null, screen.updateFor(screen.rows[2]));
    // With it on, entering the screen reads the repositories in the background, and the passes
    // take the catalogue in once it has arrived.
    fixture.update_check = true;
    screen.enter(fixture.context(.{}));
    try screen.refresh(fixture.context(.{}));
    try std.testing.expectEqual(0, fixture.catalogue.reading.?);
    try std.testing.expectEqual(null, screen.updateFor(screen.rows[2]));
    // SHOW UPDATES lists nothing until the catalogue arrives.
    screen.filter = .updates;
    screen.repick(null);
    try std.testing.expectEqual(0, screen.shown_count);
    try std.testing.expectEqual(null, screen.chosen);
    _ = try bigfile.catalogue.testing.wait(&fixture.catalogue.fetch);
    try std.testing.expectEqual(null, screen.frame(fixture.context(.{})));
    try std.testing.expectEqual(null, fixture.catalogue.reading);
    try std.testing.expect(fixture.catalogue.loaded != null);
    // Delta has an update; alpha, a folder, doesn't, nor the mods the catalogue doesn't list.
    try std.testing.expectEqualStrings("2.0", screen.updateFor(screen.rows[2]).?);
    try std.testing.expectEqual(null, screen.updateFor(screen.rows[0]));
    try std.testing.expectEqual(null, screen.updateFor(screen.rows[1]));
    // The pass that took the catalogue in put delta in the SHOW UPDATES list, and chose it.
    try std.testing.expectEqualSlices(u8, &.{2}, screen.shown[0..screen.shown_count]);
    try std.testing.expectEqual(2, screen.chosen.?);
    screen.filter = .all;
    // Entered again, the screen doesn't read the catalogue again, and the update still shows.
    screen.enter(fixture.context(.{}));
    try screen.refresh(fixture.context(.{}));
    try std.testing.expectEqual(null, fixture.catalogue.reading);
    try std.testing.expectEqualStrings("2.0", screen.updateFor(screen.rows[2]).?);
    // GET MODS opens on the chosen mod.
    try std.testing.expectEqual(null, fixture.click(Layout.backdrop.nameRect(2).middle()));
    try std.testing.expectEqualStrings("delta", fixture.click(catalogue_rect.middle()).?.catalogue.?);
}

test "the filter button shows all the mods, the ones on, the ones off, or the ones with an update" {
    var fixture: Fixture = undefined;
    try fixture.init("[OpenReliantMods]\nalpha=1\nbeta=0\ngamma=1\n");
    defer fixture.deinit();
    const screen = &fixture.screen;
    const filter = Layout.backdrop.filterRect().middle();
    // SHOW ALL lists the three mods, with the arrows that set the order.
    try std.testing.expectEqual(Filter.all, screen.filter);
    try std.testing.expectEqual(Item.filter, screen.itemAt(filter).?);
    try std.testing.expectEqual(Item{ .move = .up }, screen.itemAt(movers.area(.up).middle()).?);
    _ = fixture.click(nameCentre(1));
    try std.testing.expectEqual(1, screen.chosen.?);
    // SHOW ON lists alpha and gamma. Beta, which was chosen, is hidden, so alpha is chosen. The
    // second row shown is gamma, and the order can't be changed.
    _ = fixture.click(filter);
    try std.testing.expectEqual(Filter.on, screen.filter);
    try std.testing.expectEqualSlices(u8, &.{ 0, 2 }, screen.shown[0..screen.shown_count]);
    try std.testing.expectEqual(0, screen.chosen.?);
    try std.testing.expectEqual(Item{ .choose = 2 }, screen.itemAt(nameCentre(1)).?);
    try std.testing.expectEqual(null, screen.itemAt(movers.area(.up).middle()));
    try screen.move(.down, fixture.context(.{}));
    try std.testing.expectEqualStrings("alpha", screen.rows[0].mod.name);
    // Turning gamma off keeps it in the list, so a second click turns it back on.
    _ = fixture.click(boxCentre(1));
    try std.testing.expect(!screen.rows[2].on);
    try std.testing.expectEqual(2, screen.shown_count);
    _ = fixture.click(boxCentre(1));
    try std.testing.expect(screen.rows[2].on);
    // SHOW OFF lists beta alone, and chooses it.
    _ = fixture.click(filter);
    try std.testing.expectEqual(Filter.off, screen.filter);
    try std.testing.expectEqualSlices(u8, &.{1}, screen.shown[0..screen.shown_count]);
    try std.testing.expectEqual(1, screen.chosen.?);
    // Turned on, then CANCEL CHANGES: beta is off again, and still listed and chosen.
    _ = fixture.click(boxCentre(0));
    try std.testing.expect(screen.rows[1].on);
    _ = fixture.click(Button.cancel_changes.rect().middle());
    try std.testing.expect(!screen.rows[1].on);
    try std.testing.expectEqualSlices(u8, &.{1}, screen.shown[0..screen.shown_count]);
    try std.testing.expectEqual(1, screen.chosen.?);
    // SHOW UPDATES lists nothing without a catalogue, and nothing is chosen.
    _ = fixture.click(filter);
    try std.testing.expectEqual(Filter.updates, screen.filter);
    try std.testing.expectEqual(0, screen.shown_count);
    try std.testing.expectEqual(null, screen.chosen);
    try std.testing.expectEqual(null, screen.itemAt(nameCentre(0)));
    // The filter stays when the screen is opened again, and the next click goes back to SHOW ALL.
    _ = fixture.click(filter);
    try std.testing.expectEqual(Filter.all, screen.filter);
    try std.testing.expectEqual(3, screen.shown_count);
    _ = fixture.click(filter);
    screen.enter(fixture.context(.{}));
    try std.testing.expectEqual(Filter.on, screen.filter);
    try std.testing.expectEqualSlices(u8, &.{ 0, 2 }, screen.shown[0..screen.shown_count]);
}

test "a mod the settings file can't keep stays on and in place" {
    var fixture: Fixture = undefined;
    try fixture.init("");
    defer fixture.deinit();
    const odd: Mod = .{ .name = "odd=mod", .source = undefined };
    try std.testing.expect(!(Row{ .mod = &odd, .on = true }).listable());
    // It sits last, where the mods the file lacks load.
    fixture.screen.rows[3] = .{ .mod = &odd, .on = true };
    fixture.screen.count = 4;
    try fixture.screen.toggle(3, fixture.context(.{}));
    try std.testing.expect(fixture.screen.rows[3].on);
    fixture.screen.chosen = 2;
    try fixture.screen.move(.down, fixture.context(.{}));
    try std.testing.expectEqualStrings("gamma", fixture.screen.rows[2].mod.name);
    try std.testing.expectEqual(null, fixture.file.profile.value("OpenReliantMods", "beta"));
}

test "a screen without mods" {
    var fixture: Fixture = undefined;
    try fixture.init("");
    defer fixture.deinit();
    var empty: ModManager = .{};
    defer empty.deinit();
    empty.enter(fixture.context(.{}));
    var none: bigfile.Mods = .none;
    var context = fixture.context(.{});
    context.source.loaded = &none;
    empty.enter(context);
    try std.testing.expectEqual(0, empty.count);
    try std.testing.expectEqual(null, empty.chosen);
    try std.testing.expect(!empty.waits());
    try std.testing.expectEqual(null, empty.frame(context));
}

test "the full size layout is the screen's own" {
    const layout = Layout.backdrop;
    try std.testing.expectEqual(1, layout.share);
    try std.testing.expectEqual(templates.Area{ .x = 44, .y = 136, .width = 324, .height = 250 }, layout.list_frame);
    try std.testing.expectEqual(templates.Area{ .x = 400, .y = 136, .width = 196, .height = 250 }, layout.details_frame);
    try std.testing.expectEqual([2]i32{ 372, 136 }, layout.arrows.pair.at);
    try std.testing.expectEqual(shown_rows, layout.shown_rows);
    try std.testing.expectEqual(details_lines, layout.details_lines);
    try std.testing.expectEqual(description_lines, layout.description_lines);
    try std.testing.expectEqual(thumbnail_box, layout.thumbnail_box);
    try std.testing.expectEqual([2]i32{ box_x, first_row + row_spacing }, layout.checkBox(1).at);
    // The smallest window keeps it.
    try std.testing.expectEqual(layout, Layout.forWindow(menus.smallest_window));
}

test "a large window shows more of the list and the panel in the same frames" {
    const window: [2]u32 = .{ 1920, 1080 };
    const layout: Layout = .forWindow(window);
    try std.testing.expect(layout.share < 1);
    try std.testing.expect(layout.shown_rows > shown_rows);
    try std.testing.expect(layout.details_lines.width > details_lines.width);
    // The frames stand where they do at full size, to a pixel.
    const full = canvas_module.placed(window, canvas_module.fitted);
    const shared = canvas_module.placed(window, layout.share);
    const frames = [_][2]templates.Area{ .{ list_frame, layout.list_frame }, .{ details_frame, layout.details_frame } };
    for (frames) |pair| {
        const ends = [_][2][2]i32{
            .{ .{ pair[0].x, pair[0].y }, .{ pair[1].x, pair[1].y } },
            .{ .{ pair[0].right(), pair[0].bottom() }, .{ pair[1].right(), pair[1].bottom() } },
        };
        for (ends) |end| {
            const expected = full.inWindow(.{ @floatFromInt(end[0][0]), @floatFromInt(end[0][1]) });
            const actual = shared.inWindow(.{ @floatFromInt(end[1][0]), @floatFromInt(end[1][1]) });
            for (expected, actual) |want, got| try std.testing.expectApproxEqAbs(want, got, 1.5);
        }
    }
    // The last row's check box stays inside the list's frame.
    const last = layout.checkBox(layout.shown_rows - 1).area();
    try std.testing.expect(last.y + last.height <= layout.list_frame.y + layout.list_frame.height);
}

test "the rows fill the list's frame in every window" {
    for ([_][2]u32{ .{ 800, 600 }, .{ 1280, 720 }, .{ 1366, 768 }, .{ 1920, 1080 }, .{ 2560, 1440 }, .{ 3024, 1964 }, .{ 3840, 2160 } }) |window| {
        const layout: Layout = .forWindow(window);
        const frame = layout.list_frame;
        // The first row and the last stand as far inside the frame, and the rows between them are
        // never closer than on the full size screen, or a whole row further apart.
        try std.testing.expectEqual(frame.y + menus.inset, layout.rowTop(0));
        try std.testing.expectEqual(frame.y + frame.height - menus.inset, layout.rowTop(layout.shown_rows - 1) + skin.settings.check.size);
        for (1..layout.shown_rows) |place| {
            const apart = layout.rowTop(place) - layout.rowTop(place - 1);
            try std.testing.expect(apart >= row_spacing and apart < 2 * row_spacing);
        }
    }
}

test "on a large window, the pointer finds the rows where they are drawn" {
    var fixture: Fixture = undefined;
    try fixture.init("");
    defer fixture.deinit();
    const window: [2]u32 = .{ 1920, 1080 };
    const layout: Layout = .forWindow(window);
    var context = fixture.context(.{});
    context.window = window;
    fixture.screen.enter(context);
    try std.testing.expectEqual(layout.shown_rows, fixture.screen.list.rows.shown);
    // The point of the full size screen that lands where the third row's name is drawn.
    const name = layout.nameRect(2).middle();
    const placed = canvas_module.placed(window, layout.share).inWindow(.{ @floatFromInt(name[0]), @floatFromInt(name[1]) });
    const at = canvas_module.placed(window, canvas_module.fitted).onScreen(placed);
    const pointed: [2]i32 = .{ @intFromFloat(@round(at[0])), @intFromFloat(@round(at[1])) };
    try std.testing.expectEqual(Item{ .choose = 2 }, fixture.screen.itemIn(layout, pointed).?);
    // The buttons below stay where they are at full size.
    try std.testing.expectEqual(Item{ .button = .ok }, fixture.screen.itemIn(layout, Button.ok.rect().middle()).?);
}

test "the list shows as many rows as fit as the window changes" {
    var list: ui.list.Held = skin.list(20, shown_rows, 0);
    for (0..20) |_| list.rows.scroll(.down);
    try std.testing.expectEqual(20 - shown_rows, list.rows.first);
    // A larger window shows more rows, from higher up so that the last row stays at the bottom.
    const large: Layout = .forWindow(.{ 1920, 1080 });
    large.fit(&list);
    try std.testing.expectEqual(large.shown_rows, list.rows.shown);
    try std.testing.expectEqual(20 - large.shown_rows, list.rows.first);
    // Back to a small window, the list keeps its place.
    Layout.backdrop.fit(&list);
    try std.testing.expectEqual(shown_rows, list.rows.shown);
    try std.testing.expectEqual(20 - large.shown_rows, list.rows.first);
}

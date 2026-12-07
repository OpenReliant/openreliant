# The menus' toolkit

**Improvement:** the original lays each screen out in that screen's code, for one size.
OpenReliant puts every menu screen together from one toolkit,
[`src/engine/ui`](../../src/engine/ui.zig), which describes a screen as data and solves it for the
window ([#1722](https://github.com/OpenReliant/openreliant/issues/1722)). The game's own screens
use it as OpenReliant's do, and keep their layout at 800 by 600. Nothing in the toolkit names a
game: StarLancer gives it its templates, its skins, its colours and the surface it draws on, so
another game can describe its menus with the same parts.

| Module | What it holds |
| --- | --- |
| [`ui/screen.zig`](../../src/engine/ui/screen.zig) | Where a screen laid out in its own units stands in a window (`fit`, `centred`, `Placement`). |
| [`ui/layout.zig`](../../src/engine/ui/layout.zig) | Templates of panels, solved for a window into areas (`Template`, `Solved`, `Area`). |
| [`ui/page.zig`](../../src/engine/ui/page.zig) | A page of options as data (`Page`, `Section`, `Row`, `Preset`, `Value`), and the store that keeps its values (`Store`). |
| [`ui/fields.zig`](../../src/engine/ui/fields.zig) | A struct's fields as a page's values, by their names (`Fields`). |
| [`ui/text.zig`](../../src/engine/ui/text.zig) | The words a menu shows, by reference (`Ref`), and where they come from (`Source`). |
| [`ui/page_screen.zig`](../../src/engine/ui/page_screen.zig) | The screen that shows a page in a panel and sets its values (`PageScreen`). |
| [`ui/widgets.zig`](../../src/engine/ui/widgets.zig) | A row, pairs of arrows, a button, a check box, a slider, a progress bar and a typed line, placed and drawn by a skin. |
| [`ui/sheet.zig`](../../src/engine/ui/sheet.zig) | A screen's fixed items as data: where the pointer finds each, its shapes and its label (`Sheet`, `Item`, `Label`). |
| [`ui/skin.zig`](../../src/engine/ui/skin.zig) | The shapes and the measures of a game's widgets, as data (`Skin`). |
| [`ui/draw.zig`](../../src/engine/ui/draw.zig) | The surface the widgets draw on, which a game gives (`Surface`). |
| [`ui/list.zig`](../../src/engine/ui/list.zig) | A list that shows some of its rows and scrolls (`Scrolled`, `Held`). |
| [`ui/bindings.zig`](../../src/engine/ui/bindings.zig) | A list of actions and what each is bound to, in two panes (`Layout`, `Source`, `Row`). |

StarLancer's side is in [`game/interface`](../../src/engine/game/interface.zig):
[`menus.zig`](../../src/engine/game/interface/menus.zig) holds its templates, its pages and the
sizes its screens share, and [`skin.zig`](../../src/engine/game/interface/skin.zig) its skins, its colours
and its surface, with the widgets made from them (`skin.check`, `skin.button`, `skin.pager`,
`skin.listArrows`, `skin.scrollArrows`). A screen's file holds what is the screen's own: its
positions, its text and what a chosen item does.

`canvas.Rect` is the game's record of a rectangle, as its tables and the scripts have it. The
ITAC's tables and the rooms' hotspots keep it. A screen under `game/interface` places and finds
things with `Area`.

## Rules

- The smallest window is 800 by 600. A screen is laid out in its template's units, and in that window
  one unit is 1.25 pixels. Check every screen there and in a large window
  ([Menu layout](front-end.md#menu-layout) has the sizes OpenReliant's screens follow).
- A widget is a value that says where its parts stand. A screen draws a widget and finds the
  pointer on it from the same value, so the two can't disagree.
- Layout and hit testing are pure functions of the window, the page and the skin. Only a screen's
  own state changes: what is under the pointer, what is held, how far a list is scrolled.
- A measure or a shape's number is written once, in the skin or in the template.

## Laying out a screen

A template is a design size and a tree of panels. Each panel is split in rows or in columns, and
takes a number of units, a weight of the room the others leave, or the size of its contents.

```zig
pub const page: Template = .{
    .name = "page",
    .size = canvas.size,
    .density = density,
    .panels = &.{
        .{ .name = "head", .size = .{ .units = 136 } },
        .{ .name = "list", .size = .{ .units = 288 }, .margin = .{ .left = .{ .units = 45 }, .right = .{ .units = 43 } }, .drawn = .share },
        .{ .name = "foot", .size = .{ .weight = 1 } },
    },
};
```

`template.solve(window, &.{})` gives a `Solved`: the area of each panel, in the template's order.
`menus.panel(template, "list")` is a panel's place among them, and a name the template lacks fails
the build.

A panel marked `.drawn = .share` keeps its place on the background, but its contents are drawn
smaller in a large window, so that it holds more. Its area is in the units of that smaller
drawing, and three things go with it:

- Draw its contents on `canvas.drawnAt(solved.share)`.
- Find the pointer in it at `solved.point(pointer.at)`, which maps a point of the design to the
  panel's units.
- `solved.onDesign(area)` maps an area of the panel back to the design, for a tooltip or a test.

`Area` has `right`, `bottom`, `middle`, `intersect`, `rowWithin` and `holds`. `holds` leaves the
area's edges out, as the game's own hit test does (`interface_hit`). `layout.areaAt(areas, at)` is
the first of some areas that holds a point, and `layout.keyAt(Key, areas, at)` the key of the first
in an `EnumArray`. The game's record of a rectangle, `canvas.Rect`, converts with `Rect.of(area)`
and `rect.area()`.

## Named text

A label is a `text.Ref`, not a string:

| Ref | What it shows |
| --- | --- |
| `.none` | Nothing. |
| `.{ .words = "..." }` | The words as given, such as a mod's own label. |
| `.{ .string = id }` | A string of the game's language table. |
| `.of("settings.video.shadows", "SHADOWS")` | Text of OpenReliant's own: a name, and the English it shows where nothing replaces it. |
| `.stringOr(0x145, "READY")` | A string of the game's, with the English to show where the table lacks it. |

A `text.Source` turns a ref into words: `source.words(ref)`. `Source.english` has no strings and
replaces nothing. StarLancer's is `language.source()`, which reads the game's strings by id and a
translation's text by name ([Text files](../formats/textfile.md#in-a-mod)).

A name is lower-case words joined by full stops (`text.validName`), so that none reads as a
string's id. Translations rely on the names, so a name stays as it is once it is released.
`text.namedOf(refs)` collects the named text among some refs at compile time, each name once, and
fails the build where one name has two English texts.

A screen declares its own text in one namespace, `pub const named = struct { ... }`, with a `Ref`
for each. `text.refsIn(screen.named)` lists them, and `menus.named_text` is StarLancer's list: the
pages' refs, each screen's `named`, and the words for why a download failed
(`mod_catalogue.failure_text`). The translation loader checks names against it and
`sltool text export` writes it out.

Text that holds a name or a number has a numbered place for it, `{1}` to `{9}`:
`.of("modes.campaign", "CAMPAIGN, MISSION {1} OF {2}")`. `source.filled(buffer, ref, parts)` writes
the ref's words with each place replaced by the part of that number (`text.fill`), so a
translation moves the places to where its language wants them. A place with no part is left out,
and words that don't fit the buffer are cut off at its end. A text that changes with a count has
one name for each form, such as `modes.mission` and `modes.missions`.

## A page of options

A page is a title, rows, sections and presets. A row has a key, a label, a description, a default,
and one control:

| Control | What it sets |
| --- | --- |
| `toggle` | A boolean, with a check box. |
| `choice` | One of a list of values, each with a label, stepped by arrows. |
| `number` | A number between `min` and `max`, stepped by `step` with arrows. |
| `slider` | The same, set with a slider. |
| `text` | A line of text, typed in a box. |
| `heading` | Nothing: its label stands over the rows after it. |
| `stepped` | A value the store steps and writes out, with arrows (`Store.step`, `Store.words`). |
| `preset` | Nothing of its own: its arrows set one of the page's presets. |

```zig
const rows = [_]ui.page.Row{
    .{ .key = "", .label = .{ .words = "THE PANEL" }, .default = .{ .boolean = false }, .control = .heading },
    .{ .key = "show", .label = .{ .words = "SHOW PANEL" }, .description = .{ .words = "Shows the panel." }, .default = .{ .boolean = true }, .control = .toggle },
    .{ .key = "reach", .label = .of("panel.reach", "PANEL REACH"), .default = .{ .number = 20 }, .control = .{ .slider = .{ .min = 5, .max = 60, .step = 5 } }, .requires = &.{.on("show")} },
};
const page: ui.page.Page = .{ .title = .{ .words = "WINGMEN" }, .rows = &rows };
```

`Row.problem` and `Page.problem` say what is wrong with a row or a page, if anything; check both
at compile time for a page declared in code. `Row.fit` brings a kept value that doesn't suit the
row back to one that does. `Page.find(key)` is a row's place, and `Page.refs()` every text the
page shows.

A row has a few more fields:

- `requires` lists what other rows must hold for this one to be changed: `.on("bloom")` needs that
  toggle on, and `.not("shadows", .{ .text = "off" })` needs that row to hold another value. A row
  whose needs aren't met is dimmed, and the pointer finds nothing on it. A row that needs a dimmed
  row is dimmed too.
- `section` is the section it lies in, by its place among the page's.
- `beside` puts a toggle beside the section's rows, one a line from the top, where it would
  otherwise take a line of its own.
- `shown = false` keeps the row off the screen. Presets, `reset` and `cancel` still set it.

### A page as a tab

`Page.parent` names the screen a page is a tab of. StarLancer's settings screen shows the pages
whose parent is `"settings"` (`mod_options.settings_parent`) as tabs beside its own three
(`settings.stripItem`): OpenReliant's own, such as CONTROLLER
([`settings/controller.zig`](../../src/engine/game/interface/settings/controller.zig)), after
CONTROL DEVICES, and the mods' last. With one or more, the strip spaces all its tabs evenly over the page's width, and a label
wider than its share is drawn narrower (`sheet.Label.fitted`). Without one the game's three tabs
stand where the game has them. A mod gives the parent with
`options.register_page` ([Scripting](../guide/scripting.md)).

### Sections

A page has one section that scrolls unless it says otherwise. A `Section` with `scrolls = true` is
a framed list that shows as many rows as it has room for, in up to `most_columns` columns. One
with `scrolls = false` shows all its rows, one under the other. At most one section scrolls. The
sections stand from the top in their order, `skin.row.section_gap` apart: those that don't scroll
take the room their rows need, and the list takes the rest.

### A panel the game draws

A section with a `panel` holds no rows. It keeps room, `height` units tall and as wide as the page,
for something the game draws and handles itself, such as live readings or a list of devices.
`page.problem` refuses a panel that scrolls, that has no name or no height, or that has rows.

- `PageScreen.panelArea(placing, name)` is the panel's area, in the units it is drawn in. The game
  draws in it on the same surface as the page, after `paint`, which draws nothing there.
- A press on the panel ends the pass in `.{ .panel = .{ .section, .at } }`, with the pointer in the
  panel's units. `itemAt` finds `.panel` there.
- The mouse's wheel over the panel doesn't scroll the page's list, so that lists in the panel can
  take it.

A list in a panel scrolls with `ui.list.Held` and `widgets.listArrows`, like the page's own list.
The CONTROLLER tab's panel holds two, the controllers and the axes of the one selected.

When no section scrolls, a panel with `fills` also takes the room the other sections leave, so it
grows with the window. The CONTROLLER tab's panel does this.

### Rows side by side

A section with a `grid` puts several rows on one line, in columns. Each column gives `edge`, where
its rows' labels end, measured from the left of a row. A row's `column` says which column it goes
in. A row starts a new line unless its column is after the column of the row before it in the same
section. A column can have a `heading`: it is written once above the column, and that column's
rows don't show their own labels. A grid doesn't scroll. `page.problem` refuses a grid that
scrolls, a grid with no columns, and a row whose column the section doesn't have. On the
CONTROLLER tab each axis has one line: its choice, then INVERT and DEAD ZONE under their headings.

### Presets

A `Preset` is a name, a label and values for many rows. A row with the `preset` control flips
through the page's presets with its arrows, and shows the label of the preset whose values every
row holds, or CUSTOM (`page_screen.custom`) where none matches. A row no preset names is left as
it is.

### The store

The values live in a `Store`, functions over a context. `get(key)` and `set(key, value)` are
needed. The others are optional:

| Function | What it says |
| --- | --- |
| `state(key)` | Whether the row is `usable`, `dimmed` or `hidden` on this machine. |
| `waits(key)` | Whether the value differs from what the game runs with until it starts again. While one does, RESTART TO APPLY (`page_screen.restart_to_apply`) stands on the preset row's line. |
| `step(key, current, by)` | The value a step from `current`, for a `stepped` row. |
| `words(key, value, buffer)` | The words that show a value, as a `Ref`; null leaves them to the row. |

The mod options screen's store reads and keeps a mod's options
([`mod_options.zig`](../../src/engine/game/interface/mod_options.zig)). The VIDEO tab's store
keeps the driver's options and the game's settings
([`settings/video.zig`](../../src/engine/game/interface/settings/video.zig)).

### A struct as a store

`ui.fields.Fields(S, Codecs)` gives the fields of a struct as values, by their names, so a store
over a struct needs no list of its own. A boolean is a boolean, an enum the name of its tag, and a
number a number. `Codecs` holds, under a field's name, a `value` and a `from` function for a field
of any other type.

```zig
const graphics_fields = ui.fields.Fields(Graphics.Chosen, struct {
    pub const ui_scale = struct {
        pub fn value(scale: hud.UiScale) ?Value {
            return .{ .number = @floatFromInt(scale.percent) };
        }
        pub fn from(given: Value) ?hud.UiScale {
            return .{ .percent = ui.fields.into(u8, given) orelse return null };
        }
    };
});
```

- `has(key)`, `get(from, key)` and `set(&to, key, value)` are what a store's functions call; `set`
  returns whether the field changed.
- `default(name)` is a row's default, from the struct's.
- `values(given, left)` is a preset's values: every field of `given` but those `left` names.
- `mismatch(rows, others)` is what is wrong between the fields and a page's rows, at compile time:
  a field without a row, or a row whose key names neither a field nor one of `others`.

## Showing a page

`PageScreen` shows a page in one panel of a template. It holds the values, the list's scroll, and
what the pointer is on. The game says where it stands with a `Placing`: the skin, the solved
template, the panel, and the source of its words (`text`, English unless given).

```zig
pub fn placing(window: [2]u32) ui.page_screen.Placing {
    return .{ .skin = &skin.settings, .solved = menus.page.solve(window, &.{}), .panel = menus.panel(menus.page, "list") };
}
```

A screen uses it in three steps:

1. `open(page, store, ticks)` as the screen is entered: it reads each row's value from the store,
   which `cancel` puts back.
2. `pass(input, store, placing, extras)` once a frame. `Input` is the pointer on the design, its
   button and wheel, Escape and Enter, an arrow key held, the ticks, and the characters typed.
   `extras` are the areas of the game's own buttons round the list, on the design. The pass
   returns `.escape`, or `.{ .extra = n }` when the nth extra is pressed, and null otherwise. A
   change to a row is kept in the store at once. Each pass reads the store again, and again
   after a press, so the store has the last word: a value that something else changed shows, and
   rows that exclude one another, such as a choice of one controller, are the store's to keep so. A page with no text to type passes `.typed = .none`.
3. `paint(surface, placing)` to draw it, on the share canvas. The game draws its title and its
   buttons itself, and lights a button when `lit` is that extra.

`reset(store)` puts every row back to its default, and `cancel(store)` to what it held when the
page opened.

The rows flow into the panel (`page_screen.Layout`, made for a `Shape`: the sections, the rows
each lays out, and whether the page has a note; `Shape.list(count)` is one list with a note):

- The list holds as many rows as fit in the room the other sections and the note leave, and the
  frame is as tall as the rows it shows. A page whose rows have no description leaves no room for
  a note.
- Where the page has more rows than one column holds and the panel is wide enough for two rows side
  by side, the rows go down the first column and then down the next.
- The list's arrows are drawn, and found by the pointer, only while there are rows to scroll to.
  The wheel and a held arrow key scroll the list as the arrows do.
- The note under the list is the description of the row under the pointer.

`itemAt(placing, extras, at)` is what the pointer finds at a point: an extra, one of the list's
arrows, or a row's check box, arrow, slider or text box. `lineOf(placing, row)` is the line a row
stands on, or null while it doesn't show, and `usable(row)` whether it can be changed.

## The widgets

Each widget is a value made from a skin and a position. It has functions for where its parts stand
and `paint` functions that draw it on a surface. A screen draws a widget and finds the pointer on
it from the same value.

| Widget | Made with | Its parts |
| --- | --- | --- |
| `Line` | `.{ .skin, .left, .y }`, `Line.endingAt(skin, edge, y)` or `Line.withArrowsAt(skin, at)` | `labelAt`, `valueAt`, `arrow(step)`, `arrowAt(at)`, `box`, `slider`, `textBox`, `beside`, `paint(surface, shown)`, `paintArrows`, `paintLit(surface, step)` |
| `Pair` | `.{ .at, .apart, .size, .reach }` | `corner(which)`, `area(which)`, `itemAt(at)` |
| `ArrowPair(Key)` | a `Pair` and a shape for each tag of `Key` | `area(key)`, `itemAt(at)`, `paint(surface, lit)` |
| `BoxedPair(Key)` | two halves of one box, each with its shapes | `area(key)`, `itemAt(at)`, `paint(surface, lit)` |
| `ListArrows` | `listArrows(skin, at)` | an `ArrowPair` of `list.Arrow` |
| `Button` | `.{ .area, .look, .edge }`, `toRight()` for one whose shape stands at its right | `paint(surface, words, usable, lit)` |
| `Check` | `.{ .skin, .at, .label_gap, .reach }` | `area`, `labelAt`, `paintBox(surface, ticked)`, `paint(surface, label, ticked, usable)` |
| `Slider` | `Slider.of(&skin.slider, from)` | `knob(along)`, `held(x)`, `reach`, `valueAt(y)`, `paintTrack`, `paintKnob` |
| `Bar` | `.{ .area, .inside }` | `filled(fraction)`, `paint(surface, fraction)` |
| typed line | `paintTyped(surface, area, font, words, cursor, shown, colour)` | the end of a line being typed, kept in its area, with its cursor |

A screen that needs a row outside a page uses a `Line` directly:

```zig
const line: ui.widgets.Line = .endingAt(&skin.settings, 300, 143);
if (line.arrowAt(pointer)) |step| value = row.stepped(value, step);
try line.paint(surface, .{ .label = "DETAIL", .control = .{ .choice = "HIGH" } });
```

`Shown.usable = false` draws a row dimmed. A toggle beside a section's rows stands at the line's
`beside()`. A row placed with `at` can give its box measures of its own with `Row.box`, the gap
to its label and how far past the box the pointer finds it, where a game's screen has them
differ from the skin's (`Line.besideAs`).

## A sheet of fixed items

A screen whose layout is fixed, such as the game's main menu, declares a `sheet.Sheet(Key)`: an
`Item` for each tag of `Key`. An item is the area the pointer finds it in, the shape it shows as
it stands, the shape that lights it, and its `Label`. A label is a `text.Ref` at a point, with its
alignment, its font, its colour as it stands and its colour under the pointer.

```zig
const sheet: ui.sheet.Sheet(Item) = .init(.{
    .back = .button(.{ .off = 0x1B, .lit = 0x1C }, area, at, .string(0x105, label_at, .left)),
    // ...
});
const under = sheet.itemAt(shown, pointer.at);
try sheet.paint(surface, source, shown, under);
```

`Sheet.paint` draws the items in the order of `Key`. A label marked `lit_over` is also written as
it stands under the lit shape, for a shape that covers several labels. What a chosen item does
stays in the screen's own code. The positions are in the screen's units, as a template's panels
are.

## A list that scrolls

`list.Scrolled(Int)` is a count of rows, how many show, and the first shown, with `scroll`, `wheel`
and `end`. `list.Held` adds the wait of a held arrow: `scrollHeld(way, ticks)` scrolls a row at
once and then every `wait` ticks, `scrollBy(notches, held, ticks)` takes the wheel and a held key,
`place(row)` is where a row stands among those shown, `scrolls` is whether there is anything to
scroll to, and `showing(rows)` is the list with another number of rows shown.

### A list of bindings

`bindings.Layout` is a list of actions in two panes: each action's name in one, and what it is
bound to in the other. It is made from a skin and the two panes' areas, and its measures are the
skin's `bindings`: the rows' pitch, where their words start, how tall a row is to the pointer, and
a divider's lines. `shown()` is how many rows the panes hold, `itemAt(rows, at)` what the pointer
finds, a row or one of the list's arrows, and `paint(surface, list, source, lit)` draws the rows a
`list.Scrolled` shows. The rows come from a `Source`, a function that writes row `at` into two
buffers and says whether it is a divider or an entry, and whether the entry is bound, unbound or
waiting for a key. StarLancer's CONTROL DEVICES tab is one
([`settings/controls.zig`](../../src/engine/game/interface/settings/controls.zig)).

## A skin and a surface

A `Skin` is the numbers of the shapes and the measures of a row, a check box, the arrows, a
slider, a text box, a list and its note. A `skin.Button` is a button's two shapes and where its
label starts. `Skin.pitch`, `frameHeight`, `rowsIn`, `firstRow` and
`noteRoom` are the measures of a list that follow from them. StarLancer's are `skin.settings`, the
settings screen's shapes, and `skin.audio`, the AUDIO tab's.

A game keeps its templates, skins and pages as data that can change before the menus show.
StarLancer's are in `menus.Data`: a screen asks for one by name, with `menus.templateOf(.lists)`,
`menus.pageOf(.video)` or `skin.of(.settings)`, and gets the game's own unless the load scripts
changed it ([The menus](../guide/scripting.md#the-menus)). `Data.problem` refuses a change the
screens can't use: a template whose panels lost a name or a parent, or a page whose rows lost a
key or a kind. Values worked out while the build runs, such as a screen's fixed positions, come
from the game's own data.

A `Surface` is what the widgets and the screens draw through. A game gives one; the toolkit
never draws by itself.

| Call | What it draws |
| --- | --- |
| `shape(index, at)`, `shapeSized(index, at, size)` | A shape of the screen's set. |
| `insetShapes(outer, inner, at, inset)`, `insetShapesUnder(...)` | Two square shapes, one inside the other, such as a check box and its tick. |
| `text(font, at, words, colour, alignment)` | A line of text. |
| `wrapped(font, at, words, colour, alignment, lines)`, `lineCount(font, words, lines)` | Text broken into lines, and how many lines it takes. |
| `fitted(font, at, width, words, colour, alignment)`, `fittedIn(font, cell, words, colour)` | Text drawn smaller where it is wider than its room, in the middle of the line it would fill at full size. |
| `textWidth(font, words)` | How wide some text is. |
| `line(from, to)`, `divider(from, to)`, `box(area)` | An outline's line, a divider, and a box round an area. |
| `fill(area, with)`, `swatch(area, rgb)` | An area filled with one of the skin's grounds, or with a colour a player chose. |
| `panel(area)`, `raised(area)` | A panel's ground and outline, and that of what stands over a screen. |

`surface.dimmedUnless(usable)` is the same surface drawing dimmed, for a row that can't be
changed, and `surface.within(area)` the same surface cut to an area.

The toolkit names what a thing is for, and the game says what it looks like:

- `Font` is `small`, `large` or `title`.
- `Colour` is `plain`, `bright`, `notice`, `warning`, `failure`, `faint` or `muted`.
- `Fill` is `ground`, `chosen`, `marked`, `panel`, `raised` or `progress`.

StarLancer's surface is `skin.Painter`: a canvas of the front end, the screen's shapes, and a
`Palette`, the colour for each name. `skin.front_end` is the front end's palette. A screen that
writes in colours of its own makes one with `skin.paletteWith`, as the debriefing does for the
ITAC's orange, and a screen with a font of its own sets it on the canvas it gives the painter.

```zig
const painter: skin.Painter = .{ .canvas = canvas.drawnAt(placed.solved.share), .art = art };
try screen.shown.paint(painter.surface(), placed);
```

A game with other art gives another skin and another surface, and the same pages and widgets draw
with them.

## Adding a screen

1. Describe the screen as a template in `menus.zig`, on the grid, and add it to the templates the
   build checks.
2. For options, declare a `Page`, give a `Store`, and hold a `PageScreen`. For fixed items,
   declare a `Sheet`. For anything else, place widgets in the panels' areas. Draw everything
   through a `Surface`, and find the pointer with `Area.holds` or a widget's `itemAt`.
3. Give each text OpenReliant adds a name (`Ref.of`) in the screen's `named`, and add the screen
   to `menus.named_text`.
4. Map the pointer with `solved.point` for a share panel, and find it with the same widget values
   the screen draws.
5. Add tests that solve the template for 800 by 600 and for a large window, and capture the screen
   at both sizes.

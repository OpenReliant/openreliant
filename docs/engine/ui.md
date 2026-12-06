# The menus' toolkit

**Improvement:** the original lays each screen out in that screen's code, for one size, 640 by 480.
OpenReliant's own screens are put together from a toolkit,
[`src/engine/ui`](../../src/engine/ui.zig), which describes a screen as data and solves it for the
window ([#1722](https://github.com/OpenReliant/openreliant/issues/1722)). Nothing in it names a
game: StarLancer gives it its templates, its skin and the surface it draws on.

| Module | What it holds |
| --- | --- |
| [`ui/screen.zig`](../../src/engine/ui/screen.zig) | Where a screen laid out in its own units stands in a window (`fit`, `centred`, `Placement`). |
| [`ui/layout.zig`](../../src/engine/ui/layout.zig) | Templates of panels, solved for a window into areas (`Template`, `Solved`, `Area`). |
| [`ui/page.zig`](../../src/engine/ui/page.zig) | A page of options as data (`Page`, `Row`, `Value`), and the store that keeps its values (`Store`). |
| [`ui/page_screen.zig`](../../src/engine/ui/page_screen.zig) | The screen that shows a page in a panel and sets its values (`PageScreen`). |
| [`ui/widgets.zig`](../../src/engine/ui/widgets.zig) | A row, a pair of arrows, a slider and a check box, placed and drawn by a skin. |
| [`ui/skin.zig`](../../src/engine/ui/skin.zig) | The shapes and the measures of a game's widgets, as data (`Skin`). |
| [`ui/draw.zig`](../../src/engine/ui/draw.zig) | The surface the widgets draw on, which a game gives (`Surface`). |
| [`ui/list.zig`](../../src/engine/ui/list.zig) | A list that shows some of its rows and scrolls (`Scrolled`, `Held`). |

StarLancer's side is in [`game/interface`](../../src/engine/game/interface.zig):
[`menus.zig`](../../src/engine/game/interface/menus.zig) holds its templates and the sizes its
screens share, [`skin.zig`](../../src/engine/game/interface/skin.zig) its skin and its surface, and
[`settings/widgets.zig`](../../src/engine/game/interface/settings/widgets.zig) the same widgets for
the settings screen's tabs, which take the game's strings and give the screen's rectangles.

## Rules

- The smallest window is 800 by 600. A screen is laid out in 640 by 480 units, and in that window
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

`Area` has `right`, `bottom`, `middle` and `holds`. The front end's own rectangle, `canvas.Rect`,
converts with `Rect.of(area)` and `rect.area()`.

## A page of options

A page is a title and rows. A row has a key, a label, a description, a default, and one control:

| Control | What it sets |
| --- | --- |
| `toggle` | A boolean, with a check box. |
| `choice` | One of a list of values, each with a label, stepped by arrows. |
| `number` | A number between `min` and `max`, stepped by `step` with arrows. |
| `slider` | The same, set with a slider. |
| `text` | A line of text, typed in a box. |
| `heading` | Nothing: its label stands over the rows after it. |

```zig
const rows = [_]ui.page.Row{
    .{ .key = "", .label = "THE PANEL", .description = "", .default = .{ .boolean = false }, .control = .heading },
    .{ .key = "show", .label = "SHOW PANEL", .description = "Shows the panel.", .default = .{ .boolean = true }, .control = .toggle },
    .{ .key = "reach", .label = "PANEL REACH", .description = "", .default = .{ .number = 20 }, .control = .{ .slider = .{ .min = 5, .max = 60, .step = 5 } } },
};
const page: ui.page.Page = .{ .title = "WINGMEN", .rows = &rows };
```

`Row.problem` says what is wrong with a row, if anything, and `Row.fit` brings a kept value that
doesn't suit the row back to one that does.

The values live in a `Store`, two functions over a context: `get(key)` and `set(key, value)`. The
mod options screen's store reads and keeps a mod's options
([`mod_options.zig`](../../src/engine/game/interface/mod_options.zig)).

## Showing a page

`PageScreen` shows a page in one panel of a template. It holds the values, the list's scroll, and
what the pointer is on. The game says where it stands with a `Placing`: the skin, the solved
template and the panel.

```zig
pub fn placing(window: [2]u32) ui.page_screen.Placing {
    return .{ .skin = &skin.settings, .solved = menus.page.solve(window, &.{}), .panel = menus.panel(menus.page, "list") };
}
```

A screen uses it in three steps:

1. `open(page, store, ticks)` as the screen is entered: it reads each row's value from the store.
2. `pass(input, store, placing, extras)` once a frame. `Input` is the pointer on the design, its
   button and wheel, Escape and Enter, an arrow key held, the ticks, and the characters typed.
   `extras` are the areas of the game's own buttons round the list, on the design. The pass
   returns `.escape`, or `.{ .extra = n }` when the nth extra is pressed, and null otherwise. A
   change to a row is kept in the store at once.
3. `paint(surface, placing)` to draw it, on the share canvas. The game draws its title and its
   buttons itself, and lights a button when `lit` is that extra.

`reset(store)` puts every row back to its default, and `cancel(store)` to what it held when the
page opened.

The rows flow into the panel (`page_screen.Layout`):

- The panel holds as many rows as fit above the note, and the frame is as tall as the rows it
  shows.
- Where the page has more rows than one column holds and the panel is wide enough for two rows side
  by side, the rows go down the first column and then down the next.
- The list's arrows are drawn, and found by the pointer, only while there are rows to scroll to.
  The wheel and a held arrow key scroll the list as the arrows do.
- The note under the list is the description of the row under the pointer.

`itemAt(placing, extras, at)` is what the pointer finds at a point: an extra, one of the list's
arrows, or a row's check box, arrow, slider or text box.

## The widgets

Each widget is made from a skin and a position, and has functions for where its parts stand and
`paint` functions that draw it on a surface.

| Widget | Made with | Its parts |
| --- | --- | --- |
| `Line` | `.{ .skin, .left, .y }`, or `Line.endingAt(skin, edge, y)` | `labelAt`, `valueAt`, `arrow(step)`, `arrowAt(at)`, `box`, `slider`, `textBox`, `paint(surface, shown)`, `paintLit(surface, step)` |
| `Pair` | `.{ .at, .apart, .size, .reach }` | `corner(which)`, `area(which)`, `itemAt(at)` |
| `ArrowPair(Key)` | a `Pair` and a shape for each tag of `Key` | `area(key)`, `itemAt(at)`, `paint(surface, lit)` |
| `ListArrows` | `listArrows(skin, at)` | an `ArrowPair` of `list.Arrow` |
| `Slider` | `Slider.of(&skin.slider, from)` | `knob(along)`, `held(x)`, `reach`, `valueAt(y)`, `paintTrack`, `paintKnob` |
| check box | `paintCheck(surface, skin, area, ticked)` | |

A screen that needs a row outside a page uses a `Line` directly:

```zig
const line: ui.widgets.Line = .endingAt(&skin.settings, 300, 143);
if (line.arrowAt(pointer)) |step| value = row.stepped(value, step);
try line.paint(surface, .{ .label = "DETAIL", .control = .{ .choice = "HIGH" } });
```

## A list that scrolls

`list.Scrolled(Int)` is a count of rows, how many show, and the first shown, with `scroll`, `wheel`
and `end`. `list.Held` adds the wait of a held arrow: `scrollHeld(way, ticks)` scrolls a row at
once and then every `wait` ticks, `scrollBy(notches, held, ticks)` takes the wheel and a held key,
`place(row)` is where a row stands among those shown, `scrolls` is whether there is anything to
scroll to, and `showing(rows)` is the list with another number of rows shown.

## A skin and a surface

A `Skin` is the numbers of the shapes and the measures of a row, a check box, the arrows, a
slider, a text box, a list and its note. `Skin.pitch`, `frameHeight`, `rowsIn`, `firstRow` and
`noteRoom` are the measures of a list that follow from them. StarLancer's is `skin.settings`, the
settings screen's shapes.

A `Surface` is what the widgets draw through: a shape of the skin's set at a point, two square
shapes one inside the other, text in the small or the large font, plain or bright, wrapped text,
the width of some text, and a box round an area. StarLancer's is `skin.Painter`, a canvas of the
front end and the screen's shapes:

```zig
const painter: skin.Painter = .{ .canvas = canvas.drawnAt(placed.solved.share), .art = art };
try screen.shown.paint(painter.surface(), placed);
```

A game with other art gives another skin and another surface, and the same pages and widgets draw
with them.

## Adding a screen

1. Describe the screen as a template in `menus.zig`, on the grid, and add it to the templates the
   build checks.
2. For options, declare a `Page`, give a `Store`, and hold a `PageScreen`. For anything else, place
   widgets in the panels' areas.
3. Map the pointer with `solved.point` for a share panel, and find it with the same widget values
   the screen draws.
4. Add tests that solve the template for 800 by 600 and for a large window, and capture the screen
   at both sizes.

# Controller navigation

Start OpenReliant normally with a mapped gamepad. The original menu works
with an empty mods folder and with `--no-mods`. Use `--original` to turn off
the added navigation. The campaign rooms still have their own controls.

| Task | Controller |
| --- | --- |
| Move between items | D-pad or left stick |
| Choose | South, usually A or Cross |
| Return or skip an opening movie | East, usually B or Circle |
| Change tabs | Shoulder buttons |
| Assign Back to a control | Press and release it in the binding prompt |
| Cancel a binding | Hold Back for three seconds |

Use `--confirm-position east` to swap the roles of the two face buttons.
`--prompt-family auto` follows the reported controller family. The overrides
are `xbox`, `playstation`, `nintendo` and `generic`. They affect labels only.
The native screens still use their original artwork. A menu script can draw
its own legends using the physical position, family and label.

On Mods, move up and down to choose an installed mod. Accept toggles it and
the shoulders change its load order. Right enters the actions and Left goes
back to the list. In Get Mods, Accept on a category folds it. Selecting a
mod and installing it are separate actions.

## How focus works

`Devices.readNavigation` samples the active device once per menu frame.
`input.navigation.State` reports a press or a direction repeat to the active
screen. A held direction repeats after 350 ms and then every 140 ms. The
main menu obtains an item from either the screen's focus order or the mouse
hit test. Both use the same activation code. Using the controller hides the
cursor and leaves its position alone. Real movement or a click brings it back.

When a page closes, `leavePage` clears its pending action. The next context
waits for held controls to be released. This matters when accepting a
briefing also starts a mission.

## Registered screens

A menu script can check `input.menu_enabled` at registration. While its
screen is active, use the menu action and stable IDs in its frame callback.
Keep the selected ID between calls. For example, a briefing with Launch
and Main Menu can use the following code.

```luau
local input = require("openreliant.input")
local ui = require("openreliant.ui")
local rows = {{id = "launch"}, {id = "main"}}
local selected = "launch"

local function handleSelection()
    local action = input.menu_action
    selected = input.menu_focus(rows, selected, action)
    if action == "accept" and selected == "launch" then
        ui.launch_mission()
    elseif action == "back" or (action == "accept" and selected == "main") then
        ui.go_to("main_menu")
    end
end
```

Use `input.menu_pointer`, `ui.pointer` and `input.menu_click` for mouse
selection in the same callback. Skip hidden or disabled rows. For native
screens, `input.menu_hint` supplies the current label, tabs and hold progress.
`input.prompt("ui.accept")` and `input.prompt("ui.back")` describe the current
buttons. The [script reference](../guide/reference.md) lists the fields.

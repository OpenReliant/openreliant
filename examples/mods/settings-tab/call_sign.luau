-- Writes the call sign set on the mod's tab of the settings at the top of the flight display. The
-- options are read each frame, so a change made in the pause menu's settings shows at once.

local hud = require("openreliant.hud")
local options = require("openreliant.options")

local color = vector.create(1, 0.8, 0.3)

return {
    engine_handlers = {
        on_frame = function()
            if not hud.shown or not options.get("show") then
                return
            end
            local at = vector.create(hud.width / 2, hud.height * 0.05, 0)
            hud.text(at, options.get("call_sign"), { color = color, align = "center", scale = options.get("size") })
        end,
    },
}

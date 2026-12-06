-- The page of options the mod offers as a tab of the settings screen (GAME OPTIONS, then any of
-- its icons, then CALL SIGN in the row of tabs). This is a load script: it declares the page as
-- OpenReliant starts.
--
-- parent = "settings" makes the page a tab there. Without it the page opens from the mods screen's
-- OPTIONS button. The options are declared and read the same way either way.

local options = require("openreliant.options")

options.register_page({
    title = "CALL SIGN",
    parent = "settings",
    options = {
        {
            key = "show",
            label = "SHOW CALL SIGN",
            kind = "toggle",
            default = true,
            description = "Writes the call sign at the top of the flight display.",
        },
        {
            key = "call_sign",
            label = "CALL SIGN",
            kind = "text",
            default = "VIPER",
            description = "Click the box to type a call sign, then press Enter.",
        },
        {
            key = "size",
            label = "SIZE",
            kind = "choice",
            default = 1,
            choices = {
                { value = 1, label = "SMALL" },
                { value = 1.5, label = "MEDIUM" },
                { value = 2, label = "LARGE" },
            },
        },
    },
})

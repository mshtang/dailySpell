local ConfirmBox = require("ui/widget/confirmbox")
local Dispatcher = require("dispatcher") -- luacheck:ignore
local DataStorage = require("datastorage")
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local volumes = require("volumes")
local volumelist = require("volumelist")
local screens = require("gamescreen")

local DailySpell = WidgetContainer:extend{
    name = "dailyspell",
    is_doc_only = false,
}

function DailySpell:onDispatcherRegisterActions()
    Dispatcher:registerAction("dailyspell_open", {
        category = "none",
        event = "DailySpellOpen",
        title = _("Daily Spell"),
        general = true,
    })
end

function DailySpell:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

-- Deferred out of init() (which runs on every book opened/closed, not just
-- when the user actually taps "Daily Spell"): building self.volumes requires
-- puzzledata.lua/puzzledata_tiobe.lua, ~300KB combined of every puzzle's
-- quote/story text for both volumes, which would otherwise sit parsed in
-- memory for the rest of the koreader session whether or not this plugin is
-- ever opened.
function DailySpell:ensureLoaded()
    if not self.volumes then
        self.settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/dailyspell.lua")
        self.volumes = volumes.build(self.settings)
    end
end

function DailySpell:addToMainMenu(menu_items)
    menu_items.dailyspell = {
        text = _("Daily Spell"),
        sorting_hint = "more_tools",
        callback = function() self:openGame() end,
        -- Long-press for a debug toggle, deliberately not a visible submenu
        -- entry: it's a developer inspection aid (see gamescreen.lua's
        -- debug_mode), not something a player needs day to day, so it
        -- shouldn't add a tap/friction to the normal open-game path.
        -- Intentionally not persisted to disk: it's meant to be flipped on
        -- for one visual-inspection session and forgotten, always defaulting
        -- back off the next time KOReader starts.
        hold_callback = function() self:showDebugModeDialog() end,
    }
end

function DailySpell:showDebugModeDialog()
    local enabled = screens.is_debug_mode()
    UIManager:show(ConfirmBox:new{
        text = enabled
            and _("Debug mode is ON: the play and story screens are no longer forced into landscape.\n\nTurn it back off for normal play.")
            or _("Debug mode skips forcing the play and story screens into landscape, so they can be inspected upright on a desktop that can't rotate its monitor.\n\nNot needed for normal play, and resets next time KOReader starts."),
        ok_text = enabled and _("Turn off") or _("Turn on"),
        cancel_text = _("Cancel"),
        ok_callback = function()
            local now_enabled = not enabled
            screens.set_debug_mode(now_enabled)
            UIManager:show(InfoMessage:new{
                text = now_enabled and _("Debug mode on.") or _("Debug mode off."),
                timeout = 2,
            })
        end,
    })
end

function DailySpell:onDailySpellOpen()
    self:openGame()
    return true
end

function DailySpell:openGame()
    self:ensureLoaded()
    volumelist.show(self.volumes)
end

return DailySpell

local Dispatcher = require("dispatcher") -- luacheck:ignore
local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local Progress = require("progress")
local puzzlelist = require("puzzlelist")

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
    self.settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/dailyspell.lua")
    self.progress = Progress.new(self.settings)

    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function DailySpell:addToMainMenu(menu_items)
    menu_items.dailyspell = {
        text = _("Daily Spell"),
        sorting_hint = "more_tools",
        callback = function() self:openGame() end,
    }
end

function DailySpell:onDailySpellOpen()
    self:openGame()
    return true
end

function DailySpell:openGame()
    puzzlelist.show(self.progress)
end

return DailySpell

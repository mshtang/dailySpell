--[[
The plugin's true entry screen, shown before grouplist.lua: a short menu of
volumes (currently two: the completed Yliad Arc, and the still-updating
Tiobe/Importance of Being Earnest). Each volume opens its own grouplist.lua
scoped to that volume's archive and progress -- separate lists, separate
"next puzzle" sequencing -- since the two stories are otherwise unrelated and
mirror how the live site itself keeps them in separate sections.

Solved counts are only known at build time, so this list refreshes itself
(see refresh() below) whenever grouplist.lua's screen closes, keeping each
volume's summary current after play.
]]

local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local grouplist = require("grouplist")

local VolumeListScreen = Menu:extend{
  name = "dailyspell_volumes",
  is_borderless = true,
  is_popout = false,
  covers_fullscreen = true, -- hint for UIManager:_repaint()
  volumes = nil,
}

local function solved_summary(v)
  return v.progress:count_solved(v.archive.all) .. "/" .. v.archive.count() .. " " .. _("solved")
end

local function build_item_table(volumes)
  local item_table = {}
  for _, v in ipairs(volumes) do
    table.insert(item_table, { text = v.title, mandatory = solved_summary(v), volume = v })
  end
  return item_table
end

-- Rebuilds this list's rows in place (fresh solved-count summaries).
function VolumeListScreen:refresh()
  self:switchItemTable(nil, build_item_table(self.volumes))
end

function VolumeListScreen:onMenuChoice(item)
  grouplist.show(item.volume, function()
    self:refresh()
  end)
end

local M = {}

M.VolumeListScreen = VolumeListScreen

function M.show(volumes)
  local menu = VolumeListScreen:new{
    title = _("Daily Spell"),
    item_table = build_item_table(volumes),
    volumes = volumes,
  }
  UIManager:show(menu)
  return menu
end

return M

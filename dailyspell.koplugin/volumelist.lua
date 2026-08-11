--[[
The plugin's true entry screen, shown before puzzlelist.lua: a short menu of
volumes (currently two: the completed Yliad Arc, and the still-updating
Tiobe/Importance of Being Earnest). Each volume opens its own puzzlelist.lua
scoped to that volume's archive and progress -- separate lists, separate
"next puzzle" sequencing -- since the two stories are otherwise unrelated and
mirror how the live site itself keeps them in separate sections.
]]

local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local puzzlelist = require("puzzlelist")

local VolumeListScreen = Menu:extend{
  name = "dailyspell_volumes",
  is_borderless = true,
  is_popout = false,
  covers_fullscreen = true, -- hint for UIManager:_repaint()
}

local function build_item_table(volumes)
  local item_table = {}
  for _, v in ipairs(volumes) do
    table.insert(item_table, { text = v.title, volume = v })
  end
  return item_table
end

function VolumeListScreen:onMenuChoice(item)
  puzzlelist.show(item.volume)
end

local M = {}

M.VolumeListScreen = VolumeListScreen

function M.show(volumes)
  local menu = VolumeListScreen:new{
    title = _("Daily Spell"),
    item_table = build_item_table(volumes),
  }
  UIManager:show(menu)
  return menu
end

return M

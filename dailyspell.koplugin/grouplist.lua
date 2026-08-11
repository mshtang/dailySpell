--[[
The middle tier of the table of contents, shown after volumelist.lua and
before puzzlelist.lua: a scrollable list of a volume's Chapters (Volume 1) or
Weeks (Volume 2), each row a group of puzzles rather than a single puzzle.
Grouping exists because a flat per-puzzle list is both too long to scan (160+
rows) and, once real-world dates are dropped as irrelevant to this offline
archive, too repetitive to tell rows apart (see puzzlegroups.lua).

Tapping a row opens that group's own puzzlelist.lua on top of this list, the
same layered-Menu-screens pattern volumelist.lua/puzzlelist.lua already use.
Solved counts are only known at build time, so this list refreshes itself
(see refresh() below) whenever puzzlelist.lua's screen closes, keeping counts
current after play. Closing this list altogether (on_return) lets
volumelist.lua refresh its own solved-count summary the same way.
]]

local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local puzzlegroups = require("puzzlegroups")
local puzzlelist = require("puzzlelist")

local GroupListScreen = Menu:extend{
  name = "dailyspell_groups",
  is_borderless = true,
  is_popout = false,
  covers_fullscreen = true, -- hint for UIManager:_repaint()
  volume = nil,
  groups = nil,
}

local function build_groups(volume)
  if volume.group_by == "chunk" then
    return puzzlegroups.by_chunk(volume.archive, volume.chunk_size)
  end
  return puzzlegroups.by_chapter(volume.archive)
end

local function solved_summary(volume, group)
  return volume.progress:count_solved(group.items) .. "/" .. #group.items .. " " .. _("solved")
end

local function build_item_table(volume, groups)
  local item_table = {}
  for _, g in ipairs(groups) do
    table.insert(item_table, {
      text = g.label,
      mandatory = solved_summary(volume, g),
      group = g,
    })
  end
  return item_table
end

-- Rebuilds this list's rows in place (fresh solved-count summaries).
function GroupListScreen:refresh()
  self:switchItemTable(nil, build_item_table(self.volume, self.groups))
end

function GroupListScreen:onMenuChoice(item)
  puzzlelist.show(self.volume, item.group, function()
    self:refresh()
  end)
end

local M = {}

M.GroupListScreen = GroupListScreen

-- volume: one entry from volumes.lua's registry ({ title, archive, progress,
-- group_by, chunk_size }).
-- on_return: optional, called once this list is closed (see volumelist.lua).
function M.show(volume, on_return)
  local groups = build_groups(volume)
  local menu = GroupListScreen:new{
    title = volume.title,
    item_table = build_item_table(volume, groups),
    volume = volume,
    groups = groups,
    close_callback = on_return,
  }
  UIManager:show(menu)
  return menu
end

return M

--[[
A scrollable list of every puzzle in one group (a Chapter or Week from
grouplist.lua), built on KOReader's own Menu widget (paging, title bar, and
item layout all come for free). Tapping a row opens that puzzle -- as a live
grid, or its finished story if already solved -- via gamescreen.openPuzzle(),
on top of this list rather than replacing it, so closing that screen
naturally reveals the list again underneath (and closing *this* list, in
turn, reveals grouplist.lua).

Real-world dates are irrelevant to this offline archive, so rows show each
puzzle's position within its volume ("Day N", counting from the volume's
start and never resetting per group) instead -- that group-relative context
(chapter/week title) already lives one screen up, on grouplist.lua's row.

Solved-state markers are only known at the moment this list is (re)built, so
the list refreshes itself (see refresh() below) whenever a puzzle opened from
it is returned from, keeping "Solved" markers current after play. Closing
this list altogether (on_return) lets grouplist.lua refresh its own
solved-count summary the same way.
]]

local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local screens = require("gamescreen")

local PuzzleListScreen = Menu:extend{
  name = "dailyspell_list",
  is_borderless = true,
  is_popout = false,
  covers_fullscreen = true, -- hint for UIManager:_repaint()
  volume = nil,
  group = nil,
}

-- A bonus puzzle keeps its own distinctive title (e.g. "Week 3 Bonus")
-- alongside its day number; every other puzzle just shows the day number.
local function item_label(archive, p)
  local day = _("Day ") .. archive.index_of(p.id)
  if p.is_bonus then
    return p.bonus_title .. "   (" .. day .. ")"
  end
  return day
end

local function build_item_table(volume, group)
  local item_table = {}
  for _idx, p in ipairs(group.items) do
    table.insert(item_table, {
      text = item_label(volume.archive, p),
      mandatory = volume.progress:is_solved(p.id) and _("Solved") or "",
      puzzle_id = p.id,
    })
  end
  return item_table
end

-- Rebuilds this list's rows in place (fresh solved markers) and, if
-- `focus_id` is given, jumps to the page containing it.
function PuzzleListScreen:refresh(focus_id)
  self:switchItemTable(nil, build_item_table(self.volume, self.group), nil,
    focus_id and { puzzle_id = focus_id } or nil)
end

function PuzzleListScreen:onMenuChoice(item)
  screens.openPuzzle(item.puzzle_id, self.volume.progress, function()
    self:refresh(item.puzzle_id)
  end)
end

local M = {}

M.PuzzleListScreen = PuzzleListScreen

-- volume: one entry from volumes.lua's registry ({ title, archive, progress }).
-- group: one entry from puzzlegroups.lua ({ label, items }).
-- on_return: optional, called once this list is closed (see grouplist.lua).
function M.show(volume, group, on_return)
  local menu = PuzzleListScreen:new{
    title = group.label,
    item_table = build_item_table(volume, group),
    volume = volume,
    group = group,
    close_callback = on_return,
  }
  UIManager:show(menu)
  return menu
end

return M

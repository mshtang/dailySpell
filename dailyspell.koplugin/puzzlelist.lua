--[[
The plugin's entry screen: a scrollable list of all 140 Volume 1 puzzles,
built on KOReader's own Menu widget (paging, title bar, and item layout all
come for free). Tapping a row opens that puzzle -- as a live grid, or its
finished story if already solved -- via gamescreen.openPuzzle(), on top of
this list rather than replacing it, so closing that screen naturally reveals
the list again underneath.

Solved-state markers are only known at the moment this list is (re)built, so
the list refreshes itself (see refresh() below) whenever a puzzle opened from
it is returned from, keeping "Solved" markers current after play.
]]

local Menu = require("ui/widget/menu")
local UIManager = require("ui/uimanager")
local _ = require("gettext")

local puzzles = require("puzzles")
local screens = require("gamescreen")

local PuzzleListScreen = Menu:extend{
  name = "dailyspell_list",
  is_borderless = true,
  is_popout = false,
  covers_fullscreen = true, -- hint for UIManager:_repaint()
  progress = nil,
}

local function item_label(p)
  if p.chapter_title then
    return _("Ch. ") .. p.chapter_num .. ": " .. p.chapter_title .. "   (" .. p.date .. ")"
  end
  return p.date
end

local function build_item_table(progress)
  local item_table = {}
  for _idx, p in ipairs(puzzles.all) do
    table.insert(item_table, {
      text = item_label(p),
      mandatory = progress:is_solved(p.id) and _("Solved") or "",
      puzzle_id = p.id,
    })
  end
  return item_table
end

-- Rebuilds this list's rows in place (fresh solved markers) and, if
-- `focus_id` is given, jumps to the page containing it.
function PuzzleListScreen:refresh(focus_id)
  self:switchItemTable(nil, build_item_table(self.progress), nil,
    focus_id and { puzzle_id = focus_id } or nil)
end

function PuzzleListScreen:onMenuChoice(item)
  screens.openPuzzle(item.puzzle_id, self.progress, function()
    self:refresh(item.puzzle_id)
  end)
end

local M = {}

M.PuzzleListScreen = PuzzleListScreen

function M.show(progress)
  local menu = PuzzleListScreen:new{
    title = _("Daily Spell -- Volume 1"),
    item_table = build_item_table(progress),
    progress = progress,
  }
  UIManager:show(menu)
  return menu
end

return M

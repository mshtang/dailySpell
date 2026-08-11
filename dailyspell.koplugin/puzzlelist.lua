--[[
A scrollable list of every puzzle in one volume's archive, built on
KOReader's own Menu widget (paging, title bar, and item layout all come for
free). Tapping a row opens that puzzle -- as a live grid, or its finished
story if already solved -- via gamescreen.openPuzzle(), on top of this list
rather than replacing it, so closing that screen naturally reveals the list
again underneath (and closing *this* list, in turn, reveals volumelist.lua).

Solved-state markers are only known at the moment this list is (re)built, so
the list refreshes itself (see refresh() below) whenever a puzzle opened from
it is returned from, keeping "Solved" markers current after play.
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
}

-- Every puzzle belongs to at most one of: a numbered chapter (Volume 1), an
-- "Act" (Volume 2, which has no per-day title beyond the act number), or a
-- weekly bonus (no chapter/act at all).
local function item_label(p)
  if p.chapter_title then
    return _("Ch. ") .. p.chapter_num .. ": " .. p.chapter_title .. "   (" .. p.date .. ")"
  elseif p.act_num then
    return _("Act ") .. p.act_num .. "   (" .. p.date .. ")"
  elseif p.is_bonus then
    return p.bonus_title .. "   (" .. p.date .. ")"
  end
  return p.date
end

local function build_item_table(volume)
  local item_table = {}
  for _idx, p in ipairs(volume.archive.all) do
    table.insert(item_table, {
      text = item_label(p),
      mandatory = volume.progress:is_solved(p.id) and _("Solved") or "",
      puzzle_id = p.id,
    })
  end
  return item_table
end

-- Rebuilds this list's rows in place (fresh solved markers) and, if
-- `focus_id` is given, jumps to the page containing it.
function PuzzleListScreen:refresh(focus_id)
  self:switchItemTable(nil, build_item_table(self.volume), nil,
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
function M.show(volume)
  local menu = PuzzleListScreen:new{
    title = volume.title,
    item_table = build_item_table(volume),
    volume = volume,
  }
  UIManager:show(menu)
  return menu
end

return M

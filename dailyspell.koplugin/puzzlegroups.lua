--[[
Splits a volume's flat, chronologically-ordered archive into the mid-level
groups grouplist.lua displays (Chapters or Weeks), without ever reordering
the underlying puzzles -- only slicing archive.all into consecutive runs.
]]

local _ = require("gettext")

local M = {}

-- Volume 1: one group per chapter (7 daily puzzles sharing chapter_num/
-- chapter_title), with that chapter's trailing weekly bonus (is_bonus, no
-- chapter_num of its own) folded into the same group since it immediately
-- follows in archive.all.
function M.by_chapter(archive)
  local groups = {}
  local current
  for _idx, p in ipairs(archive.all) do
    if p.chapter_num and (not current or current.chapter_num ~= p.chapter_num) then
      current = {
        label = _("Ch. ") .. p.chapter_num .. ": " .. p.chapter_title,
        chapter_num = p.chapter_num,
        items = {},
      }
      table.insert(groups, current)
    end
    table.insert(current.items, p)
  end
  return groups
end

-- Volume 2: no chapter-like substructure exists in the data (only a 2-way
-- Act split, too coarse on its own), so group every `size` consecutive
-- puzzles regardless of act_num -- crossing the Act 1/Act 2 boundary freely.
function M.by_chunk(archive, size)
  local groups = {}
  local current
  for i, p in ipairs(archive.all) do
    if (i - 1) % size == 0 then
      current = { label = _("Week ") .. (#groups + 1), items = {} }
      table.insert(groups, current)
    end
    table.insert(current.items, p)
  end
  return groups
end

return M

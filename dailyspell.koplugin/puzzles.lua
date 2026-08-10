--[[
Thin wrapper around the static Volume 1 puzzle archive: lookup and
sequencing helpers. Volume 1 (the Yliad Arc) ran its course and is fully
published, so unlike the web version there's no daily unlock gating here --
every puzzle in the archive is available from the start.
]]

local data = require("puzzledata")

local M = {}

M.all = data

function M.count()
  return #data
end

function M.index_of(id)
  for i, p in ipairs(data) do
    if p.id == id then return i end
  end
  return nil
end

function M.by_id(id)
  local i = M.index_of(id)
  return i and data[i] or nil
end

function M.by_index(i)
  return data[i]
end

function M.first()
  return data[1]
end

function M.last()
  return data[#data]
end

function M.next(id)
  local i = M.index_of(id)
  if not i then return nil end
  return data[i + 1]
end

function M.prev(id)
  local i = M.index_of(id)
  if not i or i <= 1 then return nil end
  return data[i - 1]
end

return M

--[[
Thin wrapper around a static puzzle archive: lookup and sequencing helpers.
Both volumes are fully offline archives -- Volume 1 (the Yliad Arc) ran its
course, and Volume 2 (Tiobe) ships whatever's been published as of the last
time this plugin's data was regenerated -- so unlike the web version there's
no daily-unlock gating here -- every puzzle in a given archive is available
from the start.

M.new(data) builds one such archive from a puzzledata*.lua table; the caller
(see volumes.lua) holds on to one per volume.
]]

local M = {}

function M.new(data)
  local archive = {}

  archive.all = data

  function archive.count()
    return #data
  end

  function archive.index_of(id)
    for i, p in ipairs(data) do
      if p.id == id then return i end
    end
    return nil
  end

  function archive.by_id(id)
    local i = archive.index_of(id)
    return i and data[i] or nil
  end

  function archive.by_index(i)
    return data[i]
  end

  function archive.first()
    return data[1]
  end

  function archive.last()
    return data[#data]
  end

  function archive.next(id)
    local i = archive.index_of(id)
    if not i then return nil end
    return data[i + 1]
  end

  function archive.prev(id)
    local i = archive.index_of(id)
    if not i or i <= 1 then return nil end
    return data[i - 1]
  end

  return archive
end

return M

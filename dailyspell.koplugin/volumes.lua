--[[
Builds the plugin's two volumes -- each a { title, archive, progress,
group_by, chunk_size } table -- against one shared LuaSettings store.
Progress.new()'s `namespace` keeps their saved-session keys apart so both
volumes can live in the same settings file without clobbering each other.

group_by tells grouplist.lua which puzzlegroups.lua builder to use: "chapter"
groups by the archive's own chapter_num/chapter_title (Volume 1), "chunk"
splits into fixed-size runs of chunk_size consecutive puzzles regardless of
any category field (Volume 2, which has no chapter-like substructure).
]]

local _ = require("gettext")

local puzzles = require("puzzles")
local Progress = require("progress")

local M = {}

function M.build(store)
  local tds = puzzles.new(require("puzzledata"))
  local tiobe = puzzles.new(require("puzzledata_tiobe"))

  return {
    {
      key = "tds",
      title = _("Volume 1: The Yliad Arc"),
      archive = tds,
      progress = Progress.new(store, tds, "tds_", _("That's the last puzzle in Volume 1!")),
      group_by = "chapter",
    },
    {
      key = "tiobe",
      title = _("Volume 2: The Importance of Being Earnest"),
      archive = tiobe,
      progress = Progress.new(store, tiobe, "tiobe_",
        _("That's the last currently-available puzzle in Volume 2 -- check back for more!")),
      group_by = "chunk",
      chunk_size = 7,
    },
  }
end

return M

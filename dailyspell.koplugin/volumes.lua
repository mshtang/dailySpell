--[[
Builds the plugin's two volumes -- each a { title, archive, progress } table
-- against one shared LuaSettings store. Progress.new()'s `namespace` keeps
their saved-session keys apart so both volumes can live in the same settings
file without clobbering each other.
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
    },
    {
      key = "tiobe",
      title = _("Volume 2: The Importance of Being Earnest"),
      archive = tiobe,
      progress = Progress.new(store, tiobe, "tiobe_",
        _("That's the last currently-available puzzle in Volume 2 -- check back for more!")),
    },
  }
end

return M

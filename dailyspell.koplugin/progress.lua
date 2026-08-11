--[[
Save/resume bookkeeping, independent of KOReader: takes any `store` object
exposing :readSetting(key, default), :saveSetting(key, value), :flush() --
the same shape as KOReader's LuaSettings -- so this is unit-testable with a
plain in-memory fake and only wired to the real thing in main.lua.

One Progress instance is scoped to one puzzle archive (one volume). Several
volumes can share the same underlying `store` safely because every setting
key is prefixed with `namespace` -- see volumes.lua, which builds one
Progress per volume against a single shared LuaSettings file.

Only dynamic session data is persisted (see engine.lua's serialize_state);
puzzle text/answers always come fresh from the archive's puzzledata*.lua.
]]

local engine = require("engine")

local M = {}
M.__index = M

-- archive: a table built by puzzles.new() (lookup/sequencing over one volume).
-- namespace: prefix for this volume's setting keys, so two volumes sharing
--   one `store` don't clobber each other's "current_puzzle_id"/"sessions".
-- last_puzzle_message: shown in place of "Next puzzle" once the archive runs
--   out -- phrasing differs by volume (a finished story vs. one still being
--   published daily), so it's supplied by the caller rather than guessed here.
function M.new(store, archive, namespace, last_puzzle_message)
  return setmetatable({
    store = store,
    archive = archive,
    namespace = namespace or "",
    last_puzzle_message = last_puzzle_message,
  }, M)
end

function M:key(name)
  return self.namespace .. name
end

function M:get_current_puzzle_id()
  local id = self.store:readSetting(self:key("current_puzzle_id"))
  if id and self.archive.by_id(id) then return id end
  return self.archive.first().id
end

function M:set_current_puzzle_id(id)
  self.store:saveSetting(self:key("current_puzzle_id"), id)
end

-- Returns a live engine state for `id`: resumed from a saved session if one
-- exists, otherwise a fresh puzzle.
function M:load_game(id)
  local data = self.archive.by_id(id)
  if not data then return nil, nil end
  local sessions = self.store:readSetting(self:key("sessions"), {})
  local saved = sessions[id]
  local state = saved and engine.load_state(data, saved) or engine.init_puzzle(data)
  return state, data
end

function M:save_game(id, state)
  local sessions = self.store:readSetting(self:key("sessions"), {})
  sessions[id] = engine.serialize_state(state)
  self.store:saveSetting(self:key("sessions"), sessions)
end

function M:clear_game(id)
  local sessions = self.store:readSetting(self:key("sessions"), {})
  sessions[id] = nil
  self.store:saveSetting(self:key("sessions"), sessions)
end

-- Writes every change made through this (or any other namespace's) Progress
-- since the last flush to disk. Deliberately not called automatically by
-- set_current_puzzle_id/save_game/clear_game above -- those run on every tap
-- during play, and `store` is one settings file shared by every puzzle in
-- every volume (see this file's header comment), so flushing on every
-- keystroke would fsync the whole (multi-hundred-KB, ever-growing) file to
-- disk on every letter placed. Callers instead flush at natural checkpoints
-- -- see gamescreen.lua's onFlushSettings handlers, which koreader itself
-- invokes when a puzzle screen closes and whenever the device suspends,
-- matching how other koreader plugins persist their own settings.
function M:flush()
  self.store:flush()
end

function M:is_solved(id)
  local sessions = self.store:readSetting(self:key("sessions"), {})
  local saved = sessions[id]
  return saved ~= nil and saved.solved == true
end

-- How many of `items` (puzzle entries, e.g. a group's or a whole archive's)
-- are solved -- shared by grouplist.lua and volumelist.lua's row summaries.
function M:count_solved(items)
  local solved = 0
  for _, p in ipairs(items) do
    if self:is_solved(p.id) then solved = solved + 1 end
  end
  return solved
end

function M:hints_used(id)
  local sessions = self.store:readSetting(self:key("sessions"), {})
  local saved = sessions[id]
  return saved and saved.hints_used or 0
end

-- Advances current_puzzle_id to the next puzzle after `id`, if any. Returns
-- the new id, or nil if `id` was the last puzzle in the archive.
function M:advance_to_next(id)
  local nxt = self.archive.next(id)
  if not nxt then return nil end
  self:set_current_puzzle_id(nxt.id)
  return nxt.id
end

return M

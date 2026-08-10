--[[
Save/resume bookkeeping, independent of KOReader: takes any `store` object
exposing :readSetting(key, default), :saveSetting(key, value), :flush() --
the same shape as KOReader's LuaSettings -- so this is unit-testable with a
plain in-memory fake and only wired to the real thing in main.lua.

Only dynamic session data is persisted (see engine.lua's serialize_state);
puzzle text/answers always come fresh from puzzledata.lua.
]]

local puzzles = require("puzzles")
local engine = require("engine")

local M = {}
M.__index = M

function M.new(store)
  return setmetatable({ store = store }, M)
end

function M:get_current_puzzle_id()
  local id = self.store:readSetting("current_puzzle_id")
  if id and puzzles.by_id(id) then return id end
  return puzzles.first().id
end

function M:set_current_puzzle_id(id)
  self.store:saveSetting("current_puzzle_id", id)
  self.store:flush()
end

-- Returns a live engine state for `id`: resumed from a saved session if one
-- exists, otherwise a fresh puzzle.
function M:load_game(id)
  local data = puzzles.by_id(id)
  if not data then return nil, nil end
  local sessions = self.store:readSetting("sessions", {})
  local saved = sessions[id]
  local state = saved and engine.load_state(data, saved) or engine.init_puzzle(data)
  return state, data
end

function M:save_game(id, state)
  local sessions = self.store:readSetting("sessions", {})
  sessions[id] = engine.serialize_state(state)
  self.store:saveSetting("sessions", sessions)
  self.store:flush()
end

function M:clear_game(id)
  local sessions = self.store:readSetting("sessions", {})
  sessions[id] = nil
  self.store:saveSetting("sessions", sessions)
  self.store:flush()
end

function M:is_solved(id)
  local sessions = self.store:readSetting("sessions", {})
  local saved = sessions[id]
  return saved ~= nil and saved.solved == true
end

function M:hints_used(id)
  local sessions = self.store:readSetting("sessions", {})
  local saved = sessions[id]
  return saved and saved.hints_used or 0
end

-- Advances current_puzzle_id to the next puzzle after `id`, if any. Returns
-- the new id, or nil if `id` was the last puzzle in the archive.
function M:advance_to_next(id)
  local nxt = puzzles.next(id)
  if not nxt then return nil end
  self:set_current_puzzle_id(nxt.id)
  return nxt.id
end

return M

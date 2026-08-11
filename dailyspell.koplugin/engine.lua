--[[
Daily Spell drop-quote puzzle engine.

Ported from the-daily-spell.com's own client-side game logic (its JS bundles
are unminified enough to read directly) so that grid layout, click behavior,
hints, shuffle, and reset all match the web version. Every puzzle is loaded
in punctuation-preserving mode (the site's own puzzle-loading pipeline forces
this on for all of them), so quotes keep their commas/quotes/apostrophes as
real, fillable squares instead of being stripped down to bare letters.

No KOReader dependencies here -- this module is plain data + functions and
is unit-testable with any Lua 5.1+ interpreter.
]]

local M = {}

-- ---------------------------------------------------------------------
-- Quote normalization (mirrors the site's `k()` function)
-- ---------------------------------------------------------------------

-- U+2018/2019 single curly quotes, U+2014 em dash, U+2013 en dash, as raw UTF-8 bytes.
local LSQUO, RSQUO = "\226\128\152", "\226\128\153"
local MDASH, NDASH = "\226\128\148", "\226\128\147"
local LDQUO, RDQUO = "\226\128\156", "\226\128\157"

-- Alternates straight " into opening/closing curly quotes, mirroring the site's b().
local function alternate_double_quotes(s)
  local out, is_open = {}, true
  for i = 1, #s do
    local c = s:sub(i, i)
    if c == '"' then
      table.insert(out, is_open and LDQUO or RDQUO)
      is_open = not is_open
    else
      table.insert(out, c)
    end
  end
  return table.concat(out)
end

-- allow_punctuation is always true in practice (the site's loader forces it on for every
-- puzzle); kept as a parameter since normalize_quote itself is punctuation-agnostic.
function M.normalize_quote(quote, allow_punctuation)
  local s = alternate_double_quotes(quote)
  s = s:gsub(LSQUO, "'"):gsub(RSQUO, "'")
  -- Unlike the LSQUO/RSQUO collapse above (which mirrors the site's own k()),
  -- this one does NOT: the site keeps “/” distinct since a browser's system
  -- font always has them. Collapsing them to a plain " here is a
  -- KOReader/e-reader-specific accommodation for devices where cfont doesn't
  -- render them reliably.
  s = s:gsub(LDQUO, '<'):gsub(RDQUO, '>')
  -- Collapsed to plain ASCII " - ", same as NDASH just below, rather than
  -- kept as a real em dash: build_grid() below walks `normalized` one BYTE
  -- at a time (Lua strings are byte arrays, not codepoint arrays), so any
  -- multi-byte UTF-8 sequence that reaches it gets shredded into several
  -- separate single-byte "letters" -- each an invalid UTF-8 fragment on its
  -- own, which renders as tofu no matter how complete the font's own coverage
  -- of the real codepoint is. Every other branch above already reduces its
  -- input to single-byte ASCII for exactly this reason; this one used to be
  -- the sole exception.
  s = s:gsub(MDASH, " - ")
  s = s:gsub(NDASH, " - ")
  s = s:upper()
  if not allow_punctuation then
    s = s:gsub("[^A-Z ]", "")
  end
  return s
end

-- ---------------------------------------------------------------------
-- Grid construction (mirrors the site's `le()` / `A()`)
-- ---------------------------------------------------------------------

-- Mirrors the site's `ae()`: A-Z letters sort before any other character
-- (comma/apostrophe/curly-quote), since a plain byte comparison would not --
-- ASCII punctuation like "," or "'" sorts below "A" otherwise.
local function is_upper_letter(s)
  return s:match("^[A-Z]$") ~= nil
end

local function letter_sort(a, b)
  local a_letter, b_letter = is_upper_letter(a.value), is_upper_letter(b.value)
  if a_letter ~= b_letter then
    return a_letter
  end
  return a.value < b.value
end

-- Builds {letters = {[col]=[{id,type,value,col,used}, ...]}, answer = {[row]=[square,...]}}.
-- `prefill` pre-fills every square with its correct answer (used for full-reveal states).
function M.build_grid(quote_raw, columns, prefill, allow_punctuation)
  local normalized = M.normalize_quote(quote_raw, allow_punctuation)
  local letters = {}
  for c = 1, columns do letters[c] = {} end

  local rows = {}
  local current_row = {}
  table.insert(rows, current_row)
  local col = 0 -- 0-based position within the current row, mirrors the original

  for i = 1, #normalized do
    local ch = normalized:sub(i, i)
    if col >= columns then
      current_row = {}
      table.insert(rows, current_row)
      col = 0
    end
    local row_idx = #rows
    local col1 = col + 1
    if ch == " " then
      table.insert(current_row, {
        id = "blank-" .. row_idx .. "-" .. col1,
        type = "square",
        row = row_idx, col = col1,
        is_blank = true,
      })
    else
      table.insert(current_row, {
        id = "square-" .. row_idx .. "-" .. col1,
        type = "square",
        row = row_idx, col = col1,
        is_blank = false,
        answer = ch,
        value = prefill and ch or nil,
        is_locked = false,
        used_letter_id = nil,
      })
      local bank_idx = #letters[col1] + 1
      table.insert(letters[col1], {
        id = "letter-" .. col1 .. "-" .. bank_idx,
        type = "letter",
        col = col1,
        value = ch,
        used = prefill and true or false,
      })
    end
    col = col + 1
  end

  -- Mark squares that sit on a mid-word row wrap (drawn as an arrow in the UI).
  for r = 1, #rows do
    local row = rows[r]
    local first_sq, last_sq = row[1], row[#row]
    local prev_last = (r > 1) and rows[r - 1][#rows[r - 1]] or nil
    local next_first = (r < #rows) and rows[r + 1][1] or nil
    if first_sq and not first_sq.is_blank and prev_last and not prev_last.is_blank then
      first_sq.wrap_direction = "left"
    end
    if last_sq and not last_sq.is_blank and next_first and not next_first.is_blank then
      last_sq.wrap_direction = "right"
    end
  end

  -- Pad the last row out to full width with blanks.
  local last_row = rows[#rows]
  for c = col + 1, columns do
    table.insert(last_row, {
      id = "blank-" .. #rows .. "-" .. c,
      type = "square",
      row = #rows, col = c,
      is_blank = true,
    })
  end

  for c = 1, columns do
    table.sort(letters[c], letter_sort)
  end

  return { letters = letters, answer = rows }
end

-- ---------------------------------------------------------------------
-- Lookups
-- ---------------------------------------------------------------------

function M.num_rows(grid) return #grid.answer end
function M.num_cols(grid) return #grid.answer[1] end

function M.find_square(grid, id)
  if not id then return nil end
  for _, row in ipairs(grid.answer) do
    for _, sq in ipairs(row) do
      if sq.id == id then return sq end
    end
  end
  return nil
end

function M.find_letter(grid, id)
  if not id then return nil end
  for _, col_letters in ipairs(grid.letters) do
    for _, letter in ipairs(col_letters) do
      if letter.id == id then return letter end
    end
  end
  return nil
end

-- ---------------------------------------------------------------------
-- Selection movement (mirrors the site's `p()`)
-- ---------------------------------------------------------------------

-- dcol/drow: exactly one of them should be 1 or -1, the other 0.
-- opts.dont_wrap_to_new_word: stop instead of crossing into a different word.
-- opts.dont_wrap_at_ends: stop instead of wrapping past the first/last row.
function M.move_selection(grid, square_id, dcol, drow, opts)
  opts = opts or {}
  local origin = M.find_square(grid, square_id)
  if not origin then return nil end
  local row, col = origin.row, origin.col
  local rows_n, cols_n = M.num_rows(grid), M.num_cols(grid)
  local cur = origin

  local function leaving_blocked()
    return opts.dont_wrap_to_new_word and (cur.is_blank or not cur.wrap_direction)
  end
  local function give_up()
    return origin.is_blank and nil or origin
  end

  if dcol == 1 then
    while cur == origin or cur.is_blank do
      col = col + 1
      if col > cols_n then
        if leaving_blocked() then return give_up() end
        col = 1
        row = row + 1
        if row > rows_n then
          if opts.dont_wrap_at_ends then return give_up() end
          row = 1
        end
      end
      cur = grid.answer[row][col]
      if cur == origin then return give_up() end
    end
  elseif dcol == -1 then
    while cur == origin or cur.is_blank do
      col = col - 1
      if col < 1 then
        if leaving_blocked() then return give_up() end
        col = cols_n
        row = row - 1
        if row < 1 then
          if opts.dont_wrap_at_ends then return give_up() end
          row = rows_n
        end
      end
      cur = grid.answer[row][col]
      if cur == origin then return give_up() end
    end
  elseif drow == 1 then
    while cur == origin or cur.is_blank do
      row = row + 1
      if row > rows_n then row = 1 end
      cur = grid.answer[row][col]
      if cur == origin then return give_up() end
    end
  elseif drow == -1 then
    while cur == origin or cur.is_blank do
      row = row - 1
      if row < 1 then row = rows_n end
      cur = grid.answer[row][col]
      if cur == origin then return give_up() end
    end
  end

  return (cur.is_blank and nil or cur)
end

-- The contiguous run of fillable squares containing `square_id` (a "word").
-- cross_rows (default true) lets the run continue across a mid-word row wrap.
function M.word_squares(grid, square_id, cross_rows)
  if cross_rows == nil then cross_rows = true end
  local origin = M.find_square(grid, square_id)
  if not origin or origin.is_blank then return {} end
  local rows_n, cols_n = M.num_rows(grid), M.num_cols(grid)
  local result = { origin }

  local row, col = origin.row, origin.col - 1
  local last_seen = origin
  while row >= 1 do
    while col >= 1 do
      last_seen = grid.answer[row][col]
      if last_seen.is_blank then break end
      table.insert(result, 1, last_seen)
      col = col - 1
    end
    if last_seen.is_blank or not cross_rows then break end
    row = row - 1
    col = cols_n
  end

  row, col = origin.row, origin.col + 1
  last_seen = origin
  while row <= rows_n do
    while col <= cols_n do
      last_seen = grid.answer[row][col]
      if last_seen.is_blank then break end
      table.insert(result, last_seen)
      col = col + 1
    end
    if last_seen.is_blank or not cross_rows then break end
    row = row + 1
    col = 1
  end

  return result
end

function M.wrap_jump(grid, square)
  if not square.wrap_direction then return nil end
  return M.move_selection(grid, square.id, square.wrap_direction == "right" and 1 or -1, 0, {})
end

function M.first_selection(grid)
  local sq = grid.answer[1][1]
  if not sq then return nil end
  if sq.is_blank then
    local nxt = M.move_selection(grid, sq.id, 1, 0, {})
    return nxt and { id = nxt.id, type = "square" } or nil
  end
  return { id = sq.id, type = "square" }
end

-- ---------------------------------------------------------------------
-- Placement primitives (mirror `ce()`, `Z()`, `fe()`)
-- ---------------------------------------------------------------------

function M.clear_square(grid, square_id, opts)
  opts = opts or {}
  local sq = M.find_square(grid, square_id)
  if not sq or sq.is_blank then return false end
  if sq.is_locked and not opts.allow_locked then return false end
  if not sq.used_letter_id then return false end
  local letter = M.find_letter(grid, sq.used_letter_id)
  if letter then letter.used = false end
  sq.is_locked = false
  sq.value = nil
  sq.used_letter_id = nil
  return true
end

function M.place_letter(grid, square_id, letter_id, opts)
  opts = opts or {}
  local sq = M.find_square(grid, square_id)
  local letter = M.find_letter(grid, letter_id)
  if not sq or sq.is_blank or sq.is_locked or not letter or letter.used then return false end
  M.clear_square(grid, square_id, {})
  sq.value = letter.value
  sq.used_letter_id = letter.id
  letter.used = true
  if opts.lock then sq.is_locked = true end
  return true
end

function M.swap_squares(grid, id_a, id_b, opts)
  opts = opts or {}
  local a, b = M.find_square(grid, id_a), M.find_square(grid, id_b)
  if not a or not b or a.is_blank or b.is_blank or a.is_locked or b.is_locked or a.col ~= b.col then
    return false
  end
  a.value, b.value = b.value, a.value
  a.used_letter_id, b.used_letter_id = b.used_letter_id, a.used_letter_id
  if opts.lock then a.is_locked = true end
  return true
end

-- ---------------------------------------------------------------------
-- Correction helpers (mirror `de()`, `me()`, `J()`, `Me()`, `K()`)
-- ---------------------------------------------------------------------

-- An unused bank letter matching `answer_char` in `col`, or (failing that) a
-- square in that column that's wrongly holding it (stolen via a swap).
function M.find_correct_source(grid, answer_char, col)
  for _, letter in ipairs(grid.letters[col]) do
    if not letter.used and letter.value == answer_char then return letter end
  end
  for _, row in ipairs(grid.answer) do
    local sq = row[col]
    if sq and not sq.is_blank and not sq.is_locked and sq.value == answer_char then return sq end
  end
  return nil
end

-- A square in `col` whose correct answer is `letter_value` but is currently wrong/empty.
function M.find_square_needing(grid, letter_value, col)
  for _, row in ipairs(grid.answer) do
    local sq = row[col]
    if sq and not sq.is_blank and not sq.is_locked and sq.answer == letter_value and sq.value ~= letter_value then
      return sq
    end
  end
  return nil
end

function M.lock_if_correct(sq)
  if not sq.value or sq.value ~= sq.answer or sq.is_locked then return false end
  sq.is_locked = true
  return true
end

function M.fix_square(grid, square_id, opts)
  opts = opts or {}
  local sq = M.find_square(grid, square_id)
  if not sq or sq.is_blank then return false end
  if sq.value == sq.answer then
    if opts.lock then return M.lock_if_correct(sq) end
    return false
  end
  local source = M.find_correct_source(grid, sq.answer, sq.col)
  if not source then return false end
  if source.type == "letter" then
    return M.place_letter(grid, sq.id, source.id, opts)
  end
  return M.swap_squares(grid, sq.id, source.id, opts)
end

function M.fix_letter(grid, letter_id, opts)
  opts = opts or {}
  local letter = M.find_letter(grid, letter_id)
  if not letter or letter.used then return false end
  local target = M.find_square_needing(grid, letter.value, letter.col)
  if not target then return false end
  return M.place_letter(grid, target.id, letter.id, opts)
end

-- ---------------------------------------------------------------------
-- Status (mirrors `ke()`)
-- ---------------------------------------------------------------------

function M.check_status(grid)
  local filled, solved = true, true
  for _, row in ipairs(grid.answer) do
    for _, sq in ipairs(row) do
      if not sq.is_blank then
        if sq.value then
          if sq.value ~= sq.answer then solved = false end
        else
          filled, solved = false, false
        end
      end
    end
  end
  return filled, solved
end

-- ---------------------------------------------------------------------
-- Shuffle / drop-single-letters / reset (mirror `Ie()`, `Te()`, `Re()`)
-- ---------------------------------------------------------------------

function M.shuffle(grid)
  for _, col_letters in ipairs(grid.letters) do
    for i = #col_letters, 2, -1 do
      local j = math.random(i)
      col_letters[i], col_letters[j] = col_letters[j], col_letters[i]
    end
  end
end

-- Columns where every remaining bank letter is the same value are unambiguous:
-- returns the {letter_id, square_id} placements to make.
function M.single_letter_forced_moves(grid)
  local moves = {}
  for col = 1, M.num_cols(grid) do
    local unused = {}
    for _, letter in ipairs(grid.letters[col]) do
      if not letter.used then table.insert(unused, letter) end
    end
    if #unused > 0 then
      local all_same = true
      for _, l in ipairs(unused) do
        if l.value ~= unused[1].value then all_same = false; break end
      end
      if all_same then
        local empties = {}
        for _, row in ipairs(grid.answer) do
          local sq = row[col]
          if sq and not sq.is_blank and not sq.value then table.insert(empties, sq) end
        end
        for i = 1, math.min(#unused, #empties) do
          table.insert(moves, { letter_id = unused[i].id, square_id = empties[i].id })
        end
      end
    end
  end
  return moves
end

function M.filled_squares(grid, opts)
  opts = opts or {}
  local list = {}
  for _, row in ipairs(grid.answer) do
    for _, sq in ipairs(row) do
      if not sq.is_blank and (opts.include_locked or not sq.is_locked) and sq.used_letter_id then
        table.insert(list, { square_id = sq.id, letter_id = sq.used_letter_id })
      end
    end
  end
  return list
end

function M.has_unlocked_filled(grid)
  for _, row in ipairs(grid.answer) do
    for _, sq in ipairs(row) do
      if not sq.is_blank and sq.value and not sq.is_locked then return true end
    end
  end
  return false
end

function M.has_locked_filled(grid)
  for _, row in ipairs(grid.answer) do
    for _, sq in ipairs(row) do
      if not sq.is_blank and sq.value and sq.is_locked then return true end
    end
  end
  return false
end

-- "unlocked": plain letters to clear. "all": hint-locked letters too (needs confirmation
-- in the UI). "none": nothing to reset.
function M.reset_mode(grid)
  if M.has_unlocked_filled(grid) then return "unlocked" end
  if M.has_locked_filled(grid) then return "all" end
  return "none"
end

function M.reveal_all(grid)
  local changed = false
  for _, row in ipairs(grid.answer) do
    for _, sq in ipairs(row) do
      if not sq.is_blank then
        if sq.value == sq.answer then
          if M.lock_if_correct(sq) then changed = true end
        elseif M.fix_square(grid, sq.id, { lock = true }) then
          changed = true
        end
      end
    end
  end
  return changed
end

-- ---------------------------------------------------------------------
-- Selection advance after placing a letter (mirrors `ze()`)
-- ---------------------------------------------------------------------

function M.advance_after_place(grid, square_id, dont_wrap_to_new_word)
  local nxt = M.move_selection(grid, square_id, 1, 0, { dont_wrap_to_new_word = dont_wrap_to_new_word })
  if nxt and nxt.id ~= square_id then
    if not nxt.value then return { id = nxt.id, type = "square" } end
    local word = M.word_squares(grid, square_id, false)
    local idx
    for i, sq in ipairs(word) do
      if sq.id == square_id then idx = i; break end
    end
    if idx then
      for i = idx + 1, #word do
        if not word[i].value then return { id = word[i].id, type = "square" } end
      end
      for i = 1, idx - 1 do
        if not word[i].value then return { id = word[i].id, type = "square" } end
      end
    end
  end
  return nil
end

-- ---------------------------------------------------------------------
-- Game-state level API: what the UI actually calls
-- ---------------------------------------------------------------------

-- puzzle_data: one entry from puzzledata.lua ({quote=, columns=, ...}).
-- The site's own puzzle-loading pipeline always sets allowPunctuation=true for every
-- puzzle (confirmed by reading its live bundle) -- punctuation is never actually stripped.
function M.init_puzzle(puzzle_data)
  local grid = M.build_grid(puzzle_data.quote, puzzle_data.columns, false, true)
  return {
    puzzle = grid,
    selection = M.first_selection(grid),
    state = "playing",
    hints_used = 0,
    full_reveal = false,
  }
end

function M.update_status(state)
  local filled, solved = M.check_status(state.puzzle)
  if solved then
    state.selection = nil
    state.state = "solved"
  elseif filled then
    state.state = "incorrect"
  else
    state.state = "playing"
  end
  return state.state
end

local function selected_object(state)
  local sel = state.selection
  if not sel then return nil end
  if sel.type == "square" then return M.find_square(state.puzzle, sel.id) end
  return M.find_letter(state.puzzle, sel.id)
end

function M.place_and_advance(state, square_id, letter_id, dont_wrap_to_new_word)
  if not M.place_letter(state.puzzle, square_id, letter_id, {}) then return false end
  state.selection = M.advance_after_place(state.puzzle, square_id, dont_wrap_to_new_word)
  return true
end

-- Tap on a grid square: selects it, or (if a same-column letter/square is
-- already selected) places/swaps into it, or (tapping the selected square
-- again) clears it. Mirrors the site's default "Mouse" click behavior.
function M.on_square_tap(state, square_id)
  local sq = M.find_square(state.puzzle, square_id)
  if not sq then return false end
  local sel = state.selection

  if sel and sel.type == "square" and sel.id == square_id then
    if sq.used_letter_id and not sq.is_locked then
      M.clear_square(state.puzzle, square_id, {})
    end
    state.selection = { id = square_id, type = "square" }
    return true
  end

  if sq.is_blank then return false end

  if sel then
    local obj = selected_object(state)
    if obj and obj.col == sq.col then
      if sel.type == "letter" then
        return M.place_and_advance(state, square_id, sel.id, false)
      elseif sel.type == "square" then
        if M.swap_squares(state.puzzle, sel.id, square_id, {}) then
          state.selection = { id = square_id, type = "square" }
          return true
        end
      end
    end
  end

  state.selection = { id = square_id, type = "square" }
  return true
end

-- Tap on a bank letter: symmetric to on_square_tap.
function M.on_letter_tap(state, letter_id)
  local letter = M.find_letter(state.puzzle, letter_id)
  if not letter or letter.used then return false end
  local sel = state.selection

  if sel and sel.type == "letter" and sel.id == letter_id then
    state.selection = nil
    return true
  end

  if sel then
    local obj = selected_object(state)
    if obj and obj.col == letter.col then
      if sel.type == "square" then
        return M.place_and_advance(state, sel.id, letter_id, false)
      elseif sel.type == "letter" then
        state.selection = { id = letter_id, type = "letter" }
        return true
      end
    end
  end

  state.selection = { id = letter_id, type = "letter" }
  return true
end

-- Tap on the wrap arrow of a square that sits on a mid-word row break.
function M.on_wrap_tap(state, square_id)
  local sq = M.find_square(state.puzzle, square_id)
  if not sq or sq.is_blank or not sq.wrap_direction then return false end
  local target = M.wrap_jump(state.puzzle, sq)
  if not target then return false end
  state.selection = { id = target.id, type = "square" }
  return true
end

function M.action_shuffle(state)
  M.shuffle(state.puzzle)
end

function M.action_drop_single_letters(state)
  local moves = M.single_letter_forced_moves(state.puzzle)
  for _, mv in ipairs(moves) do
    M.place_letter(state.puzzle, mv.square_id, mv.letter_id, {})
  end
  return #moves > 0
end

function M.action_reset(state, mode)
  mode = mode or M.reset_mode(state.puzzle)
  local list = M.filled_squares(state.puzzle, { include_locked = (mode == "all") })
  if #list == 0 then return false end
  for _, item in ipairs(list) do
    M.clear_square(state.puzzle, item.square_id, { allow_locked = (mode == "all") })
  end
  state.selection = M.first_selection(state.puzzle)
  return true
end

-- "Reveal a letter" hint, targeting a specific (blank-filled or empty) square.
function M.action_hint_square(state, square_id)
  local sq = M.find_square(state.puzzle, square_id)
  if not sq or sq.is_blank then return false end
  if sq.value == sq.answer then
    M.lock_if_correct(sq)
    state.selection = { id = square_id, type = "square" }
    return true
  end
  if not M.find_correct_source(state.puzzle, sq.answer, sq.col) then return false end
  if not M.fix_square(state.puzzle, square_id, { lock = true }) then return false end
  state.selection = { id = square_id, type = "square" }
  state.hints_used = state.hints_used + 1
  return true
end

-- "Reveal a letter" hint, targeting a specific bank letter tile instead.
function M.action_hint_letter(state, letter_id)
  local letter = M.find_letter(state.puzzle, letter_id)
  if not letter or letter.used then return false end
  local target = M.find_square_needing(state.puzzle, letter.value, letter.col)
  if not target then return false end
  if not M.fix_letter(state.puzzle, letter_id, { lock = true }) then return false end
  state.selection = { id = target.id, type = "square" }
  state.hints_used = state.hints_used + 1
  return true
end

-- "Validate letters": locks correct squares, clears wrong ones. Doesn't touch
-- already-locked (hinted) squares and doesn't cost a hint.
function M.action_validate(state)
  local changed = false
  for _, row in ipairs(state.puzzle.answer) do
    for _, sq in ipairs(row) do
      if not sq.is_blank and sq.value and sq.used_letter_id and not sq.is_locked then
        if sq.value == sq.answer then
          M.lock_if_correct(sq)
        else
          M.clear_square(state.puzzle, sq.id, {})
        end
        changed = true
      end
    end
  end
  return changed
end

-- "Reveal full solution": fills and locks everything, marks the puzzle as
-- solved-via-reveal (tracked separately from a genuine solve).
function M.action_reveal_solution(state)
  local changed = M.reveal_all(state.puzzle)
  state.full_reveal = true
  state.selection = nil
  state.state = "solved"
  return changed
end

-- ---------------------------------------------------------------------
-- Save / resume: everything here is dynamic session data. The grid's static
-- shape (quote, columns, answers, initial bank contents) is reconstructed
-- from puzzledata.lua on load, so only placements, locks, shuffle order,
-- selection and hint count need to be persisted.
-- ---------------------------------------------------------------------

function M.serialize_state(state)
  local grid = state.puzzle
  local squares = {}
  for _, row in ipairs(grid.answer) do
    for _, sq in ipairs(row) do
      if not sq.is_blank and sq.value then
        table.insert(squares, {
          id = sq.id,
          value = sq.value,
          locked = sq.is_locked or false,
          letter_id = sq.used_letter_id,
        })
      end
    end
  end
  local bank_order = {}
  for c = 1, M.num_cols(grid) do
    local ids = {}
    for _, l in ipairs(grid.letters[c]) do
      table.insert(ids, l.id)
    end
    bank_order[c] = ids
  end
  return {
    selection = state.selection,
    hints_used = state.hints_used,
    full_reveal = state.full_reveal,
    solved = (state.state == "solved"),
    squares = squares,
    bank_order = bank_order,
  }
end

-- Rebuilds a fresh grid from puzzle_data and replays a previously-serialized
-- session on top of it.
function M.load_state(puzzle_data, saved)
  local state = M.init_puzzle(puzzle_data)
  if not saved then return state end
  local grid = state.puzzle

  if saved.bank_order then
    for c, ids in pairs(saved.bank_order) do
      local by_id = {}
      for _, l in ipairs(grid.letters[c]) do by_id[l.id] = l end
      local reordered = {}
      for _, id in ipairs(ids) do
        if by_id[id] then table.insert(reordered, by_id[id]) end
      end
      if #reordered == #grid.letters[c] then
        grid.letters[c] = reordered
      end
    end
  end

  for _, s in ipairs(saved.squares or {}) do
    local sq = M.find_square(grid, s.id)
    local letter = M.find_letter(grid, s.letter_id)
    if sq and letter then
      sq.value = s.value
      sq.used_letter_id = letter.id
      sq.is_locked = s.locked or false
      letter.used = true
    end
  end

  state.selection = saved.selection
  state.hints_used = saved.hints_used or 0
  state.full_reveal = saved.full_reveal or false
  M.update_status(state)
  return state
end

return M

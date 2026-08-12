--[[
Full-screen puzzle UI. Two widgets: PuzzleScreen (the grid itself) and
StoryScreen (shown once a puzzle is solved, with a "Next puzzle" action).

Deliberately plain: system fonts, default button chrome, no custom icons or
decoration -- KOReader's own default look, nothing added on top of it.
]]

local Blitbuffer = require("ffi/blitbuffer")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local ReaderDictionary = require("apps/reader/modules/readerdictionary")
local ScrollTextWidget = require("ui/widget/scrolltextwidget")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local _ = require("gettext")

local Screen = Device.screen

local engine = require("engine")

local openPuzzle -- forward declaration; defined near the bottom of this file

-- Every puzzle belongs to at most one of: a numbered chapter (Volume 1), an
-- "Act" (Volume 2, which has no per-day title beyond the act number), or a
-- weekly bonus (no chapter/act at all). Shared by PuzzleScreen:titleText()
-- and StoryScreen:init(), which each wrap this in their own surrounding text.
local function chapter_label(p)
  if p.chapter_title then
    return _("Ch. ") .. p.chapter_num .. ": " .. p.chapter_title
  elseif p.act_num then
    return _("Act ") .. p.act_num
  elseif p.is_bonus then
    return p.bonus_title
  end
  return nil
end

-- Extra breathing room between the grid and the action-button row (kept
-- larger than the other inter-section spans so the buttons read as clearly
-- separate from the puzzle itself). chromeHeight() below must stay in sync
-- with this -- it's part of the height budget tileSize() fits the bank and
-- grid into.
local ACTION_ROW_GAP = Size.padding.large * 2

-- Tighter title-bar button padding than the koreader default (11): measured
-- via a throwaway TitleBar in the real emulator (title bar height 51px -> 44px
-- at width=800), with the close icon's own rendered size untouched (governed
-- by right_icon_size_ratio, not button_padding) -- only the padding/tap-zone
-- cushion around it shrinks, and it stays generously tappable regardless
-- since IconButton's own padding_left/padding_bottom (in titlebar.lua) are
-- fixed multiples of the icon size, independent of this value.
local TITLEBAR_BUTTON_PADDING = Screen:scaleBySize(6)

-- Tighter action/hints-row buttons than the koreader Button default (font 20,
-- default padding_v), measured the same way (button height 40px -> 32px at
-- width=800) so the two rows at the bottom of the screen cost less of the
-- height budget tileSize() has to fit the bank and grid into.
local ACTION_BUTTON_FONT_SIZE = 16
local ACTION_BUTTON_PADDING_V = Size.padding.tiny

-- #656565: darker than koreader's own COLOR_GRAY_9 (0x99), per request, for
-- the grid's non-fillable squares.
local BLANK_SQUARE_BG = Blitbuffer.Color8(0x65)

-- Debug escape hatch (see main.lua's hold_callback on the main menu entry):
-- when on, forceLandscapeFor() below is a no-op, so the play/story screens
-- render in whatever orientation the device is already in. Meant for
-- inspecting this UI on a Linux desktop emulator, where the window can't be
-- physically rotated -- not for normal play.
local debug_mode = false

local function set_debug_mode(enabled)
  debug_mode = enabled
end

local function is_debug_mode()
  return debug_mode
end

-- Both PuzzleScreen and StoryScreen force landscape while shown (the grid
-- needs width more than height, and the story text gets a wider line length
-- for it too) and restore whatever rotation was active right before them
-- once they close. Storing the saved mode per-instance rather than in one
-- shared slot means each widget is fully self-contained -- correct even
-- across an abnormal close that skips a screen's own onClose() handler --
-- and a hand-off from one to the other (goToStory, Next puzzle, Reset) never
-- produces a visible flip: closing one and showing the next both merely mark
-- things dirty (see UIManager:setDirty's own docs), so the transient
-- portrait moment in between is never actually painted to the screen.
local function forceLandscapeFor(widget)
  widget._prev_rotation_mode = nil
  if not debug_mode and not Device:isAlwaysPortrait() and Screen:getScreenOrientation() == "portrait" then
    widget._prev_rotation_mode = Screen:getRotationMode()
    Screen:setRotationMode(Screen.DEVICE_ROTATED_CLOCKWISE)
  end
end

local function restoreRotationFor(widget)
  if widget._prev_rotation_mode then
    Screen:setRotationMode(widget._prev_rotation_mode)
    widget._prev_rotation_mode = nil
  end
end

-- Lazy singleton: a lookup carries no per-puzzle state, so one instance can
-- serve both screens for the whole plugin lifetime. Mirrors how FileManager
-- itself runs ReaderDictionary without a document (filemanager.lua's own
-- `ReaderDictionary:new{ ui = self }`) -- but FileManager's "ui" is a real
-- InputContainer that broadcasts events to a whole tree of registered
-- modules (registerModule() both sets self[name] AND appends to the widget
-- array); our stub only ever has one module (the dictionary itself), so
-- ui_stub:handleEvent() re-implements just enough of EventListener's own
-- one-line dispatch (self[event.handler](self, ...)) to route events back
-- to it. This is NOT optional/defensive: ReaderDictionary:stardictLookup()
-- unconditionally fires self.ui:handleEvent(Event:new("WordLookedUp", ...))
-- on every lookup (not nil-guarded like most other self.ui.* accesses in
-- readerdictionary.lua/dictquicklookup.lua), and DictQuickLookup's own
-- prev/next-result and re-search buttons round-trip through
-- self.ui:handleEvent(Event:new("LookupWord", ...)) rather than calling the
-- dictionary module directly. Without this, every lookup -- including the
-- hold-word path in the story screen, which shares this same singleton --
-- throws inside Trapper:wrap's xpcall, which only logger.warn()s the error
-- and returns false: no crash dialog, no result window, just silence.
local dictionary
local function getDictionary()
  if not dictionary then
    local ui_stub = { menu = { registerToMainMenu = function() end } }
    function ui_stub:handleEvent(event)
      local target = self.dictionary
      if target and target[event.handler] then
        return target[event.handler](target, unpack(event.args, 1, event.args.n))
      end
    end
    dictionary = ReaderDictionary:new{ ui = ui_stub }
    ui_stub.dictionary = dictionary

    -- The stock default_layout's second row is {"wikipedia", "search",
    -- "close"}. Unlike "highlight" (enabled = not self:isDocless() and
    -- self.highlight ~= nil) and "search" (canSearch() returns false when
    -- isDocless()), the "wikipedia" button has no such guard -- tapping it
    -- unconditionally calls self.ui.wikipedia:getWikiLanguages(), and we
    -- deliberately have no wikipedia module (full Wikipedia article
    -- browsing is out of scope for a word puzzle). Drop it rather than
    -- leave a live crash button in the popup.
    dictionary.default_layout = {
      { "prev_dict", "next_dict" }
    }
  end
  return dictionary
end

-- Strips leading/trailing punctuation a story-text word may carry (quotes,
-- commas, em/en dashes) so e.g. holding on "story," looks up "story".
--
-- on_dict_close is handed straight through as ReaderDictionary's
-- dict_close_callback (the 6th onLookupWord arg), used here to un-highlight
-- the held word. It's safe to rely on for cleanup because readerdictionary.lua
-- fires it on *every* way out of a lookup, not just the result popup closing:
-- a cancelled lookup, "no dictionaries installed", and a dismissed no-results
-- dialog all call it too -- so cleanup can't be stranded by a lookup that
-- never opened a result window. Holding on bare punctuation is the one case
-- that never reaches the dictionary at all, so it runs the callback itself.
local function lookupWord(word, on_dict_close)
  local trimmed = word:gsub("^%A+", ""):gsub("%A+$", "")
  if trimmed == "" then
    if on_dict_close then on_dict_close() end
    return
  end
  getDictionary():onLookupWord(trimmed, true, nil, nil, nil, on_dict_close)
end

local PuzzleScreen = InputContainer:extend{
  name = "dailyspell_puzzle",
  covers_fullscreen = true, -- hint for UIManager:_repaint()
  puzzle_id = nil,
  progress = nil,
  preloaded_state = nil,
  preloaded_data = nil,
  on_return = nil, -- optional: called once this screen (or wherever it leads) is closed
}

local StoryScreen = InputContainer:extend{
  name = "dailyspell_story",
  covers_fullscreen = true, -- hint for UIManager:_repaint()
  puzzle_id = nil,
  puzzle_data = nil,
  progress = nil,
  full_reveal = false,
  on_return = nil, -- optional: called once this screen is closed
}

-- ---------------------------------------------------------------------
-- PuzzleScreen
-- ---------------------------------------------------------------------

-- puzzle_id/progress are required; preloaded_state/preloaded_data let a
-- caller that already loaded the game (see M.openPuzzle below) hand it over
-- instead of loading it a second time here.
function PuzzleScreen:init()
  self.key_events.Close = { { Device.input.group.Back } }
  forceLandscapeFor(self)

  self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }

  if self.preloaded_state then
    self.state, self.puzzle_data = self.preloaded_state, self.preloaded_data
  else
    self.state, self.puzzle_data = self.progress:load_game(self.puzzle_id)
  end

  -- Flashing full refresh on first load only: whatever was on screen before
  -- (puzzle list, a different puzzle) can leave e-ink ghosting behind, and
  -- "full" is the refresh type whose flashing waveform actually clears that.
  -- Every later render() from this same screen (afterAction, hints toggle)
  -- stays a plain "ui" refresh -- flashing on every tap would be both slow
  -- and distracting.
  self:render(true)
end

-- Folds the "N hints used" note into the title string itself rather than
-- giving it its own row below the action row: left-aligning the title bar
-- (see buildTitleBar()) frees up horizontal space to its right that a
-- centered title didn't have, and a single-line TitleBar's *height* doesn't
-- depend on how long its text is (only truncates), so this costs zero extra
-- vertical space -- unlike the row it replaces.
function PuzzleScreen:titleText()
  local p = self.puzzle_data
  local label = chapter_label(p)
  local day = _("Day ") .. self.progress.archive.index_of(self.puzzle_id)
  local title = label and (label .. "   (" .. day .. ")") or day
  local hints_used = self.state.hints_used
  if hints_used and hints_used > 0 then
    local hints_text = hints_used == 1 and _("1 hint used") or (hints_used .. _(" hints used"))
    title = title .. "   \u{00B7}   " .. hints_text
  end
  return title
end

-- Shared by chromeHeight() (which must measure exactly what render() will
-- actually show) and render() itself.
function PuzzleScreen:buildTitleBar(close_callback)
  return TitleBar:new{
    width = Screen:getWidth(),
    title = self:titleText(),
    align = "left",
    with_bottom_line = true,
    button_padding = TITLEBAR_BUTTON_PADDING,
    close_callback = close_callback,
    show_parent = self,
  }
end

local function square_label(sq)
  return sq.value or ""
end

-- Fixed vertical space taken by everything around the bank+grid (title bar,
-- the spans on either side of them, the action row, the frame's own
-- padding) -- i.e. everything tileSize() must leave height for so the bank
-- and grid themselves never need to scroll.
--
-- The hints row (three extra buttons, shown once the user taps "Hints")
-- renders *below* the action row -- see render() -- but is only added to
-- `content` conditionally, on self.hints_open. It's reserved here
-- unconditionally regardless of current state: tileSize() runs fresh on
-- every render(), so sizing the budget off only the *current* state would
-- shrink the bank/grid tiles the instant hints_open flips on, and would
-- still overflow the screen on any puzzle tall enough that the
-- unconditional part alone already used up all the spare height (the
-- original bug this fixes -- reproduced on puzzle 2025-11-16, where opening
-- Hints pushed the hints row 31px past the bottom of the screen).
--
-- The "N hints used" note used to be a second such conditionally-rendered
-- block here too, but it's now folded into the title bar's own title text
-- (see titleText()/buildTitleBar()) -- which doesn't change the title bar's
-- height -- so it needs no reservation of its own any more.
function PuzzleScreen:chromeHeight()
  local titlebar_h = self:buildTitleBar(function() end):getHeight()
  local action_row_h = self:buildActionRow():getSize().h
  local hints_row_h = self:buildHintsRow():getSize().h
  return 2 * Size.padding.default -- the FrameContainer's own top+bottom padding
    + titlebar_h
    + Size.padding.default -- span before the bank
    + Size.padding.large -- span before the grid
    + ACTION_ROW_GAP -- span before the action row
    + action_row_h
    + Size.padding.default + hints_row_h -- span + hints row, once opened
end

-- The bank's tallest column, by *total* letter count -- fixed for the whole
-- session (letters only ever get marked used, a column's own letter count
-- never changes) -- used both to size tiles (tileSize()) and to reserve a
-- constant-height slot for the whole bank block (buildBankWidget()) so
-- neither jumps around as letters get placed.
function PuzzleScreen:maxBankRows()
  local grid = self.state.puzzle
  local max_rows = 1 -- at least the sizing-anchor row (see buildBankWidget)
  for c = 1, engine.num_cols(grid) do
    if #grid.letters[c] > max_rows then max_rows = #grid.letters[c] end
  end
  return max_rows
end

-- Bank and grid must both fit on screen without scrolling, at whatever size
-- lets their tiles be as large (and thus as easy to tap) as possible: shrink
-- to fit the tighter of the two dimensions, never grow past what's needed to
-- fill the other one.
function PuzzleScreen:tileSize()
  local grid = self.state.puzzle
  local cols = self.puzzle_data.columns
  local rows = engine.num_rows(grid)
  local max_bank_rows = self:maxBankRows()

  -- Width: `cols` tiles, plus a wrap-arrow margin (~0.4 tile) on each side.
  local avail_w = Screen:getWidth() - Size.margin.default * 2
  local tile_w = math.floor(avail_w / (cols + 0.8))

  -- Height: the bank's tallest column, stacked above every grid row. A
  -- rendered tile is a few px taller than its own nominal size (Button
  -- pre-compensates its *width* for border+margin, not its height -- see
  -- buildSquareWidget's comment on this), so dividing avail_h by the row
  -- count alone overestimates what actually fits; measure the real overhead
  -- once and subtract it per row.
  local avail_h = Screen:getHeight() - self:chromeHeight()
  local rows_total = max_bank_rows + rows
  local overhead = self:buildLetterWidget({ value = "" }, 100):getSize().h - 100
  local tile_h = math.floor(avail_h / rows_total) - overhead

  local tile_size = math.min(tile_w, tile_h)
  local min_size = Screen:scaleBySize(16)
  local max_size = Screen:scaleBySize(44)
  if tile_size < min_size then tile_size = min_size end
  if tile_size > max_size then tile_size = max_size end
  return tile_size
end

function PuzzleScreen:buildSquareWidget(sq, tile_size)
  if sq.is_blank then
    -- Plain filled rectangle -- a childless FrameContainer would crash
    -- (its getSize() unconditionally calls self[1]:getSize()).
    return LineWidget:new{
      dimen = Geom:new{ w = tile_size, h = tile_size },
      background = BLANK_SQUARE_BG,
    }
  end

  local sel = self.state.selection
  local selected = sel and sel.type == "square" and sel.id == sq.id
  local bg
  if selected then
    bg = Blitbuffer.COLOR_GRAY_D
  elseif sq.is_locked then
    bg = Blitbuffer.COLOR_GRAY_E
  end

  return Button:new{
    text = square_label(sq),
    width = tile_size,
    height = tile_size,
    margin = Size.margin.tiny,
    -- Selection is shown via background color only, never bordersize: Button
    -- pre-compensates its *width* for border+margin+padding so the total
    -- comes out exactly right, but it does NOT do the same for height, so a
    -- changing bordersize made selected tiles grow taller than their
    -- neighbors and visibly shift every row below them.
    bordersize = Size.border.thin,
    padding = 0,
    background = bg,
    -- Button defaults to Size.radius.button (rounded corners) on any
    -- non-nil background; squares/letters should look like plain flat grid
    -- cells even when highlighted.
    radius = 0,
    text_font_size = math.max(10, math.floor(tile_size * 0.45)),
    callback = function() self:onSquareTap(sq.id) end,
  }
end

function PuzzleScreen:buildLetterWidget(letter, tile_size)
  local sel = self.state.selection
  local selected = sel and sel.type == "letter" and sel.id == letter.id
  return Button:new{
    text = letter.value,
    width = tile_size,
    height = tile_size,
    margin = Size.margin.tiny,
    bordersize = Size.border.thin,
    padding = 0,
    background = selected and Blitbuffer.COLOR_GRAY_D or nil,
    radius = 0, -- see buildSquareWidget()'s comment on this
    text_font_size = math.max(10, math.floor(tile_size * 0.45)),
    callback = function() self:onLetterTap(letter.id) end,
  }
end

-- Fixed-width, otherwise-invisible slot showing `text` (a wrap arrow, or ""),
-- used on both sides of every row (grid *and* bank) so a row that happens to
-- have an arrow doesn't shift its own letter columns out of alignment with
-- every other row -- the arrow floats in a shared margin instead of sharing
-- space with a letter tile. CenterContainer (not OverlapGroup, which only
-- ever centers horizontally -- it paints its child at the slot's own `y`
-- with no vertical adjustment) centers the arrow on both axes, so it lines
-- up with the vertical center of the adjacent tile rather than its top edge.
function PuzzleScreen:buildMarginSlot(text, margin_w, tile_size)
  return CenterContainer:new{
    dimen = Geom:new{ w = margin_w, h = tile_size },
    TextWidget:new{
      text = text,
      face = Font:getFace("cfont", math.max(10, math.floor(tile_size * 0.5))),
      fgcolor = Blitbuffer.COLOR_GRAY,
    },
  }
end

function PuzzleScreen:marginWidth(tile_size)
  return math.max(Screen:scaleBySize(10), math.floor(tile_size * 0.4))
end

function PuzzleScreen:buildGridWidget(tile_size)
  local grid = self.state.puzzle
  local margin_w = self:marginWidth(tile_size)
  local rows_group = VerticalGroup:new{ align = "left" }
  for _, row in ipairs(grid.answer) do
    local hgroup = HorizontalGroup:new{}
    local first_sq, last_sq = row[1], row[#row]
    local left_arrow = first_sq and not first_sq.is_blank and first_sq.wrap_direction == "left"
    local right_arrow = last_sq and not last_sq.is_blank and last_sq.wrap_direction == "right"
    table.insert(hgroup, self:buildMarginSlot(left_arrow and "\u{2039}" or "", margin_w, tile_size))
    for _, sq in ipairs(row) do
      table.insert(hgroup, self:buildSquareWidget(sq, tile_size))
    end
    table.insert(hgroup, self:buildMarginSlot(right_arrow and "\u{203A}" or "", margin_w, tile_size))
    table.insert(rows_group, hgroup)
  end
  return rows_group
end

function PuzzleScreen:buildBankWidget(tile_size)
  local grid = self.state.puzzle
  local margin_w = self:marginWidth(tile_size)
  -- Within a column, used letters are skipped and the rest compact toward
  -- the bottom row (un-using one later restores it to its original slot,
  -- pushing the compacted ones back up) -- mirrors the site's own bank
  -- behavior. Across columns, align = "bottom" means a column with fewer
  -- *currently unused* letters than the tallest one leaves its gap at its
  -- own top, so every column's lowest visible letter shares one baseline.
  local hgroup = HorizontalGroup:new{ align = "bottom" }
  -- Matches the grid rows' left-margin slot so bank and grid columns line up.
  table.insert(hgroup, self:buildMarginSlot("", margin_w, tile_size))
  for c = 1, engine.num_cols(grid) do
    local vgroup = VerticalGroup:new{ align = "left" }
    -- Sizing anchor: a column with zero (or fewer) unused letters must still
    -- claim a full tile_size-wide slot, or it collapses and every column
    -- after it drifts out of alignment with the grid above.
    table.insert(vgroup, HorizontalSpan:new{ width = tile_size })
    for _, letter in ipairs(grid.letters[c]) do
      if not letter.used then
        table.insert(vgroup, self:buildLetterWidget(letter, tile_size))
      end
    end
    table.insert(hgroup, vgroup)
  end
  table.insert(hgroup, self:buildMarginSlot("", margin_w, tile_size))

  -- Reserve a constant-height slot -- the tallest column's *total* letter
  -- count, not however many remain unused -- so the whole bank block (and
  -- thus the grid below it) never shifts position as the session
  -- progresses; the actual (shrinking) hgroup bottom-anchors within it.
  --
  -- The slot must be sized off a *real* letter tile's rendered height, not
  -- the nominal tile_size: a Button pre-compensates its width for its own
  -- border+margin so that comes out exact (see buildSquareWidget's comment
  -- on this), but does NOT do the same for height, so real tiles render
  -- slightly taller than tile_size. Using the nominal value here made the
  -- slot too short, so BottomContainer -- which bottom-anchors its child
  -- and lets any excess poke out the *top* -- pushed the top rows up above
  -- the title bar, worse the more rows the bank had.
  local real_tile_h = self:buildLetterWidget({ value = "" }, tile_size):getSize().h
  return BottomContainer:new{
    dimen = Geom:new{ w = hgroup:getSize().w, h = self:maxBankRows() * real_tile_h },
    hgroup,
  }
end

-- Shared by every action-row and hints-row button below: a smaller font and
-- tighter vertical padding than koreader's own Button defaults (measured via
-- a throwaway Button: 40px -> 32px tall at width=800), so these two rows
-- cost less of the height budget tileSize() has to fit the bank and grid
-- into. See ACTION_BUTTON_FONT_SIZE/ACTION_BUTTON_PADDING_V above.
function PuzzleScreen:buildButton(text, callback)
  return Button:new{
    text = text,
    padding_h = Size.padding.large,
    padding_v = ACTION_BUTTON_PADDING_V,
    text_font_size = ACTION_BUTTON_FONT_SIZE,
    callback = callback,
  }
end

-- Once solved (by self or by full reveal), the action row becomes a single
-- "View story" button: the fully-filled grid stays on screen so the user
-- actually gets to see it, rather than being whisked straight to the story
-- text the instant the last square is right.
function PuzzleScreen:buildActionRow()
  if self.state.state == "solved" then
    return HorizontalGroup:new{
      self:buildButton(_("View story"), function() self:goToStory() end),
      HorizontalSpan:new{ width = Size.span.horizontal_default },
      self:buildButton(_("Dictionary"), function() self:onDictionaryPressed() end),
    }
  end

  local hint_text = self.hint_pick_mode and _("Pick a square or letter…") or _("Hints")
  return HorizontalGroup:new{
    self:buildButton(_("Shuffle"), function() self:onShufflePressed() end),
    HorizontalSpan:new{ width = Size.span.horizontal_default },
    self:buildButton(_("Drop singles"), function() self:onDropSinglesPressed() end),
    HorizontalSpan:new{ width = Size.span.horizontal_default },
    self:buildButton(_("Reset"), function() self:onResetPressed() end),
    HorizontalSpan:new{ width = Size.span.horizontal_default },
    self:buildButton(hint_text, function() self:onHintsPressed() end),
    HorizontalSpan:new{ width = Size.span.horizontal_default },
    self:buildButton(_("Dictionary"), function() self:onDictionaryPressed() end),
  }
end

function PuzzleScreen:buildHintsRow()
  return HorizontalGroup:new{
    self:buildButton(_("Reveal a letter"), function() self:onHintRevealPressed() end),
    HorizontalSpan:new{ width = Size.span.horizontal_default },
    self:buildButton(_("Validate letters"), function() self:onValidatePressed() end),
    HorizontalSpan:new{ width = Size.span.horizontal_default },
    self:buildButton(_("Reveal full solution"), function() self:onRevealSolutionPressed() end),
  }
end

-- force_full_refresh (optional): use a flashing "full" e-ink refresh for
-- this paint instead of the usual "ui" one -- see the call from init().
function PuzzleScreen:render(force_full_refresh)
  local tile_size = self:tileSize()

  local titlebar = self:buildTitleBar(function() self:onClose() end)

  local content = VerticalGroup:new{
    align = "left",
    titlebar,
    VerticalSpan:new{ width = Size.padding.default },
    self:buildBankWidget(tile_size),
    VerticalSpan:new{ width = Size.padding.large },
    self:buildGridWidget(tile_size),
    VerticalSpan:new{ width = ACTION_ROW_GAP },
    self:buildActionRow(),
  }

  if self.hints_open then
    table.insert(content, VerticalSpan:new{ width = Size.padding.default })
    table.insert(content, self:buildHintsRow())
  end

  self[1] = FrameContainer:new{
    width = Screen:getWidth(),
    height = Screen:getHeight(),
    background = Blitbuffer.COLOR_WHITE,
    bordersize = 0,
    padding = Size.padding.default,
    content,
  }

  UIManager:setDirty(self, force_full_refresh and "full" or "ui")
end

function PuzzleScreen:flash(text)
  UIManager:show(InfoMessage:new{ text = text, timeout = 2 })
end

function PuzzleScreen:saveProgress()
  self.progress:save_game(self.puzzle_id, self.state)
end

-- Solving never auto-navigates: it just re-renders this same screen showing
-- the completed grid, with buildActionRow() above swapping in a "View story"
-- button in place of Shuffle/Drop singles/Reset/Hints. goToStory() only
-- fires once the user actually taps that.
function PuzzleScreen:afterAction()
  engine.update_status(self.state)
  self:saveProgress()
  if self.state.state == "solved" then
    self.hints_open = false
    self.hint_pick_mode = false
  end
  self:render()
end

function PuzzleScreen:onSquareTap(square_id)
  if self.hint_pick_mode then
    self.hint_pick_mode = false
    if not engine.action_hint_square(self.state, square_id) then
      self:flash(_("Nothing to reveal there."))
    end
  else
    engine.on_square_tap(self.state, square_id)
  end
  self:afterAction()
end

function PuzzleScreen:onLetterTap(letter_id)
  if self.hint_pick_mode then
    self.hint_pick_mode = false
    if not engine.action_hint_letter(self.state, letter_id) then
      self:flash(_("Nothing to reveal there."))
    end
  else
    engine.on_letter_tap(self.state, letter_id)
  end
  self:afterAction()
end

function PuzzleScreen:onShufflePressed()
  engine.action_shuffle(self.state)
  self:afterAction()
end

function PuzzleScreen:onDropSinglesPressed()
  local changed = engine.action_drop_single_letters(self.state)
  if not changed then
    self:flash(_("No obvious single-letter placements right now."))
  end
  self:afterAction()
end

function PuzzleScreen:onResetPressed()
  local mode = engine.reset_mode(self.state.puzzle)
  if mode == "none" then
    self:flash(_("Nothing to reset."))
    return
  end
  local text = mode == "all"
    and _("Reset all locked hint letters and start over?")
    or _("Clear all letters? (Letters from hints will not be cleared.)")
  UIManager:show(ConfirmBox:new{
    text = text,
    ok_text = _("Reset puzzle"),
    ok_callback = function()
      engine.action_reset(self.state, mode)
      self.hints_open = false
      self:afterAction()
    end,
  })
end

function PuzzleScreen:onHintsPressed()
  if self.hint_pick_mode then
    self.hint_pick_mode = false
  else
    self.hints_open = not self.hints_open
  end
  self:render()
end

function PuzzleScreen:onHintRevealPressed()
  self.hint_pick_mode = true
  self.hints_open = false
  self:render()
end

function PuzzleScreen:onValidatePressed()
  engine.action_validate(self.state)
  self.hints_open = false
  self:afterAction()
end

function PuzzleScreen:onDictionaryPressed()
  getDictionary():onShowDictionaryLookup()
end

function PuzzleScreen:onRevealSolutionPressed()
  UIManager:show(ConfirmBox:new{
    text = _("Reveal the full solution? You can still reset afterwards to try again."),
    ok_text = _("Reveal"),
    ok_callback = function()
      engine.action_reveal_solution(self.state)
      self.hints_open = false
      self:afterAction()
    end,
  })
end

function PuzzleScreen:goToStory()
  self:saveProgress()
  UIManager:close(self)
  UIManager:show(StoryScreen:new{
    puzzle_id = self.puzzle_id,
    puzzle_data = self.puzzle_data,
    progress = self.progress,
    full_reveal = self.state.full_reveal,
    on_return = self.on_return,
  })
end

function PuzzleScreen:onClose()
  self:saveProgress()
  UIManager:close(self)
  if self.on_return then self.on_return() end
  return true
end

-- koreader fires FlushSettings on a widget right before UIManager:close()
-- tears it down, and broadcasts it to every widget on the window stack
-- (this one included, while it's showing) whenever the device suspends or
-- powers off -- see progress.lua's flush() for why saving progress doesn't
-- write to disk on its own.
function PuzzleScreen:onFlushSettings()
  self.progress:flush()
end

function PuzzleScreen:onCloseWidget()
  restoreRotationFor(self)
  UIManager:setDirty(nil, "full")
end

-- ---------------------------------------------------------------------
-- StoryScreen
-- ---------------------------------------------------------------------

function StoryScreen:init()
  self.key_events.Close = { { Device.input.group.Back } }
  forceLandscapeFor(self)

  self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }

  local p = self.puzzle_data
  local label = chapter_label(p)
  local title = label and (_("Solved! ") .. label) or _("Solved!")

  local body_parts = {}
  if p.text then table.insert(body_parts, p.text) end
  if p.note_headline then
    table.insert(body_parts, "\n\n— " .. p.note_headline .. " —\n" .. (p.note_article or ""))
  end
  if self.full_reveal then
    table.insert(body_parts, "\n\n(" .. _("solved via full reveal") .. ")")
  end

  local titlebar = TitleBar:new{
    width = Screen:getWidth(),
    title = title,
    with_bottom_line = true,
    close_callback = function() self:onClose() end,
    show_parent = self,
  }

  local titlebar_h = Screen:scaleBySize(60)
  local button_row_h = Screen:scaleBySize(60)
  local text_h = Screen:getHeight() - titlebar_h - button_row_h - Size.padding.default * 6
  if text_h < Screen:scaleBySize(100) then text_h = Screen:scaleBySize(100) end

  local scroll_text = ScrollTextWidget:new{
    text = table.concat(body_parts, "\n"),
    face = Font:getFace("cfont", 20),
    width = Screen:getWidth() - Size.padding.default * 2,
    height = text_h,
    -- Required by ScrollTextWidget:updateScrollBar() (crashes indexing a nil
    -- `self.dialog` otherwise, e.g. on a tap-to-scroll gesture) -- every core
    -- caller (textviewer.lua, infomessage.lua, dictquicklookup.lua) passes
    -- its own containing widget the same way. Also what redrawHighlight()
    -- below setDirty()s to repaint a highlight change.
    dialog = self,
    -- Draws the held word inverted while its lookup is up, the way holding a
    -- word in a book does. Opt-in and off by default in both ScrollTextWidget
    -- and TextBoxWidget: without it, TextBoxWidget still *resolves* the held
    -- word (so the lookup works either way) but forces highlight_rects = nil
    -- and makes redrawHighlight() an early-return no-op, so nothing is ever
    -- painted. Core's own text viewers (textviewer.lua, dictquicklookup.lua)
    -- set it for exactly this.
    highlight_text_selection = true,
  }

  -- ScrollTextWidget doesn't wire a hold gesture to anything by default.
  -- TextBoxWidget:onHoldWord (a single-event word lookup) is dead under the
  -- xtext renderer -- koreader's own textboxwidget_spec.lua comments out its
  -- only test of it as "not implemented when use_xtext=true", and use_xtext
  -- defaults on (textboxwidget.lua's own `use_xtext = G_reader_settings:
  -- nilOrTrue("use_xtext")`). onHoldStartText/onHoldReleaseText is the still
  -- live pair (actively unit-tested, and named by textboxwidget.lua's own
  -- comment as what a widget like this should wire up) that resolves a
  -- hold to the word(s) under it; a plain hold with no real drag between
  -- start and release resolves to the single word held.
  scroll_text.ges_events.HoldStartLookup = {
    GestureRange:new{ ges = "hold", range = function() return scroll_text.dimen end },
  }
  scroll_text.ges_events.HoldReleaseLookup = {
    GestureRange:new{ ges = "hold_release", range = function() return scroll_text.dimen end },
  }
  --
  -- onHoldStartText highlights the word on its own (it calls updateHighlight/
  -- redrawHighlight), but nothing in TextBoxWidget ever takes that highlight
  -- back down -- onHoldReleaseText only clears the hold *position*, leaving
  -- the highlight painted. So the lookup's close callback has to clear it,
  -- which is how core does it too (dictquicklookup.lua passes its nested
  -- lookups a dict_close_callback of `self:clearDictionaryHighlight()`, which
  -- is this same scheduleClearHighlightAndRedraw call). Scheduled rather than
  -- immediate on purpose: it's the same brief lag the reader has, so you can
  -- see which word you'd looked up when you land back on the story text.
  function scroll_text:onHoldStartLookup(_, ges)
    return self.text_widget:onHoldStartText(nil, ges)
  end
  function scroll_text:onHoldReleaseLookup(_, ges)
    return self.text_widget:onHoldReleaseText(function(word)
      lookupWord(word, function() self.text_widget:scheduleClearHighlightAndRedraw() end)
    end, ges)
  end

  local next_data = self.progress.archive.next(self.puzzle_id)
  local button_row = HorizontalGroup:new{}
  if next_data then
    table.insert(button_row, Button:new{
      text = _("Next puzzle"),
      padding_h = Size.padding.large,
      callback = function() self:onNextPuzzle(next_data) end,
    })
    table.insert(button_row, HorizontalSpan:new{ width = Size.span.horizontal_default })
  else
    table.insert(button_row, TextWidget:new{
      text = self.progress.last_puzzle_message or _("That's the last puzzle!"),
      face = Font:getFace("smallinfofont"),
    })
    table.insert(button_row, HorizontalSpan:new{ width = Size.span.horizontal_default })
  end
  table.insert(button_row, Button:new{
    text = _("Reset"),
    padding_h = Size.padding.large,
    callback = function() self:onResetPressed() end,
  })
  table.insert(button_row, HorizontalSpan:new{ width = Size.span.horizontal_default })
  table.insert(button_row, Button:new{ text = _("Close"), padding_h = Size.padding.large, callback = function() self:onClose() end })

  -- Kept for onCloseWidget() to cancel a pending highlight clear against it.
  self.scroll_text = scroll_text

  local content = VerticalGroup:new{
    align = "left",
    titlebar,
    VerticalSpan:new{ width = Size.padding.default },
    scroll_text,
    VerticalSpan:new{ width = Size.padding.default },
    button_row,
  }

  self[1] = FrameContainer:new{
    width = Screen:getWidth(),
    height = Screen:getHeight(),
    background = Blitbuffer.COLOR_WHITE,
    bordersize = 0,
    padding = Size.padding.default,
    content,
  }

  UIManager:setDirty(self, "full")
end

function StoryScreen:onNextPuzzle(next_data)
  UIManager:close(self)
  openPuzzle(next_data.id, self.progress, self.on_return)
end

-- Clears this puzzle's saved session and reopens it fresh, so the user can
-- play it again from scratch.
function StoryScreen:onResetPressed()
  UIManager:show(ConfirmBox:new{
    text = _("Reset this puzzle and start over? Your solved progress on it will be lost."),
    ok_text = _("Reset puzzle"),
    ok_callback = function()
      self.progress:clear_game(self.puzzle_id)
      UIManager:close(self)
      openPuzzle(self.puzzle_id, self.progress, self.on_return)
    end,
  })
end

function StoryScreen:onClose()
  UIManager:close(self)
  if self.on_return then self.on_return() end
  return true
end

-- See PuzzleScreen:onFlushSettings() above -- same reasoning, since Reset
-- (onResetPressed) and Next puzzle (onNextPuzzle) both mutate progress
-- through this screen too.
function StoryScreen:onFlushSettings()
  self.progress:flush()
end

function StoryScreen:onCloseWidget()
  -- The un-highlight scheduled by onHoldReleaseLookup's close callback outlives
  -- this screen if it's torn down first (Close/Next puzzle/Reset are all one
  -- tap away while a lookup is up). TextBoxWidget:free() only unschedules its
  -- image update, not this action, and firing it post-free re-renders into a
  -- fresh blitbuffer that nothing will ever free again -- so cancel it here,
  -- while the widget is still whole. Cheap and a no-op if none is pending.
  self.scroll_text.text_widget:unscheduleClearHighlightAndRedraw()
  restoreRotationFor(self)
  UIManager:setDirty(nil, "full")
end

-- The one entry point for "open puzzle X": decides up front whether that
-- means a live grid or its story (already solved), and only then shows
-- something -- a screen must never make that call about itself mid-`init()`,
-- since at that point it hasn't been added to UIManager's window stack yet
-- and closing/replacing "itself" is a no-op that leaves a blank, dead screen
-- on top of whatever really got shown.
-- on_return is optional: a callback fired once the user navigates back out
-- of this puzzle (whether straight from here, or after solving it and then
-- closing the story screen, or resetting and closing that). It does NOT
-- fire when the user taps "Next puzzle" -- that's a hand-off, not a return,
-- and it gets forwarded to the puzzle that follows.
function openPuzzle(puzzle_id, progress, on_return)
  local state, data = progress:load_game(puzzle_id)
  progress:set_current_puzzle_id(puzzle_id)
  if state.state == "solved" then
    UIManager:show(StoryScreen:new{
      puzzle_id = puzzle_id,
      puzzle_data = data,
      progress = progress,
      full_reveal = state.full_reveal,
      on_return = on_return,
    })
  else
    UIManager:show(PuzzleScreen:new{
      puzzle_id = puzzle_id,
      progress = progress,
      preloaded_state = state,
      preloaded_data = data,
      on_return = on_return,
    })
  end
end

return {
  PuzzleScreen = PuzzleScreen,
  StoryScreen = StoryScreen,
  openPuzzle = openPuzzle,
  set_debug_mode = set_debug_mode,
  is_debug_mode = is_debug_mode,
}

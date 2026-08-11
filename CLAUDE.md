# Daily Spell — project context for AI sessions

This file is project-level context (committed to the repo, not tied to any
one machine or Claude session). See `README.md` for the human-facing
description of what this project is.

## The two-repo setup — read this first

This repo (`dailySpell/`) holds the plugin itself, under
`dailyspell.koplugin/`. It has no automated tests of its own.

The UI layer is tested against a **separate, sibling checkout** of the real
KOReader source at `/home/<username>/other_repos/koreader/` (not part of this repo,
not committed here, has its own independent git state). That checkout has:

- A working emulator build (`./kodev` wrapper).
- `plugins/dailyspell.koplugin` **symlinked** to this repo's
  `dailyspell.koplugin/`, so the real emulator (`./kodev run`) genuinely
  loads and runs this plugin.
- The regression suite at `spec/unit/dailyspell_spec.lua`, which requires
  this plugin's Lua modules directly from their real path via
  `package.path`.

Run the full suite with:

```
cd /home/<username>/other_repos/koreader && ./kodev test front dailyspell
```

As of the latest work in this file, **27/27 tests pass**.

Why a whole separate KOReader checkout exists: `engine.lua` (pure game
logic) is unit-testable standalone, but the UI layer (`gamescreen.lua`,
`puzzlelist.lua`, `main.lua`) can only be meaningfully verified against
KOReader's actual widget/paint/gesture-dispatch code — a hand-rolled mock
would not have caught several of the real bugs found this way (see History
below). Prefer extending `dailyspell_spec.lua` over writing new mocks.

## File structure

- `puzzledata.lua` — all 140 Volume 1 puzzles (auto-generated/reverse-engineered
  from the-daily-spell.com's client JS bundles; do not hand-edit).
- `engine.lua` — pure game logic (grid construction, tap/shuffle/hint/reset
  actions, solve detection). No KOReader dependencies; unit-testable standalone.
- `puzzles.lua` — thin lookup/sequencing wrapper over `puzzledata.lua`
  (`by_id`, `by_index`, `next`, `prev`, `first`, `last`, `count`).
- `progress.lua` — save/resume bookkeeping against any `LuaSettings`-shaped
  store (`load_game`, `save_game`, `clear_game`, `is_solved`, `hints_used`,
  current-puzzle tracking). KOReader-independent, testable with a plain fake.
- `gamescreen.lua` — `PuzzleScreen` (the live grid), `StoryScreen` (the
  finished/solved view with Next/Reset/Close), and `openPuzzle()` (the one
  entry point that decides which of the two to show).
- `puzzlelist.lua` — `PuzzleListScreen`, the plugin's entry screen: all 140
  puzzles in a KOReader `Menu` widget, with a "Solved" marker per row.
- `main.lua` / `_meta.lua` — KOReader plugin registration (menu item +
  dispatcher action, both open the puzzle list).

## History

### Session 1 — MVP build + bug-fixing

Built the MVP: puzzle data, engine, and a plain (system-font,
default-chrome) UI replicating the web version's mechanics — tap-place,
shuffle, drop-singles, reset, 3 hint types, pause/resume, next-puzzle-on-solve.

Real bugs found via the KOReader test harness (not caught by any earlier
hand-rolled mock) and fixed, each now a regression test in
`dailyspell_spec.lua`:

- A childless `FrameContainer` crash on blank grid squares (fixed with `LineWidget`).
- Bank/grid ordering, zero-letter-column collapse, and default `VerticalGroup`
  centering (fixed with reordering, a sizing anchor, explicit `align="left"`).
- Wrap arrows merging into letter tiles instead of floating in the margin
  (fixed with a dedicated `OverlapGroup` margin slot).
- Row jitter on selection from toggling `Button` `bordersize` — a real
  `Button` compensates *width* for border/margin but not *height* (fixed by
  using background color only for selection).
- A severe UI freeze: a screen redirecting to another screen from inside its
  own `init()`, before KOReader had added it to the window stack, left a
  blank dead widget on top absorbing all input. Fixed by centralizing that
  decision in `openPuzzle()`, called *before* anything is shown. This was
  confirmed fixed on the user's real device/emulator.

Status at end of session 1: 16/16 tests passing, freeze fix confirmed by the user.

### Session 2 — puzzle list, forced landscape, real-device verification, git init

**Feature: puzzle-picker list as the entry screen.** Added `puzzlelist.lua`
(`PuzzleListScreen`, built on KOReader's `ui/widget/menu` `Menu` — chosen
over a hand-rolled list for free paging/title-bar/tap-handling across 140
rows). Tapping a row calls `gamescreen.openPuzzle()` *on top of* the list
(the list is never closed), so closing the puzzle/story screen naturally
reveals the list again.

To keep the list's "Solved" markers accurate after play, `openPuzzle()`
gained a third `on_return` callback parameter, threaded through
`PuzzleScreen`/`StoryScreen`:
- Fires from `onClose()` (the real "user backed out" path).
- Is *forwarded but never fired* through hand-offs (`goToStory`,
  `onNextPuzzle`, the reset-then-reopen path) — those replace one screen
  with another, they don't return control anywhere.

`StoryScreen` (the finished/solved view) gained a **Reset** button
(same `ConfirmBox` pattern as `PuzzleScreen`'s own reset) that clears the
saved session and reopens the puzzle fresh. `main.lua`'s `openGame()` now
always shows the list instead of jumping straight to the last-played puzzle.

**Feature: forced-landscape playing screen.** Both `PuzzleScreen` and
`StoryScreen` now force landscape orientation while shown, and restore
whatever rotation was active before once they close (`forceLandscapeFor()`
/ `restoreRotationFor()` in `gamescreen.lua`, using
`Screen:setRotationMode()`/`getRotationMode()`/`getScreenOrientation()`,
guarded by `Device:isAlwaysPortrait()`; precedent copied from
`frontend/ui/screensaver.lua` + `screensaverwidget.lua`'s own
save/force/restore pattern). The list itself is never rotated — it follows
whatever orientation the device/reader is already in.

**Important design lesson (don't re-derive this):** the first attempt used
a *shared* module-level "landscape lock" so that only the *first* screen in
a solve→story→next-puzzle chain would lock/unlock rotation, to avoid a
visible flip at each hand-off. This was reverted — it was needlessly
fragile (stale shared state could leak across an abnormal close, or across
tests, since nothing but a screen's own close path ever cleared it). It
turned out unnecessary: `UIManager:show()`/`close()` only call `setDirty()`
— per that method's own doc comment, `setDirty` "doesn't actually 'do'
anything visible on its own" — actual painting is deferred to the next
`_repaint()`. So a hand-off's close-then-show (always synchronous) never
paints the transient in-between state. **Each screen can independently
force-on-open/restore-on-close, storing the saved mode as a per-instance
field, with zero visible flicker during handoffs.** Prefer this simpler
pattern over trying to explicitly track "is this a hand-off or a real
exit" if similar orientation/state-lifecycle work comes up again.

**`tileSize()` reworked to be height-aware, not just width-aware.** Added
`chromeHeight()` (measures the *real* title bar + action row + fixed
paddings via throwaway widget construction, not a guess) and sized bank/grid
tiles against `min(width-constrained size, height-constrained size)`, so
the bank and grid always fit on one screen without scrolling, using each
bank column's *total* letter count (not the shrinking "still unused" count)
so tile size stays stable through a play session instead of growing as
letters get placed.

Checked empirically across all 140 puzzles: columns go up to 23, but
rows/bank-height never exceed 5 — so width is *always* the binding
constraint at every screen aspect ratio tested so far (the emulator's
800×600 landscape, and the user's real device's 1680×1264). The
height-based path is a correctness safety net, not something the current
puzzle archive actually exercises.

**Real-device verification (calculated, not yet hands-on-device).** The
user's actual hardware is a Kindle Paperwhite 2024, landscape resolution
1680×1264 @ 300ppi. Verified by mocking `Screen:getWidth()/getHeight()` to
those exact values in a throwaway spec and running the real `tileSize()`/
`chromeHeight()`/content-height code across all 140 puzzles: worst-case
tile size 70px (puzzle `2025-11-12`), zero content overflow on any puzzle,
width always the binding constraint. This was a one-off diagnostic, not
committed as a permanent test.

Also learned (useful if asked to help with manual/visual testing again):
the KOReader emulator's SDL window does **not** auto-resize when the app
internally rotates — `setRotationMode` is a pure in-memory blitbuffer
operation, no window resize call. `./kodev run` supports
`--simulate=<device>` presets (`kindle-paperwhite` = 1072×1448@300,
`kobo-clara`, `kobo-forma`, etc.) and `-W`/`-H`/`-D` for exact custom
dimensions, but none of that changes how the window visually reshapes on
rotation — only real hardware will show that correctly.

**Testing gotchas hit and fixed along the way** (useful precedent for
future test-writing in this suite):
- `UIManager:close(widget)` fires the framework `onCloseWidget()` hook
  regardless of how a widget is closed, but an app-level `onClose()` method
  (the Back-key/close-button handler) is a *different*, narrower hook —
  don't assume a bare `UIManager:close()` exercises app-level close logic
  like `on_return`.
- Calling a `ConfirmBox`'s `ok_callback` field directly bypasses its own
  self-dismissal; use `real_tap_on()` on the actual button (the established
  pattern in this suite) if the dialog needs to actually leave the stack.
- A widget's buttons don't have `.dimen` (needed by `real_tap_on`) until
  after a real `UIManager:_repaint()` following whatever showed them.
- `before_each` resets both `UIManager._window_stack` *and*
  `Device.screen`'s rotation mode to a known baseline — several tests
  (old and new) construct a screen via `:new{}` without ever closing it
  (e.g. to leave a `ConfirmBox` open), and since `:new{}` runs `init()`
  immediately, that already-existing pattern was silently leaking
  forced-landscape rotation state across tests before this reset existed.

**Git repo initialized this session.** Previously this directory had no
`.git`. `git init` was run; local (not global) `user.name`/`user.email` set
to `mshtang <32868278+mshtang@users.noreply.github.com>` per explicit user
request — no global git config was touched (none existed beforehand
either). `.claude/settings.local.json` (a personal Claude Code permission
allowlist, no secrets) is excluded via `.gitignore`. Default branch is
`master` (not renamed; wasn't asked to).

### Session 3 — debug mode (disable forced landscape for desktop inspection)

**Feature: a debug toggle that skips forced landscape.** The user develops
on a Linux desktop where the emulator window can't be physically rotated, so
`forceLandscapeFor()` (session 2) makes the play/story screens awkward to
visually inspect there. Added a `debug_mode` module-level flag in
`gamescreen.lua` (`set_debug_mode(enabled)` / `is_debug_mode()`) that
`forceLandscapeFor()` checks first and no-ops on if true.

**How it's surfaced — deliberately not a visible menu entry.** Since this
is a developer-only inspection aid ("not for daily use"), it's reached via
`hold_callback` (long-press) on the existing top-level "Daily Spell" main
menu item in `main.lua`, leaving the normal tap-to-open-game path completely
unchanged. Long-press opens a `ConfirmBox` reporting the current state and
offering to flip it ("Turn on"/"Turn off"), confirmed via `real_tap_on()` in
tests. This mirrors an existing KOReader-wide convention (e.g.
`SSH.koplugin`, `autoturn.koplugin`, `filemanagermenu.lua`) of using
`hold_callback` on a menu row for a secondary/advanced action distinct from
its tap action; `TouchMenu:onMenuHold()` dispatches `item.hold_callback`
generically for any main-menu item, so no plugin-specific menu plumbing was
needed.

**Deliberately not persisted to disk.** Considered storing it in the
plugin's existing `LuaSettings` store alongside `progress.lua`'s data, but
rejected that: it would silently survive a KOReader restart, so a forgotten
debug session could leave forced-landscape broken for real play indefinitely
without being obviously the cause. It's a plain in-memory flag instead —
always defaults off on every launch, flip it on again each time it's needed.
The tradeoff (matching the "not for daily use" framing) is worth it here;
this is the wrong call for anything actually meant to persist.

Regression tests added to `dailyspell_spec.lua` (`describe("debug mode
...")`): debug mode leaves both `PuzzleScreen` and `StoryScreen` in whatever
orientation the device already had, and `main.lua`'s `hold_callback`
actually flips `gamescreen`'s flag via a real tap on the `ConfirmBox`
button. Also added a `screens.set_debug_mode(false)` reset to `before_each`
— `gamescreen` is `require`d once for the whole spec file, so without this,
any test enabling debug mode would leak it into every test after it (same
category of hazard as the pre-existing rotation-mode reset there).

### Session 4 — pause on solve before the story screen

**Bug fixed: solving used to skip straight past the completed grid.**
`PuzzleScreen:afterAction()` used to call `goToStory()` (close self, show
`StoryScreen`) the instant `engine.update_status()` reported
`state.state == "solved"` — with no distinction between tapping the last
correct letter yourself and tapping "Reveal full solution". Either way, the
user never actually got to see their own fully-filled grid; it was replaced
by the story text before they could look at it.

**Fix:** `afterAction()` no longer auto-navigates on solve. It just
re-renders the same `PuzzleScreen`, now showing the completed grid.
`buildActionRow()` checks `self.state.state == "solved"` and, if so, swaps
out the whole Shuffle/Drop singles/Reset/Hints row for a single
**"View story"** button; `goToStory()` only fires once the user taps it.
This applies identically to both solve paths (self-solved and full-reveal),
so there's no special-casing between them. `afterAction()` also force-closes
`hints_open`/`hint_pick_mode` on solve so the hints row can't linger under
the new button.

Reopening a puzzle that was saved as solved (via the list, or via
`openPuzzle()` generally) still goes straight to `StoryScreen` as before —
this pause is only for the moment right after solving, in the same session;
it's not persisted as its own state.

Updated every `dailyspell_spec.lua` assertion that previously expected
`ps:afterAction()` to immediately produce a `StoryScreen` on the stack —
each now finds and taps the real "View story" button first (`real_tap_on`),
matching the actual new user path. No tests were added or removed, all
27/27 still pass.

### Session 5 — wrap-arrow glyph and centering fix

**Bug fixed: the row-wrap indicator wasn't vertically centered on its
adjacent tile.** `buildMarginSlot()` (the fixed-width slot floating the
wrap arrow in the row margin, added in session 1) used an `OverlapGroup`
with `overlap_align = "center"`. Looking at `OverlapGroup:paintTo()`
(koreader core) confirmed `overlap_align` only ever adjusts the *x*
position — it always paints its child at the same `y` it was given, i.e.
pinned to the top of the tile-height slot, not centered against the
adjacent square. Switched to `CenterContainer` (koreader core, centers its
one child on both axes), which fixes the vertical alignment for free.

**First glyph attempt (real arrow characters) failed visually — root
cause was font coverage, not just alignment.** Initially swapped
`"<"`/`">"` for `"\u{2190}"`/`"\u{2192}"` (←/→). The user's screenshot
showed these rendering as oversized, heavy, mismatched icon-style arrows
overlapping the grid edge — nothing like the crisp UI font used for
letters/digits. Root cause, confirmed by parsing the actual font file's
`cmap` table (`resources/fonts/noto/NotoSans-Regular.ttf`, `cfont`'s
backing font): **NotoSans-Regular has no glyph at all for U+2190/U+2192**,
so KOReader was silently substituting a fallback font with a completely
different, heavier arrow style. (The earlier justification — "precedent
exists for `\u{2192}` in `touchmenu.lua`" — was true but irrelevant: that
precedent doesn't establish the *current UI font* actually has the glyph.
Don't repeat that reasoning gap; check the actual font's cmap, not just
"a string literal like this exists somewhere in the codebase.")

**Final glyph choice: `"\u{2039}"`/`"\u{203A}"` (‹ / ›, single angle
quotation marks / chevrons)** — confirmed present in NotoSans-Regular's
own cmap (along with `«`/`»` and `–`/`—` as fallback options also
confirmed present, if chevrons ever need revisiting), so they render in
the *same* font as everything else: small, thin, and matching the rest of
the UI. Reads naturally as a "continues this way" indicator (same
convention as an iOS-style disclosure chevron), while ASCII `<`/`>` reads
more like a comparison operator, which was the original complaint.

Extended the existing "should show wrap arrows in the row margin..." test
in `dailyspell_spec.lua` with positive assertions on the margin slot's own
text (previously it only asserted the *square* didn't contain an arrow
glyph, never checked what the margin slot actually showed) — asserts the
chevron codepoints directly. 27/27 still pass (no tests added/removed, one
extended).

**Vertical-centering fix (still applies): `OverlapGroup` → `CenterContainer`.**
`buildMarginSlot()` used an `OverlapGroup` with `overlap_align = "center"`.
Looking at `OverlapGroup:paintTo()` (koreader core) confirmed
`overlap_align` only ever adjusts the *x* position — it always paints its
child at the same `y` it was given, i.e. pinned to the top of the
tile-height slot, not centered against the adjacent square. Switched to
`CenterContainer` (koreader core, centers its one child on both axes),
which fixes the vertical alignment for free. This part of the fix held up
fine in the user's screenshot — the chevrons in that screenshot (before
the font-glyph fix) *were* vertically centered, just ugly.

**Not visually confirmed on-screen this session** for the *final* chevron
choice (only the earlier, rejected arrow glyph was actually screenshotted
by the user) — this dev environment (WSL2) has an X display but lacks
input-simulation and screenshot-conversion tooling (`xdotool`,
`netpbm`/Pillow) needed to drive the real emulator window and capture it
directly. Verified instead by parsing the real font file's cmap table
(see above) to confirm glyph coverage, plus the regression test. If this still looks
off on-device, it's a good candidate to actually wire up screenshot
verification (`/run-skill-generator`) rather than repeat this reasoning.

### Session 6 — punctuation was being stripped from every puzzle

**Bug found: `engine.lua` assumed Volume 1 never preserves punctuation, and
that assumption was backwards.** The user noticed the koreader grid for
2025-11-13 didn't match a real-site screenshot (missing commas/apostrophes/
curly quotes as fillable squares). `puzzledata.lua`'s stored `quote` strings
already contain punctuation characters byte-for-byte from the site, but
`M.init_puzzle` hardcoded `allow_punctuation=false`, so `build_grid` silently
stripped all of it via `normalize_quote`'s `[^A-Z ]` gsub.

**Confirmed by reading the site's live bundle, not just guessing.** Fetched
`puzzles-*.js`/`puzzleState-*.js` from the live site and found the actual
puzzle-loading pipeline (a local function `te()` in `puzzles.js`, unrelated
to `engine.lua`'s own `M.te`-named alias) unconditionally sets
`allowPunctuation: true` on every puzzle object before it ever reaches the
grid-builder — the per-puzzle JSON itself never carries this flag at all.
Copied the site's actual minified `b()`/`k()`/`le()` functions verbatim into
a throwaway Node script and ran them against our stored quote for
2025-11-13: the output matched the user's screenshot exactly, cell for
cell (bank column contents, comma/apostrophe placement, everything). Fix:
`M.init_puzzle` now passes `true` instead of `false`.

**Second, latent bug this exposed: bank letter sort order.** The site's own
sort comparator (`ae()`) sorts A-Z letters before any other character
within a bank column. `engine.lua`'s `letter_sort` did a plain
`a.value < b.value` string comparison, which was harmless when every bank
value was always an uppercase letter (comma/apostrophe never occurred), but
now sorts ASCII punctuation like `,` and `'` *before* letters (they're lower
in byte value than `'A'`) — backwards from the site. Fixed `letter_sort` to
classify by `is_upper_letter` first, matching `ae()`.

**Third, unrelated bug this exposed via test failure: `tileSize()`'s height
budget didn't account for real per-tile overhead.** With punctuation now
counted, at least one puzzle (2026-02-21) needs 6 grid rows instead of 5 —
session 2's "rows never exceed 5, height path is just a safety net" finding
no longer holds. That pushed a pre-existing, previously-harmless rounding
gap over the edge: `Button` widgets render ~4px taller than their own
nominal `tile_size` (border/margin isn't height-compensated, same class of
issue noted in session 1's row-jitter fix), so dividing the available
height by row count alone overestimates what actually fits. Fixed by
measuring one throwaway `Button`'s real overhead and subtracting it per row
in `tileSize()`'s height calculation.

**Testing gotcha hit while chasing a 4th, seemingly-impossible failure:**
`LuaSettings:open(path)` (koreader core) silently falls back to reading
`path .. ".old"` if the main file can't be read/doesn't exist. The 140-puzzle
sweep test's shared session-store file (`/tmp/dailyspell_spec_settings_sweep.lua`)
had accumulated a `.old` backup from a much earlier (pre-fix) run; deleting
only the main file before the test still let stale, wrong-schema saved
sessions leak back in via the `.old` fallback, corrupting the freshly-built
grid on load and producing bizarre, hard-to-explain wrong-letter mismatches
that looked like an engine bug but weren't. Both sweep tests now
`os.remove()` **both** the main file and its `.old` sibling before their
loop starts. If a future sweep-style test using `LuaSettings:open()` on a
fixed `/tmp` path ever shows inexplicable stale-looking state, check for a
`.old` file before assuming the code is wrong.

All three real bugs fixed, 29/29 tests passing (two new sweep tests were
added since the 27/27 baseline; no existing test needed rewriting).

### Session 7 — dictionary lookup (manual dialog in the grid, hold-word in the story)

**Feature: reuse KOReader's own dictionary popup, not a hand-rolled one.**
The user wanted to look up a word while playing, without leaving the
plugin. Investigated whether `ReaderDictionary` (`apps/reader/modules/
readerdictionary.lua`) — the module behind dictionary lookup while reading
— can run with no document at all. Confirmed yes: `FileManager` already
does exactly this (`filemanager.lua`'s own
`ReaderDictionary:new{ ui = self }`, no `.document`), and every
`self.ui.X` access across `readerdictionary.lua`/`ui/widget/
dictquicklookup.lua` is nil-guarded *except* `ReaderDictionary:init()`'s
unconditional `self.ui.menu:registerToMainMenu(self)` — so a docless caller
only needs a `ui` stub shaped `{ menu = { registerToMainMenu = function()
end } }`. `gamescreen.lua` now has a lazy module-level singleton
(`getDictionary()`) built exactly this way, shared by both screens.

**What the user actually wanted, after two rounds of clarification.**
First pass: press-and-hold a specific grid tile to look up *that* word
(using `engine.word_squares()`, already available for exactly this). The
user rejected this — they wanted the same *quick gesture* used while
reading (which opens a type-a-word dialog, not a word-under-finger lookup)
reused on the puzzle screen. Investigated whether a plugin screen (not
`ReaderUI`/`FileManager`) can receive gesture-manager-configured gestures:
no — that binding now lives in `gestures.koplugin` (a plugin, refactored
out of `readergesture.lua` around 2020), instantiated per-`ReaderUI`/
`FileManager` instance via each's own plugin-loading loop; a bare
`InputContainer` screen gets no `Gestures` instance of its own, so it
can't inherit the user's personal reading-gesture binding without
reimplementing that plugin's settings lookup. Reusing the *same
manual-lookup dialog* (`ReaderDictionary:onShowDictionaryLookup()`,
readerdictionary.lua:1153 — the type-a-word-then-search flow, confirmed to
have no other reader-specific dependencies) from our *own* fixed
touch-zone gesture on `PuzzleScreen` was still fully feasible
(`registerTouchZones` is a generic `InputContainer` method, not
reader-specific), but asking the user to pick a gesture (two-finger-tap
vs. double-tap vs. skip it) surfaced their actual preference: **skip the
gesture, use a button.** `PuzzleScreen:buildActionRow()` now has a
"Dictionary" button (in both the normal and solved/"View story" rows)
calling `onShowDictionaryLookup()` directly.

**Story screen: hold a word, exactly as first planned — but the first
implementation would have silently done nothing.** Initial version wired
`ScrollTextWidget`'s hold gesture to `TextBoxWidget:onHoldWord` (a
single-event position→word resolver). Caught before shipping by noticing
koreader's own `textboxwidget_spec.lua` has this exact call **commented
out**, with the note "not implemented when use_xtext=true" — and
`use_xtext` (`textboxwidget.lua`'s own `G_reader_settings:
nilOrTrue("use_xtext")`) defaults **on**. **Lesson: a function existing
and being unit-tested are different claims — check whether the test for
it is still live, not just whether the function is still defined.**
Switched to the pair textboxwidget.lua's own source comment names as the
intended replacement ("Gestures should be declared in widget using us,
e.g. dictquicklookup.lua"): `onHoldStartText`(`ges="hold"`) +
`onHoldReleaseText`(`ges="hold_release"`) — still actively tested
upstream, unlike `onHoldWord`. A plain hold with no real drag between
start and release resolves to the single word held. Verified this
actually works in this environment (not just in theory) with a real test:
constructs a `StoryScreen` with controlled body text, calls both handlers
at the same synthetic position, and asserts the resolved word is exactly
`"HELLO"`.

**Testing: stubbed at the `ReaderDictionary` boundary, not the UI.**
`dailyspell_spec.lua` has a new `describe("dictionary lookup", ...)` block
(3 tests) using busted's `stub(ReaderDictionary, "methodName")` /
`:revert()` (same pattern already used for `Device:isKobo()` etc.
elsewhere in the koreader suite) — this avoids depending on real `sdcv`/
StarDict dictionary files being present in the test environment, while
still exercising every line of *our* code (button wiring, gesture wiring,
word resolution, punctuation trimming) through the real widget tree. No
existing test needed changing. 32/32 tests passing.

### Session 8 — dictionary lookup was actually silently broken end to end

**Real-device report: the "Search dictionary" button did nothing, and
hold-word in the story screen did nothing either.** Session 7's dictionary
feature had never been exercised for real — its own tests
(`stub(ReaderDictionary, "onShowDictionaryLookup"/"onLookupWord")`) only
proved *our* button/gesture wiring called those methods, never that a
lookup actually completed. That was the blind spot.

**Root cause: `ReaderDictionary:stardictLookup()` (koreader core) does
`self.ui:handleEvent(Event:new("WordLookedUp", ...))` unconditionally** —
unlike almost every other `self.ui.*` access in
`readerdictionary.lua`/`dictquicklookup.lua`, this one is *not*
nil-guarded. `gamescreen.lua`'s docless `ui_stub` was a plain
`{ menu = {...} }` table with no `handleEvent` method at all, so this threw
on *every* lookup. The error happened inside `Trapper:wrap()`'s
`xpcall` (`onLookupWord` runs `stardictLookup` through `Trapper:wrap`),
which only `logger.warn()`s a caught error and returns — no crash dialog,
nothing on screen. Both reported symptoms (manual search, hold-word) share
this exact same code path (`onLookupWord` → `stardictLookup`), so one root
cause explains both.

**Confirmed feasible, and fixed, without patching koreader core.** Real
`ui` objects (`FileManager`/`ReaderUI`) are `InputContainer`s that
broadcast events to a tree of `registerModule()`-registered children;
`WidgetContainer:handleEvent` → `propagateEvent` → each child's own
`EventListener:handleEvent`, which is just `self[event.handler](self,
unpack(event.args, 1, event.args.n))`. Our stub only ever has one such
"module" (the dictionary singleton itself), so `ui_stub:handleEvent()` now
reimplements that same one-liner directly against it. This isn't just for
the `WordLookedUp` event (which nothing needs to actually handle in our
docless setup, so it silently no-ops now instead of throwing) — it's load
-bearing for `DictQuickLookup`'s own prev/next-result and re-search
buttons, which round-trip through `self.ui:handleEvent(Event:new(
"LookupWord", ...))` rather than calling the dictionary module directly.

**Second, latent bug this exposed: the stock button layout's "Wikipedia"
button has no docless guard.** Unlike "Highlight" (`enabled = not
self:isDocless() and self.highlight ~= nil`) and "Search" (`canSearch()`
returns false when docless), "Wikipedia" unconditionally calls
`self.ui.wikipedia:getWikiLanguages()` on tap. We deliberately have no
`wikipedia` module (full Wikipedia article browsing is out of scope for a
word puzzle), so tapping it would have hit the exact same class of bug.
Fixed by overriding `dictionary.default_layout` after construction to drop
"wikipedia" from the button pool — `DictQuickLookup:buildButtonLayout()`
reads this straight off `self.ui.dictionary.default_layout`, a field we
own, so no koreader-core change was needed here either.

**Testing gotcha / lesson for future dictionary-adjacent work:** stubbing
`ReaderDictionary`'s own methods (as session 7 did) proves wiring, not
correctness — it never runs the code that actually broke. Added two new,
deliberately *unstubbed* end-to-end tests (real manual lookup, real
hold-word lookup) that let the full pipeline run and assert a real
`DictQuickLookup` window lands on top of the stack. Verified these two
specifically fail against the pre-fix code (reproducing the user's exact
symptom) and pass with the fix, without needing real StarDict dictionary
files or a working `sdcv` binary present — `ReaderDictionary:rawSdcv()`'s
own empty-dict-dir early exit produces a normal "No dictionaries
installed" result, which still flows all the way to a real `showDict()`/
`DictQuickLookup` window. 34/34 tests passing (32 prior + 2 new).

### Session 9 — hint buttons could overflow past the bottom of the screen

**Bug reported: on puzzles where the bank+grid already used most of the
screen, pressing "Hints" pushed its three buttons (Reveal a letter/Validate
letters/Reveal full solution) partly or fully off screen.** Root cause:
`chromeHeight()` — the fixed vertical budget `tileSize()` subtracts from
`Screen:getHeight()` before sizing bank/grid tiles — only accounted for the
title bar, the bank/grid spans, and the *action row*. It never accounted
for the hints row or the "N hints used" note, both of which `render()`
inserts *below* the action row, conditionally, only once the user taps
"Hints" or actually uses a hint. Since `tileSize()` runs fresh on every
`render()`, sizing tiles as large as possible against a budget that ignored
those two conditional blocks meant a puzzle whose bank+grid already filled
the leftover height had no room left once either block appeared.

**Confirmed with a real repro, not just code reading.** Added a throwaway
probe (since removed) that force-opened `hints_open` and re-rendered all
140 puzzles: puzzle `2025-11-16` overflowed the emulator's 800px-tall test
screen by 31px — reproducing the exact reported symptom.

**Fix:** `chromeHeight()` now also adds a real `buildHintsRow()`'s height
and a real "1 hint used" `TextWidget`'s height (each plus its own
`Size.padding.default` span), matching exactly what `render()` conditionally
inserts. Both are reserved *unconditionally*, regardless of the screen's
current `hints_open`/`hints_used` state — reserving only for the current
state would (a) still overflow the instant the state changed mid-session,
since `tileSize()` doesn't know in advance it's about to grow the content,
and (b) make bank/grid tiles visibly resize the moment hints were opened.
Reserving both up front costs a slightly smaller max tile size on every
puzzle, in exchange for the hints row never being pushed off screen and the
grid never jumping size when hints are toggled.

Added a new sweep test to `dailyspell_spec.lua` (next to the existing
"tiles fit within the real screen height" sweep), covering the worst case —
`hints_open = true` *and* `state.hints_used = 1` simultaneously — across
all 140 puzzles. Confirmed it fails against the pre-fix code (reproducing
puzzle `2025-11-16`'s overflow) and passes with the fix. 35/35 tests passing
(34 prior + 1 new).

### Session 10 — PuzzleScreen chrome shrunk to win back bank/grid height

**Request, from a screenshot of puzzle `2025-11-16` (a tall one) with Hints
open:** the bank/grid area was cramped because the chrome around it (title
bar, action buttons) ate too much of the screen. Five specific asks: (1)
shrink the title bar, keeping the close "X" reasonably tappable, (2) shift
the title left and show the "N hints used" note in that freed space instead
of its own row, (3) shrink the action/hints-row buttons, (4) no corner
radius on the highlighted/selected tile, (5) darker gray (`#656565`) for
non-fillable squares.

**Measured every height trade-off with throwaway probes in the real
emulator rather than guessing — and the obvious guess for (1) was wrong.**
A throwaway `TitleBar`/`Button` busted spec (since deleted) showed that
*shrinking the title font actually increases* `TitleBar:getHeight()` (51px
→ 56-59px at font 18-14): `title_top_padding` is computed as
`icon_baseline - text_baseline`, and a smaller font has a smaller baseline,
so the gap needed to align it with the (font-independent) close-icon's
baseline grows, not shrinks. The lever that actually works is
`button_padding` (part of that same icon-baseline formula, and otherwise
only a padding/tap-zone cushion around the icon — the icon's own rendered
size is fixed by `right_icon_size_ratio`): default 11 → 6 (scaled) took
51px → 44px with the close icon visually unchanged and still generously
tappable (`IconButton`'s own `padding_left`/`padding_bottom` in
`titlebar.lua` are large fixed multiples of the icon size, independent of
`button_padding`). Same probe technique for (3): default `Button` (font 20)
is 40px tall; font 16 + `padding_v = Size.padding.tiny` is 32px, with no
other side effect found.

**(2)'s "room in the title bar" is real, and bigger than it looks — the
`TitleBar`'s `subtitle` field is the wrong tool for it.** Tried three
options empirically: (a) leave the "N hints used" note as its own row
(unchanged, ~34px reserved unconditionally — `Size.padding.default` +
the note's own text height — regardless of whether it's currently shown,
per session 9's fix), (b) add it via `TitleBar`'s built-in `subtitle`
(measured 72px total — subtitle has its own line height *and* padding,
costing more than it saves), (c) fold it directly into `titleText()`'s own
string, appended after `align = "left"` frees up the row's right-hand
space. (c) measured 44px total — because a single-line, non-multiline
`TitleBar`'s height depends only on font metrics, never on string length,
appending text to the title costs *zero* extra height. Went with (c):
`titleText()` now appends `"   ·   N hint(s) used"` when
`self.state.hints_used > 0`, and `chromeHeight()` no longer reserves
anything for it at all (down from title+note costing ~85px combined to
just 44px for the title alone). Swept the longest known `chapter_title`
("Message in a Bottle") plus a padded-out "10 hints used" suffix at the
narrowest tested width (800px): still no truncation (633px used of 750px
available). `buildTitleBar()` is a new shared helper (`chromeHeight()` and
`render()` were already constructing near-identical `TitleBar`s
separately; now both go through it, so they can't drift out of sync on
these new options).

**(4): `Button` defaults to rounded corners on any non-nil `background`,
which is exactly the selection-highlight mechanism from session 1's row-
jitter fix.** `button.lua`'s own init: `radius = self.radius or
Size.radius.button` whenever `self.background` is truthy, and neither
`buildSquareWidget` nor `buildLetterWidget` had ever set `self.radius`
explicitly (no reason to, before now). Fixed by passing `radius = 0`
explicitly in both.

**(5):** swapped `Blitbuffer.COLOR_GRAY_9` (`0x99`) for
`Blitbuffer.Color8(0x65)` (exactly `#656565`, since `Color8` is a plain
grayscale byte and `0x65` has equal R/G/B) in `buildSquareWidget`'s
blank-square `LineWidget`.

**Verification technique — solves session 5's documented dead end.**
Session 5 noted this WSL2 environment has no `xdotool`/`netpbm`/Pillow to
drive or capture the real emulator window, and left visual verification to
source-level reasoning instead. Found a better path this session that needs
none of that: `Device.screen:shot(path)` (the exact primitive behind
koreader's own in-app `Screenshoter` widget, `frontend/ui/widget/
screenshoter.lua`) dumps the *in-memory* blitbuffer straight to a PNG file
—no display server, no window, no input simulation involved. A throwaway
busted spec (since deleted) rendered the real `PuzzleScreen` for puzzle
`2025-11-16` with hints open/used and a forced square selection, called
`UIManager:_repaint()`, then `Screen:shot()`'d it — producing a real PNG
confirmed visually to show all five fixes correctly (compact left-aligned
title bar with the hint count folded in, smaller buttons, sharp-cornered
selected tile, darker blank squares). Also rendered a single isolated
300px `Button` the same way to unambiguously confirm square (not rounded)
corners at a size too big to misjudge. **Worth reusing whenever this
environment needs actual pixel-level UI verification again, not just
`dailyspell_spec.lua` assertions** — no external tooling dependency at all,
unlike the `xdotool`/screenshot-conversion path session 5 considered and
couldn't use.

Scoped to `PuzzleScreen` only (not `StoryScreen`) — the request and its
motivating screenshot were specifically about the grid screen's chrome; `
StoryScreen`'s own title bar/buttons were left untouched. No existing test
needed changing (none pinned exact pixel geometry, or asserted on the
removed "N hints used" `TextWidget`'s presence/content directly — only on
overall content height fitting the screen, which still holds, with more
margin than before). 35/35 tests passing, unchanged from the prior count.

### Current status

- Puzzle list, Reset-from-story, forced-landscape, debug-mode, the
  pause-on-solve "View story" step, the wrap-arrow glyph/centering fix,
  correct punctuation-preserving grids (with the matching bank-sort and
  tile-sizing fixes), dictionary lookup (manual-dialog button in the
  grid, hold-word in the story screen — now actually working end to end,
  not just wired up), hint-row overflow protection (chromeHeight() now
  reserves room for the hints row, not just the action row), and the
  compacted PuzzleScreen chrome (shorter left-aligned title bar with the
  hint count folded into its own text, smaller action/hints-row buttons,
  square-cornered tile highlighting, darker non-fillable squares) are all
  implemented and covered by the automated suite (35/35 passing), plus the
  real-device-resolution calculation from session 2.
- **Not yet confirmed hands-on a real device by the user** for the list,
  landscape, pause-on-solve, wrap-arrow, dictionary-lookup, or session-10
  chrome-layout features specifically (the earlier freeze fix *was*
  confirmed hands-on; these newer features have only been verified via the
  test harness, the resolution calculation, and — for session 10
  specifically — a real headless screenshot via `Device.screen:shot()`, see
  above). Dictionary lookup in particular also depends on the device
  actually having StarDict dictionary data installed (the same requirement
  reading-mode lookup already has) — if lookups return nothing on-device,
  check that first before assuming a plugin bug. If the user reports back
  from real-device testing, treat that the same way session 1's bugs were
  handled: reproduce the exact reported symptom as a new assertion in
  `dailyspell_spec.lua`, confirm it fails, fix, confirm it passes.
- No known open bugs.

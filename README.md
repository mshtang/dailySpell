# Daily Spell for KOReader

An offline [KOReader](https://koreader.rocks/) plugin that lets you play
[The Daily Spell](https://www.the-daily-spell.com/)'s drop-quote word puzzle
on your e-reader — no internet connection needed.

Each puzzle hides a short quote or headline behind a grid of blank squares.
Letters for each column are shuffled into a bank below the grid; you place
them one at a time until the sentence is revealed. Solving a puzzle unlocks
a short story tied to that day's quote. Since both volumes' archives ship as
static data baked into the plugin, every puzzle is available from the start
— there's no daily-unlock waiting.

Two volumes are included:

- **Volume 1, "The Yliad Arc"** — 140 daily puzzles (2025-11-10 through
  2026-03-29) plus 20 weekly bonus puzzles, telling a complete, self-contained
  fantasy news serial. Finished; nothing more will be added.
- **Volume 2, a dramatization of Oscar Wilde's *The Importance of Being
  Earnest*** (public domain) — one scene at a time, grouped into Acts rather
  than chapters. The live site drips this out day by day and gates
  not-yet-"today" scenes from view, but the full text for everything authored
  so far is already generated client-side regardless of that gate — this
  plugin ships all of it, not just what the site would show a visitor on the
  day its data was last pulled. The play itself is still being extended
  there, though, so this volume will fall behind again eventually; re-run the
  data pull periodically to catch up.

Opening the plugin shows a short volume picker first, then that volume's own
puzzle list — the two stories are otherwise unrelated, so they're kept
separate rather than merged into one continuous archive.

## Features

- **Puzzle list, per volume.** Opening a volume shows every puzzle in it at
  once, each marked "Solved" if you've already finished it. Tap any puzzle to
  jump straight to it — solved ones open their story, unsolved ones open the
  live grid.
- **Same mechanics as the web version:** tap a square then a letter (or a
  letter then a square) to place it, shuffle the bank, drop obvious
  single-letter placements automatically, reset your progress, and three
  levels of hints (reveal a letter, validate what's placed, reveal the full
  solution).
- **Reset from a finished puzzle.** Already solved something but want
  another go? The finished-puzzle view has a Reset button.
- **Pause and resume.** Close a puzzle mid-solve and come back later —
  your placements are saved.
- **Landscape play screen.** Opening a puzzle (or its finished story)
  automatically switches to landscape and back, and sizes the letter tiles
  as large as the screen allows — useful on a 6"-class e-reader where a
  wide puzzle grid barely fits in portrait.
- Deliberately plain UI: system fonts, KOReader's own default button
  chrome, no custom icons or decoration layered on top.

## Installing

Copy (or symlink) the `dailyspell.koplugin` folder into your KOReader
installation's `plugins` directory, then restart KOReader:

```
cp -r dailyspell.koplugin /path/to/koreader/plugins/
```

Once installed, open it from KOReader's main menu under **More tools →
Daily Spell**, or bind the `dailyspell_open` action to a gesture via
KOReader's gesture manager.

## Project layout

| File | Purpose |
|---|---|
| `puzzledata.lua` | All Volume 1 puzzles, including bonuses (quote text, columns, chapter/story text). |
| `puzzledata_tiobe.lua` | Every Volume 2 puzzle authored so far (quote text, columns, act number, story text) -- not just what the live site currently displays; see Data provenance below. |
| `engine.lua` | Puzzle logic ported from the web version: grid construction, tap/shuffle/hint/reset, solve detection. No KOReader dependency. |
| `puzzles.lua` | Factory building lookup/sequencing helpers over one volume's archive. |
| `volumes.lua` | Builds both volumes' archives and Progress instances against one shared settings store. |
| `progress.lua` | Save/resume bookkeeping, scoped to one volume's archive and settings namespace. |
| `gamescreen.lua` | The live grid screen and the finished-puzzle story screen. |
| `volumelist.lua` | The volume picker shown when you open the plugin. |
| `puzzlegroups.lua` | Splits a volume's archive into Chapter (Volume 1) or Week (Volume 2) groups, without reordering it. |
| `grouplist.lua` | The Chapter/Week picker shown after choosing a volume. |
| `puzzlelist.lua` | The puzzle-picker list shown after choosing a group. |
| `main.lua` / `_meta.lua` | KOReader plugin registration. |

## Development

`engine.lua` is plain Lua with no KOReader dependency and can be exercised
with any Lua 5.1+ interpreter. The UI layer (`gamescreen.lua`,
`puzzlelist.lua`, `main.lua`) is tested against a real KOReader checkout's
widget/paint/gesture pipeline rather than a mock — see `CLAUDE.md` for
details on that setup if you're picking this project back up.

## Data provenance

Puzzle text and mechanics were ported from the-daily-spell.com's own
client-side bundles, for personal offline use. The site is a client-rendered
SPA with no server API: its whole puzzle archive (past, present, and
not-yet-unlocked future puzzles alike) ships as data embedded directly in its
JS bundles, gated client-side by a same-or-before-today check. Volume 2's
puzzles specifically are generated client-side from the full text of Oscar
Wilde's public-domain play *The Importance of Being Earnest*, split into daily
scenes; this plugin's `puzzledata_tiobe.lua` is a snapshot of that generated
output as of the day the data was last pulled, deliberately including every
scene already generated even past the site's own "today" gate -- there's no
reason for an offline archive to honor a live site's daily-drip pacing.
Regenerate it the same way to catch up once more of the play has been
written.

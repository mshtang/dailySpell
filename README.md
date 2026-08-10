# Daily Spell for KOReader

An offline [KOReader](https://koreader.rocks/) plugin that lets you play
**Volume 1 ("The Yliad Arc")** of [The Daily Spell](https://www.the-daily-spell.com/)'s
drop-quote word puzzle on your e-reader — no internet connection needed.

Each puzzle hides a short quote or headline behind a grid of blank squares.
Letters for each column are shuffled into a bank below the grid; you place
them one at a time until the sentence is revealed. Solving a puzzle unlocks
a short story tied to that day's quote. Volume 1 shipped 140 puzzles
(2025-11-10 through 2026-03-29); since the volume is complete, every puzzle
is available from the start — there's no daily-unlock waiting.

## Features

- **Puzzle list.** Opening the plugin shows all 140 puzzles at once, each
  marked "Solved" if you've already finished it. Tap any puzzle to jump
  straight to it — solved ones open their story, unsolved ones open the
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
| `puzzledata.lua` | All 140 Volume 1 puzzles (quote text, columns, chapter/story text). |
| `engine.lua` | Puzzle logic ported from the web version: grid construction, tap/shuffle/hint/reset, solve detection. No KOReader dependency. |
| `puzzles.lua` | Lookup and sequencing over the puzzle archive. |
| `progress.lua` | Save/resume bookkeeping. |
| `gamescreen.lua` | The live grid screen and the finished-puzzle story screen. |
| `puzzlelist.lua` | The puzzle-picker list shown when you open the plugin. |
| `main.lua` / `_meta.lua` | KOReader plugin registration. |

## Development

`engine.lua` is plain Lua with no KOReader dependency and can be exercised
with any Lua 5.1+ interpreter. The UI layer (`gamescreen.lua`,
`puzzlelist.lua`, `main.lua`) is tested against a real KOReader checkout's
widget/paint/gesture pipeline rather than a mock — see `CLAUDE.md` for
details on that setup if you're picking this project back up.

## Data provenance

Puzzle text and mechanics were ported from the-daily-spell.com's own
client-side bundles, for personal offline use.

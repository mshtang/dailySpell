describe("Daily Spell plugin", function()
    local UIManager, Device, screens, puzzlelist, grouplist, puzzlegroups, volumelist, volumesModule, puzzles, puzzles_tiobe, engine, ProgressModule, Event, Geom, DailySpell

    setup(function()
        require("commonrequire")
        UIManager = require("ui/uimanager")
        Device = require("device")
        Event = require("ui/event")
        Geom = require("ui/geometry")
        package.path = "/home/tmsh/other_repos/dailySpell/dailyspell.koplugin/?.lua;" .. package.path
        engine = require("engine")
        local puzzles_factory = require("puzzles")
        -- `puzzles` keeps standing for the Volume 1 (tds) archive throughout
        -- this file -- exactly what the old global `require("puzzles")`
        -- module WAS -- so every existing `puzzles.first()`/`.next()`/
        -- `.count()`/`.all`/`.by_index()` call site below still works
        -- unchanged against the new per-volume factory.
        puzzles = puzzles_factory.new(require("puzzledata"))
        puzzles_tiobe = puzzles_factory.new(require("puzzledata_tiobe"))
        ProgressModule = require("progress")
        volumesModule = require("volumes")
        screens = require("gamescreen")
        puzzlelist = require("puzzlelist")
        grouplist = require("grouplist")
        puzzlegroups = require("puzzlegroups")
        volumelist = require("volumelist")
        DailySpell = require("main")
    end)

    local function make_progress()
        local LuaSettings = require("luasettings")
        os.remove("/tmp/dailyspell_spec_settings.lua")
        local store = LuaSettings:open("/tmp/dailyspell_spec_settings.lua")
        return ProgressModule.new(store, puzzles, "tds_", "That's the last puzzle in Volume 1!")
    end

    -- Same store/progress as make_progress(), but wrapped as the
    -- { title, archive, progress, group_by } shape grouplist.show()/
    -- volumelist.show() actually take.
    local function make_volume()
        return { title = "Volume 1: The Yliad Arc", archive = puzzles, progress = make_progress(), group_by = "chapter" }
    end

    before_each(function()
        -- Several tests intentionally leave a dialog open (e.g. a ConfirmBox
        -- from onResetPressed) without dismissing it; without this, that
        -- leaks onto the window stack for every later test in this file.
        UIManager._window_stack = {}
        -- Ditto for screen rotation: PuzzleScreen forces landscape and a few
        -- tests below construct one without ever closing it (e.g. via
        -- `:new{}` alone, which already runs init()), which would otherwise
        -- leave the emulator's real rotation state stuck in landscape for
        -- every test that runs after. The emulator's own default is
        -- portrait, so that's the known-good baseline to reset to.
        Device.screen:setRotationMode(Device.screen.DEVICE_ROTATED_UPRIGHT)
        -- Ditto for gamescreen's debug_mode: it's a single module-level flag
        -- shared by every test in this file (gamescreen is required once in
        -- `setup` above), so a test that turns it on must not leak that into
        -- every test that runs after it.
        screens.set_debug_mode(false)
    end)

    local function find_widget(root, pred, seen)
        seen = seen or {}
        if type(root) ~= "table" or seen[root] then return nil end
        seen[root] = true
        if pred(root) then return root end
        for _, child in ipairs(root) do
            local found = find_widget(child, pred, seen)
            if found then return found end
        end
        return nil
    end

    -- Simulates an actual finger tap through the REAL event pipeline
    -- (UIManager:sendEvent -> handleEvent -> propagateEvent down through
    -- every container -> onGesture on the Button leaf), rather than calling
    -- a callback method directly. This is the one thing no earlier test
    -- exercised, and it's exactly the path a real touchscreen tap takes.
    local function real_tap_on(widget)
        assert(widget.dimen, "widget has no dimen -- was it ever painted?")
        local cx = widget.dimen.x + math.floor(widget.dimen.w / 2)
        local cy = widget.dimen.y + math.floor(widget.dimen.h / 2)
        UIManager:sendEvent(Event:new("Gesture", {
            ges = "tap",
            pos = Geom:new{ x = cx, y = cy, w = 0, h = 0 },
        }))
    end

    it("should render the puzzle screen (and actually paint it) without crashing", function()
        local prog = make_progress()
        local ps = screens.PuzzleScreen:new{ puzzle_id = puzzles.first().id, progress = prog }
        UIManager:show(ps)
        UIManager:_repaint()
        UIManager:close(ps)
    end)

    it("should tap-solve a real puzzle end to end and reach the story screen", function()
        local prog = make_progress()
        local p1 = puzzles.first()
        local ps = screens.PuzzleScreen:new{ puzzle_id = p1.id, progress = prog }
        UIManager:show(ps)
        UIManager:_repaint()

        -- Exercise shuffle, drop-singles, and reset-with-nothing-to-do first.
        ps:onShufflePressed()
        UIManager:_repaint()
        ps:onDropSinglesPressed()
        UIManager:_repaint()
        ps:onResetPressed() -- nothing filled yet -> should just flash, not crash
        UIManager:_repaint()

        local sq_list = {}
        for _, row in ipairs(ps.state.puzzle.answer) do
            for _, sq in ipairs(row) do
                if not sq.is_blank then table.insert(sq_list, sq) end
            end
        end

        for _, sq in ipairs(sq_list) do
            if sq.value then
                -- Already placed by the earlier drop-singles pass (a column
                -- where every remaining letter was identical); just verify
                -- it's actually correct.
                assert.are.equal(sq.answer, sq.value)
            else
                ps:onSquareTap(sq.id)
                UIManager:_repaint()
                local letter_id
                for _, l in ipairs(ps.state.puzzle.letters[sq.col]) do
                    if not l.used and l.value == sq.answer then letter_id = l.id break end
                end
                assert.is_not_nil(letter_id, "no unused correct letter for " .. sq.id)
                ps:onLetterTap(letter_id)
                UIManager:_repaint()
                assert.are.equal(sq.answer, sq.value)
            end
        end

        assert.is_true(prog:is_solved(p1.id))
    end)

    it("should show hints UI, apply a hint, and reset with a confirm dialog without crashing", function()
        local prog = make_progress()
        local p2 = puzzles.by_index(2)
        local ps = screens.PuzzleScreen:new{ puzzle_id = p2.id, progress = prog }
        UIManager:show(ps)
        UIManager:_repaint()

        ps:onHintsPressed() -- open hints row
        UIManager:_repaint()
        ps:onHintRevealPressed() -- enter pick mode
        UIManager:_repaint()

        local target = ps.state.selection
        assert.is_not_nil(target)
        ps:onSquareTap(target.id) -- picks the hint target
        UIManager:_repaint()

        local sq = engine.find_square(ps.state.puzzle, target.id)
        assert.are.equal(sq.answer, sq.value)
        assert.are.equal(1, ps.state.hints_used)

        -- reset_mode should now be "all" (only a hint-locked square is filled)
        assert.are.equal("all", engine.reset_mode(ps.state.puzzle))
        ps:onResetPressed() -- shows a ConfirmBox, doesn't apply immediately
        UIManager:_repaint()
        assert.are.equal(sq.answer, sq.value) -- unchanged until confirmed
    end)

    it("should resume a paused puzzle with the same placements after close/reopen", function()
        local prog = make_progress()
        local p3 = puzzles.by_index(5)
        local psA = screens.PuzzleScreen:new{ puzzle_id = p3.id, progress = prog }
        UIManager:show(psA)
        UIManager:_repaint()

        local sel = psA.state.selection
        local sq = engine.find_square(psA.state.puzzle, sel.id)
        local letter_id
        for _, l in ipairs(psA.state.puzzle.letters[sq.col]) do
            if not l.used and l.value == sq.answer then letter_id = l.id break end
        end
        psA:onLetterTap(letter_id)
        UIManager:_repaint()
        assert.are.equal(sq.answer, sq.value)
        psA:onClose()

        local psB = screens.PuzzleScreen:new{ puzzle_id = p3.id, progress = prog }
        UIManager:show(psB)
        UIManager:_repaint()
        local sqB = engine.find_square(psB.state.puzzle, sel.id)
        assert.are.equal(sq.answer, sqB.value)
        psB:onClose()
    end)

    it("should render the story screen (real ScrollTextWidget) and advance via Next puzzle", function()
        local prog = make_progress()
        local p4 = puzzles.by_index(3)
        local ps = screens.PuzzleScreen:new{ puzzle_id = p4.id, progress = prog }
        UIManager:show(ps)
        UIManager:_repaint()

        engine.action_reveal_solution(ps.state)
        ps:afterAction() -- re-renders ps showing the solved grid; doesn't navigate yet
        UIManager:_repaint()

        assert.is_true(prog:is_solved(p4.id))

        local next_data = puzzles.next(p4.id)
        assert.is_not_nil(next_data)

        -- Rebuild a StoryScreen directly (afterAction already closed the
        -- original one) to exercise its Next-puzzle handler explicitly.
        local story = screens.StoryScreen:new{
            puzzle_id = p4.id,
            puzzle_data = p4,
            progress = prog,
            full_reveal = true,
        }
        UIManager:show(story)
        UIManager:_repaint()
        story:onNextPuzzle(next_data)
        UIManager:_repaint()
        assert.are.equal(next_data.id, prog:get_current_puzzle_id())
    end)

    -- Regression test for a real crash: tapping the story text to page it
    -- (ScrollTextWidget's own default tap-to-scroll gesture) threw
    -- "attempt to index field 'dialog' (a nil value)" inside
    -- updateScrollBar(), because gamescreen.lua built the ScrollTextWidget
    -- without a `dialog` field -- every koreader-core caller of
    -- ScrollTextWidget (textviewer.lua, infomessage.lua, dictquicklookup.lua)
    -- passes `dialog = self` for exactly this reason. Needs text long enough
    -- to actually overflow the visible area: updateScrollBar() only reaches
    -- the crashing branch when the visible-height ratios actually change.
    it("should not crash when tapping the story text to scroll it (regression: missing ScrollTextWidget dialog field)", function()
        local prog = make_progress()
        local long_text = string.rep("A long paragraph of story text, repeated many times over so the real ScrollTextWidget has more content than fits on one screen. ", 40)
        local ss = screens.StoryScreen:new{
            puzzle_id = puzzles.first().id,
            puzzle_data = { text = long_text },
            progress = prog,
        }
        UIManager:show(ss)
        UIManager:_repaint()

        local scroll_text = find_widget(ss, function(w) return w.text_widget ~= nil end)
        assert.is_not_nil(scroll_text, "expected the story ScrollTextWidget")
        assert.is_not_nil(scroll_text.dialog, "ScrollTextWidget must be given a dialog, or tap-to-scroll crashes")

        real_tap_on(scroll_text) -- routes through the real TapScrollText gesture -> onTapScrollText -> scrollText -> updateScrollBar
        UIManager:_repaint()
    end)

    it("should reach the story screen and respond to taps when following the EXACT real user path (tap Hints, tap Reveal full solution, tap Reveal on the ConfirmBox, tap View story, tap Next puzzle)", function()
        local prog = make_progress()
        local p = puzzles.by_index(8)
        local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
        UIManager:show(ps)
        UIManager:_repaint()

        local hints_btn = find_widget(ps, function(w) return w.text == "Hints" and w.callback end)
        assert.is_not_nil(hints_btn)
        real_tap_on(hints_btn)
        UIManager:_repaint()

        local reveal_btn = find_widget(ps, function(w) return w.text == "Reveal full solution" and w.callback end)
        assert.is_not_nil(reveal_btn, "hints row (with Reveal full solution) should be open after tapping Hints")
        real_tap_on(reveal_btn)
        UIManager:_repaint()

        -- This should have opened a real ConfirmBox on top of the stack.
        local confirm = UIManager._window_stack[#UIManager._window_stack].widget
        assert.is_not_nil(confirm.ok_callback, "expected a ConfirmBox on top of the stack after tapping Reveal full solution")

        local confirm_ok_btn = find_widget(confirm, function(w) return w.text == "Reveal" and w.callback end)
        assert.is_not_nil(confirm_ok_btn, "could not find the ConfirmBox's own Reveal button")
        real_tap_on(confirm_ok_btn)
        UIManager:_repaint()

        -- The reveal should NOT have jumped straight to the story screen: the
        -- user should still be looking at their own (now fully-filled) grid.
        local after_reveal = UIManager._window_stack[#UIManager._window_stack].widget
        assert.are.equal(screens.PuzzleScreen, getmetatable(after_reveal),
            "revealing the solution should show the completed grid first, not jump straight to the story screen")
        assert.is_true(prog:is_solved(p.id))

        local view_story_btn = find_widget(after_reveal, function(w) return w.text == "View story" and w.callback end)
        assert.is_not_nil(view_story_btn, "expected a 'View story' button on the completed grid")
        real_tap_on(view_story_btn)
        UIManager:_repaint()

        local top = UIManager._window_stack[#UIManager._window_stack].widget
        assert.are.equal(screens.StoryScreen, getmetatable(top),
            "tapping 'View story' should move to the StoryScreen")

        local next_btn = find_widget(top, function(w) return w.text == "Next puzzle" and w.callback end)
        assert.is_not_nil(next_btn)
        assert.is_not_nil(next_btn.dimen)
        real_tap_on(next_btn)

        assert.are.equal(puzzles.next(p.id).id, prog:get_current_puzzle_id(),
            "tapping Next puzzle at the end of the real user path should have advanced the puzzle")
    end)

    it("should respond to an actual simulated finger tap on the story screen's buttons", function()
        local prog = make_progress()
        local p = puzzles.by_index(6)
        local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
        UIManager:show(ps)
        UIManager:_repaint()
        engine.action_reveal_solution(ps.state)
        ps:afterAction() -- re-renders ps with the completed grid and a "View story" button
        UIManager:_repaint()

        local view_story_btn = find_widget(ps, function(w) return w.text == "View story" and w.callback end)
        assert.is_not_nil(view_story_btn, "expected a 'View story' button on the completed grid")
        real_tap_on(view_story_btn)
        UIManager:_repaint()

        local story = UIManager._window_stack[#UIManager._window_stack].widget
        assert.are.equal(screens.StoryScreen, getmetatable(story))

        local next_btn = find_widget(story, function(w) return w.text == "Next puzzle" and w.callback end)
        assert.is_not_nil(next_btn, "could not find the Next puzzle button in the painted tree")
        assert.is_not_nil(next_btn.dimen, "Next puzzle button has no dimen after a real paint pass")

        real_tap_on(next_btn)

        local next_data = puzzles.next(p.id)
        assert.are.equal(next_data.id, prog:get_current_puzzle_id(),
            "a simulated real tap on 'Next puzzle' should have advanced the current puzzle")

        local top_after = UIManager._window_stack[#UIManager._window_stack].widget
        assert.are.equal(screens.PuzzleScreen, getmetatable(top_after),
            "a simulated real tap on 'Next puzzle' should have opened the next PuzzleScreen")
        assert.are.equal(next_data.id, top_after.puzzle_id)
    end)

    it("should respond to an actual simulated finger tap on the story screen's Close button", function()
        local prog = make_progress()
        local p = puzzles.by_index(7)
        local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
        UIManager:show(ps)
        UIManager:_repaint()
        engine.action_reveal_solution(ps.state)
        ps:afterAction()
        UIManager:_repaint()

        local view_story_btn = find_widget(ps, function(w) return w.text == "View story" and w.callback end)
        assert.is_not_nil(view_story_btn, "expected a 'View story' button on the completed grid")
        real_tap_on(view_story_btn)
        UIManager:_repaint()

        local story = UIManager._window_stack[#UIManager._window_stack].widget
        local stack_size_before = #UIManager._window_stack

        local close_btn = find_widget(story, function(w) return w.text == "Close" and w.callback end)
        assert.is_not_nil(close_btn, "could not find the Close button in the painted tree")
        assert.is_not_nil(close_btn.dimen)

        real_tap_on(close_btn)

        assert.are.equal(stack_size_before - 1, #UIManager._window_stack,
            "a simulated real tap on 'Close' should have closed the story screen")
    end)

    it("should show a StoryScreen (not a PuzzleScreen) when opening an already-solved puzzle via openPuzzle()", function()
        local prog = make_progress()
        local p5 = puzzles.by_index(4)
        local ps = screens.PuzzleScreen:new{ puzzle_id = p5.id, progress = prog }
        UIManager:show(ps)
        UIManager:_repaint()
        engine.action_reveal_solution(ps.state)
        prog:save_game(p5.id, ps.state)
        UIManager:close(ps)

        screens.openPuzzle(p5.id, prog)
        UIManager:_repaint()
        local top = UIManager._window_stack[#UIManager._window_stack].widget
        assert.are.equal(screens.StoryScreen, getmetatable(top))
        assert.is_not_nil(top[1], "the StoryScreen must actually be rendered, not blank")
    end)

    -- Regression test for a real, severe bug: opening the plugin on an
    -- already-solved puzzle used to freeze the whole UI. The old
    -- PuzzleScreen:init() called self:goToStory() (close self + show a
    -- StoryScreen) *during its own construction*, i.e. before the widget
    -- returned by `PuzzleScreen:new{}` had ever been passed to
    -- UIManager:show() by its caller. UIManager:close(self) on a widget
    -- that was never added to the window stack is a silent no-op (though it
    -- still fires CloseWidget/FlushSettings on it), so the StoryScreen it
    -- showed was correct -- but then the *caller* (main.lua's openGame)
    -- went on to call UIManager:show() on that same "closed" PuzzleScreen
    -- anyway, since Lua evaluates `PuzzleScreen:new{...}` to completion
    -- before the outer show() call runs. That put a blank PuzzleScreen
    -- (render() was never reached) on top of the StoryScreen, permanently
    -- swallowing all input into a widget with nothing to route it to.
    it("should show exactly one screen, with real tappable buttons, when opening an already-solved puzzle (regression: used to freeze the whole UI)", function()
        local prog = make_progress()
        local p6 = puzzles.by_index(9)
        local ps = screens.PuzzleScreen:new{ puzzle_id = p6.id, progress = prog }
        UIManager:show(ps)
        UIManager:_repaint()
        engine.action_reveal_solution(ps.state)
        prog:save_game(p6.id, ps.state)
        UIManager:close(ps)

        assert.are.equal(0, #UIManager._window_stack)
        screens.openPuzzle(p6.id, prog) -- the exact call main.lua's openGame() makes
        UIManager:_repaint()

        assert.are.equal(1, #UIManager._window_stack,
            "opening an already-solved puzzle must result in exactly one screen on the stack, not a stale one buried under it")
        local top = UIManager._window_stack[1].widget
        assert.are.equal(screens.StoryScreen, getmetatable(top))
        assert.is_not_nil(top[1])

        local close_btn = find_widget(top, function(w) return w.text == "Close" and w.callback end)
        assert.is_not_nil(close_btn)
        assert.is_not_nil(close_btn.dimen)
        real_tap_on(close_btn)
        assert.are.equal(0, #UIManager._window_stack, "a real tap on Close should actually close the (correct, top) screen")
    end)

    describe("main.lua's DailySpell:openGame() (the real menu entry point)", function()
        local function fresh_store(name)
            local LuaSettings = require("luasettings")
            local path = "/tmp/dailyspell_spec_" .. name .. ".lua"
            os.remove(path)
            return LuaSettings:open(path)
        end

        -- DailySpell:init() would otherwise open its settings from the real
        -- DataStorage path, which is a real file on disk shared across runs;
        -- always inject an explicit, freshly-reset one instead.
        local function make_plugin(store)
            local fake_ui = { menu = { registerToMainMenu = function() end } }
            local plugin = DailySpell:new{ ui = fake_ui }
            plugin.volumes = volumesModule.build(store)
            return plugin
        end

        local function tap_volume_row(list, key)
            local row = find_widget(list, function(w) return w.entry and w.entry.volume and w.entry.volume.key == key end)
            assert.is_not_nil(row, "expected a row for volume '" .. key .. "'")
            real_tap_on(row)
        end

        it("should always open the volume list first, then a volume's chapter list, never jump straight into a puzzle", function()
            local plugin = make_plugin(fresh_store("mainlua_fresh"))
            plugin:openGame()
            UIManager:_repaint()
            assert.are.equal(1, #UIManager._window_stack)
            local volume_screen = UIManager._window_stack[1].widget
            assert.are.equal(volumelist.VolumeListScreen, getmetatable(volume_screen))
            assert.are.equal(#plugin.volumes, #volume_screen.item_table)

            tap_volume_row(volume_screen, "tds")
            UIManager:_repaint()
            assert.are.equal(2, #UIManager._window_stack,
                "picking a volume should open its chapter list on top of the volume list, not replace it")
            local groups_screen = UIManager._window_stack[2].widget
            assert.are.equal(grouplist.GroupListScreen, getmetatable(groups_screen))
            local expected_groups = puzzlegroups.by_chapter(puzzles)
            assert.are.equal(#expected_groups, #groups_screen.item_table)

            local chapter_row = find_widget(groups_screen, function(w) return w.entry and w.entry.group end)
            assert.is_not_nil(chapter_row, "expected a row for a chapter group")
            real_tap_on(chapter_row)
            UIManager:_repaint()
            assert.are.equal(3, #UIManager._window_stack,
                "picking a chapter should open its puzzle list on top of the chapter list, not replace it")
            local top = UIManager._window_stack[3].widget
            assert.are.equal(puzzlelist.PuzzleListScreen, getmetatable(top))
            assert.are.equal(#chapter_row.entry.group.items, #top.item_table)
        end)

        it("should reach a StoryScreen (not freeze) by tapping an already-solved puzzle's row in the list", function()
            local store = fresh_store("mainlua_solved")

            -- Solve the first Volume 1 puzzle and save it, exactly as a prior
            -- session would (same namespace volumes.build() itself uses, so
            -- the plugin sees this session when it rebuilds from `store`).
            local prog = ProgressModule.new(store, puzzles, "tds_", "last!")
            local p1 = puzzles.first()
            local ps = screens.PuzzleScreen:new{ puzzle_id = p1.id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()
            engine.action_reveal_solution(ps.state)
            prog:save_game(p1.id, ps.state)
            UIManager:close(ps)
            assert.are.equal(0, #UIManager._window_stack)

            -- Reopen the plugin fresh, exactly like relaunching KOReader and
            -- tapping "Daily Spell" from the menu again, then drill into
            -- Volume 1 exactly as a real user would.
            local plugin = make_plugin(store)
            plugin:openGame()
            UIManager:_repaint()
            tap_volume_row(UIManager._window_stack[1].widget, "tds")
            UIManager:_repaint()

            -- p1 (puzzles.first()) lives in Chapter 1's group; drill into it.
            local groups_screen = UIManager._window_stack[2].widget
            assert.are.equal(grouplist.GroupListScreen, getmetatable(groups_screen))
            local chapter1_row = find_widget(groups_screen, function(w)
                return w.entry and w.entry.group and w.entry.group.chapter_num == 1
            end)
            assert.is_not_nil(chapter1_row, "expected a row for Chapter 1")
            real_tap_on(chapter1_row)
            UIManager:_repaint()

            local list = UIManager._window_stack[3].widget
            assert.are.equal(puzzlelist.PuzzleListScreen, getmetatable(list))
            local row = find_widget(list, function(w) return w.entry and w.entry.puzzle_id == p1.id end)
            assert.is_not_nil(row, "expected a row for the solved puzzle")
            assert.are.equal("Solved", row.entry.mandatory)
            real_tap_on(row)
            UIManager:_repaint()

            assert.are.equal(4, #UIManager._window_stack,
                "must be [volume list, chapter list, puzzle list, StoryScreen], not a blank PuzzleScreen replacing anything")
            local top = UIManager._window_stack[4].widget
            assert.are.equal(screens.StoryScreen, getmetatable(top))
            assert.is_not_nil(top[1], "must actually be rendered")

            local close_btn = find_widget(top, function(w) return w.text == "Close" and w.callback end)
            assert.is_not_nil(close_btn)
            real_tap_on(close_btn)
            assert.are.equal(3, #UIManager._window_stack,
                "the real Close button must actually work and reveal the puzzle list again")
        end)
    end)

    describe("puzzle list screen", function()
        it("should list every puzzle in the group, all unsolved, when nothing has been played yet", function()
            local group = puzzlegroups.by_chapter(puzzles)[1]
            local list = puzzlelist.show(make_volume(), group)
            UIManager:_repaint()

            assert.are.equal(#group.items, #list.item_table)
            for _, item in ipairs(list.item_table) do
                assert.are.equal("", item.mandatory)
            end
            UIManager:close(list)
        end)

        it("should open the right screen for a tapped row, mark it Solved on return, and un-mark it after Reset", function()
            local volume = make_volume()
            local prog = volume.progress
            local target = puzzles.by_index(10)
            local group = puzzlegroups.by_chapter(puzzles)[2] -- the chapter containing by_index(10)
            local list = puzzlelist.show(volume, group)
            UIManager:_repaint()

            local function find_row()
                return find_widget(list, function(w) return w.entry and w.entry.puzzle_id == target.id end)
            end

            assert.are.equal("", find_row().entry.mandatory)
            real_tap_on(find_row())
            UIManager:_repaint()

            assert.are.equal(2, #UIManager._window_stack,
                "tapping a fresh puzzle's row should open it on top of the list, not replace the list")
            local ps = UIManager._window_stack[2].widget
            assert.are.equal(screens.PuzzleScreen, getmetatable(ps))
            assert.are.equal(target.id, ps.puzzle_id)

            -- Solve it, move past the completed-grid pause, and close via the
            -- story screen's real Close button.
            engine.action_reveal_solution(ps.state)
            ps:afterAction() -- re-renders ps (still on top of the list) with the completed grid
            UIManager:_repaint()
            local view_story_btn = find_widget(ps, function(w) return w.text == "View story" and w.callback end)
            assert.is_not_nil(view_story_btn, "expected a 'View story' button on the completed grid")
            real_tap_on(view_story_btn)
            UIManager:_repaint()
            local story = UIManager._window_stack[2].widget
            assert.are.equal(screens.StoryScreen, getmetatable(story))
            local close_btn = find_widget(story, function(w) return w.text == "Close" and w.callback end)
            real_tap_on(close_btn)
            UIManager:_repaint()

            assert.are.equal(1, #UIManager._window_stack, "closing the story screen should reveal the list again")
            assert.are.equal("Solved", find_row().entry.mandatory,
                "the list must refresh its Solved marker after returning from a completed puzzle")

            -- Reopening that row now must go straight to its StoryScreen.
            real_tap_on(find_row())
            UIManager:_repaint()
            local story2 = UIManager._window_stack[2].widget
            assert.are.equal(screens.StoryScreen, getmetatable(story2))

            -- Tap Reset on it, confirm, and verify it comes back fresh and unmarked.
            local reset_btn = find_widget(story2, function(w) return w.text == "Reset" and w.callback end)
            assert.is_not_nil(reset_btn, "expected a Reset button on the finished-puzzle view")
            real_tap_on(reset_btn)
            UIManager:_repaint()

            local confirm = UIManager._window_stack[#UIManager._window_stack].widget
            assert.is_not_nil(confirm.ok_callback, "expected a ConfirmBox after tapping Reset")
            local confirm_ok_btn = find_widget(confirm, function(w) return w.text == "Reset puzzle" and w.callback end)
            assert.is_not_nil(confirm_ok_btn)
            real_tap_on(confirm_ok_btn)
            UIManager:_repaint()

            assert.is_false(prog:is_solved(target.id), "Reset should clear the saved solved session")
            assert.are.equal(2, #UIManager._window_stack)
            local fresh_ps = UIManager._window_stack[2].widget
            assert.are.equal(screens.PuzzleScreen, getmetatable(fresh_ps))
            assert.are.equal(target.id, fresh_ps.puzzle_id)

            fresh_ps:onClose() -- the real close path (saves + fires on_return), not a bare UIManager:close()
            UIManager:_repaint()
            assert.are.equal("", find_row().entry.mandatory,
                "the list must un-mark a puzzle as soon as it's reset")
        end)
    end)

    describe("group list screen", function()
        it("should show a solved-count summary per group, refreshing after a puzzle in it is solved", function()
            local volume = make_volume()
            local prog = volume.progress
            local groups_screen = grouplist.show(volume)
            UIManager:_repaint()

            local expected_group = puzzlegroups.by_chapter(puzzles)[1]
            local function chapter1_row()
                return find_widget(groups_screen, function(w)
                    return w.entry and w.entry.group and w.entry.group.chapter_num == 1
                end)
            end

            assert.are.equal("0/" .. #expected_group.items .. " solved", chapter1_row().entry.mandatory)

            real_tap_on(chapter1_row())
            UIManager:_repaint()
            local list = UIManager._window_stack[2].widget
            assert.are.equal(puzzlelist.PuzzleListScreen, getmetatable(list))

            -- Solve the group's first puzzle exactly as a real play session would.
            local target = expected_group.items[1]
            local ps = screens.PuzzleScreen:new{ puzzle_id = target.id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()
            engine.action_reveal_solution(ps.state)
            prog:save_game(target.id, ps.state)
            UIManager:close(ps)
            UIManager:_repaint()

            list:onClose() -- the real close path, fires close_callback back to the group list
            UIManager:_repaint()

            assert.are.equal(1, #UIManager._window_stack, "closing the puzzle list should reveal the group list again")
            assert.are.equal("1/" .. #expected_group.items .. " solved", chapter1_row().entry.mandatory,
                "the group list must refresh its solved-count summary after the puzzle list closes")
        end)
    end)

    describe("volume list screen", function()
        it("should show a solved-count summary per volume, refreshing after a puzzle is solved and the chapter list closes", function()
            local volume = make_volume()
            local prog = volume.progress
            local volume_screen = volumelist.show({ volume })
            UIManager:_repaint()

            local function volume_row()
                return find_widget(volume_screen, function(w) return w.entry and w.entry.volume == volume end)
            end

            assert.are.equal("0/" .. puzzles.count() .. " solved", volume_row().entry.mandatory)

            real_tap_on(volume_row())
            UIManager:_repaint()
            local groups_screen = UIManager._window_stack[2].widget
            assert.are.equal(grouplist.GroupListScreen, getmetatable(groups_screen))

            -- Solve the volume's first puzzle exactly as a real play session would.
            local target = puzzles.first()
            local ps = screens.PuzzleScreen:new{ puzzle_id = target.id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()
            engine.action_reveal_solution(ps.state)
            prog:save_game(target.id, ps.state)
            UIManager:close(ps)
            UIManager:_repaint()

            groups_screen:onClose() -- the real close path, fires close_callback back to the volume list
            UIManager:_repaint()

            assert.are.equal(1, #UIManager._window_stack, "closing the chapter list should reveal the volume list again")
            assert.are.equal("1/" .. puzzles.count() .. " solved", volume_row().entry.mandatory,
                "the volume list must refresh its solved-count summary after the chapter list closes")
        end)
    end)

    describe("landscape play screen", function()
        it("should force landscape orientation for the playing screen, and restore the previous rotation when it closes", function()
            local Screen = Device.screen
            assert.are.equal("portrait", Screen:getScreenOrientation(),
                "test setup expects the emulator's default orientation to be portrait")

            local prog = make_progress()
            local ps = screens.PuzzleScreen:new{ puzzle_id = puzzles.first().id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()
            assert.are.equal("landscape", Screen:getScreenOrientation(),
                "the playing screen must always be shown in landscape")

            ps:onClose() -- the real close path; a bare UIManager:close() is a hand-off signal elsewhere
            assert.are.equal("portrait", Screen:getScreenOrientation(),
                "closing the playing screen must restore whatever orientation was active before it")
        end)

        it("should leave rotation untouched if the device is already in landscape when a puzzle is opened", function()
            local Screen = Device.screen
            Screen:setRotationMode(Screen.DEVICE_ROTATED_COUNTER_CLOCKWISE)

            local prog = make_progress()
            local ps = screens.PuzzleScreen:new{ puzzle_id = puzzles.first().id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()
            assert.are.equal(Screen.DEVICE_ROTATED_COUNTER_CLOCKWISE, Screen:getRotationMode(),
                "a device already in (the other) landscape mode should be left exactly as it was")

            ps:onClose()
            assert.are.equal(Screen.DEVICE_ROTATED_COUNTER_CLOCKWISE, Screen:getRotationMode(),
                "closing shouldn't touch rotation if opening it never changed it")
        end)

        it("should stay in landscape through solve -> story -> next puzzle, restoring only when the user finally closes", function()
            local Screen = Device.screen
            assert.are.equal("portrait", Screen:getScreenOrientation())

            local prog = make_progress()
            local p1 = puzzles.first()
            local ps = screens.PuzzleScreen:new{ puzzle_id = p1.id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()
            assert.are.equal("landscape", Screen:getScreenOrientation())

            engine.action_reveal_solution(ps.state)
            ps:afterAction() -- re-renders ps with the completed grid, not a hand-off yet
            UIManager:_repaint()
            assert.are.equal("landscape", Screen:getScreenOrientation(),
                "solving must not flip back to portrait while the completed grid is shown")

            local view_story_btn = find_widget(ps, function(w) return w.text == "View story" and w.callback end)
            assert.is_not_nil(view_story_btn, "expected a 'View story' button on the completed grid")
            real_tap_on(view_story_btn) -- the real hand-off to StoryScreen, not a real Close
            UIManager:_repaint()
            assert.are.equal("landscape", Screen:getScreenOrientation(),
                "moving to the story screen must not flip back to portrait")

            local story = UIManager._window_stack[#UIManager._window_stack].widget
            assert.are.equal(screens.StoryScreen, getmetatable(story))

            story:onNextPuzzle(puzzles.next(p1.id))
            UIManager:_repaint()
            assert.are.equal("landscape", Screen:getScreenOrientation(), "Next puzzle must also stay in landscape")

            local next_ps = UIManager._window_stack[#UIManager._window_stack].widget
            assert.are.equal(screens.PuzzleScreen, getmetatable(next_ps))

            next_ps:onClose() -- the real, final return
            assert.are.equal("portrait", Screen:getScreenOrientation(),
                "closing must restore the orientation from before the whole chain started")
        end)

        it("should force landscape when a StoryScreen is opened directly for an already-solved puzzle, and restore on close", function()
            local Screen = Device.screen
            local prog = make_progress()
            local p = puzzles.first()
            local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()
            engine.action_reveal_solution(ps.state)
            prog:save_game(p.id, ps.state)
            ps:onClose()
            assert.are.equal("portrait", Screen:getScreenOrientation())

            screens.openPuzzle(p.id, prog) -- solved, so this opens a StoryScreen directly
            UIManager:_repaint()
            assert.are.equal("landscape", Screen:getScreenOrientation(),
                "opening straight into a solved puzzle's story screen must also be landscape")

            local story = UIManager._window_stack[#UIManager._window_stack].widget
            assert.are.equal(screens.StoryScreen, getmetatable(story))
            story:onClose()
            assert.are.equal("portrait", Screen:getScreenOrientation())
        end)

        it("should stay in landscape through the Reset-from-story flow, restoring only on the final close", function()
            local Screen = Device.screen
            local prog = make_progress()
            local p = puzzles.first()
            local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()
            engine.action_reveal_solution(ps.state)
            ps:afterAction()
            UIManager:_repaint()

            local view_story_btn = find_widget(ps, function(w) return w.text == "View story" and w.callback end)
            assert.is_not_nil(view_story_btn, "expected a 'View story' button on the completed grid")
            real_tap_on(view_story_btn)
            UIManager:_repaint()

            local story = UIManager._window_stack[#UIManager._window_stack].widget
            story:onResetPressed()
            UIManager:_repaint()
            local confirm = UIManager._window_stack[#UIManager._window_stack].widget
            local confirm_ok_btn = find_widget(confirm, function(w) return w.text == "Reset puzzle" and w.callback end)
            assert.is_not_nil(confirm_ok_btn)
            real_tap_on(confirm_ok_btn) -- a real tap both dismisses the ConfirmBox and fires ok_callback
            UIManager:_repaint()

            assert.are.equal("landscape", Screen:getScreenOrientation(),
                "resetting from the story screen must stay in landscape")
            local fresh_ps = UIManager._window_stack[#UIManager._window_stack].widget
            assert.are.equal(screens.PuzzleScreen, getmetatable(fresh_ps))

            fresh_ps:onClose()
            assert.are.equal("portrait", Screen:getScreenOrientation())
        end)

        it("should size tiles so the bank and grid actually fit within the real screen height, for every puzzle in both volumes", function()
            local Screen = Device.screen
            os.remove("/tmp/dailyspell_spec_tilesize_sweep.lua")
            os.remove("/tmp/dailyspell_spec_tilesize_sweep.lua.old")
            for _, archive in ipairs({ puzzles, puzzles_tiobe }) do
              for _, p in ipairs(archive.all) do
                local prog = ProgressModule.new(require("luasettings"):open("/tmp/dailyspell_spec_tilesize_sweep.lua"), archive, "x_")
                local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
                assert.are.equal("landscape", Screen:getScreenOrientation())

                -- self[1] is the fixed-size, screen-filling FrameContainer built by
                -- render(); self[1][1] is its content VerticalGroup (titlebar, bank,
                -- grid, action row), whose *natural* height reveals whether tileSize()
                -- actually kept everything inside the real screen, or is silently
                -- relying on the FrameContainer clipping an overflow.
                local content_h = ps[1][1]:getSize().h
                assert.is_true(content_h <= Screen:getHeight(),
                    p.id .. ": full-screen content (" .. content_h .. "px) must fit within the actual screen height ("
                    .. Screen:getHeight() .. "px)")

                -- content[3] is the bank: a fixed-height BottomContainer
                -- (see buildBankWidget()) wrapping the real
                -- [margin, col1, ..., colN, margin] row. BottomContainer's
                -- own getSize() reports its *fixed* dimen, not the real row's
                -- height, so the check above can't see a too-short slot --
                -- it would silently paint the row's excess *above* the slot
                -- (and thus above the title bar) rather than fail here.
                local bank = ps[1][1][3]
                local bank_row_h = bank[1]:getSize().h
                assert.is_true(bank_row_h <= bank:getSize().h,
                    p.id .. ": the bank's real content (" .. bank_row_h .. "px) must fit within its reserved slot ("
                    .. bank:getSize().h .. "px), or it paints above the title bar")

                ps:onClose()
              end
            end
        end)

        it("should keep the hints row on screen once opened, for every puzzle in both volumes, even with a hints-used note showing too", function()
            -- Regression test: chromeHeight() (which tileSize() budgets
            -- against) used to only account for the title bar, bank/grid
            -- spans, and the action row -- not the hints row or the
            -- "N hints used" note, both of which render conditionally
            -- *below* the action row (see render()) once the user actually
            -- taps "Hints" or uses a hint. Reproduced on puzzle 2025-11-16,
            -- whose bank/grid alone already used the full screen height, so
            -- opening Hints pushed its three buttons 31px past the bottom
            -- of the (800px-tall) emulator screen -- exactly the reported
            -- symptom of hint buttons not fully visible after pressing Hint.
            local Screen = Device.screen
            os.remove("/tmp/dailyspell_spec_hints_row_sweep.lua")
            os.remove("/tmp/dailyspell_spec_hints_row_sweep.lua.old")
            for _, archive in ipairs({ puzzles, puzzles_tiobe }) do
              for _, p in ipairs(archive.all) do
                local prog = ProgressModule.new(require("luasettings"):open("/tmp/dailyspell_spec_hints_row_sweep.lua"), archive, "x_")
                local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
                ps.hints_open = true
                ps.state.hints_used = 1 -- worst case: hints row AND the hints-used note both showing at once
                ps:render()

                local content_h = ps[1][1]:getSize().h
                assert.is_true(content_h <= Screen:getHeight(),
                    p.id .. ": full-screen content with hints open (" .. content_h .. "px) must fit within the actual screen height ("
                    .. Screen:getHeight() .. "px)")

                ps:onClose()
              end
            end
        end)
    end)

    describe("debug mode (forced-landscape escape hatch for desktop visual inspection)", function()
        it("should leave the playing screen in portrait when debug mode is on, and not restore anything on close", function()
            local Screen = Device.screen
            assert.are.equal("portrait", Screen:getScreenOrientation())

            screens.set_debug_mode(true)
            local prog = make_progress()
            local ps = screens.PuzzleScreen:new{ puzzle_id = puzzles.first().id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()
            assert.are.equal("portrait", Screen:getScreenOrientation(),
                "debug mode must skip forcing landscape")

            ps:onClose()
            assert.are.equal("portrait", Screen:getScreenOrientation(),
                "with nothing forced, closing must not touch rotation either")
        end)

        it("should leave the story screen in portrait when debug mode is on", function()
            local Screen = Device.screen
            local prog = make_progress()
            local p = puzzles.first()
            local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
            UIManager:show(ps)
            engine.action_reveal_solution(ps.state)
            prog:save_game(p.id, ps.state)
            ps:onClose()

            screens.set_debug_mode(true)
            screens.openPuzzle(p.id, prog) -- solved, so this opens a StoryScreen directly
            UIManager:_repaint()
            assert.are.equal("portrait", Screen:getScreenOrientation(),
                "debug mode must skip forcing landscape on the story screen too")
        end)

        it("main.lua's hold_callback on the menu entry should toggle debug mode via a ConfirmBox", function()
            local fake_ui = { menu = { registerToMainMenu = function() end } }
            local plugin = DailySpell:new{ ui = fake_ui }
            assert.is_false(screens.is_debug_mode())

            local menu_items = {}
            plugin:addToMainMenu(menu_items)
            assert.is_function(menu_items.dailyspell.hold_callback,
                "the debug toggle must be reachable via long-press, not clutter the tap path")

            menu_items.dailyspell.hold_callback()
            UIManager:_repaint()
            local confirm = UIManager._window_stack[#UIManager._window_stack].widget
            local ok_btn = find_widget(confirm, function(w) return w.text == "Turn on" and w.callback end)
            assert.is_not_nil(ok_btn, "expected a 'Turn on' button when debug mode starts off")
            real_tap_on(ok_btn)
            assert.is_true(screens.is_debug_mode(), "confirming must actually flip gamescreen's debug flag")

            -- And it must be a live toggle, reporting (and flipping) the current state again.
            menu_items.dailyspell.hold_callback()
            UIManager:_repaint()
            confirm = UIManager._window_stack[#UIManager._window_stack].widget
            local off_btn = find_widget(confirm, function(w) return w.text == "Turn off" and w.callback end)
            assert.is_not_nil(off_btn, "expected a 'Turn off' button once debug mode is on")
            real_tap_on(off_btn)
            assert.is_false(screens.is_debug_mode())
        end)
    end)

    describe("dictionary lookup", function()
        it("should show a Dictionary button in the action row that opens the manual lookup dialog", function()
            local ReaderDictionary = require("apps/reader/modules/readerdictionary")
            stub(ReaderDictionary, "onShowDictionaryLookup")

            local prog = make_progress()
            local ps = screens.PuzzleScreen:new{ puzzle_id = puzzles.first().id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()

            local dict_btn = find_widget(ps, function(w) return w.text == "Dictionary" and w.callback end)
            assert.is_not_nil(dict_btn, "expected a 'Dictionary' button in the action row")
            real_tap_on(dict_btn)

            assert.stub(ReaderDictionary.onShowDictionaryLookup).was.called(1)
            ReaderDictionary.onShowDictionaryLookup:revert()
        end)

        it("should still show the Dictionary button once solved, alongside View story", function()
            local prog = make_progress()
            local ps = screens.PuzzleScreen:new{ puzzle_id = puzzles.first().id, progress = prog }
            UIManager:show(ps)
            engine.action_reveal_solution(ps.state)
            ps:afterAction() -- re-renders with the completed grid and the solved action row
            UIManager:_repaint()

            local dict_btn = find_widget(ps, function(w) return w.text == "Dictionary" and w.callback end)
            assert.is_not_nil(dict_btn, "expected a 'Dictionary' button alongside 'View story'")
        end)

        it("should look up the held word in the story text", function()
            local ReaderDictionary = require("apps/reader/modules/readerdictionary")
            stub(ReaderDictionary, "onLookupWord")

            local prog = make_progress()
            local ss = screens.StoryScreen:new{
                puzzle_id = puzzles.first().id,
                puzzle_data = { text = "HELLO world" },
                progress = prog,
            }
            UIManager:show(ss)
            UIManager:_repaint()

            local scroll_text = find_widget(ss, function(w) return w.text_widget ~= nil end)
            assert.is_not_nil(scroll_text, "expected the story ScrollTextWidget")
            local tw = scroll_text.text_widget
            -- A plain hold (no drag): start and release at the same spot, a
            -- few px inside the top-left corner of the text, i.e. on "HELLO".
            local pos = { x = tw.dimen.x + 3, y = tw.dimen.y + 3 }
            scroll_text:onHoldStartLookup(nil, { pos = pos })
            scroll_text:onHoldReleaseLookup(nil, { pos = pos })

            assert.stub(ReaderDictionary.onLookupWord).was.called(1)
            local word = ReaderDictionary.onLookupWord.calls[1].vals[2]
            assert.are.equal("HELLO", word)
            ReaderDictionary.onLookupWord:revert()
        end)

        -- The tests above stub ReaderDictionary's own methods, so they only
        -- prove our button/gesture wiring calls them -- not that a lookup
        -- actually completes. Real bug found this way: ReaderDictionary:
        -- stardictLookup() unconditionally calls self.ui:handleEvent(...),
        -- but gamescreen.lua's docless ui_stub was a plain table with no
        -- handleEvent method, so every real lookup threw inside Trapper:
        -- wrap's xpcall (silently logged, no crash dialog) before ever
        -- reaching showDict() -- from the user's side, tapping "Search
        -- dictionary" (or holding a word in the story) just did nothing.
        -- These let the real, unstubbed pipeline run end to end.
        it("should actually show a result window for a real (unstubbed) manual lookup", function()
            local DictQuickLookup = require("ui/widget/dictquicklookup")

            local prog = make_progress()
            local ps = screens.PuzzleScreen:new{ puzzle_id = puzzles.first().id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()

            local dict_btn = find_widget(ps, function(w) return w.text == "Dictionary" and w.callback end)
            real_tap_on(dict_btn)
            UIManager:_repaint()

            local lookup_dialog = UIManager._window_stack[#UIManager._window_stack].widget
            assert.is_not_nil(lookup_dialog.setInputText, "expected the manual lookup InputDialog on top of the stack")
            lookup_dialog:setInputText("hello")

            local search_btn = find_widget(lookup_dialog, function(w) return w.text == "Search dictionary" and w.callback end)
            assert.is_not_nil(search_btn, "could not find the lookup dialog's own Search dictionary button")
            real_tap_on(search_btn)
            UIManager:_repaint()

            local top = UIManager._window_stack[#UIManager._window_stack].widget
            assert.are.equal(DictQuickLookup, getmetatable(top),
                "a real manual lookup should end in a DictQuickLookup result window, not silently do nothing")
        end)

        it("should actually show a result window for a real (unstubbed) held word in the story text", function()
            local DictQuickLookup = require("ui/widget/dictquicklookup")

            local prog = make_progress()
            local ss = screens.StoryScreen:new{
                puzzle_id = puzzles.first().id,
                puzzle_data = { text = "HELLO world" },
                progress = prog,
            }
            UIManager:show(ss)
            UIManager:_repaint()

            local scroll_text = find_widget(ss, function(w) return w.text_widget ~= nil end)
            local tw = scroll_text.text_widget
            local pos = { x = tw.dimen.x + 3, y = tw.dimen.y + 3 }
            scroll_text:onHoldStartLookup(nil, { pos = pos })
            scroll_text:onHoldReleaseLookup(nil, { pos = pos })
            UIManager:_repaint()

            local top = UIManager._window_stack[#UIManager._window_stack].widget
            assert.are.equal(DictQuickLookup, getmetatable(top),
                "a real held-word lookup should end in a DictQuickLookup result window, not silently do nothing")
        end)

        -- The lookup working is only half of what holding a word in a book
        -- does -- it also inverts the word while the popup is up, then puts it
        -- back. TextBoxWidget can do that, but only if asked: with
        -- highlight_text_selection left at its default false, it still
        -- *resolves* the held word (highlight_start_idx gets set, so the
        -- lookup fires and every test above passes) while forcing
        -- highlight_rects = nil and turning redrawHighlight() into a no-op.
        -- So the story text used to give no visual feedback at all, and these
        -- three tests pin down the parts that silent failure mode touched.
        local function hold_story_word(ss)
            local scroll_text = find_widget(ss, function(w) return w.text_widget ~= nil end)
            assert.is_not_nil(scroll_text, "expected the story ScrollTextWidget")
            local tw = scroll_text.text_widget
            -- A plain hold (no drag) a few px inside the top-left of the text,
            -- i.e. on "HELLO".
            local pos = { x = tw.dimen.x + 3, y = tw.dimen.y + 3 }
            scroll_text:onHoldStartLookup(nil, { pos = pos })
            scroll_text:onHoldReleaseLookup(nil, { pos = pos })
            return tw
        end

        local function shown_story_screen()
            local ss = screens.StoryScreen:new{
                puzzle_id = puzzles.first().id,
                puzzle_data = { text = "HELLO world" },
                progress = make_progress(),
            }
            UIManager:show(ss)
            UIManager:_repaint()
            return ss
        end

        it("should highlight the held word in the story text, not just look it up", function()
            local ss = shown_story_screen()
            local scroll_text = find_widget(ss, function(w) return w.text_widget ~= nil end)
            local tw = scroll_text.text_widget
            local pos = { x = tw.dimen.x + 3, y = tw.dimen.y + 3 }

            -- Hold START alone, before any release: that's when a book
            -- highlights the word, so it's when this must too.
            scroll_text:onHoldStartLookup(nil, { pos = pos })
            UIManager:_repaint()

            assert.is_not_nil(tw.highlight_rects,
                "holding a story word should produce highlight rects to darken, not nil")
            assert.is_true(#tw.highlight_rects > 0,
                "holding a story word should darken at least one rect -- an empty list paints nothing")
        end)

        it("should un-highlight the held word once its lookup window closes", function()
            local ss = shown_story_screen()
            local tw = hold_story_word(ss)
            UIManager:_repaint()
            assert.is_not_nil(tw.highlight_rects, "the held word should be highlighted while its lookup is open")

            local top = UIManager._window_stack[#UIManager._window_stack].widget
            top:onClose()
            UIManager:_repaint()

            -- The clear is scheduled (DELAY_CLEAR_HIGHLIGHT_S), matching the
            -- reader's brief lag, so run the pending action rather than
            -- sleeping out the real delay.
            local pending = tw.highlight_clear_and_redraw_action
            assert.is_function(pending,
                "closing the lookup should schedule the held word's un-highlight")
            pending()
            assert.is_nil(tw.highlight_rects,
                "the held word should be un-highlighted once its lookup closes, not stay inverted forever")
        end)

        it("should cancel a pending un-highlight if the story screen closes first", function()
            local ss = shown_story_screen()
            local tw = hold_story_word(ss)
            UIManager:_repaint()

            local top = UIManager._window_stack[#UIManager._window_stack].widget
            top:onClose() -- schedules the un-highlight
            assert.is_function(tw.highlight_clear_and_redraw_action)

            -- Close/Next puzzle/Reset are all one tap away while a lookup is
            -- up, and TextBoxWidget:free() doesn't cancel this action itself --
            -- left scheduled, it would fire against a freed widget and
            -- re-render into a blitbuffer nothing will free again.
            UIManager:close(ss)
            assert.is_nil(tw.highlight_clear_and_redraw_action,
                "closing the story screen should cancel a pending un-highlight, not leave it to fire against a freed widget")
        end)
    end)

    it("should keep the letter bank's columns aligned with the grid even when a column has zero letters", function()
        local prog = make_progress()
        -- Puzzle #1 has a column (index 6) that's blank in every row, i.e.
        -- zero letters in that column's bank -- the exact case that used to
        -- collapse and misalign everything after it.
        local p = puzzles.first()
        local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
        local tile_size = ps:tileSize()
        local n_cols = engine.num_cols(ps.state.puzzle)

        local empty_col_found = false
        for c = 1, n_cols do
            if #ps.state.puzzle.letters[c] == 0 then empty_col_found = true end
        end
        assert.is_true(empty_col_found, "expected puzzle #1 to have a zero-letter column to test against")

        -- buildBankWidget() wraps the actual [margin, col1, ..., colN, margin]
        -- row in a fixed-height BottomContainer (see below), so unwrap it first.
        local bank = ps:buildBankWidget(tile_size)
        local bank_row = bank[1]
        assert.are.equal(n_cols + 2, #bank_row, "bank should have one slot per grid column plus two margins")
        for c = 1, n_cols do
            local w = bank_row[c + 1]:getSize().w
            assert.are.equal(tile_size, w, "bank column " .. c .. " should claim a full tile_size slot even if empty")
        end

        local grid = ps:buildGridWidget(tile_size)
        local first_row = grid[1]
        assert.are.equal(n_cols + 2, #first_row)
        local bank_total_w, grid_total_w = 0, 0
        for i = 1, n_cols + 2 do
            bank_total_w = bank_total_w + bank_row[i]:getSize().w
            grid_total_w = grid_total_w + first_row[i]:getSize().w
        end
        assert.are.equal(grid_total_w, bank_total_w, "bank and grid should span the exact same total width")
        assert.are.equal(bank_row[1]:getSize().w, first_row[1]:getSize().w, "left margins should match")
        assert.are.equal(bank_row[n_cols + 2]:getSize().w, first_row[n_cols + 2]:getSize().w, "right margins should match")
        assert.are.equal(bank:getSize().w, bank_row:getSize().w, "the fixed-height wrapper must report the row's exact width")
    end)

    it("should keep the bank's own height constant across a session, even as its tallest column empties out", function()
        local prog = make_progress()
        local p = puzzles.first()
        local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
        local tile_size = ps:tileSize()

        -- This is the fix for the reported bug: the grid used to creep
        -- upward over a play session because the bank's reported height
        -- shrank as its tallest column's letters got used up.
        local before = ps:buildBankWidget(tile_size)
        local before_h = before:getSize().h
        engine.action_reveal_solution(ps.state) -- uses every single bank letter
        local after = ps:buildBankWidget(tile_size)
        local after_h = after:getSize().h

        assert.are.equal(before_h, after_h, "bank height must not shrink as letters get used")
        -- And the reserved slot must actually contain the real (fully
        -- populated, i.e. tallest possible) row -- not just some constant
        -- that happens to match itself before and after.
        assert.is_true(before[1]:getSize().h <= before_h,
            "the real bank row, fully populated, must fit within the reserved slot")
    end)

    it("should pin bank letters below a just-used one to the bottom row, and shift only the ones above it down", function()
        local prog = make_progress()
        local p = puzzles.first()
        local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
        local n_cols = engine.num_cols(ps.state.puzzle)

        local col
        for c = 1, n_cols do
            if #ps.state.puzzle.letters[c] >= 3 then col = c; break end
        end
        assert.is_not_nil(col, "expected puzzle #1 to have a column with at least 3 bank letters")

        local letters = ps.state.puzzle.letters[col]
        local mid = letters[2] -- not the topmost letter, matches the reported scenario

        local target
        for _, row in ipairs(ps.state.puzzle.answer) do
            local sq = row[col]
            if sq and not sq.is_blank and not sq.value then target = sq; break end
        end
        assert.is_not_nil(target, "expected an empty square in column " .. col)

        UIManager:show(ps)
        UIManager:_repaint()

        -- content[3] is the bank (see render()): a BottomContainer wrapping
        -- the [margin, col1, ..., colN, margin] row; column `col` is at
        -- row[col + 1], whose own children are [sizing-anchor, letter, letter, ...]
        -- in the letters' original (unshuffled) order.
        local function colRow()
            return ps[1][1][3][1][col + 1]
        end

        local top_before = colRow()[2].dimen.y
        local mid_before = colRow()[3].dimen.y
        local bottom_before = colRow()[4].dimen.y
        assert.is_true(top_before < mid_before and mid_before < bottom_before)

        assert.is_true(engine.place_letter(ps.state.puzzle, target.id, mid.id, {}))
        ps:render()
        UIManager:_repaint()

        local top_after = colRow()[2].dimen.y
        local bottom_after = colRow()[3].dimen.y -- mid is gone, bottom shifted up one slot in the list
        assert.are.equal(mid_before, top_after,
            "the letter above the used one should drop down to fill its slot")
        assert.are.equal(bottom_before, bottom_after,
            "the letter below the used one must stay pinned to the bottom row")

        -- Clearing it must restore everyone to their original position.
        assert.is_true(engine.clear_square(ps.state.puzzle, target.id, {}))
        ps:render()
        UIManager:_repaint()

        assert.are.equal(top_before, colRow()[2].dimen.y)
        assert.are.equal(mid_before, colRow()[3].dimen.y)
        assert.are.equal(bottom_before, colRow()[4].dimen.y)
    end)

    it("should show wrap arrows in the row margin, not merged into a letter tile", function()
        local prog = make_progress()
        local p = puzzles.first() -- known to contain multi-row wraps
        local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
        local tile_size = ps:tileSize()
        local grid = ps:buildGridWidget(tile_size)

        local any_wrap_found = false
        for r, row in ipairs(ps.state.puzzle.answer) do
            local widget_row = grid[r]
            local first_sq, last_sq = row[1], row[#row]
            if first_sq and not first_sq.is_blank and first_sq.wrap_direction == "left" then
                any_wrap_found = true
                -- The margin slot (index 1) carries the arrow; the actual
                -- first square (index 2) must still show only its letter.
                local square_widget = widget_row[2]
                assert.is_not_nil(square_widget.text)
                assert.is_nil(square_widget.text:find("[<>]"), "square text must not contain an arrow glyph")
                assert.are.equal("\u{2039}", widget_row[1][1].text, "left wrap should show a leftwards chevron glyph")
            end
            if last_sq and not last_sq.is_blank and last_sq.wrap_direction == "right" then
                any_wrap_found = true
                local square_widget = widget_row[#widget_row - 1]
                assert.is_not_nil(square_widget.text)
                assert.is_nil(square_widget.text:find("[<>]"), "square text must not contain an arrow glyph")
                assert.are.equal("\u{203A}", widget_row[#widget_row][1].text, "right wrap should show a rightwards chevron glyph")
            end
        end
        assert.is_true(any_wrap_found, "expected puzzle #1 to contain at least one row wrap")
    end)

    it("should not change any row's height when selection moves to a different row", function()
        local prog = make_progress()
        local p = puzzles.first()
        local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
        local tile_size = ps:tileSize()

        local function row_heights()
            local grid = ps:buildGridWidget(tile_size)
            local heights = {}
            for i, row in ipairs(grid) do heights[i] = row:getSize().h end
            return heights, grid:getSize()
        end

        -- Selection currently defaults to a square in row 1.
        assert.are.equal(1, engine.find_square(ps.state.puzzle, ps.state.selection.id).row)
        local heights1, total1 = row_heights()

        -- Move selection to a square in row 2.
        local target
        for _, row in ipairs(ps.state.puzzle.answer) do
            if row[1].row == 2 then
                for _, sq in ipairs(row) do
                    if not sq.is_blank then target = sq; break end
                end
            end
        end
        assert.is_not_nil(target)
        ps.state.selection = { id = target.id, type = "square" }

        local heights2, total2 = row_heights()

        print("row heights (selection in row 1): " .. table.concat(heights1, ", "))
        print("row heights (selection in row 2): " .. table.concat(heights2, ", "))
        print("grid total (row1 sel): " .. total1.w .. "x" .. total1.h)
        print("grid total (row2 sel): " .. total2.w .. "x" .. total2.h)

        for i = 1, #heights1 do
            assert.are.equal(heights1[i], heights2[i], "row " .. i .. " height changed when selection moved rows")
        end
        assert.are.equal(total1.h, total2.h, "grid total height changed when selection moved rows")

        -- Same square (elsewhere, unselected both times) should report an
        -- identical size in both selection states.
        local unrelated_sq = ps.state.puzzle.answer[1][2]
        local size_before = ps:buildSquareWidget(unrelated_sq, tile_size):getSize()
        ps.state.selection = { id = ps.state.puzzle.answer[1][1].id, type = "square" }
        local size_after = ps:buildSquareWidget(unrelated_sq, tile_size):getSize()
        print("unrelated square size: " .. size_before.w .. "x" .. size_before.h ..
              " vs " .. size_after.w .. "x" .. size_after.h)
        assert.are.same(size_before, size_after)
    end)

    it("should construct, paint, and reveal-solve every puzzle in both volumes without crashing", function()
        os.remove("/tmp/dailyspell_spec_settings_sweep.lua")
        os.remove("/tmp/dailyspell_spec_settings_sweep.lua.old")
        for _, archive in ipairs({ puzzles, puzzles_tiobe }) do
          for _, p in ipairs(archive.all) do
            local prog = ProgressModule.new(require("luasettings"):open("/tmp/dailyspell_spec_settings_sweep.lua"), archive, "x_")
            local ps = screens.PuzzleScreen:new{ puzzle_id = p.id, progress = prog }
            UIManager:show(ps)
            UIManager:_repaint()
            engine.action_reveal_solution(ps.state)
            local filled, solved = engine.check_status(ps.state.puzzle)
            assert.is_true(filled and solved, p.id .. " should be fully solved by reveal_solution")
            ps:afterAction() -- re-renders ps with the completed grid
            UIManager:_repaint()

            local view_story_btn = find_widget(ps, function(w) return w.text == "View story" and w.callback end)
            assert.is_not_nil(view_story_btn, p.id .. ": expected a 'View story' button on the completed grid")
            real_tap_on(view_story_btn) -- exercises the StoryScreen (text/notes) for every puzzle, as before
            UIManager:_repaint()
          end
        end
    end)
end)

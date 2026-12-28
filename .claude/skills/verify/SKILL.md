---
name: verify
description: Check that a Reagent Tracker change works. Use after editing the addon, before calling a change done.
---

# Verify Reagent Tracker

## What a machine can test

Run `bash scripts/check.sh`. It syntax-checks every addon file, then runs the test suite.
`Data.lua` and `Logic.lua` are pure Lua, so the tests load them the way WoW does.

To see the lines a player would get, write a small case in `tests/test_logic_*.lua` that passes a
snapshot into the logic and compares the lines that come back. Copy the shape of a test already there.

## What a machine cannot test

`Core.lua` is only syntax-checked. It is the only file that calls WoW, and nothing outside the game
can run it. That covers drawing the text, dragging, the right-click menu, saved settings, and
updates during combat.

If `Core.lua` changed, say "not tested in game" and ask Brian to:

1. Run `make install` once on the computer that has the game, then type `/reload` in game.
2. Check that the text shows, moves when dragged, and opens the menu on right-click.
3. Turn one item off, `/reload`, and check that it stays off.
4. Run `/rrt check` and paste any `MISMATCH` line. Do this for `Data.lua` changes too.

Never run `make release`. Only Brian does that.

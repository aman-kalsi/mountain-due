# The Mountain's Due

LÖVE 11.x game, Lua 5.1 / LuaJIT. Current scope: MILESTONE_2.md (it replaces Milestone 1's
build steps 2-4 and window size; Milestone 1's codebase rules, tick timing and tie rule still apply).

## Workflow

- Build MILESTONE_2.md one part at a time. After each part: run the tests, say what to try, stop.
- **Do not commit.** The user reviews and commits each part themselves.
- User decisions that override MILESTONE_2.md:
  - No History screen or saved history (title is just New dive / Quit). Skip Part 5's history and "Replay seed from history".
  - Rooms are larger than 9x7 (the test room is 13x9); the board fits any room size into its area.
  - Hits are shown on the board: floating "-N" / "miss" / "dead" over whoever was hit, plus a tile flash.
  - Every enemy moves 1 tile per tick (moveCost = 1 in data/enemies.lua), not 2-3 as in the milestone table.
  - No Help button in the top bar (`?` and the pause menu still open controls).
  - No "Next" timeline bar under the room; intent labels over enemies show what comes next.
  - The log leaves out routine movement (steps, waits, enemy moves); it keeps hits, misses, kills and other events.
  - No full floor map overlay; the minimap (bottom right) is the only map.
  - Levelling up is wanted later (not designed yet); don't build it until the user asks.
  - Enemies stay in their own room (as Part 3 says); the user asked and this stays unless they decide otherwise.

## Run and test

- Play: `love .`
- Test: `luajit tests/run.lua` (from the repo root; exits non-zero on failure)
- UI smoke test: `luajit tests/ui_smoke.lua` (stubs `love`, drives every screen with random input)
- Purity check: `grep -rnE "love\.|math\.random" rules data` must print nothing

## Rules of the codebase

1. Nothing in `rules/` or `data/` may reference `love`.
2. The UI never changes game state directly. It calls `game.apply(state, action)`, which returns `ok, events`. An illegal action returns `false` and costs no ticks.
3. The same seed and same actions always give the same result. Never use `math.random`. `rules/rng.lua` is a Park-Miller generator (multiply by 16807, mod 2147483647) whose state is stored in the game state.
4. Never iterate with `pairs` where order affects the outcome. Keep actors in an array.

Also:
- Every tunable number lives in `data/`: `balance.lua` (player, costs, food, combos, floor layout, line-ups per floor, dive clock/marks, presets, test room), `weapons.lua`, `enemies.lua` (adding an enemy there needs no code), `stations.lua`, `display.lua` (window and UI timing).
- Rules: `rules/game.lua` (state + actions, works on the current room), `rules/room.lua` (per-room map queries), `rules/floor.lua` (seeded floor generation), `rules/enemy.lua`, `rules/rng.lua`.
- `game.new(seed, {floors, preset})` is a dive (`state.phase`: floor / cleared / ended; `state.dive` holds depth, clock, marks); `game.newRoom(seed, opts)` is a single test room used by most rule tests.
- UI lives in `ui/`: `screens.lua` (manager), `screens/*.lua` (title, setup, dive), `view.lua` (1280x720 virtual resolution, letterboxed), `widgets.lua` (fonts, colours, buttons).
- Every action must be usable by key and by mouse; unavailable actions are greyed out with the reason from `game.describe`.
- Lua 5.1 only: no `//`, `&`, `|`, `<const>`, `goto`. No `love` APIs newer than 11.3.
- No third-party libraries and no sound files. Images: only Kenney's Tiny Dungeon (CC0, user decision),
  kept in `assets/kenney_tiny-dungeon/` with its License.txt. Sprite indices live in `data/sprites.lua` and in
  each enemy/station/weapon's `sprite` field; `ui/sprites.lua` draws them (falls back to letters).

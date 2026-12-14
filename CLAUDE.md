# The Mountain's Due

LÖVE 11.x game, Lua 5.1 / LuaJIT. See MILESTONE_1.md for the current scope.

## Run and test

- Play: `love .`
- Test: `luajit tests/run.lua` (from the repo root; exits non-zero on failure)
- Purity check: `grep -rnE "love\.|math\.random" rules data` must print nothing

## Rules of the codebase

1. Nothing in `rules/` or `data/` may reference `love`.
2. The UI never changes game state directly. It calls `game.apply(state, action)`, which returns `ok, events`. An illegal action returns `false` and costs no ticks.
3. The same seed and same actions always give the same result. Never use `math.random`. `rules/rng.lua` is a Park-Miller generator (multiply by 16807, mod 2147483647) whose state is stored in the game state.
4. Never iterate with `pairs` where order affects the outcome. Keep actors in an array.

Also:
- Every balance number lives in `data/balance.lua`.
- Lua 5.1 only: no `//`, `&`, `|`, `<const>`, `goto`. No `love` APIs newer than 11.3.
- No third-party libraries, no image or sound files.

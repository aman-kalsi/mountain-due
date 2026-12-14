# The Mountain's Due: Milestone 1

## Instructions for Claude Code

Build a tiny playable combat room in LÖVE (love2d) to test one question:
**is it fun when time only moves as you act?**

Read this whole file, propose a short plan, then implement it in the steps under "Build order".
Stop after each step, run the checks and tell me how to try it. Do not build anything from "Later milestones".

## Environment

- WSL (Ubuntu), LÖVE 11.x from apt, LuaJIT for tests.
- Code must run on Lua 5.1 / LuaJIT. Use no 5.3+ features (`//`, `&`, `|`, `<const>`) and no `love` APIs newer than 11.3.
- No third-party libraries and no image or sound files. Draw with rectangles, letters and the default font.

## Layout

```
main.lua          LÖVE callbacks only; wires input -> rules -> render
conf.lua          window 960x640, title "The Mountain's Due"
data/balance.lua  every number in this file, nothing hardcoded elsewhere
rules/game.lua    state and actions, pure Lua
rules/rng.lua     seeded generator, pure Lua
ui/render.lua     drawing
ui/input.lua      keys and mouse -> actions
tests/run.lua     `luajit tests/run.lua`, no framework
CLAUDE.md         the rules under "Rules of the codebase" plus how to run and test
.gitignore
```

## Rules of the codebase

1. Nothing in `rules/` or `data/` may reference `love`.
2. The UI never changes game state directly. It calls `game.apply(state, action)`, which returns `ok, events`. An illegal action returns `false` and costs no ticks.
3. The same seed and same actions always give the same result. Never use `math.random`. Write `rng.lua` as a Park-Miller generator (multiply by 16807, mod 2147483647) with its state stored in the game state.
4. Never iterate with `pairs` where order affects the outcome. Keep actors in an array.

## Game rules

### Room
9 wide x 7 tall floor, surrounded by walls, with 2 one-tile pillars. Movement is up, down, left, right only. "Adjacent" means exactly one of those four tiles.

### Time
- The game keeps a tick counter. Each actor has `readyAt`, the tick when it next acts.
- A player action takes effect **immediately**, then sets `readyAt = now + cost`.
- After a player action, advance time and resolve every enemy whose `readyAt <= player.readyAt`, in `readyAt` order. **On a tie, enemies go before the player.** Equal enemies resolve in array order.
- Stop immediately if the player dies.

### Player
20 health. Starts with 2 cooked fish.

| Action | Ticks | Effect |
|---|---|---|
| Step | 1 | Move one tile into empty floor |
| Stab | 4 | 3 damage to an adjacent rat (moving into a rat does this) |
| Eat | 3 | Heal 8, up to max. Illegal with no fish or at full health |
| Wait | 1 | Nothing |
| Look | 0 | UI only, never changes state |

### Rats (2 of them)
9 health. Spawn on random floor tiles at least 4 steps from the player, from the seed.
Each rat always has a visible **intent** that resolves at its `readyAt`:

- `step` (2 ticks): move one tile toward the player.
- `bite` (5 ticks): deal 4 damage if the player is adjacent when it resolves. Otherwise it misses.

When an intent resolves, perform it, then declare the next one: `bite` if now adjacent, else `step`.
A `step` intent that resolves while already adjacent moves nowhere and just declares `bite`.
For stepping, try the axis with the larger distance first (horizontal on a tie), then the other axis if it also gets closer. If both are blocked, stay.

This allows the key trick: **stab (4) then step (1)** gets you out just before a 5-tick bite lands. A test must prove it.

### End
Win when both rats are dead. Lose at 0 health. Show ticks used, damage taken and the seed. `R` replays the same seed, `N` starts a new one.

## Screen

- **Grid:** large tiles. `@` for you, `r` for rats, grey walls.
- **Each rat:** above it, show intent and ticks left, such as `bite 3`. Tiles threatened by a pending bite get a red outline.
- **Timeline:** a strip showing who acts next and in how many ticks.
- **Side panel:** your health, fish, current tick, and a "Looking at" box (mouse hover, or `Tab` to cycle rats) with health, intent and ticks left.
- **Log:** last 6 events in plain sentences.
- **Controls line:** always visible. Arrows or WASD move and attack, `E` eat, `Space` wait, `Tab` look.
- Show the action cost on screen before the player needs to guess it.

Keep it static. No animation in this milestone, apart from a brief red flash when you are hit.

## Build order

1. `rules/`, `data/` and tests, with no graphics.
2. Grid, movement and input.
3. Intents, timeline, look panel and log.
4. Win, lose, restart and a README with run commands.

Commit after each step.

## Done when

- `luajit tests/run.lua` passes, covering: tick costs, tie order, illegal actions, eating, a missed bite after stab then step, win, loss, and same seed giving the same result.
- A test bot plays 1,000 games with random legal actions, capped at 500 actions each, with no errors.
- `grep -rnE "love\.|math\.random" rules data` finds nothing.
- `love .` opens and a full game can be won and lost using only the keyboard.

## Later milestones (do not build yet)

| Milestone | Adds | Question it answers |
|---|---|---|
| 2 | Hammer, spear, one ability each, a second enemy type | Do weapons feel different? |
| 3 | Item tags, 3 combos, mining and cooking in the room | Do players try combos on purpose? |
| 4 | Several rooms, stairway guard, collectors' clock, 5 floor taxes, marks | Are the tradeoffs interesting? |
| 5 | 3-floor dive, perks, death receipt | Do testers start another run? |
| 6 | Town, skill levels, debt ledger, story | Do players want to come back? |

Milestone 5 is the playtest checkpoint at the end of February 2027.

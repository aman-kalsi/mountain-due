# The Mountain's Due: Milestone 2, a playable dive

## Instructions for Claude Code

Turn the current code into a small but complete game: set up a dive, explore floors, fight, gather, craft, and see how far you got.

- Build **one part at a time**, in order. After each part, run the tests, tell me what to try, and stop.
- Before Part 1, read the existing code and `MILESTONE_1.md`. This file replaces its build steps 2-4 and its window size. Its "Rules of the codebase", tick timing and tie rule still apply. Where this file differs, this file wins.
- Do not commit. I review and commit each part myself. Update `CLAUDE.md` to say so.
- No story, town, or image or sound files yet. Shapes, letters and the default font.
- Put every number in `data/` so I can tune it. All numbers below are starting guesses.
- Keep rules in pure Lua (LuaJIT), UI in `ui/`. New rules need tests.

---

## Part 1: Screens and a readable interface

**Goal:** one room I can play comfortably.

- Window 1280x720, resizable, scaled to keep its shape.
- A simple screen manager: `title` (New dive, History, Quit) and `dive`.
- Temporary: New dive opens the two-rat room from Milestone 1.

Dive screen layout:

| Area | Contents |
|---|---|
| Top bar | Floor, tick count, marks (placeholders for now) |
| Left, large | The room, 9x7 tiles |
| Right panel | Health bar, inventory, "Looking at" box, available actions with tick costs |
| Bottom | "Next" timeline, then the last 5 log lines |

- Every action is usable by key and by mouse button. Unavailable actions are greyed out with the reason.
- Hover or `Tab` to look: name, health, intent, damage, ticks left. Costs no ticks.
- Pending attacks outline the threatened tiles in red.
- `?` opens a controls overlay. `Esc` pauses (resume, quit to title).
- Controls: arrows/WASD move and attack, `E` eat, `C` use what is next to you, `F` weapon ability, `1`-`3` swap weapon, `Space` wait.

**Done when:** I can win and lose the room by keyboard or mouse, and always see what happens next.

---

## Part 2: Weapons and enemies

**Goal:** weapons that feel different. For testing, a key in the pause menu switches weapon.

| Weapon | Attack | Ability (`F`, 12-tick cooldown) |
|---|---|---|
| Fists | 1 damage, 3 ticks | None |
| Dagger | 3 damage, 4 ticks | Twin stab: two hits of 3, 6 ticks |
| Spear | 3 damage, 5 ticks, reaches 2 tiles in a line, only 1 damage when adjacent | Shove: 3 damage, push 1 tile, 6 ticks |
| Hammer | 5 damage, 6 ticks | Stun: 4 damage, delay the enemy 5 ticks, 8 ticks |

Armor reduces each hit by that amount, minimum 1.

| Enemy | Health | Armor | Move | Attack |
|---|---|---|---|---|
| Rat | 9 | 0 | 2 ticks | Bite 4, 5-tick warning, adjacent |
| Beetle | 14 | 1 | 3 ticks | Crush 6, 6-tick warning, adjacent |
| Imp | 8 | 0 | 2 ticks | Throw 3, 6-tick warning, straight line up to 4 |
| Stair guard | 30 | 1 | 3 ticks | Slam 9, 8-tick warning, all 8 surrounding tiles |

- A thrown attack targets the tiles shown when declared, so moving dodges it. Walls block it.
- A stunned enemy keeps its intent but resolves it later.
- Enemy definitions are data: adding one should not need new UI code.

**Done when:** tests cover armor, spear range, push blocked by walls, stun delay and dodging each attack.

---

## Part 3: A floor

**Goal:** a floor to explore, where I start with nothing and make my gear.

### Layout
- 7 rooms on a 3x3 grid, all connected, generated from the seed. Doors sit mid-wall. Stepping through costs 1 tick.
- Room types: entrance, 2 fight rooms, ore room, fishing pool, campfire, stairway. The stairway is the farthest from the entrance.
- Only the current room's enemies act. Cleared enemies stay dead. On re-entry, living enemies declare a fresh intent.
- Enemies never spawn within 3 steps of a door.
- A minimap shows the current room, visited rooms, cleared rooms and the stairway once seen.

### Gathering and crafting (`C` while adjacent)

| Station | Where | Action | Ticks |
|---|---|---|---|
| Ore vein (3 uses) | Entrance, ore room | Mine 1 ore | 5 |
| Anvil | Entrance, ore room | Dagger (2 ore), spear (3), hammer (4) | 6 |
| Fishing spot (3 uses) | Fishing pool | Catch 1 raw fish | 4 |
| Campfire | Campfire room | Cook 1 fish | 4 |
| Campfire | Campfire room | Heat weapon: next 3 hits are Fire | 3 |

- You start with fists and no food. Raw fish heals 3, cooked heals 8, eating costs 3.
- Crafted weapons stay for the whole dive. Swapping costs 2 ticks.
- The entrance vein holds at least 2 ore, so a dagger is always possible.

### Two combos
- **Dust fire:** mining leaves Dust on nearby floor tiles. A Fire hit on someone standing in Dust does 5 damage to everyone in that patch, including you, then clears it.
- **Wet:** pushing an enemy into shallow water makes its moves take 2 extra ticks for 20 ticks.

### Clearing the floor
Defeat the stair guard, then use the stairs. Every other room is optional. That is the tradeoff: more gear and marks against the clock.

**Done when:** across 1,000 seeds every station and the stairway are reachable, and I can craft, cook, beat the guard and reach the stairs.

---

## Part 4: The dive

**Goal:** start a run, go deeper, end it.

- **Dive setup screen:** seed (random or typed), length (3 floors, or 5), skill preset. Presets stand in for the future town: *Novice* (no bonus) or *Trained* (mining, cooking and fishing take 1 tick less; anvil takes 2 less).
- State has a phase: `tax`, `floor`, `cleared`, `ended`. The UI follows it. (`tax` does nothing until Part 5.)
- **Clock:** 180 ticks on floor 1, 20 fewer per floor. After it runs out, lose 2 health and 5 floor marks every 10 ticks. Warn at 30 ticks.
- **Deeper floors:** enemy health and damage rise 20% per floor. Floor 2 adds beetles, floor 3 adds imps.
- **Floor cleared screen:** ticks, kills, marks, damage taken, then "Go deeper" or "Leave".
- **Marks:** rat 10, beetle or imp 20, guard 60, floor clear 100. Clearing a floor banks them. Dying loses only the current floor's marks.
- Health, inventory and weapons carry between floors. Heal 10 when descending.

**Done when:** I can complete a 3-floor dive, leave early, or die, and each shows an end screen.

---

## Part 5: Rewards and progress

**Goal:** a reason to make choices and to play again.

- **Perks:** after each floor, pick 1 of 3 from: +8 max health; dagger hits 1 tick faster; cooked fish heals 4 more; stun lasts 3 ticks longer; fire hits last 5 instead of 3; ore veins give 2 ore.
- **Floor taxes:** before each floor, one random offer to accept or decline:

| Tax | Cost | Bonus |
|---|---|---|
| Footstep | Each step costs 1 floor mark | Attacks 1 tick faster |
| Luxury dining | Eating takes 2 more ticks | Food heals double |
| Fire permit | Dust fire hurts you double | Fire does double damage to enemies |
| Overtime | 40 fewer ticks on the clock | All marks +50% |

- Floor marks never go below 0.
- **Progress bar:** floor pips, clock, floor marks (at risk) and banked marks (safe), shown differently.
- **End receipt:** result, what killed you, floors cleared, ticks, marks earned and lost, taxes accepted, perks, seed.
- **History:** the last 20 dives and your best (deepest floor, then most marks), saved with `love.filesystem`. A corrupt or missing file must not crash. "Replay seed" button.

**Done when:** perks and taxes visibly change play, and history survives a restart.

---

## Part 6: Make it feel like a game

**Goal:** every action has a visible response. UI only; no rule changes.

- Tiles and actors slide between positions (about 0.08 s). Input during an animation is queued, one deep.
- Floating damage and mark numbers. Flash on hit, a small screen shake on heavy hits, a ring for Dust fire.
- Enemies show a filling warning bar as their attack gets closer.
- Big banners: "Floor cleared", "Dagger forged", "Collectors are here".
- A consistent palette, with distinct shapes for each enemy, not colour alone.
- Hints on the first floor only, one at a time: move, mine, craft, look, stab then step.
- Pause menu toggle to turn off shake and flash.

**Done when:** I can tell what happened without reading the log.

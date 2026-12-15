-- Run from the repo root:  luajit tests/run.lua
package.path = "./?.lua;" .. package.path

local balance = require("data.balance")
local enemyDefs = require("data.enemies")
local weapons = require("data.weapons")
local rng = require("rules.rng")
local game = require("rules.game")

local passed, failed = 0, 0

local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print("  ok    " .. name)
  else
    failed = failed + 1
    print("  FAIL  " .. name .. "\n        " .. tostring(err))
  end
end

local function eq(actual, expected, msg)
  if actual ~= expected then
    error((msg or "values differ") .. ": expected " .. tostring(expected)
      .. ", got " .. tostring(actual), 2)
  end
end

local function truthy(v, msg)
  if not v then error(msg or "expected truthy value", 2) end
end

-- Deterministic serialisation (sorted keys) for comparing whole states.
local function dump(v)
  local t = type(v)
  if t ~= "table" then return tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local parts = {}
  for i = 1, #keys do
    parts[#parts + 1] = tostring(keys[i]) .. "=" .. dump(v[keys[i]])
  end
  return "{" .. table.concat(parts, ",") .. "}"
end

-- A state with the player at (px, py) holding `weapon` (default dagger), and enemies
-- placed exactly. `list` is an array of {x, y, kind}; kind defaults to "rat".
-- All intents are declared at tick 0.
local function setup(px, py, list, weapon)
  local s = game.newRoom(1)
  s.player.x, s.player.y = px, py
  s.player.weapon = weapon or "dagger"
  local rm = game.room(s)
  rm.enemies = {}
  for i = 1, #list do
    rm.enemies[i] = game.makeEnemy(list[i][3] or "rat", i, list[i][1], list[i][2])
  end
  for i = 1, #rm.enemies do game.declareIntent(s, rm.enemies[i], 0) end
  return s
end

local function move(dir) return { type = "move", dir = dir } end
local function ability(dir) return { type = "ability", dir = dir } end
local WAIT, EAT = { type = "wait" }, { type = "eat" }
local RAT = enemyDefs.rat

local function hasEvent(events, typ)
  for i = 1, #events do if events[i].type == typ then return events[i] end end
  return nil
end

local function countEvents(events, typ)
  local n = 0
  for i = 1, #events do if events[i].type == typ then n = n + 1 end end
  return n
end

-- Wait until the given tick (or the game ends); returns all events seen.
local function waitUntil(s, tick)
  local all = {}
  while s.tick < tick and not s.over do
    local _, ev = game.apply(s, WAIT)
    for i = 1, #ev do all[#all + 1] = ev[i] end
  end
  return all
end

print("rng")

test("Park-Miller known sequence from seed 1", function()
  local r = rng.new(1)
  eq(rng.next(r), 16807)
  eq(rng.next(r), 282475249)
  eq(rng.next(r), 1622650073)
end)

test("10,000th value from seed 1 is 1043618065", function()
  local r = rng.new(1)
  local v
  for _ = 1, 10000 do v = rng.next(r) end
  eq(v, 1043618065)
end)

test("rng.int stays in range", function()
  local r = rng.new(42)
  for _ = 1, 1000 do
    local v = rng.int(r, 3, 7)
    truthy(v >= 3 and v <= 7 and v == math.floor(v), "out of range: " .. v)
  end
end)

print("setup")

test("every encounter spawns its enemies far enough away, on distinct floor tiles", function()
  for ei = 1, #balance.encounters do
    local kinds = balance.encounters[ei].enemies
    for seed = 1, 100 do
      local s = game.newRoom(seed, { enemies = kinds })
      eq(#game.enemies(s), #kinds)
      local dist = game.distances(s, s.player.x, s.player.y)
      for i = 1, #game.enemies(s) do
        local e = game.enemies(s)[i]
        eq(e.kind, kinds[i])
        truthy(not game.isWall(s, e.x, e.y), "enemy in wall")
        truthy(dist[e.y][e.x] >= balance.spawnDistance, "enemy too close, seed " .. seed)
        -- Ranged enemies may already be lined up with you; everyone else starts moving.
        if enemyDefs[e.kind].attack.shape ~= "line" then
          eq(e.intent, "step")
          eq(e.readyAt, enemyDefs[e.kind].moveCost)
        end
        for j = i + 1, #game.enemies(s) do
          truthy(e.x ~= game.enemies(s)[j].x or e.y ~= game.enemies(s)[j].y, "enemies share a tile")
        end
      end
    end
  end
end)

test("a dive starts with fists, no food, full health, in the entrance", function()
  local s = game.new(3)
  eq(s.player.health, balance.player.maxHealth)
  eq(s.player.cookedFish, 0); eq(s.player.rawFish, 0); eq(s.player.ore, 0)
  eq(s.player.weapon, "fists"); eq(s.player.weapons[1], nil)
  eq(s.roomId, s.floor.entrance); eq(game.room(s).kind, "entrance")
end)

test("the test room uses its own loadout", function()
  local s = game.newRoom(3)
  eq(s.player.cookedFish, balance.testRoom.cookedFish)
  for i = 1, #balance.testRoom.weapons do eq(s.player.weapons[i], balance.testRoom.weapons[i]) end
  eq(s.player.weapon, balance.testRoom.weapons[1])
end)

test("enemy names are numbered only when there is more than one of a kind", function()
  local s = game.newRoom(1, { enemies = { "rat", "rat", "imp" } })
  eq(game.enemies(s)[1].name, "rat 1"); eq(game.enemies(s)[2].name, "rat 2"); eq(game.enemies(s)[3].name, "imp")
end)

print("tick costs")

test("step costs 1, wait costs 1", function()
  local s = setup(5, 4, { { 1, 1 } })
  game.enemies(s)[1].readyAt = 100
  truthy(game.apply(s, move("left")))
  eq(s.player.x, 4); eq(s.tick, 1); eq(s.player.readyAt, 1)
  game.apply(s, WAIT)
  eq(s.tick, 2)
end)

test("dagger attack costs 4 and deals 3", function()
  local s = setup(5, 4, { { 6, 4 } })
  local ok, events = game.apply(s, move("right"))
  truthy(ok)
  truthy(hasEvent(events, "attack"))
  eq(game.enemies(s)[1].health, RAT.health - 3)
  eq(s.player.x, 5, "attacking does not move you")
  eq(s.tick, 4)
end)

test("eat costs 3 and heals 8", function()
  local s = setup(5, 4, { { 1, 1 } })
  game.enemies(s)[1].readyAt = 100
  s.player.health = 10
  truthy(game.apply(s, EAT))
  eq(s.player.health, 18); eq(s.player.cookedFish, 1); eq(s.tick, 3)
end)

test("describe reports kind, cost and damage without changing state", function()
  local s = setup(5, 4, { { 6, 4 } })
  local before = dump(s)
  local k, c, d = game.describe(s, move("right"))
  eq(k, "attack"); eq(c, 4); eq(d.damage, 3); eq(d.target, game.enemies(s)[1])
  k, c = game.describe(s, move("left"))
  eq(k, "step"); eq(c, 1)
  eq(dump(s), before)
end)

test("enemies move one tile per tick", function()
  local s = setup(7, 5, { { 1, 5 } })
  eq(game.enemies(s)[1].intent, "step"); eq(game.enemies(s)[1].readyAt, 1)
  game.apply(s, WAIT) -- tick 1
  eq(game.enemies(s)[1].x, 2)
  game.apply(s, WAIT) -- tick 2
  eq(game.enemies(s)[1].x, 3)
  eq(game.enemies(s)[1].readyAt, 3)
end)

test("enemy takes the larger axis first, horizontal on a tie", function()
  local s = setup(5, 4, { { 3, 1 } }) -- dx=2, dy=3: vertical first
  game.apply(s, WAIT)
  eq(game.enemies(s)[1].x, 3); eq(game.enemies(s)[1].y, 2)
  local t = setup(6, 6, { { 4, 4 } }) -- dx=2, dy=2: horizontal first
  game.apply(t, WAIT)
  eq(game.enemies(t)[1].x, 5); eq(game.enemies(t)[1].y, 4)
end)

test("enemy falls back to the other axis when blocked by a pillar", function()
  local s = setup(4, 5, { { 3, 2 } }) -- vertical first, (3,3) is a pillar, so go right
  game.apply(s, WAIT)
  eq(game.enemies(s)[1].x, 4); eq(game.enemies(s)[1].y, 2)
end)

test("enemy stays put when both closing moves are blocked", function()
  -- rat 1 at (2,3): right is the pillar (3,3), down is rat 2 at (2,4)
  local s = setup(4, 4, { { 2, 3 }, { 2, 4 } })
  game.enemies(s)[2].readyAt = 100
  local _, events = game.apply(s, WAIT)
  eq(game.enemies(s)[1].x, 2); eq(game.enemies(s)[1].y, 3)
  truthy(hasEvent(events, "enemyBlocked"))
end)

test("a step that resolves while already in reach stays put and declares the attack", function()
  local s = setup(5, 4, { { 6, 4 } })
  game.enemies(s)[1].intent, game.enemies(s)[1].readyAt = "step", 1
  game.apply(s, WAIT)
  eq(game.enemies(s)[1].x, 6)
  eq(game.enemies(s)[1].intent, "attack")
  eq(game.enemies(s)[1].readyAt, 1 + RAT.attack.warning)
end)

print("tie order")

test("on a tie, the enemy resolves before the player acts", function()
  local s = setup(5, 4, { { 6, 4 } })
  eq(game.enemies(s)[1].intent, "attack"); eq(game.enemies(s)[1].readyAt, 5)
  game.apply(s, move("right")) -- dagger attack, ready at 4
  eq(s.player.health, 20)
  local _, events = game.apply(s, WAIT) -- ready at 5 == bite
  truthy(hasEvent(events, "hit"), "bite should land at the tied tick")
  eq(s.player.health, 20 - RAT.attack.damage)
  eq(s.tick, 5)
end)

test("tied enemies resolve in array order", function()
  local s = setup(5, 4, { { 5, 1 }, { 5, 8 } })
  local _, events = game.apply(s, WAIT)
  local order = {}
  for i = 1, #events do if events[i].enemy then order[#order + 1] = events[i].enemy end end
  eq(order[1], 1); eq(order[2], 2)
end)

test("timeline lists enemies before the player on a tie", function()
  local s = setup(5, 4, { { 1, 1 } })
  game.enemies(s)[1].readyAt = 0
  local tl = game.timeline(s)
  eq(tl[1].who, "rat 1"); eq(tl[2].who, "you")
end)

print("illegal actions")

test("walking into a wall or pillar is illegal and costs nothing", function()
  local s = setup(1, 1, { { 9, 7 } })
  local before = dump(s)
  local ok, reason = game.apply(s, move("up"))
  eq(ok, false); truthy(type(reason) == "string")
  eq((game.apply(s, move("left"))), false)
  eq(dump(s), before)
  local t = setup(3, 4, { { 9, 7 } })
  eq((game.apply(t, move("up"))), false) -- pillar at (3,3)
end)

test("eating with no fish or at full health is illegal", function()
  local s = setup(5, 4, { { 1, 1 } })
  local before = dump(s)
  eq((game.apply(s, EAT)), false, "full health")
  eq(dump(s), before)
  s.player.health, s.player.cookedFish = 10, 0
  before = dump(s)
  eq((game.apply(s, EAT)), false, "no food")
  eq(dump(s), before)
end)

test("unknown actions are illegal", function()
  local s = setup(5, 4, { { 1, 1 } })
  eq((game.apply(s, { type = "fly" })), false)
  eq((game.apply(s, move("north"))), false)
  eq((game.apply(s, nil)), false)
  eq(s.tick, 0)
end)

test("actions after the game ends are illegal", function()
  local s = setup(5, 4, { { 6, 4 } })
  s.over = "won"
  eq((game.apply(s, WAIT)), false)
end)

test("use is refused with a reason until stations exist", function()
  local s = setup(5, 4, { { 6, 4 } })
  local ok, reason = game.apply(s, { type = "use" })
  eq(ok, false); truthy(#reason > 0)
end)

test("illegal swaps and abilities give a reason and cost nothing", function()
  local s = setup(5, 4, { { 1, 1 } })
  local before = dump(s)
  local cases = {
    { type = "swap", slot = 1 },        -- already holding the dagger
    { type = "swap", slot = 4 },        -- empty slot
    ability("right"),                    -- nothing there
    { type = "ability" },                -- nothing in reach anywhere
  }
  for i = 1, #cases do
    local ok, reason = game.apply(s, cases[i])
    eq(ok, false, "case " .. i)
    truthy(type(reason) == "string" and #reason > 0, "missing reason, case " .. i)
  end
  local f = setup(5, 4, { { 6, 4 } }, "fists")
  eq((game.apply(f, ability("right"))), false, "fists have no ability")
  eq(dump(s), before)
end)

print("hit events")

test("hit events say who was hit, where, and for how much", function()
  local s = setup(5, 4, { { 6, 4 } })
  local _, events = game.apply(s, move("right"))
  local e = hasEvent(events, "attack")
  eq(e.target, "enemy"); eq(e.x, 6); eq(e.y, 4); eq(e.damage, 3)
  _, events = game.apply(s, WAIT)
  e = hasEvent(events, "hit")
  eq(e.target, "player"); eq(e.x, 5); eq(e.y, 4); eq(e.damage, RAT.attack.damage)
  local t = setup(5, 4, { { 6, 4 } })
  game.apply(t, move("right"))
  _, events = game.apply(t, move("left"))
  e = hasEvent(events, "miss")
  eq(e.target, "player"); eq(e.x, 4); eq(e.y, 4)
end)

print("look")

test("intentInfo reports name, damage and ticks left", function()
  local s = setup(5, 4, { { 6, 4 }, { 1, 1 } })
  local a = game.intentInfo(s, game.enemies(s)[1])
  eq(a.name, "bite"); eq(a.damage, RAT.attack.damage); eq(a.ticksLeft, 5)
  local b = game.intentInfo(s, game.enemies(s)[2])
  eq(b.name, "step"); eq(b.damage, 0); eq(b.ticksLeft, RAT.moveCost)
  game.apply(s, WAIT)
  eq(game.intentInfo(s, game.enemies(s)[1]).ticksLeft, 4)
end)

print("eating")

test("eating heals up to max only", function()
  local s = setup(5, 4, { { 1, 1 } })
  game.enemies(s)[1].readyAt = 100
  s.player.health = 17
  local _, events = game.apply(s, EAT)
  eq(s.player.health, 20)
  eq(hasEvent(events, "eat").healed, 3)
end)

test("two fish, then no more", function()
  local s = setup(5, 4, { { 1, 1 } })
  game.enemies(s)[1].readyAt = 100
  s.player.health = 1
  truthy(game.apply(s, EAT)); truthy(game.apply(s, EAT))
  eq(s.player.health, 17); eq(s.player.cookedFish, 0)
  eq((game.apply(s, EAT)), false)
end)

print("regeneration")

local REGEN = balance.player.regenTicks

test("while hurt, heal 1 every regenTicks ticks", function()
  local s = setup(5, 4, { { 1, 1 } })
  game.enemies(s)[1].readyAt = 1000
  s.player.health = 15
  local ev = waitUntil(s, REGEN - 1)
  eq(s.player.health, 15); eq(countEvents(ev, "regen"), 0)
  ev = waitUntil(s, REGEN)
  eq(s.player.health, 16); eq(hasEvent(ev, "regen").tick, REGEN)
  waitUntil(s, 3 * REGEN)
  eq(s.player.health, 18)
end)

test("a long action can span several heals, and healing stops at max", function()
  local s = setup(5, 4, { { 1, 1 } })
  game.enemies(s)[1].readyAt = 1000
  s.player.health = 19
  local ev = waitUntil(s, 5 * REGEN)
  eq(s.player.health, 20); eq(countEvents(ev, "regen"), 1)
end)

test("no healing at full health; the timer starts once you are hurt", function()
  local s = setup(5, 4, { { 1, 1 } })
  game.enemies(s)[1].readyAt = 1000
  local ev = waitUntil(s, 12)
  eq(countEvents(ev, "regen"), 0)
  s.player.health = 15
  waitUntil(s, 12 + REGEN - 1)
  eq(s.player.health, 15)
  waitUntil(s, 12 + REGEN)
  eq(s.player.health, 16)
end)

test("an enemy hit on the same tick lands before the heal", function()
  local s = setup(5, 4, { { 6, 4 } })
  local e = game.enemies(s)[1]
  eq(e.intent, "attack")
  e.readyAt = 10
  s.player.health = RAT.attack.damage
  s.player.regenAt = 10
  waitUntil(s, 10)
  eq(s.over, "lost")
end)

test("a heal on an earlier tick lands before the hit", function()
  local s = setup(5, 4, { { 6, 4 } })
  local e = game.enemies(s)[1]
  e.readyAt = 10
  s.player.health = RAT.attack.damage
  s.player.regenAt = 9
  waitUntil(s, 10)
  eq(s.over, nil); eq(s.player.health, 1)
end)

print("weapons")

test("fists: 1 damage, 3 ticks", function()
  local s = setup(5, 4, { { 6, 4 } }, "fists")
  game.apply(s, move("right"))
  eq(game.enemies(s)[1].health, RAT.health - 1); eq(s.tick, 3)
end)

test("hammer: 5 damage, 6 ticks", function()
  local s = setup(5, 4, { { 6, 4 } }, "hammer")
  game.apply(s, move("right"))
  eq(game.enemies(s)[1].health, RAT.health - 5); eq(s.tick, 6)
end)

test("armor reduces each hit, to a minimum of 1", function()
  local beetle = enemyDefs.beetle
  local s = setup(5, 4, { { 6, 4, "beetle" } })
  game.apply(s, move("right")) -- dagger 3 - armor 1
  eq(game.enemies(s)[1].health, beetle.health - 2)
  local f = setup(5, 4, { { 6, 4, "beetle" } }, "fists")
  game.apply(f, move("right")) -- fists 1 - armor 1 -> still 1
  eq(game.enemies(f)[1].health, beetle.health - 1)
  eq(game.armored(1, 5), 1)
end)

test("spear reaches 2 tiles for 3 damage in 5 ticks", function()
  local s = setup(5, 5, { { 7, 5 } }, "spear")
  local k, c, d = game.describe(s, move("right"))
  eq(k, "attack"); eq(c, 5); eq(d.damage, 3)
  game.apply(s, move("right"))
  eq(s.player.x, 5, "spear attack does not move you")
  eq(game.enemies(s)[1].health, RAT.health - 3)
  eq(s.tick, 5)
end)

test("spear does only 1 damage to an adjacent enemy", function()
  local s = setup(5, 5, { { 6, 5 } }, "spear")
  game.apply(s, move("right"))
  eq(game.enemies(s)[1].health, RAT.health - 1)
end)

test("spear reach is stopped by walls, and hits the nearer of two enemies", function()
  local t = setup(3, 4, { { 3, 2 } }, "spear") -- pillar (3,3) between
  eq((game.describe(t, move("up"))), nil, "pillar blocks the spear and the step")
  local u = setup(5, 5, { { 6, 5 }, { 7, 5 } }, "spear")
  local _, _, d = game.describe(u, move("right"))
  eq(d.target, game.enemies(u)[1]); eq(d.damage, 1)
end)

test("an enemy 3 tiles away is out of spear reach: you step instead", function()
  local s = setup(5, 5, { { 8, 5 } }, "spear")
  eq((game.describe(s, move("right"))), "step")
end)

test("swap costs 2 ticks and holds the weapon in that slot", function()
  local s = setup(5, 4, { { 1, 1 } })
  game.enemies(s)[1].readyAt = 100
  truthy(game.apply(s, { type = "swap", slot = 3 }))
  eq(s.player.weapon, "hammer"); eq(s.tick, balance.costs.swap)
end)

test("the test switch cycles weapons and costs no time", function()
  local s = setup(5, 4, { { 1, 1 } })
  truthy(game.apply(s, { type = "testSwitch" }))
  eq(s.player.weapon, "spear"); eq(s.tick, 0)
  game.apply(s, { type = "testSwitch" }); game.apply(s, { type = "testSwitch" })
  eq(s.player.weapon, "fists")
end)

print("abilities")

test("twin stab: two hits of 3 for 6 ticks, then a 12-tick cooldown", function()
  local s = setup(5, 4, { { 6, 4 } })
  s.player.health = 1000; s.player.maxHealth = 1000
  local _, events = game.apply(s, ability("right"))
  eq(countEvents(events, "attack"), 2)
  eq(game.enemies(s)[1].health, RAT.health - 6)
  eq(s.tick, 6)
  local ok, reason = game.apply(s, ability("right"))
  eq(ok, false); truthy(reason:find("ready in 6"), reason)
  waitUntil(s, 12)
  truthy(game.describe(s, ability("right")), "ready again at tick 12")
end)

test("twin stab against armor: each hit is reduced", function()
  local s = setup(5, 4, { { 6, 4, "beetle" } })
  game.apply(s, ability("right"))
  eq(game.enemies(s)[1].health, enemyDefs.beetle.health - 4)
end)

test("shove: 3 damage and a push of 1 tile", function()
  local s = setup(5, 5, { { 6, 5 } }, "spear")
  local _, events = game.apply(s, ability("right"))
  eq(game.enemies(s)[1].health, RAT.health - 3)
  eq(hasEvent(events, "push").x, 7, "pushed from 6 to 7 (it may walk back during the 6 ticks)")
end)

test("shove reaches 2 tiles like the spear", function()
  local s = setup(5, 5, { { 7, 5 } }, "spear")
  local _, events = game.apply(s, ability("right"))
  eq(hasEvent(events, "push").x, 8)
end)

test("push is blocked by walls and pillars", function()
  local s = setup(12, 5, { { 13, 5 } }, "spear") -- rat against the east wall
  local _, events = game.apply(s, ability("right"))
  eq(game.enemies(s)[1].x, 13)
  truthy(hasEvent(events, "pushBlocked"))
  eq(game.enemies(s)[1].health, RAT.health - 3, "still takes the damage")
  local t = setup(3, 5, { { 3, 4 } }, "spear") -- pillar (3,3) behind the rat
  game.apply(t, ability("up"))
  eq(game.enemies(t)[1].y, 4)
end)

test("push is blocked by another enemy", function()
  local s = setup(5, 5, { { 6, 5 }, { 7, 5 } }, "spear")
  local _, events = game.apply(s, ability("right"))
  truthy(hasEvent(events, "pushBlocked"))
end)

test("shoving a biting rat out of reach makes the bite miss", function()
  local s = setup(5, 5, { { 6, 5 } }, "spear")
  eq(game.enemies(s)[1].intent, "attack")
  game.apply(s, ability("right")) -- 6 ticks; bite was due at 5
  -- the bite resolved at tick 5 with the rat at (7,5): not adjacent
  eq(s.player.health, 20)
end)

test("stun: 4 damage, the enemy keeps its intent but acts 5 ticks later", function()
  local s = setup(5, 4, { { 6, 4 } }, "hammer")
  eq(game.enemies(s)[1].readyAt, 5)
  local _, events = game.apply(s, ability("right")) -- 8 ticks
  truthy(hasEvent(events, "stun"))
  eq(game.enemies(s)[1].health, RAT.health - 4)
  eq(game.enemies(s)[1].intent, "attack", "keeps its intent")
  eq(game.enemies(s)[1].readyAt, 10, "delayed by 5")
  eq(s.player.health, 20, "nothing landed at tick 5")
  events = waitUntil(s, 10)
  truthy(hasEvent(events, "hit"), "bite lands at tick 10")
end)

print("dodging each attack")

test("rat: stab (4) then step (1) dodges a 5-tick bite", function()
  local s = setup(5, 4, { { 6, 4 } })
  truthy(game.apply(s, move("right")))
  eq(s.tick, 4)
  local _, events = game.apply(s, move("left"))
  truthy(hasEvent(events, "miss"), "bite should miss")
  truthy(not hasEvent(events, "hit"))
  eq(s.player.health, 20)
  eq(game.enemies(s)[1].intent, "step", "declares step after missing at range")
end)

test("rat: attacking twice does not dodge", function()
  local s = setup(5, 4, { { 6, 4 } })
  game.apply(s, move("right"))
  local _, events = game.apply(s, move("right"))
  truthy(hasEvent(events, "hit"))
end)

test("beetle: crush 6 after a 6-tick warning; stepping away dodges", function()
  local B = enemyDefs.beetle
  local s = setup(5, 4, { { 6, 4, "beetle" } })
  eq(game.enemies(s)[1].intent, "attack"); eq(game.enemies(s)[1].readyAt, B.attack.warning)
  local hit = setup(5, 4, { { 6, 4, "beetle" } })
  waitUntil(hit, B.attack.warning)
  eq(hit.player.health, 20 - B.attack.damage)
  game.apply(s, move("left")) -- (4,4): the beetle stays put while winding up
  local events = waitUntil(s, B.attack.warning)
  truthy(hasEvent(events, "miss"), "crush should miss once we step away")
  eq(s.player.health, 20)
end)

test("imp: throw hits the line it declared; stepping off the line dodges", function()
  local I = enemyDefs.imp
  local s = setup(5, 5, { { 1, 5, "imp" } }) -- 4 tiles away in a row
  eq(game.enemies(s)[1].intent, "attack"); eq(game.enemies(s)[1].readyAt, I.attack.warning)
  eq(#game.enemies(s)[1].targets, 4)
  local stay = setup(5, 5, { { 1, 5, "imp" } })
  waitUntil(stay, I.attack.warning)
  eq(stay.player.health, 20 - I.attack.damage)
  game.apply(s, move("up")) -- off the line
  local events = waitUntil(s, I.attack.warning)
  truthy(hasEvent(events, "miss")); eq(s.player.health, 20)
end)

test("imp: the thrown line stays where it was declared even if you walk into it", function()
  local s = setup(5, 4, { { 1, 5, "imp" } })
  s.player.x, s.player.y = 5, 5
  game.declareIntent(s, game.enemies(s)[1], 0)
  game.apply(s, move("up"))   -- leave the line (5,4)
  game.apply(s, move("down")) -- walk back in (5,5)
  local events = waitUntil(s, enemyDefs.imp.attack.warning)
  truthy(hasEvent(events, "hit"))
end)

test("imp: walls block the throw", function()
  local s = setup(5, 3, { { 1, 3, "imp" } }) -- pillar (3,3) between
  eq(game.enemies(s)[1].intent, "step")
  local far = setup(6, 5, { { 1, 5, "imp" } }) -- 5 tiles: out of range
  eq(game.enemies(far)[1].intent, "step")
end)

test("stair guard: slam hits all 8 surrounding tiles; stepping out dodges", function()
  local G = enemyDefs.guard
  local diag = setup(6, 6, { { 5, 5, "guard" } }) -- diagonal neighbour
  eq(game.enemies(diag)[1].intent, "attack"); eq(game.enemies(diag)[1].readyAt, G.attack.warning)
  waitUntil(diag, G.attack.warning)
  eq(diag.player.health, math.max(0, 20 - G.attack.damage))
  local s = setup(6, 6, { { 5, 5, "guard" } })
  game.apply(s, move("right")) -- (7,6): two columns away
  local events = waitUntil(s, G.attack.warning)
  truthy(hasEvent(events, "miss")); eq(s.player.health, 20)
end)

test("stair guard armor 1 reduces hammer hits", function()
  local s = setup(6, 6, { { 6, 5, "guard" } }, "hammer")
  game.apply(s, move("up"))
  eq(game.enemies(s)[1].health, enemyDefs.guard.health - 4)
end)

print("win and loss")

test("killing every enemy wins", function()
  local s = setup(5, 4, { { 6, 4 }, { 4, 4 } })
  s.player.health = 1000; s.player.maxHealth = 1000
  local events
  for _ = 1, 3 do _, events = game.apply(s, move("right")) end
  truthy(hasEvent(events, "kill")); eq(game.enemies(s)[1].alive, false)
  eq(s.over, nil)
  for _ = 1, 3 do _, events = game.apply(s, move("left")) end
  truthy(hasEvent(events, "win"))
  eq(s.over, "won")
  eq(s.stats.kills, 2)
  eq((game.apply(s, WAIT)), false)
end)

test("dead enemies are not attacked again; their tile is free", function()
  local s = setup(5, 4, { { 6, 4 }, { 1, 8 } })
  s.player.health = 1000; s.player.maxHealth = 1000
  for _ = 1, 3 do game.apply(s, move("right")) end
  eq(game.enemies(s)[1].alive, false)
  eq((game.describe(s, move("right"))), "step")
end)

test("reaching 0 health loses and stops time immediately", function()
  local s = setup(5, 4, { { 6, 4 }, { 4, 4 } })
  s.player.health = 4
  local events = waitUntil(s, 5)
  eq(s.over, "lost")
  eq(s.player.health, 0)
  eq(s.tick, 5)
  eq(countEvents(events, "hit"), 1, "second rat must not act after the player dies")
  eq(game.enemies(s)[2].readyAt, 5, "second rat untouched")
  eq(s.stats.damageTaken, 4)
  eq(s.killedBy, "rat 1")
  eq((game.apply(s, WAIT)), false)
end)

-- ---------------------------------------------------------------- Part 3: floors

local roomlib = require("rules.room")
local floorGen = require("rules.floor")
local stationDefs = require("data.stations")

local function addStation(s, kind, x, y)
  local rm = game.room(s)
  rm.stations[#rm.stations + 1] = { kind = kind, x = x, y = y, uses = stationDefs[kind].uses }
  return #rm.stations
end

local function use(option, station) return { type = "use", option = option, station = station } end

local function findStation(rm, kind)
  for i = 1, #rm.stations do if rm.stations[i].kind == kind then return rm.stations[i], i end end
  return nil
end

local function findRoom(s, kind)
  for id = 1, #s.floor.rooms do if s.floor.rooms[id].kind == kind then return id end end
end

print("floor layout")

test("1,000 seeds: 7 connected rooms, right room types, stairway farthest, every station reachable", function()
  local cfg = balance.floor
  for seed = 1, 1000 do
    local s = game.new(seed)
    local fl = s.floor
    eq(#fl.rooms, cfg.rooms, "room count, seed " .. seed)
    local dist = floorGen.roomDistances(fl.rooms, fl.entrance)
    local counts, far = {}, 0
    for id = 1, #fl.rooms do
      truthy(dist[id], "room " .. id .. " unreachable, seed " .. seed)
      if dist[id] > far then far = dist[id] end
      local rm = fl.rooms[id]
      counts[rm.kind] = (counts[rm.kind] or 0) + 1
      truthy(floorGen.roomIsSound(rm), "room " .. id .. " has an unreachable tile or station, seed " .. seed)
      -- Doors are mid-wall, lead back, and have open floor just inside.
      for i = 1, #game.DIR_ORDER do
        local d = game.DIR_ORDER[i]
        local to = rm.doors[d]
        if to then
          eq(fl.rooms[to].doors[roomlib.OPPOSITE[d]], id, "door back, seed " .. seed)
          local ex, ey = roomlib.entryTile(rm, d)
          truthy(not roomlib.isWall(rm, ex, ey), "door blocked, seed " .. seed)
        end
      end
      -- Enemies never within doorClearance steps of a door.
      for i = 1, #rm.enemies do
        local e = rm.enemies[i]
        for j = 1, #game.DIR_ORDER do
          local d = game.DIR_ORDER[j]
          if rm.doors[d] then
            local ex, ey = roomlib.entryTile(rm, d)
            local dd = roomlib.distances(rm, ex, ey)
            truthy(dd[e.y][e.x] + 1 > cfg.doorClearance, "enemy too close to a door, seed " .. seed)
          end
        end
      end
    end
    eq(dist[fl.stairway], far, "stairway is the farthest room, seed " .. seed)
    eq(counts.entrance, 1); eq(counts.stairway, 1); eq(counts.fight, 2)
    eq(counts.ore, 1); eq(counts.fishing, 1); eq(counts.campfire, 1)
    local entrance = fl.rooms[fl.entrance]
    local vein = findStation(entrance, "vein")
    truthy(vein and vein.uses >= 2, "entrance vein must hold at least 2 ore")
    truthy(findStation(entrance, "anvil"), "entrance anvil")
    truthy(not roomlib.isWall(entrance, s.player.x, s.player.y), "start tile open")
    eq(#entrance.enemies, 0, "no enemies in the entrance")
    truthy(findStation(fl.rooms[fl.stairway], "stairs"), "stairs")
    eq(fl.rooms[fl.stairway].enemies[1].kind, "guard")
  end
end)

test("same seed builds the same floor", function()
  eq(dump(game.new(777).floor), dump(game.new(777).floor))
end)

print("doors and rooms")

-- Put the player on the entry tile of the entrance's first door.
local function atDoor(s)
  local rm = game.room(s)
  for i = 1, #game.DIR_ORDER do
    local d = game.DIR_ORDER[i]
    if rm.doors[d] then
      s.player.x, s.player.y = roomlib.entryTile(rm, d)
      return d, rm.doors[d]
    end
  end
end

test("stepping through a door costs 1 tick and lands just inside the next room", function()
  local s = game.new(5)
  local d, to = atDoor(s)
  local k, c = game.describe(s, move(d))
  eq(k, "door"); eq(c, balance.costs.door)
  local ok, events = game.apply(s, move(d))
  truthy(ok); truthy(hasEvent(events, "door"))
  eq(s.roomId, to); eq(s.tick, 1)
  local ex, ey = roomlib.entryTile(game.room(s), roomlib.OPPOSITE[d])
  eq(s.player.x, ex); eq(s.player.y, ey)
  truthy(game.room(s).visited)
end)

test("only the current room's enemies act", function()
  local s = game.new(9)
  local fight = s.floor.rooms[findRoom(s, "fight")]
  local before = dump(fight.enemies)
  for _ = 1, 20 do game.apply(s, WAIT) end
  eq(dump(fight.enemies), before, "enemies elsewhere stay frozen")
end)

test("on re-entry, living enemies declare a fresh intent", function()
  local s = game.new(5)
  local d, to = atDoor(s)
  local rm = s.floor.rooms[to]
  rm.enemies = { game.makeEnemy("rat", nil, 7, 5) }
  rm.enemies[1].readyAt = 999
  game.apply(s, move(d))
  eq(rm.enemies[1].intent, "step")
  eq(rm.enemies[1].readyAt, 1 + enemyDefs.rat.moveCost, "declared at tick 0, then it stepped at tick 1")
end)

test("a door is blocked while an enemy stands just inside it", function()
  local s = game.new(5)
  local d, to = atDoor(s)
  local rm = s.floor.rooms[to]
  local ex, ey = roomlib.entryTile(rm, roomlib.OPPOSITE[d])
  rm.enemies = { game.makeEnemy("rat", nil, ex, ey) }
  local ok, reason = game.apply(s, move(d))
  eq(ok, false); truthy(reason:find("blocks"), reason)
end)

test("cleared enemies stay dead when you come back", function()
  local s = game.new(5)
  local d, to = atDoor(s)
  local rm = s.floor.rooms[to]
  rm.enemies = { game.makeEnemy("rat", nil, 7, 5) }
  rm.enemies[1].alive = false
  game.apply(s, move(d))
  game.apply(s, move(roomlib.OPPOSITE[d]))
  game.apply(s, move(d))
  eq(rm.enemies[1].alive, false); eq(game.aliveCount(s), 0)
end)

print("stations")

test("mining: 5 ticks, 1 ore, 3 uses, leaves Dust around the vein", function()
  local s = setup(5, 5, { { 13, 9 } })
  game.enemies(s)[1].readyAt = 1000
  local v = addStation(s, "vein", 6, 5)
  local ok = game.apply(s, use("mine", v))
  truthy(ok); eq(s.player.ore, 1); eq(s.tick, stationDefs.vein.mineCost)
  truthy(roomlib.hasDust(game.room(s), 5, 5), "dust where you stand")
  truthy(roomlib.hasDust(game.room(s), 7, 6), "dust diagonal to the vein")
  game.apply(s, use("mine", v)); game.apply(s, use("mine", v))
  eq(s.player.ore, 3)
  local no, reason = game.apply(s, use("mine", v))
  eq(no, false); truthy(reason:find("empty"), reason)
end)

test("stations block movement", function()
  local s = setup(5, 5, { { 13, 9 } })
  addStation(s, "anvil", 6, 5)
  eq((game.describe(s, move("right"))), nil)
end)

test("anvil: forge needs ore, fills a slot, takes the weapon in hand, 6 ticks", function()
  local s = setup(5, 5, { { 13, 9 } }, "fists")
  s.player.weapons = {}
  game.enemies(s)[1].readyAt = 1000
  local a = addStation(s, "anvil", 6, 5)
  s.player.ore = 1
  local ok, reason = game.apply(s, use("craft:dagger", a))
  eq(ok, false); truthy(reason:find("Needs 2 ore"), reason)
  s.player.ore = 5
  truthy(game.apply(s, use("craft:dagger", a)))
  eq(s.player.ore, 3); eq(s.player.weapons[1], "dagger"); eq(s.player.weapon, "dagger")
  eq(s.tick, stationDefs.anvil.cost)
  ok, reason = game.apply(s, use("craft:dagger", a))
  eq(ok, false); truthy(reason:find("already"), reason)
  truthy(game.apply(s, use("craft:spear", a)))
  eq(s.player.weapons[2], "spear"); eq(s.player.ore, 0)
end)

test("C with several choices asks you to choose", function()
  local s = setup(5, 5, { { 13, 9 } })
  addStation(s, "anvil", 6, 5)
  s.player.weapons = {}; s.player.weapon = "fists"; s.player.ore = 9
  local k, c, d = game.describe(s, { type = "use" })
  eq(k, "use"); eq(c, nil); truthy(d.choose); eq(#d.options, 3)
  local ok, reason = game.apply(s, { type = "use" })
  eq(ok, false); truthy(reason:find("Choose"), reason)
end)

test("C with exactly one choice just does it", function()
  local s = setup(5, 5, { { 13, 9 } })
  game.enemies(s)[1].readyAt = 1000
  addStation(s, "fishing", 6, 5)
  truthy(game.apply(s, { type = "use" }))
  eq(s.player.rawFish, 1); eq(s.tick, stationDefs.fishing.cost)
end)

test("fishing spot: 3 fish, then empty", function()
  local s = setup(5, 5, { { 13, 9 } })
  game.enemies(s)[1].readyAt = 1000
  local f = addStation(s, "fishing", 6, 5)
  for _ = 1, 3 do truthy(game.apply(s, use("fish", f))) end
  eq(s.player.rawFish, 3)
  eq((game.apply(s, use("fish", f))), false)
end)

test("campfire: cook a fish (4 ticks), heat a weapon (3 ticks, 3 Fire hits)", function()
  local s = setup(5, 5, { { 13, 9 } })
  game.enemies(s)[1].readyAt = 1000
  local c = addStation(s, "campfire", 6, 5)
  eq((game.apply(s, use("cook", c))), false, "no raw fish")
  s.player.rawFish = 1
  truthy(game.apply(s, use("cook", c)))
  eq(s.player.rawFish, 0); eq(s.player.cookedFish, balance.testRoom.cookedFish + 1)
  eq(s.tick, stationDefs.campfire.cookCost)
  truthy(game.apply(s, use("heat", c)))
  eq(s.player.fireHits, 3); eq(s.tick, stationDefs.campfire.cookCost + stationDefs.campfire.heatCost)
  s.player.weapon = "fists"
  eq((game.apply(s, use("heat", c))), false, "fists can't be heated")
end)

test("raw fish heals 3, cooked heals 8, and eat picks cooked first", function()
  local s = setup(5, 5, { { 13, 9 } })
  game.enemies(s)[1].readyAt = 1000
  s.player.health = 5; s.player.rawFish = 1; s.player.cookedFish = 1
  game.apply(s, EAT)
  eq(s.player.health, 5 + balance.food.cooked); eq(s.player.cookedFish, 0)
  game.apply(s, EAT)
  eq(s.player.health, 5 + balance.food.cooked + balance.food.raw); eq(s.player.rawFish, 0)
  eq((game.apply(s, EAT)), false)
end)

test("stairs: refused while the guard lives, then taking them clears the floor", function()
  local s = setup(5, 5, { { 13, 9, "guard" } })
  local st = addStation(s, "stairs", 6, 5)
  local ok, reason = game.apply(s, use("descend", st))
  eq(ok, false); truthy(reason:find("guard"), reason)
  game.enemies(s)[1].alive = false
  s.mode = "floor"
  local events
  ok, events = game.apply(s, use("descend", st))
  truthy(ok); eq(s.over, "cleared"); truthy(hasEvent(events, "descend"))
end)

print("combos")

local function dustAt(s, tiles)
  local rm = game.room(s)
  for i = 1, #tiles do rm.dust[tiles[i][2]][tiles[i][1]] = true end
end

test("Dust fire: a Fire hit on someone in Dust burns everyone in the patch, then clears it", function()
  local s = setup(5, 5, { { 6, 5 }, { 7, 6 } })
  dustAt(s, { { 6, 5 }, { 7, 5 }, { 7, 6 } }) -- one connected patch; you are not in it
  s.player.fireHits = 1
  local _, events = game.apply(s, move("right"))
  truthy(hasEvent(events, "dustFire"))
  local dmg = balance.combos.dustFireDamage
  eq(game.enemies(s)[1].health, RAT.health - 3 - dmg, "target: hit + fire")
  eq(game.enemies(s)[2].health, RAT.health - dmg, "other rat in the patch")
  eq(s.player.health, 20)
  eq(s.player.fireHits, 0)
  truthy(not roomlib.hasDust(game.room(s), 7, 5), "patch cleared")
end)

test("Dust fire burns you too if you stand in the patch", function()
  local s = setup(5, 5, { { 6, 5 } })
  dustAt(s, { { 5, 5 }, { 6, 5 } })
  s.player.fireHits = 1
  game.apply(s, move("right"))
  eq(s.player.health, 20 - balance.combos.dustFireDamage)
end)

test("a Fire hit without Dust is a normal hit, and Fire runs out after 3 hits", function()
  local s = setup(5, 5, { { 6, 5 } })
  s.player.health = 1000; s.player.maxHealth = 1000
  s.player.fireHits = 3
  game.apply(s, move("right"))
  eq(game.enemies(s)[1].health, RAT.health - 3)
  eq(s.player.fireHits, 2)
end)

test("Dust that isn't connected does not burn", function()
  local s = setup(5, 5, { { 6, 5 }, { 9, 5 } })
  dustAt(s, { { 6, 5 }, { 9, 5 } })
  s.player.fireHits = 1
  game.apply(s, move("right"))
  eq(game.enemies(s)[2].health, RAT.health)
  truthy(roomlib.hasDust(game.room(s), 9, 5), "the other patch stays")
end)

test("Wet: shoving an enemy into water makes its moves take 2 ticks longer for 20 ticks", function()
  local s = setup(5, 5, { { 6, 5 } }, "spear")
  game.room(s).water[5][7] = true
  local _, events = game.apply(s, ability("right"))
  truthy(hasEvent(events, "wet"))
  local e = game.enemies(s)[1]
  eq(e.wetUntil, balance.combos.wetDuration)
  eq(game.moveCost(e, 1), enemyDefs.rat.moveCost + balance.combos.wetExtraTicks)
  eq(game.moveCost(e, balance.combos.wetDuration), enemyDefs.rat.moveCost, "dries off")
  truthy(game.intentInfo(s, e).wet)
end)

test("shoving onto dry floor does not make it wet", function()
  local s = setup(5, 5, { { 6, 5 } }, "spear")
  local _, events = game.apply(s, ability("right"))
  truthy(not hasEvent(events, "wet"))
end)

print("a whole floor")

-- Next step (direction) from the player toward the nearest tile where goal(x, y) is true,
-- walking around walls and stations. Enemies count as passable: bumping one attacks it.
local function pathDir(s, goal)
  local rm, p = game.room(s), s.player
  local prev = {}
  for y = 1, rm.height do prev[y] = {} end
  local queue, head = { { p.x, p.y } }, 1
  prev[p.y][p.x] = false
  while head <= #queue do
    local x, y = queue[head][1], queue[head][2]
    head = head + 1
    if goal(x, y) and not (x == p.x and y == p.y) then
      -- walk back to the first step
      while true do
        local back = prev[y][x]
        if back[1] == p.x and back[2] == p.y then
          for i = 1, #game.DIR_ORDER do
            local d = game.DIR_ORDER[i]
            local v = game.DIRS[d]
            if p.x + v[1] == x and p.y + v[2] == y then return d end
          end
        end
        x, y = back[1], back[2]
      end
    end
    for i = 1, #game.DIR_ORDER do
      local v = game.DIRS[game.DIR_ORDER[i]]
      local nx, ny = x + v[1], y + v[2]
      if not roomlib.isWall(rm, nx, ny) and prev[ny][nx] == nil then
        prev[ny][nx] = { x, y }
        queue[#queue + 1] = { nx, ny }
      end
    end
  end
  return nil
end

local function act(s, a)
  local ok = game.apply(s, a)
  if not ok then game.apply(s, WAIT) end
end

local function goNextTo(s, tx, ty)
  for _ = 1, 400 do
    if game.adjacent(s.player.x, s.player.y, tx, ty) then return end
    local d = pathDir(s, function(x, y) return game.adjacent(x, y, tx, ty) end)
    assert(d, "no path to " .. tx .. "," .. ty)
    act(s, move(d))
  end
  error("could not reach " .. tx .. "," .. ty)
end

local function goToRoom(s, target)
  for _ = 1, 40 do
    if s.roomId == target then return end
    -- next room on a shortest path
    local dist = floorGen.roomDistances(s.floor.rooms, target)
    local rm = game.room(s)
    local best
    for i = 1, #game.DIR_ORDER do
      local d = game.DIR_ORDER[i]
      if rm.doors[d] and (best == nil or dist[rm.doors[d]] < dist[rm.doors[best]]) then best = d end
    end
    local ex, ey = roomlib.entryTile(rm, best)
    for _ = 1, 400 do
      if s.player.x == ex and s.player.y == ey then break end
      local d = pathDir(s, function(x, y) return x == ex and y == ey end)
      act(s, move(d))
    end
    act(s, move(best))
  end
  assert(s.roomId == target, "could not reach room " .. target)
end

local beatGuardAndDescend

local function useAt(s, kind, option)
  local st, i = findStation(game.room(s), kind)
  goNextTo(s, st.x, st.y)
  local ok, reason = game.apply(s, use(option, i))
  assert(ok, option .. ": " .. tostring(reason))
end

-- Go to the stairway, beat the guard, take the stairs.
beatGuardAndDescend = function(s, seed)
  goToRoom(s, s.floor.stairway)
  local guard = game.enemies(s)[1]
  for _ = 1, 600 do
    if not guard.alive then break end
    if game.adjacent(s.player.x, s.player.y, guard.x, guard.y) then
      local d
      for i = 1, #game.DIR_ORDER do
        local v = game.DIRS[game.DIR_ORDER[i]]
        if s.player.x + v[1] == guard.x and s.player.y + v[2] == guard.y then d = game.DIR_ORDER[i] end
      end
      act(s, move(d))
    else
      goNextTo(s, guard.x, guard.y)
    end
  end
  eq(guard.alive, false, "guard beaten, seed " .. tostring(seed))
  useAt(s, "stairs", "descend")
end

test("on 50 seeds: mine, forge, fish, cook, heat, eat, beat the guard and take the stairs", function()
  for seed = 1, 50 do
    local s = game.new(seed)
    s.player.health = 900; s.player.maxHealth = 1000 -- this test checks the rules, not the balance
    useAt(s, "vein", "mine"); useAt(s, "vein", "mine")
    eq(s.player.ore, 2)
    useAt(s, "anvil", "craft:dagger")
    eq(s.player.weapon, "dagger")
    goToRoom(s, findRoom(s, "fishing"))
    useAt(s, "fishing", "fish")
    goToRoom(s, findRoom(s, "campfire"))
    useAt(s, "campfire", "cook")
    useAt(s, "campfire", "heat")
    eq(s.player.cookedFish, 1); eq(s.player.fireHits, 3)
    truthy(game.apply(s, EAT), "eat the cooked fish")
    beatGuardAndDescend(s, seed)
    eq(s.over, "cleared", "seed " .. seed)
  end
end)

print("the dive")

local DIVE = balance.dive

-- A dive whose current floor has no enemies, so time can pass quietly.
local function quietDive(opts)
  local s = game.new(5, opts)
  for id = 1, #s.floor.rooms do s.floor.rooms[id].enemies = {} end
  return s
end

test("the clock: 180 ticks on floor 1, 20 fewer per floor", function()
  eq(game.clockFor(1), 180); eq(game.clockFor(2), 160); eq(game.clockFor(3), 140); eq(game.clockFor(5), 100)
  local s = game.new(1)
  eq(s.phase, "floor"); eq(s.dive.depth, 1); eq(s.dive.clock, 180); eq(s.dive.floors, 3)
  eq(game.new(1, { floors = 5 }).dive.floors, 5)
end)

test("a warning at 30 ticks left, once", function()
  local s = quietDive()
  local ev = waitUntil(s, 180 - DIVE.warnAt - 1)
  eq(countEvents(ev, "clockWarning"), 0)
  ev = waitUntil(s, 180 - DIVE.warnAt)
  eq(hasEvent(ev, "clockWarning").tick, 180 - DIVE.warnAt)
  ev = waitUntil(s, 179)
  eq(countEvents(ev, "clockWarning"), 0)
end)

test("overtime: 5 floor marks when the clock runs out, then every 10 ticks; no health (for now)", function()
  local s = quietDive()
  s.player.maxHealth = 100; s.player.health = 100
  s.dive.floorMarks = 12
  waitUntil(s, 179)
  local ev = waitUntil(s, 180)
  eq(hasEvent(ev, "overtime").tick, 180)
  eq(countEvents(ev, "hit"), 0)
  eq(s.player.health, 100); eq(s.dive.floorMarks, 7)
  waitUntil(s, 189)
  eq(s.dive.floorMarks, 7)
  waitUntil(s, 200)
  eq(s.dive.floorMarks, 0, "never below 0")
end)

test("overtime never kills while overtimeDamage is 0", function()
  local s = quietDive()
  s.player.health = 1
  s.player.regenAt = 100000
  waitUntil(s, 400)
  eq(s.over, nil); eq(s.player.health, 1)
end)

-- A dive with one rat next to you, about to bite; you have `health`.
local function ratDive(health)
  local s = quietDive()
  local rm = game.room(s)
  rm.enemies = { game.makeEnemy("rat", nil, s.player.x + 1, s.player.y) }
  game.declareIntent(s, rm.enemies[1], s.tick)
  s.player.health = health
  s.player.regenAt = 100000
  return s
end

test("dying in a dive ends it", function()
  local s = ratDive(1)
  waitUntil(s, 50)
  eq(s.over, "lost"); eq(s.phase, "ended"); eq(s.dive.result, "died"); eq(s.killedBy, "rat")
end)

test("kills pay marks; taking the stairs adds 100 and banks them", function()
  local s = game.new(5)
  local rm = game.room(s)
  rm.enemies = { game.makeEnemy("rat", nil, s.player.x + 1, s.player.y) }
  rm.enemies[1].health = 1
  game.declareIntent(s, rm.enemies[1], s.tick)
  local _, ev = game.apply(s, move("right"))
  eq(hasEvent(ev, "kill").marks, enemyDefs.rat.marks)
  eq(s.dive.floorMarks, 10); eq(s.dive.banked, 0)
  s.player.health = 900; s.player.maxHealth = 1000
  beatGuardAndDescend(s, 5)
  eq(s.phase, "cleared"); eq(s.over, "cleared")
  eq(s.dive.banked, 10 + enemyDefs.guard.marks + DIVE.floorClearMarks)
  eq(s.dive.floorMarks, 0); eq(s.dive.floorsCleared, 1)
  eq(s.dive.lastFloor.marks, s.dive.banked); eq(s.dive.lastFloor.kills, 2)
end)

test("dying loses only the current floor's marks", function()
  local s = ratDive(1)
  s.dive.banked = 150; s.dive.floorMarks = 30
  waitUntil(s, 50)
  eq(s.dive.result, "died"); eq(s.dive.banked, 150); eq(s.dive.floorMarks, 0)
  eq(s.dive.lost, 30)
end)

test("deeper / leave only on the cleared screen; nothing else there", function()
  local s = game.new(5)
  eq((game.apply(s, { type = "deeper" })), false)
  eq((game.apply(s, { type = "leave" })), false)
  s.player.health = 900; s.player.maxHealth = 1000
  beatGuardAndDescend(s, 5)
  eq((game.apply(s, WAIT)), false)
  eq((game.apply(s, move("left"))), false)
  local tick = s.tick
  truthy(game.apply(s, { type = "deeper" }))
  eq(s.tick, tick, "free")
end)

test("going deeper: new floor, fresh clock, +10 health, everything else carries", function()
  local s = game.new(5)
  s.player.health = 900; s.player.maxHealth = 1000
  useAt(s, "vein", "mine"); useAt(s, "vein", "mine")
  useAt(s, "anvil", "craft:dagger")
  s.player.rawFish = 2
  beatGuardAndDescend(s, 5)
  local hp, tick = s.player.health, s.tick
  local _, ev = game.apply(s, { type = "deeper" })
  truthy(hasEvent(ev, "deeper"))
  eq(s.phase, "floor"); eq(s.over, nil); eq(s.dive.depth, 2)
  eq(s.dive.clock, 160); eq(s.dive.floorStart, tick)
  eq(s.player.health, math.min(1000, hp + DIVE.healOnDescend))
  eq(s.player.weapon, "dagger"); eq(s.player.rawFish, 2)
  eq(s.roomId, s.floor.entrance)
  eq(s.player.x, balance.player.startX); eq(s.player.y, balance.player.startY)
end)

test("healing on descent stops at max health", function()
  local s = game.new(5)
  s.player.health = 900; s.player.maxHealth = 1000
  beatGuardAndDescend(s, 5)
  s.player.health = 995
  game.apply(s, { type = "deeper" })
  eq(s.player.health, 1000)
end)

test("deeper floors: enemies 20% tougher per floor; floor 2 adds beetles, floor 3 imps", function()
  local floorGen2 = require("rules.floor")
  for seed = 1, 100 do
    for depth = 1, 3 do
      local f = floorGen2.generate(rng.new(seed), depth)
      local scale = 1 + 0.2 * (depth - 1)
      for id = 1, #f.rooms do
        local rm = f.rooms[id]
        for i = 1, #rm.enemies do
          local e = rm.enemies[i]
          local def = enemyDefs[e.kind]
          eq(e.maxHealth, math.floor(def.health * scale + 0.5))
          eq(e.damage, math.floor(def.attack.damage * scale + 0.5))
          if depth == 1 then truthy(e.kind == "rat" or e.kind == "guard", "floor 1: " .. e.kind) end
          if depth == 2 then truthy(e.kind ~= "imp", "no imps on floor 2") end
        end
        if rm.kind == "ore" and depth == 2 then eq(rm.enemies[1].kind, "beetle") end
        if rm.kind == "ore" and depth == 3 then eq(rm.enemies[1].kind, "imp") end
      end
    end
  end
end)

test("a scaled enemy hits for its scaled damage", function()
  local s = setup(5, 4, {})
  local rm = game.room(s)
  rm.enemies = { game.makeEnemy("rat", nil, 6, 4, 1.4) }
  game.declareIntent(s, rm.enemies[1], 0)
  eq(game.intentInfo(s, rm.enemies[1]).damage, 6)
  waitUntil(s, RAT.attack.warning)
  eq(s.player.health, 20 - 6)
end)

test("the same seed gives the same floors, however you play", function()
  local a, b = game.new(42), game.new(42)
  for _ = 1, 30 do game.apply(b, WAIT) end
  for _, s in ipairs({ a, b }) do
    s.player.health = 900; s.player.maxHealth = 1000
    beatGuardAndDescend(s, 42)
    game.apply(s, { type = "deeper" })
  end
  eq(dump(a.floor), dump(b.floor))
end)

test("Trained: mining, cooking, fishing 1 tick faster, the anvil 2", function()
  local novice, trained = {}, {}
  for _, pair in ipairs({ { novice, "novice" }, { trained, "trained" } }) do
    local s = game.new(5, { preset = pair[2] })
    s.player.ore = 9; s.player.rawFish = 1; s.player.weapon = "dagger"
    local rm = game.room(s)
    local px, py = s.player.x, s.player.y
    rm.stations = {
      { kind = "vein", x = px - 1, y = py, uses = 3 }, { kind = "anvil", x = px + 1, y = py },
      { kind = "fishing", x = px, y = py - 1, uses = 3 }, { kind = "campfire", x = px, y = py + 1 },
    }
    local opts = game.useOptions(s)
    for i = 1, #opts do pair[1][opts[i].option] = opts[i].cost end
  end
  eq(trained.mine, novice.mine - 1); eq(trained.fish, novice.fish - 1); eq(trained.cook, novice.cook - 1)
  eq(trained["craft:dagger"], novice["craft:dagger"] - 2); eq(trained.heat, novice.heat)
end)

test("a whole 3-floor dive on 10 seeds ends 'completed'; leaving early ends 'left'", function()
  for seed = 1, 10 do
    local s = game.new(seed)
    s.player.health = 900; s.player.maxHealth = 1000
    useAt(s, "vein", "mine"); useAt(s, "vein", "mine")
    useAt(s, "anvil", "craft:dagger")
    for depth = 1, 3 do
      eq(s.dive.depth, depth)
      beatGuardAndDescend(s, seed)
      eq(s.phase, "cleared", "seed " .. seed .. " floor " .. depth)
      if depth < 3 then truthy(game.apply(s, { type = "deeper" })) end
    end
    eq((game.apply(s, { type = "deeper" })), false, "no floor 4")
    truthy(game.apply(s, { type = "leave" }))
    eq(s.phase, "ended"); eq(s.dive.result, "completed"); eq(s.over, "completed")
    eq(s.dive.floorsCleared, 3)
    truthy(s.dive.banked >= 3 * (DIVE.floorClearMarks + enemyDefs.guard.marks))
  end
  local s = game.new(3)
  s.player.health = 900; s.player.maxHealth = 1000
  beatGuardAndDescend(s, 3)
  truthy(game.apply(s, { type = "leave" }))
  eq(s.dive.result, "left"); eq(s.over, "left"); eq(s.dive.floorsCleared, 1)
end)

print("determinism")

-- kinds = nil plays a whole generated floor; otherwise a test room with those enemies.
local function playRandom(seed, botSeed, maxActions, kinds)
  local s = kinds and game.newRoom(seed, { enemies = kinds }) or game.new(seed)
  local r = rng.new(botSeed)
  local n = 0
  while (not s.over or s.phase == "cleared") and n < maxActions do
    local legal = game.legalActions(s)
    assert(#legal > 0, "no legal actions")
    local a = legal[rng.int(r, 1, #legal)]
    local ok, err = game.apply(s, a)
    assert(ok, "legal action rejected: " .. tostring(err))
    n = n + 1
  end
  return s, n
end

test("same seed gives the same spawn", function()
  eq(dump(game.new(12345)), dump(game.new(12345)))
  eq(dump(game.newRoom(12345)), dump(game.newRoom(12345)))
  truthy(dump(game.new(1)) ~= dump(game.new(2)), "different seeds should differ")
end)

test("same seed and same actions give the same result", function()
  for seed = 1, 20 do
    local kinds = seed % 2 == 0 and balance.encounters[seed % #balance.encounters + 1].enemies or nil
    local a = playRandom(seed, seed * 7, 300, kinds)
    local b = playRandom(seed, seed * 7, 300, kinds)
    eq(dump(a), dump(b), "seed " .. seed)
  end
end)

print("bot")

test("1,000 random games of up to 500 actions run without errors (half on whole floors)", function()
  local won, lost, capped = 0, 0, 0
  for g = 1, balance.bot.games do
    local kinds = g % 2 == 0 and balance.encounters[g % #balance.encounters + 1].enemies or nil
    local s, n = playRandom(g, g + 99991, balance.bot.maxActions, kinds)
    truthy(s.player.health >= 0 and s.player.health <= s.player.maxHealth, "health out of range")
    truthy(s.player.cookedFish >= 0 and s.player.rawFish >= 0 and s.player.ore >= 0, "negative items")
    for i = 1, #game.enemies(s) do
      local e = game.enemies(s)[i]
      if e.alive and e.readyAt < s.tick then error("enemy left behind in time") end
      truthy(e.health >= 0, "negative enemy health")
      if e.alive then truthy(not game.isWall(s, e.x, e.y), "enemy inside wall") end
    end
    if s.over == "won" or s.over == "completed" or s.over == "left" then won = won + 1
    elseif s.over == "lost" then lost = lost + 1
    else capped = capped + 1; eq(n, balance.bot.maxActions) end
  end
  print(string.format("        won %d, lost %d, hit cap %d", won, lost, capped))
end)

print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)

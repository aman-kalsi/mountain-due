-- Run from the repo root:  luajit tests/run.lua
package.path = "./?.lua;" .. package.path

local balance = require("data.balance")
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

-- A state with the player at (px, py) and rats placed exactly, all intents
-- declared at tick 0. `rats` is an array of {x, y}.
local function setup(px, py, rats)
  local s = game.new(1)
  s.player.x, s.player.y = px, py
  s.rats = {}
  for i = 1, #rats do
    s.rats[i] = game.makeRat(i, rats[i][1], rats[i][2])
  end
  for i = 1, #s.rats do game.declareIntent(s, s.rats[i], 0) end
  return s
end

local function move(dir) return { type = "move", dir = dir } end
local WAIT, EAT = { type = "wait" }, { type = "eat" }

local function hasEvent(events, typ)
  for i = 1, #events do if events[i].type == typ then return events[i] end end
  return nil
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

test("new game: player, fish, rats spawn at least 4 steps away", function()
  for seed = 1, 200 do
    local s = game.new(seed)
    eq(s.player.health, balance.player.maxHealth)
    eq(s.player.fish, balance.player.startFish)
    eq(#s.rats, balance.rat.count)
    local dist = game.distances(s, s.player.x, s.player.y)
    for i = 1, #s.rats do
      local r = s.rats[i]
      truthy(not game.isWall(s, r.x, r.y), "rat in wall")
      truthy(dist[r.y][r.x] >= balance.rat.minSpawnDistance, "rat too close, seed " .. seed)
      eq(r.intent, "step")
      eq(r.readyAt, balance.rat.stepCost)
    end
    truthy(s.rats[1].x ~= s.rats[2].x or s.rats[1].y ~= s.rats[2].y, "rats share a tile")
  end
end)

print("tick costs")

test("step costs 1, wait costs 1", function()
  local s = setup(5, 4, { { 1, 1 } })
  s.rats[1].readyAt = 100
  local ok = game.apply(s, move("left"))
  truthy(ok)
  eq(s.player.x, 4); eq(s.tick, 1); eq(s.player.readyAt, 1)
  game.apply(s, WAIT)
  eq(s.tick, 2)
end)

test("stab costs 4 and deals 3", function()
  local s = setup(5, 4, { { 6, 4 } })
  local ok, events = game.apply(s, move("right"))
  truthy(ok)
  truthy(hasEvent(events, "stab"))
  eq(s.rats[1].health, balance.rat.maxHealth - 3)
  eq(s.player.x, 5, "stabbing does not move you")
  eq(s.player.readyAt, 4)
  eq(s.tick, 4)
end)

test("eat costs 3 and heals 8", function()
  local s = setup(5, 4, { { 1, 1 } })
  s.rats[1].readyAt = 100
  s.player.health = 10
  truthy(game.apply(s, EAT))
  eq(s.player.health, 18); eq(s.player.fish, 1); eq(s.tick, 3)
end)

test("describe reports kind and cost without changing state", function()
  local s = setup(5, 4, { { 6, 4 } })
  local before = dump(s)
  local k, c = game.describe(s, move("right"))
  eq(k, "stab"); eq(c, 4)
  k, c = game.describe(s, move("left"))
  eq(k, "step"); eq(c, 1)
  eq(dump(s), before)
end)

test("rat step intent costs 2 and moves toward player", function()
  local s = setup(5, 4, { { 1, 4 } })
  eq(s.rats[1].intent, "step"); eq(s.rats[1].readyAt, 2)
  game.apply(s, WAIT) -- tick 1
  eq(s.rats[1].x, 1)
  game.apply(s, WAIT) -- tick 2: rat steps
  eq(s.rats[1].x, 2)
  eq(s.rats[1].readyAt, 4)
end)

test("rat takes the larger axis first, horizontal on a tie", function()
  local s = setup(5, 4, { { 3, 1 } }) -- dx=2, dy=3: vertical first
  s.tick, s.player.readyAt = 2, 2
  s.rats[1].readyAt = 2
  game.apply(s, WAIT)
  eq(s.rats[1].x, 3); eq(s.rats[1].y, 2)
  local t = setup(5, 4, { { 3, 2 } }) -- dx=2, dy=2: horizontal first
  t.tick, t.player.readyAt = 2, 2
  t.rats[1].readyAt = 2
  game.apply(t, WAIT)
  eq(t.rats[1].x, 4); eq(t.rats[1].y, 2)
end)

test("rat falls back to the other axis when blocked by a pillar", function()
  local s = setup(4, 5, { { 3, 2 } })
  -- larger axis is vertical, (3,3) is a pillar, so try horizontal (4,2)
  s.rats[1].readyAt = 1
  game.apply(s, WAIT)
  eq(s.rats[1].x, 4); eq(s.rats[1].y, 2)
end)

test("rat stays put when both closing moves are blocked", function()
  -- rat at (2,3): player at (4,4) -> dx=2 (right to pillar (3,3)), dy=1 (down to (2,4))
  local s = setup(4, 4, { { 2, 3 }, { 2, 4 } })
  s.rats[1].readyAt = 1
  s.rats[2].readyAt = 100
  local _, events = game.apply(s, WAIT)
  eq(s.rats[1].x, 2); eq(s.rats[1].y, 3)
  truthy(hasEvent(events, "ratBlocked"))
end)

test("step intent resolving while adjacent stays put and declares bite", function()
  local s = setup(5, 4, { { 6, 4 } })
  s.rats[1].intent, s.rats[1].readyAt = "step", 1
  game.apply(s, WAIT)
  eq(s.rats[1].x, 6)
  eq(s.rats[1].intent, "bite")
  eq(s.rats[1].readyAt, 1 + balance.rat.biteCost)
end)

print("tie order")

test("on a tie, the rat resolves before the player acts", function()
  local s = setup(5, 4, { { 6, 4 } })
  eq(s.rats[1].intent, "bite"); eq(s.rats[1].readyAt, 5)
  game.apply(s, move("right")) -- stab, player ready at 4
  eq(s.player.health, 20)
  local _, events = game.apply(s, WAIT) -- player ready at 5 == bite
  truthy(hasEvent(events, "bite"), "bite should land at the tied tick")
  eq(s.player.health, 16)
  eq(s.tick, 5)
end)

test("tied rats resolve in array order", function()
  local s = setup(5, 4, { { 5, 1 }, { 5, 7 } })
  s.rats[1].readyAt, s.rats[2].readyAt = 1, 1
  local _, events = game.apply(s, WAIT)
  local order = {}
  for i = 1, #events do if events[i].rat then order[#order + 1] = events[i].rat end end
  eq(order[1], 1); eq(order[2], 2)
end)

test("timeline lists rats before the player on a tie", function()
  local s = setup(5, 4, { { 1, 1 } })
  s.rats[1].readyAt = 0
  local tl = game.timeline(s)
  eq(tl[1].who, "rat 1"); eq(tl[2].who, "you")
end)

print("illegal actions")

test("walking into a wall or pillar is illegal and costs nothing", function()
  local s = setup(1, 1, { { 9, 7 } })
  local before = dump(s)
  local ok, reason = game.apply(s, move("up"))
  eq(ok, false); truthy(type(reason) == "string")
  ok = game.apply(s, move("left"))
  eq(ok, false)
  local t = setup(3, 4, { { 9, 7 } })
  ok = game.apply(t, move("up")) -- pillar at (3,3)
  eq(ok, false)
  eq(dump(s), before)
end)

test("eating with no fish or at full health is illegal", function()
  local s = setup(5, 4, { { 1, 1 } })
  local before = dump(s)
  eq((game.apply(s, EAT)), false, "full health")
  eq(dump(s), before)
  s.player.health, s.player.fish = 10, 0
  before = dump(s)
  eq((game.apply(s, EAT)), false, "no fish")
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

print("eating")

test("eating heals up to max only", function()
  local s = setup(5, 4, { { 1, 1 } })
  s.rats[1].readyAt = 100
  s.player.health = 17
  local _, events = game.apply(s, EAT)
  eq(s.player.health, 20)
  eq(hasEvent(events, "eat").healed, 3)
end)

test("two fish, then no more", function()
  local s = setup(5, 4, { { 1, 1 } })
  s.rats[1].readyAt = 100
  s.player.health = 1
  truthy(game.apply(s, EAT)); truthy(game.apply(s, EAT))
  eq(s.player.health, 17); eq(s.player.fish, 0)
  eq((game.apply(s, EAT)), false)
end)

print("the key trick")

test("stab (4) then step (1) dodges a 5-tick bite", function()
  local s = setup(5, 4, { { 6, 4 } })
  eq(s.rats[1].intent, "bite"); eq(s.rats[1].readyAt, 5)
  truthy(game.apply(s, move("right"))) -- stab, tick 4
  eq(s.tick, 4)
  local ok, events = game.apply(s, move("left")) -- step away, tick 5
  truthy(ok)
  truthy(hasEvent(events, "miss"), "bite should miss")
  truthy(not hasEvent(events, "bite"))
  eq(s.player.health, 20)
  eq(s.stats.damageTaken, 0)
  eq(s.rats[1].intent, "step", "rat declares step after missing at range")
end)

test("stab then stab does not dodge", function()
  local s = setup(5, 4, { { 6, 4 } })
  game.apply(s, move("right"))
  local _, events = game.apply(s, move("right"))
  truthy(hasEvent(events, "bite"))
  eq(s.player.health, 16)
end)

print("win and loss")

test("killing both rats wins", function()
  local s = setup(5, 4, { { 6, 4 }, { 4, 4 } })
  s.player.health = 1000; s.player.maxHealth = 1000
  local events
  for _ = 1, 3 do _, events = game.apply(s, move("right")) end
  truthy(hasEvent(events, "kill")); eq(s.rats[1].alive, false)
  eq(s.over, nil)
  for _ = 1, 3 do _, events = game.apply(s, move("left")) end
  truthy(hasEvent(events, "win"))
  eq(s.over, "won")
  eq((game.apply(s, WAIT)), false)
end)

test("dead rats are not stabbed again; their tile is free", function()
  local s = setup(5, 4, { { 6, 4 }, { 1, 7 } })
  s.player.health = 1000; s.player.maxHealth = 1000
  for _ = 1, 3 do game.apply(s, move("right")) end
  eq(s.rats[1].alive, false)
  local k = game.describe(s, move("right"))
  eq(k, "step")
end)

test("reaching 0 health loses and stops time immediately", function()
  local s = setup(5, 4, { { 6, 4 }, { 4, 4 } })
  s.player.health = 4
  -- both bites land at tick 5; rat 1 kills, rat 2 must not act
  local _, events
  for _ = 1, 5 do
    _, events = game.apply(s, WAIT)
    if s.over then break end
  end
  eq(s.over, "lost")
  eq(s.player.health, 0)
  eq(s.tick, 5)
  local bites = 0
  for i = 1, #events do if events[i].type == "bite" then bites = bites + 1 end end
  eq(bites, 1, "second rat must not act after the player dies")
  eq(s.rats[2].readyAt, 5, "second rat untouched")
  eq(s.stats.damageTaken, 4)
  eq((game.apply(s, WAIT)), false)
end)

print("determinism")

local function playRandom(seed, botSeed, maxActions)
  local s = game.new(seed)
  local r = rng.new(botSeed)
  local n = 0
  while not s.over and n < maxActions do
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
  truthy(dump(game.new(1)) ~= dump(game.new(2)), "different seeds should differ")
end)

test("same seed and same actions give the same result", function()
  for seed = 1, 20 do
    local a = playRandom(seed, seed * 7, 300)
    local b = playRandom(seed, seed * 7, 300)
    eq(dump(a), dump(b), "seed " .. seed)
  end
end)

print("bot")

test("1,000 random games of up to 500 actions run without errors", function()
  local won, lost, capped = 0, 0, 0
  for g = 1, balance.bot.games do
    local s, n = playRandom(g, g + 99991, balance.bot.maxActions)
    -- invariants
    truthy(s.player.health >= 0 and s.player.health <= s.player.maxHealth, "health out of range")
    truthy(s.player.fish >= 0, "negative fish")
    truthy(s.tick >= 0)
    for i = 1, #s.rats do
      local rt = s.rats[i]
      truthy(rt.health >= 0, "negative rat health")
      if rt.alive then truthy(not game.isWall(s, rt.x, rt.y), "rat inside wall") end
    end
    if s.over == "won" then won = won + 1
    elseif s.over == "lost" then lost = lost + 1
    else capped = capped + 1; eq(n, balance.bot.maxActions) end
  end
  print(string.format("        won %d, lost %d, hit cap %d", won, lost, capped))
end)

print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)

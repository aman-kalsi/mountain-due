-- Game state and actions. Pure Lua 5.1: no engine calls, no global RNG.
--
-- Public API:
--   game.new(seed, opts)          -> a dive (mode "floor"), on floor 1
--                                    opts.floors = 3 | 5, opts.preset = "novice" | "trained"
--   game.newRoom(seed, opts)      -> state in one test room (mode "room"; win = kill everything)
--                                    opts.enemies = { kind, ... }, opts.weapons = { id, ... }
--   game.apply(state, action)     -> true, events  |  false, reason
--   game.describe(state, action)  -> kind, cost, detail  |  nil, reason   (no state change)
--   game.useOptions(state)        -> what C can do here: { {station, option, label, cost, ok, reason} }
--   game.legalActions(state)      -> array of actions
--   game.room(state)              -> the room you are in
--   game.threatenedTiles(state)   -> array of {x, y, enemy}
--   game.timeline(state)          -> array of {who, actor, readyAt, ticksLeft}
--   game.intentInfo(state, enemy) -> {name, damage, ticksLeft, stunned, wet}
--
-- Actions:
--   {type="move", dir=D}     step, go through a door, or attack with the held weapon if an
--                            enemy is in reach that way
--   {type="ability", dir=D}  the held weapon's ability (F)
--   {type="swap", slot=n}    hold the weapon in slot n
--   {type="use", station=i, option=o}  use a station next to you (C); without station/option it
--                            does the only thing available, if there is exactly one
--   {type="eat"} {type="wait"}
--   {type="testSwitch"}      testing only: hold the next weapon in weapons.order, free
--   {type="deeper"} {type="leave"}   on the floor-cleared screen only; free
-- D is "up" | "down" | "left" | "right".
--
-- A dive (game.new) has state.phase: "floor" (playing) | "cleared" (took the stairs; deeper or
-- leave) | "ended". "tax" is reserved for floor taxes (Part 5). state.dive holds the floor
-- number, clock and marks; state.dive.result is "died" | "left" | "completed" once ended.
-- state.over is set whenever play is frozen:
--   nil | "won" (test room) | "lost" | "cleared" (took the stairs) | "left" | "completed"

local balance = require("data.balance")
local enemyDefs = require("data.enemies")
local weapons = require("data.weapons")
local stationDefs = require("data.stations")
local rng = require("rules.rng")
local room = require("rules.room")
local enemy = require("rules.enemy")
local floorGen = require("rules.floor")

local game = {}

local DIRS = room.DIRS
local DIR_ORDER = room.DIR_ORDER
game.DIRS = DIRS
game.DIR_ORDER = DIR_ORDER

local AROUND = {
  { -1, -1 }, { 0, -1 }, { 1, -1 },
  { -1, 0 },             { 1, 0 },
  { -1, 1 },  { 0, 1 },  { 1, 1 },
}
local ADJ = { { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }

local function adjacent(ax, ay, bx, by)
  return math.abs(ax - bx) + math.abs(ay - by) == 1
end
game.adjacent = adjacent

local function ticksWord(n) return n .. (n == 1 and " tick" or " ticks") end

-- ---------------------------------------------------------------- map (current room)

local function R(state) return state.floor.rooms[state.roomId] end
game.room = R

function game.inBounds(state, x, y) return room.inBounds(R(state), x, y) end
function game.isPillar(state, x, y) return room.isPillar(R(state), x, y) end
function game.isWall(state, x, y) return room.isWall(R(state), x, y) end
function game.stationAt(state, x, y) return room.stationAt(R(state), x, y) end
function game.enemyAt(state, x, y) return room.enemyAt(R(state), x, y) end
function game.distances(state, sx, sy) return room.distances(R(state), sx, sy) end
function game.enemies(state) return R(state).enemies end

local function occupied(state, x, y)
  if state.player.x == x and state.player.y == y then return true end
  return game.enemyAt(state, x, y) ~= nil
end

-- ---------------------------------------------------------------- enemies

function game.def(e) return enemyDefs[e.kind] end
game.makeEnemy = enemy.make

local function inTiles(tiles, x, y)
  for i = 1, #tiles do
    if tiles[i].x == x and tiles[i].y == y then return true end
  end
  return false
end

-- The tiles a line attack would cover if declared now: a straight line toward the
-- player, up to `range`, stopped by walls. nil if the player is not on such a line.
local function lineTiles(state, e, range)
  local p = state.player
  local dx, dy = p.x - e.x, p.y - e.y
  if (dx ~= 0 and dy ~= 0) or (dx == 0 and dy == 0) then return nil end
  if math.abs(dx) + math.abs(dy) > range then return nil end
  local sx = dx > 0 and 1 or (dx < 0 and -1 or 0)
  local sy = dy > 0 and 1 or (dy < 0 and -1 or 0)
  local tiles = {}
  for i = 1, range do
    local x, y = e.x + sx * i, e.y + sy * i
    if game.isWall(state, x, y) then break end
    tiles[#tiles + 1] = { x = x, y = y }
  end
  if inTiles(tiles, p.x, p.y) then return tiles end
  return nil
end

local function ringTiles(state, e, offsets)
  local tiles = {}
  for i = 1, #offsets do
    local x, y = e.x + offsets[i][1], e.y + offsets[i][2]
    if not game.isWall(state, x, y) then tiles[#tiles + 1] = { x = x, y = y } end
  end
  return tiles
end

-- Tiles this enemy's attack covers right now. Line attacks use the tiles fixed at
-- declaration; the others follow the enemy (so a pushed enemy's reach moves with it).
function game.attackTiles(state, e)
  local atk = enemyDefs[e.kind].attack
  if atk.shape == "line" then return e.targets or {} end
  if atk.shape == "around" then return ringTiles(state, e, AROUND) end
  return ringTiles(state, e, ADJ)
end

-- Tiles the attack would cover if declared now, or nil if the player is out of reach.
local function attackIfDeclared(state, e)
  local atk = enemyDefs[e.kind].attack
  local tiles
  if atk.shape == "line" then
    tiles = lineTiles(state, e, atk.range)
  elseif atk.shape == "around" then
    tiles = ringTiles(state, e, AROUND)
  else
    tiles = ringTiles(state, e, ADJ)
  end
  if tiles and inTiles(tiles, state.player.x, state.player.y) then return tiles end
  return nil
end

local function isWet(e, now)
  return e.wetUntil ~= nil and now < e.wetUntil
end

-- Ticks this enemy's next step takes (slower while wet).
function game.moveCost(e, now)
  local c = enemyDefs[e.kind].moveCost
  if isWet(e, now) then c = c + balance.combos.wetExtraTicks end
  return c
end

-- Declare the enemy's next intent at tick `now`.
function game.declareIntent(state, e, now)
  local def = enemyDefs[e.kind]
  local tiles = attackIfDeclared(state, e)
  e.stunned = false
  if tiles then
    e.intent = "attack"
    e.readyAt = now + def.attack.warning
    e.targets = def.attack.shape == "line" and tiles or nil
  else
    e.intent = "step"
    e.readyAt = now + game.moveCost(e, now)
    e.targets = nil
  end
end

-- Try to move one tile toward the player. Larger-distance axis first
-- (horizontal on a tie), then the other axis if it also closes distance.
local function enemyStep(state, e)
  local p = state.player
  local dx, dy = p.x - e.x, p.y - e.y
  local sx = dx > 0 and 1 or (dx < 0 and -1 or 0)
  local sy = dy > 0 and 1 or (dy < 0 and -1 or 0)

  local tries = {}
  if math.abs(dx) >= math.abs(dy) then
    if sx ~= 0 then tries[#tries + 1] = { sx, 0 } end
    if sy ~= 0 then tries[#tries + 1] = { 0, sy } end
  else
    if sy ~= 0 then tries[#tries + 1] = { 0, sy } end
    if sx ~= 0 then tries[#tries + 1] = { sx, 0 } end
  end

  for i = 1, #tries do
    local nx, ny = e.x + tries[i][1], e.y + tries[i][2]
    if not game.isWall(state, nx, ny) and not occupied(state, nx, ny) then
      e.x, e.y = nx, ny
      return true
    end
  end
  return false
end

local function indexOf(state, e)
  local list = game.enemies(state)
  for i = 1, #list do
    if list[i] == e then return i end
  end
  return nil
end

local function hurtPlayer(state, amount, source, events, now, text, enemyIndex)
  local p = state.player
  local dmg = math.min(amount, p.health)
  p.health = p.health - dmg
  state.stats.damageTaken = state.stats.damageTaken + dmg
  events[#events + 1] = { type = "hit", damage = amount, tick = now, target = "player",
    x = p.x, y = p.y, enemy = enemyIndex, text = text }
  if p.health <= 0 then
    p.health = 0
    state.over = "lost"
    state.killedBy = source
    events[#events + 1] = { type = "lose", tick = now, text = "You died." }
    local dv = state.dive
    if dv then
      dv.lost = dv.lost + dv.floorMarks
      dv.floorMarks = 0
      dv.result = "died"
      state.phase = "ended"
    end
  end
end

-- An enemy dies: count it and pay its marks (in a dive).
local function killEnemy(state, e, now, events)
  e.alive = false
  state.stats.kills = state.stats.kills + 1
  local marks = 0
  if state.dive then
    marks = enemyDefs[e.kind].marks or 0
    state.dive.floorMarks = state.dive.floorMarks + marks
  end
  events[#events + 1] = { type = "kill", enemy = indexOf(state, e), tick = now, marks = marks,
    target = "enemy", x = e.x, y = e.y,
    text = e.title .. " dies." .. (marks > 0 and (" +" .. marks .. " marks.") or "") }
end

-- Resolve one enemy's intent at its readyAt, then declare the next one.
local function resolveEnemy(state, e, events)
  local p = state.player
  local def = enemyDefs[e.kind]
  local now = e.readyAt
  local idx = indexOf(state, e)
  state.tick = now

  if e.intent == "attack" then
    local atk = def.attack
    if inTiles(game.attackTiles(state, e), p.x, p.y) then
      local dmg = e.damage or atk.damage
      hurtPlayer(state, dmg, e.name, events, now,
        e.title .. "'s " .. atk.name .. " hits you for " .. dmg .. ".", idx)
    else
      events[#events + 1] = { type = "miss", enemy = idx, tick = now, target = "player", x = p.x, y = p.y,
        text = e.title .. "'s " .. atk.name .. " misses." }
    end
  else -- step: unless already in reach, in which case it just declares the attack
    if not attackIfDeclared(state, e) then
      if enemyStep(state, e) then
        events[#events + 1] = { type = "enemyStep", enemy = idx, x = e.x, y = e.y, tick = now,
          text = e.title .. " moves closer." }
      else
        events[#events + 1] = { type = "enemyBlocked", enemy = idx, tick = now,
          text = e.title .. " is blocked." }
      end
    end
  end

  game.declareIntent(state, e, now)
end

-- Slow healing: while hurt, +1 health every regenTicks ticks, counted from when you
-- last were at full health. Applied for every tick up to and including `upTo`.
local function regenerate(state, upTo, events)
  local p = state.player
  local every = balance.player.regenTicks
  if not every or every <= 0 then return end
  if p.health >= p.maxHealth then
    p.regenAt = upTo + every
    return
  end
  while p.regenAt <= upTo and p.health < p.maxHealth do
    p.health = p.health + 1
    events[#events + 1] = { type = "regen", tick = p.regenAt, healed = 1, x = p.x, y = p.y,
      text = "You recover 1 health." }
    p.regenAt = p.regenAt + every
  end
  if p.health >= p.maxHealth then p.regenAt = upTo + every end
end

-- The floor clock, for every tick up to and including `upTo`: a warning when little is left,
-- then overtime penalties (floor marks, and health if overtimeDamage > 0) once it runs out.
local function clockTicks(state, upTo, events)
  local dv = state.dive
  if not dv or state.phase ~= "floor" then return end
  local d = balance.dive
  local endsAt = dv.floorStart + dv.clock
  if not dv.warned and endsAt - d.warnAt <= upTo and endsAt > upTo then
    dv.warned = true
    events[#events + 1] = { type = "clockWarning", tick = endsAt - d.warnAt,
      text = d.warnAt .. " ticks left on the clock. Then the mountain starts taking its due." }
  end
  while dv.penaltyAt <= upTo and not state.over do
    local at = dv.penaltyAt
    local lost = math.min(d.overtimeMarks, dv.floorMarks)
    dv.floorMarks = dv.floorMarks - lost
    dv.lost = dv.lost + lost
    dv.penaltyAt = at + d.overtimeEvery
    local parts = {}
    if d.overtimeDamage > 0 then parts[#parts + 1] = d.overtimeDamage .. " health" end
    if lost > 0 then parts[#parts + 1] = lost .. " floor marks" end
    local text = #parts > 0 and ("Overtime: the mountain takes " .. table.concat(parts, " and ") .. ".")
      or "Overtime: nothing left for the mountain to take."
    events[#events + 1] = { type = "overtime", tick = at, marks = lost, text = text }
    if d.overtimeDamage > 0 then
      hurtPlayer(state, d.overtimeDamage, "the mountain (overtime)", events, at, text)
    end
  end
end

-- Everything that happens with time alone, up to tick `upTo`.
local function passTime(state, upTo, events)
  clockTicks(state, upTo, events)
  if not state.over then regenerate(state, upTo, events) end
end

-- Next living enemy in the current room with readyAt <= limit: lowest readyAt,
-- array order on ties.
local function nextEnemy(state, limit)
  local best = nil
  local list = game.enemies(state)
  for i = 1, #list do
    local e = list[i]
    if e.alive and e.readyAt <= limit and (best == nil or e.readyAt < best.readyAt) then
      best = e
    end
  end
  return best
end

-- Advance time up to the player's readyAt. Only the current room's enemies act.
-- Enemies go before the player on ties.
local function advance(state, events)
  local p = state.player
  while not state.over do
    local e = nextEnemy(state, p.readyAt)
    if not e then break end
    passTime(state, e.readyAt - 1, events) -- enemies act first on the same tick
    if state.over then break end
    resolveEnemy(state, e, events)
  end
  if not state.over then passTime(state, p.readyAt, events) end
  if not state.over then
    state.tick = p.readyAt
  end
end

function game.aliveCount(state)
  return room.livingEnemies(R(state))
end

-- ---------------------------------------------------------------- weapons

function game.weapon(state)
  return weapons[state.player.weapon]
end

-- Damage after armor: each hit loses `armor`, but always does at least 1.
function game.armored(damage, armor)
  return math.max(1, damage - (armor or 0))
end

-- The enemy a weapon (or ability) with `reach` would hit in direction `dir`, and how far.
-- Reach passes over empty floor only: a wall stops it, and the first enemy is the target.
local function targetInDir(state, dir, reach)
  local p = state.player
  local d = DIRS[dir]
  for i = 1, reach do
    local x, y = p.x + d[1] * i, p.y + d[2] * i
    if game.isWall(state, x, y) then return nil end
    local e = game.enemyAt(state, x, y)
    if e then return e, i end
  end
  return nil
end

local function weaponDamage(w, dist)
  if dist == 1 and w.closeDamage then return w.closeDamage end
  return w.damage
end

local function owns(p, id)
  for i = 1, 3 do if p.weapons[i] == id then return true end end
  return false
end

local function freeSlot(p)
  for i = 1, 3 do if not p.weapons[i] then return i end end
  return nil
end

-- ---------------------------------------------------------------- setup

local function newPlayer(x, y)
  local b = balance.player
  return {
    x = x, y = y,
    health = b.maxHealth, maxHealth = b.maxHealth,
    rawFish = b.startRawFish, cookedFish = b.startCookedFish, ore = b.startOre,
    fireHits = 0,          -- the next N hits are Fire
    readyAt = 0,
    weapons = {},          -- slots 1..3, weapon ids
    weapon = "fists",      -- held weapon id
    abilityReadyAt = 0,
    regenAt = balance.player.regenTicks, -- next tick that heals 1 (while hurt)
  }
end

local function giveWeapons(p, list)
  for i = 1, #list do p.weapons[i] = list[i] end
  if list[1] then p.weapon = list[1] end
end

-- Enter room `id` at tick `now`: living enemies declare a fresh intent.
local function enterRoom(state, id, now)
  state.roomId = id
  local rm = R(state)
  rm.visited = true
  for i = 1, #rm.enemies do
    local e = rm.enemies[i]
    if e.alive then game.declareIntent(state, e, now) end
  end
end

-- Each floor has its own generator, from the seed and the floor number, so the same seed
-- always gives the same floors however you play.
local function floorRng(seed, depth)
  local m = balance.rng.modulus
  local r = rng.new((seed % (m - 1)) + depth * 1000003)
  for _ = 1, 4 do rng.next(r) end -- spread out nearby seeds
  return r
end

-- Ticks on floor `depth`'s clock.
function game.clockFor(depth)
  local d = balance.dive
  return math.max(d.clockMin, d.clockFirst - d.clockStep * (depth - 1))
end

-- Start floor `depth` at the current tick: new rooms, the clock reset, you at the entrance.
local function startFloor(state, depth)
  local dv = state.dive
  local p = state.player
  dv.depth = depth
  dv.floorStart = state.tick
  dv.clock = game.clockFor(depth)
  dv.penaltyAt = dv.floorStart + dv.clock
  dv.warned = false
  dv.floorMarks = 0
  dv.floorStats = { kills = state.stats.kills, damageTaken = state.stats.damageTaken }
  state.floor = floorGen.generate(floorRng(state.seed, depth), depth)
  p.x, p.y = balance.player.startX, balance.player.startY
  p.readyAt = state.tick
  state.phase = "floor"
  state.over = nil
  enterRoom(state, state.floor.entrance, state.tick)
end

function game.new(seed, opts)
  opts = opts or {}
  seed = math.floor(tonumber(seed) or 1)
  local floors = opts.floors or balance.dive.defaultLength
  local preset = opts.preset or "novice"
  assert(balance.presets[preset], "unknown preset: " .. tostring(preset))
  local state = {
    mode = "floor",
    seed = seed,
    rng = rng.new(seed),
    tick = 0,
    floor = nil,
    roomId = 1,
    player = newPlayer(balance.player.startX, balance.player.startY),
    over = nil,
    killedBy = nil,
    stats = { damageTaken = 0, actions = 0, kills = 0 },
    phase = "floor",
    dive = {
      floors = floors, preset = preset,
      depth = 1, floorsCleared = 0,
      banked = 0, floorMarks = 0, lost = 0,
      result = nil, lastFloor = nil,
    },
  }
  giveWeapons(state.player, balance.player.startWeapons)
  startFloor(state, 1)
  return state
end

function game.newRoom(seed, opts)
  opts = opts or {}
  seed = math.floor(tonumber(seed) or 1)
  local b = balance
  local rm = room.new(1, "test", b.room.width, b.room.height)
  rm.name = "Test room"
  for i = 1, #b.room.pillars do
    rm.pillars[i] = { x = b.room.pillars[i].x, y = b.room.pillars[i].y }
  end
  local state = {
    mode = "room",
    seed = seed,
    rng = rng.new(seed),
    tick = 0,
    floor = { rooms = { rm }, cells = { { 1 } }, entrance = 1, stairway = 1, gridW = 1, gridH = 1 },
    roomId = 1,
    player = newPlayer(b.player.startX, b.player.startY),
    over = nil,
    killedBy = nil,
    stats = { damageTaken = 0, actions = 0, kills = 0 },
  }
  state.player.cookedFish = b.testRoom.cookedFish
  giveWeapons(state.player, opts.weapons or b.testRoom.weapons)

  -- Candidate spawn tiles in fixed scan order.
  local dist = room.distances(rm, state.player.x, state.player.y)
  local candidates = {}
  for y = 1, rm.height do
    for x = 1, rm.width do
      local d = dist[y][x]
      if d and d >= b.spawnDistance then candidates[#candidates + 1] = { x = x, y = y } end
    end
  end
  local kinds = opts.enemies or b.encounters[1].enemies
  local nums = enemy.names(kinds)
  for i = 1, #kinds do
    local c = table.remove(candidates, rng.int(state.rng, 1, #candidates))
    rm.enemies[i] = enemy.make(kinds[i], nums[i], c.x, c.y)
  end
  enterRoom(state, 1, 0)
  return state
end

-- ---------------------------------------------------------------- stations

local function stationsNextToPlayer(state)
  local rm, p = R(state), state.player
  local out = {}
  for i = 1, #rm.stations do
    local s = rm.stations[i]
    if adjacent(s.x, s.y, p.x, p.y) then out[#out + 1] = i end
  end
  return out
end

-- Everything C could do here, available or not.
function game.useOptions(state)
  local rm, p = R(state), state.player
  local out = {}
  local faster = state.dive and balance.presets[state.dive.preset].faster or {}
  local function add(i, option, label, cost, reason)
    local key = option:match("^(%a+)")
    cost = math.max(1, cost - (faster[key] or 0))
    out[#out + 1] = { station = i, option = option, label = label, cost = cost,
      ok = reason == nil, reason = reason }
  end
  local near = stationsNextToPlayer(state)
  for n = 1, #near do
    local i = near[n]
    local s = rm.stations[i]
    local def = stationDefs[s.kind]
    if s.kind == "vein" then
      add(i, "mine", "Mine ore", def.mineCost, s.uses <= 0 and "The vein is empty." or nil)
    elseif s.kind == "anvil" then
      for r = 1, #def.recipes do
        local rec = def.recipes[r]
        local wname = string.lower(weapons[rec.weapon].name)
        local reason
        if owns(p, rec.weapon) then reason = "You already have a " .. wname .. "."
        elseif p.ore < rec.ore then reason = "Needs " .. rec.ore .. " ore (you have " .. p.ore .. ")."
        elseif not freeSlot(p) then reason = "No free weapon slot." end
        add(i, "craft:" .. rec.weapon, "Forge " .. wname .. " (" .. rec.ore .. " ore)", def.cost, reason)
      end
    elseif s.kind == "fishing" then
      add(i, "fish", "Catch a fish", def.cost, s.uses <= 0 and "No fish left here." or nil)
    elseif s.kind == "campfire" then
      add(i, "cook", "Cook a fish", def.cookCost, p.rawFish <= 0 and "You have no raw fish." or nil)
      add(i, "heat", "Heat weapon (next " .. def.fireHits .. " hits are Fire)", def.heatCost,
        p.weapon == "fists" and "Fists can't hold fire. Hold a weapon." or nil)
    elseif s.kind == "stairs" then
      add(i, "descend", "Take the stairs down", def.cost,
        not room.isCleared(rm) and "Defeat the stair guard first." or nil)
    end
  end
  return out
end

local function describeUse(state, action)
  local opts = game.useOptions(state)
  if #opts == 0 then return nil, "Nothing to use here." end
  if action.option then
    for i = 1, #opts do
      local o = opts[i]
      if o.option == action.option and (action.station == nil or o.station == action.station) then
        if not o.ok then return nil, o.reason end
        return "use", o.cost, { option = o }
      end
    end
    return nil, "You can't do that here."
  end
  local ok = {}
  for i = 1, #opts do if opts[i].ok then ok[#ok + 1] = opts[i] end end
  if #ok == 0 then return nil, opts[1].reason end
  if #ok == 1 then return "use", ok[1].cost, { option = ok[1] } end
  return "use", nil, { choose = true, options = ok }
end

local function makeDust(rm, s)
  local radius = stationDefs.vein.dustRadius
  for y = s.y - radius, s.y + radius do
    for x = s.x - radius, s.x + radius do
      if not room.isWall(rm, x, y) then rm.dust[y][x] = true end
    end
  end
end

local function applyUse(state, o, now, events)
  local rm, p = R(state), state.player
  local s = rm.stations[o.station]
  if o.option == "mine" then
    s.uses = s.uses - 1
    p.ore = p.ore + 1
    makeDust(rm, s)
    events[#events + 1] = { type = "mine", tick = now, x = s.x, y = s.y,
      text = "You mine 1 ore. Dust settles around the vein." }
  elseif o.option:sub(1, 6) == "craft:" then
    local id = o.option:sub(7)
    local rec
    local recipes = stationDefs.anvil.recipes
    for i = 1, #recipes do if recipes[i].weapon == id then rec = recipes[i] end end
    p.ore = p.ore - rec.ore
    p.weapons[freeSlot(p)] = id
    p.weapon = id
    events[#events + 1] = { type = "craft", weapon = id, tick = now,
      text = "You forge a " .. string.lower(weapons[id].name) .. " and take it in hand." }
  elseif o.option == "fish" then
    s.uses = s.uses - 1
    p.rawFish = p.rawFish + 1
    events[#events + 1] = { type = "fish", tick = now, text = "You catch a fish." }
  elseif o.option == "cook" then
    p.rawFish = p.rawFish - 1
    p.cookedFish = p.cookedFish + 1
    events[#events + 1] = { type = "cook", tick = now, text = "You cook a fish." }
  elseif o.option == "heat" then
    p.fireHits = stationDefs.campfire.fireHits
    events[#events + 1] = { type = "heat", tick = now,
      text = "Your " .. string.lower(weapons[p.weapon].name) .. " glows. The next "
        .. p.fireHits .. " hits are Fire." }
  elseif o.option == "descend" then
    state.over = "cleared"
    events[#events + 1] = { type = "descend", tick = now, text = "You take the stairs. Floor cleared." }
    local dv = state.dive
    if dv then
      local bonus = balance.dive.floorClearMarks
      dv.floorMarks = dv.floorMarks + bonus
      dv.lastFloor = {
        depth = dv.depth,
        ticks = now + o.cost - dv.floorStart,
        kills = state.stats.kills - dv.floorStats.kills,
        damageTaken = state.stats.damageTaken - dv.floorStats.damageTaken,
        marks = dv.floorMarks,
      }
      dv.banked = dv.banked + dv.floorMarks
      dv.floorMarks = 0
      dv.floorsCleared = dv.floorsCleared + 1
      state.phase = "cleared"
      events[#events + 1] = { type = "banked", tick = now, marks = dv.lastFloor.marks, bonus = bonus,
        text = "+" .. bonus .. " marks for the floor. " .. dv.lastFloor.marks .. " marks banked." }
    end
  end
end

-- ---------------------------------------------------------------- actions

-- What would this action do, and what does it cost? Never changes state.
-- Returns kind, cost, detail  (detail = { target = enemy, damage = n } for attacks)
-- or nil, reason.
function game.describe(state, action)
  if type(action) ~= "table" then return nil, "Unknown action." end
  if action.type == "deeper" or action.type == "leave" then
    if state.phase ~= "cleared" then return nil, "Only after clearing a floor." end
    local dv = state.dive
    if action.type == "deeper" and dv.depth >= dv.floors then return nil, "This was the last floor." end
    return action.type, 0
  end
  if state.over then return nil, "The game is over." end
  local p = state.player
  local rm = R(state)
  local c = balance.costs
  local w = weapons[p.weapon]

  if action.type == "move" then
    local d = DIRS[action.dir]
    if not d then return nil, "Unknown direction." end
    local e, dist = targetInDir(state, action.dir, w.reach)
    if e then
      return "attack", w.cost, { target = e, damage = game.armored(weaponDamage(w, dist), e.armor) }
    end
    local nx, ny = p.x + d[1], p.y + d[2]
    local door = room.doorAt(rm, nx, ny)
    if door then
      local to = state.floor.rooms[rm.doors[door]]
      local ex, ey = room.entryTile(to, room.OPPOSITE[door])
      if room.enemyAt(to, ex, ey) then return nil, "Something blocks the doorway." end
      return "door", c.door, { room = to }
    end
    if game.isWall(state, nx, ny) then
      if game.stationAt(state, nx, ny) then return nil, "A station is in the way (C to use it)." end
      return nil, "A wall blocks the way."
    end
    return "step", c.step

  elseif action.type == "ability" then
    local a = w.ability
    if not a then return nil, w.name .. " have no ability." end
    if p.abilityReadyAt > state.tick then
      return nil, a.name .. " is ready in " .. ticksWord(p.abilityReadyAt - state.tick) .. "."
    end
    if action.dir == nil then
      for i = 1, #DIR_ORDER do
        if targetInDir(state, DIR_ORDER[i], a.reach) then return "ability", a.cost end
      end
      return nil, "No enemy in reach of " .. a.name .. "."
    end
    if not DIRS[action.dir] then return nil, "Unknown direction." end
    local e = targetInDir(state, action.dir, a.reach)
    if not e then return nil, "No enemy in reach that way." end
    return "ability", a.cost, { target = e, damage = game.armored(a.damage, e.armor) }

  elseif action.type == "swap" then
    local id = p.weapons[action.slot]
    if not id then return nil, "Slot " .. tostring(action.slot) .. " is empty." end
    if id == p.weapon then return nil, "You are already holding the " .. string.lower(weapons[id].name) .. "." end
    return "swap", c.swap

  elseif action.type == "use" then
    return describeUse(state, action)

  elseif action.type == "testSwitch" then
    return "testSwitch", c.testSwitch

  elseif action.type == "eat" then
    if p.cookedFish <= 0 and p.rawFish <= 0 then return nil, "You have no food." end
    if p.health >= p.maxHealth then return nil, "You are already at full health." end
    return "eat", c.eat

  elseif action.type == "wait" then
    return "wait", c.wait
  end
  return nil, "Unknown action."
end

-- Dust fire: everyone in the Dust patch at (x, y) takes damage, then the patch clears.
local function dustFire(state, x, y, now, events)
  local rm, p = R(state), state.player
  local patch = room.dustPatch(rm, x, y)
  if #patch == 0 then return end
  local dmg = balance.combos.dustFireDamage
  events[#events + 1] = { type = "dustFire", tick = now, tiles = patch, x = x, y = y,
    text = "The Dust ignites!" }
  for i = 1, #patch do
    local t = patch[i]
    local e = room.enemyAt(rm, t.x, t.y)
    if e then
      e.health = math.max(0, e.health - dmg)
      events[#events + 1] = { type = "attack", enemy = indexOf(state, e), damage = dmg, tick = now,
        target = "enemy", x = e.x, y = e.y, text = "The fire burns " .. e.name .. " for " .. dmg .. "." }
      if e.health <= 0 then killEnemy(state, e, now, events) end
    end
  end
  for i = 1, #patch do
    local t = patch[i]
    if p.x == t.x and p.y == t.y and not state.over then
      hurtPlayer(state, dmg, "dust fire", events, now, "The fire burns you for " .. dmg .. ".")
    end
    rm.dust[t.y][t.x] = nil
  end
end

local function hitEnemy(state, e, raw, verb, now, events)
  local p = state.player
  local fire = p.fireHits > 0
  if fire then p.fireHits = p.fireHits - 1 end
  local dmg = game.armored(raw, e.armor)
  local x, y = e.x, e.y
  e.health = math.max(0, e.health - dmg)
  events[#events + 1] = { type = "attack", enemy = indexOf(state, e), damage = dmg, tick = now,
    target = "enemy", x = x, y = y, fire = fire,
    text = "You " .. verb .. " " .. e.name .. " for " .. dmg .. (fire and " (Fire)." or ".") }
  if e.health <= 0 then killEnemy(state, e, now, events) end
  if fire and room.hasDust(R(state), x, y) then dustFire(state, x, y, now, events) end
end

local function wasCleared(rm, before, events, now)
  if before > 0 and room.livingEnemies(rm) == 0 then
    local text = rm.kind == "stairway" and "The stair guard falls. The way down is open."
      or "Room cleared."
    events[#events + 1] = { type = "roomCleared", tick = now, text = text }
  end
end

-- Apply a player action. Illegal actions return false and cost nothing.
function game.apply(state, action)
  local kind, cost, detail = game.describe(state, action)
  if not kind then return false, cost end
  if kind == "use" and detail.choose then return false, "Choose what to do here." end

  local p = state.player
  local events = {}
  local now = state.tick

  if kind == "deeper" then
    local dv = state.dive
    local heal = math.min(balance.dive.healOnDescend, p.maxHealth - p.health)
    p.health = p.health + heal
    startFloor(state, dv.depth + 1)
    events[#events + 1] = { type = "deeper", tick = now, depth = dv.depth, healed = heal,
      text = "Floor " .. dv.depth .. "." .. (heal > 0 and (" You catch your breath (+" .. heal .. " health).") or "")
        .. " The clock starts: " .. dv.clock .. " ticks." }
    return true, events
  elseif kind == "leave" then
    local dv = state.dive
    dv.result = dv.floorsCleared >= dv.floors and "completed" or "left"
    state.phase = "ended"
    state.over = dv.result
    events[#events + 1] = { type = "leave", tick = now, text = dv.result == "completed"
      and "You finish the dive." or "You leave the mountain with what you have." }
    return true, events
  end

  local rm = R(state)
  local w = weapons[p.weapon]
  local livingBefore = room.livingEnemies(rm)

  if kind == "step" then
    local d = DIRS[action.dir]
    p.x, p.y = p.x + d[1], p.y + d[2]
    events[#events + 1] = { type = "step", tick = now, text = "You step " .. action.dir .. "." }

  elseif kind == "door" then
    local to = detail.room
    local ex, ey = room.entryTile(to, room.OPPOSITE[action.dir])
    p.x, p.y = ex, ey
    local first = not to.visited
    enterRoom(state, to.id, now)
    events[#events + 1] = { type = "door", room = to.id, tick = now,
      text = (first and "You enter the " or "You return to the ") .. string.lower(to.name) .. "." }

  elseif kind == "attack" then
    local e, dist = targetInDir(state, action.dir, w.reach)
    local verb = (p.weapon == "fists") and "punch" or "hit"
    hitEnemy(state, e, weaponDamage(w, dist), verb, now, events)

  elseif kind == "ability" then
    local a = w.ability
    local e = targetInDir(state, action.dir, a.reach)
    p.abilityReadyAt = now + weapons.abilityCooldown
    if a.kind == "twin" then
      for _ = 1, a.hits do
        if e.alive and not state.over then hitEnemy(state, e, a.damage, "twin-stab", now, events) end
      end
    elseif a.kind == "shove" then
      hitEnemy(state, e, a.damage, "shove", now, events)
      if e.alive and not state.over then
        local d = DIRS[action.dir]
        local moved = 0
        for _ = 1, a.push do
          local nx, ny = e.x + d[1], e.y + d[2]
          if game.isWall(state, nx, ny) or occupied(state, nx, ny) then break end
          e.x, e.y = nx, ny
          moved = moved + 1
        end
        if moved > 0 then
          events[#events + 1] = { type = "push", enemy = indexOf(state, e), tick = now, x = e.x, y = e.y,
            text = e.title .. " is pushed back." }
          if room.hasWater(rm, e.x, e.y) then
            e.wetUntil = now + balance.combos.wetDuration
            events[#events + 1] = { type = "wet", enemy = indexOf(state, e), tick = now, x = e.x, y = e.y,
              target = "enemy",
              text = e.title .. " lands in the water: its moves take " .. balance.combos.wetExtraTicks
                .. " ticks longer for " .. balance.combos.wetDuration .. " ticks." }
          end
        else
          events[#events + 1] = { type = "pushBlocked", enemy = indexOf(state, e), tick = now, x = e.x, y = e.y,
            text = e.title .. " can't be pushed: something is behind it." }
        end
      end
    elseif a.kind == "stun" then
      hitEnemy(state, e, a.damage, "smash", now, events)
      if e.alive and not state.over then
        e.readyAt = e.readyAt + a.delay
        e.stunned = true
        events[#events + 1] = { type = "stun", enemy = indexOf(state, e), tick = now, x = e.x, y = e.y,
          target = "enemy", delay = a.delay,
          text = e.title .. " is stunned: it acts " .. ticksWord(a.delay) .. " later." }
      end
    end

  elseif kind == "swap" then
    p.weapon = p.weapons[action.slot]
    events[#events + 1] = { type = "swap", tick = now,
      text = "You ready the " .. string.lower(weapons[p.weapon].name) .. "." }

  elseif kind == "use" then
    applyUse(state, detail.option, now, events)

  elseif kind == "testSwitch" then
    local order = weapons.order
    local nextIdx = 1
    for i = 1, #order do
      if order[i] == p.weapon then nextIdx = i % #order + 1 end
    end
    p.weapon = order[nextIdx]
    events[#events + 1] = { type = "swap", tick = now,
      text = "(Test) You now hold: " .. weapons[p.weapon].name .. "." }

  elseif kind == "eat" then
    local cooked = p.cookedFish > 0
    local heal = cooked and balance.food.cooked or balance.food.raw
    local healed = math.min(heal, p.maxHealth - p.health)
    p.health = p.health + healed
    if cooked then p.cookedFish = p.cookedFish - 1 else p.rawFish = p.rawFish - 1 end
    events[#events + 1] = { type = "eat", healed = healed, tick = now,
      text = "You eat a " .. (cooked and "cooked" or "raw") .. " fish and heal " .. healed .. "." }

  elseif kind == "wait" then
    events[#events + 1] = { type = "wait", tick = now, text = "You wait." }
  end

  state.stats.actions = state.stats.actions + 1
  p.readyAt = now + cost
  if kind ~= "door" then wasCleared(rm, livingBefore, events, now) end

  if state.over then
    if state.over ~= "lost" then state.tick = p.readyAt end
    return true, events
  end

  if state.mode == "room" and game.aliveCount(state) == 0 then
    state.over = "won"
    state.tick = p.readyAt
    events[#events + 1] = { type = "win", tick = state.tick, text = "Every enemy is dead. You win." }
    return true, events
  end

  advance(state, events)
  return true, events
end

-- Every legal action in a fixed order (for bots and UI hints). Leaves out testSwitch.
function game.legalActions(state)
  local out = {}
  local candidates = {}
  for i = 1, #DIR_ORDER do candidates[#candidates + 1] = { type = "move", dir = DIR_ORDER[i] } end
  for i = 1, #DIR_ORDER do candidates[#candidates + 1] = { type = "ability", dir = DIR_ORDER[i] } end
  for i = 1, 3 do candidates[#candidates + 1] = { type = "swap", slot = i } end
  local uses = game.useOptions(state)
  for i = 1, #uses do
    candidates[#candidates + 1] = { type = "use", station = uses[i].station, option = uses[i].option }
  end
  candidates[#candidates + 1] = { type = "eat" }
  candidates[#candidates + 1] = { type = "wait" }
  candidates[#candidates + 1] = { type = "deeper" }
  candidates[#candidates + 1] = { type = "leave" }
  for i = 1, #candidates do
    if game.describe(state, candidates[i]) then out[#out + 1] = candidates[i] end
  end
  return out
end

-- ---------------------------------------------------------------- read-only views

-- What an enemy is about to do, for the look box and intent labels.
function game.intentInfo(state, e)
  local atk = enemyDefs[e.kind].attack
  local attacking = e.intent == "attack"
  return {
    name = attacking and atk.name or "step",
    damage = attacking and (e.damage or atk.damage) or 0,
    ticksLeft = e.readyAt - state.tick,
    stunned = e.stunned,
    wet = isWet(e, state.tick),
  }
end

-- Tiles a pending attack will hit if the player is standing there when it lands.
function game.threatenedTiles(state)
  local out = {}
  local list = game.enemies(state)
  for i = 1, #list do
    local e = list[i]
    if e.alive and e.intent == "attack" then
      local tiles = game.attackTiles(state, e)
      for j = 1, #tiles do
        out[#out + 1] = { x = tiles[j].x, y = tiles[j].y, enemy = e }
      end
    end
  end
  return out
end

-- Who acts next, in resolution order (enemies before the player on ties).
function game.timeline(state)
  local entries = {}
  local list = game.enemies(state)
  for i = 1, #list do
    local e = list[i]
    if e.alive then
      entries[#entries + 1] = { who = e.name, actor = e, readyAt = e.readyAt,
        ticksLeft = e.readyAt - state.tick, order = i }
    end
  end
  local p = state.player
  entries[#entries + 1] = { who = "you", actor = p, readyAt = p.readyAt,
    ticksLeft = p.readyAt - state.tick, order = #list + 1 }
  table.sort(entries, function(a, b)
    if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
    return a.order < b.order
  end)
  return entries
end

return game

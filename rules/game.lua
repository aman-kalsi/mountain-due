-- Game state and actions. Pure Lua 5.1: no engine calls, no global RNG.
--
-- Public API:
--   game.new(seed)               -> state
--   game.apply(state, action)    -> true, events  |  false, reason
--   game.describe(state, action) -> kind, cost    |  nil, reason   (no state change)
--   game.legalActions(state)     -> array of actions
--   game.threatenedTiles(state)  -> array of {x, y, rat}
--   game.timeline(state)         -> array of {who, actor, readyAt, ticksLeft}
--
-- Actions: {type="move", dir="up"|"down"|"left"|"right"}  (step, or stab if a rat is there)
--          {type="eat"}  {type="wait"}

local balance = require("data.balance")
local rng = require("rules.rng")

local game = {}

local DIRS = {
  up    = { 0, -1 },
  down  = { 0, 1 },
  left  = { -1, 0 },
  right = { 1, 0 },
}
local DIR_ORDER = { "up", "down", "left", "right" }
game.DIRS = DIRS
game.DIR_ORDER = DIR_ORDER

local function manhattan(ax, ay, bx, by)
  return math.abs(ax - bx) + math.abs(ay - by)
end

local function adjacent(ax, ay, bx, by)
  return manhattan(ax, ay, bx, by) == 1
end
game.adjacent = adjacent

-- ---------------------------------------------------------------- map

function game.inBounds(state, x, y)
  return x >= 1 and y >= 1 and x <= state.width and y <= state.height
end

function game.isPillar(state, x, y)
  for i = 1, #state.pillars do
    local p = state.pillars[i]
    if p.x == x and p.y == y then return true end
  end
  return false
end

-- Wall = outside the floor, or a pillar.
function game.isWall(state, x, y)
  return not game.inBounds(state, x, y) or game.isPillar(state, x, y)
end

function game.ratAt(state, x, y)
  for i = 1, #state.rats do
    local r = state.rats[i]
    if r.alive and r.x == x and r.y == y then return r end
  end
  return nil
end

local function occupied(state, x, y)
  if state.player.x == x and state.player.y == y then return true end
  return game.ratAt(state, x, y) ~= nil
end

-- Walking distances from (sx, sy) over floor tiles (ignores actors).
-- Returns dist[y][x], nil for unreachable.
function game.distances(state, sx, sy)
  local dist = {}
  for y = 1, state.height do dist[y] = {} end
  dist[sy][sx] = 0
  local queue, head = { { sx, sy } }, 1
  while head <= #queue do
    local cx, cy = queue[head][1], queue[head][2]
    head = head + 1
    for i = 1, #DIR_ORDER do
      local d = DIRS[DIR_ORDER[i]]
      local nx, ny = cx + d[1], cy + d[2]
      if not game.isWall(state, nx, ny) and dist[ny][nx] == nil then
        dist[ny][nx] = dist[cy][cx] + 1
        queue[#queue + 1] = { nx, ny }
      end
    end
  end
  return dist
end

-- ---------------------------------------------------------------- rats

-- Build a rat with no intent yet. Exposed so tests can set up exact positions.
function game.makeRat(id, x, y)
  return {
    id = id,
    name = "rat " .. id,
    x = x,
    y = y,
    health = balance.rat.maxHealth,
    maxHealth = balance.rat.maxHealth,
    alive = true,
    intent = nil,
    readyAt = 0,
  }
end

-- Declare the rat's next intent at tick `now`.
function game.declareIntent(state, rat, now)
  local p = state.player
  if adjacent(rat.x, rat.y, p.x, p.y) then
    rat.intent = "bite"
    rat.readyAt = now + balance.rat.biteCost
  else
    rat.intent = "step"
    rat.readyAt = now + balance.rat.stepCost
  end
end

-- Try to move one tile toward the player. Larger-distance axis first
-- (horizontal on a tie), then the other axis if it also closes distance.
local function ratStep(state, rat)
  local p = state.player
  local dx, dy = p.x - rat.x, p.y - rat.y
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
    local nx, ny = rat.x + tries[i][1], rat.y + tries[i][2]
    if not game.isWall(state, nx, ny) and not occupied(state, nx, ny) then
      rat.x, rat.y = nx, ny
      return true
    end
  end
  return false
end

-- Resolve one rat's intent at its readyAt, then declare the next one.
local function resolveRat(state, rat, events)
  local p = state.player
  local now = rat.readyAt
  state.tick = now

  if rat.intent == "bite" then
    if adjacent(rat.x, rat.y, p.x, p.y) then
      local dmg = math.min(balance.rat.biteDamage, p.health)
      p.health = p.health - dmg
      state.stats.damageTaken = state.stats.damageTaken + dmg
      events[#events + 1] = { type = "bite", rat = rat.id, damage = balance.rat.biteDamage, tick = now,
        text = "The " .. rat.name .. " bites you for " .. balance.rat.biteDamage .. "." }
      if p.health <= 0 then
        p.health = 0
        state.over = "lost"
        events[#events + 1] = { type = "lose", tick = now, text = "You died." }
      end
    else
      events[#events + 1] = { type = "miss", rat = rat.id, tick = now,
        text = "The " .. rat.name .. " bites at empty air." }
    end
  else -- step
    if not adjacent(rat.x, rat.y, p.x, p.y) then
      if ratStep(state, rat) then
        events[#events + 1] = { type = "ratStep", rat = rat.id, x = rat.x, y = rat.y, tick = now,
          text = "The " .. rat.name .. " scurries closer." }
      else
        events[#events + 1] = { type = "ratBlocked", rat = rat.id, tick = now,
          text = "The " .. rat.name .. " is blocked." }
      end
    end
  end

  game.declareIntent(state, rat, now)
end

-- Next living rat with readyAt <= limit: lowest readyAt, array order on ties.
local function nextRat(state, limit)
  local best = nil
  for i = 1, #state.rats do
    local r = state.rats[i]
    if r.alive and r.readyAt <= limit and (best == nil or r.readyAt < best.readyAt) then
      best = r
    end
  end
  return best
end

-- Advance time up to the player's readyAt. Enemies go before the player on ties.
local function advance(state, events)
  local p = state.player
  while not state.over do
    local r = nextRat(state, p.readyAt)
    if not r then break end
    resolveRat(state, r, events)
  end
  if not state.over then
    state.tick = p.readyAt
  end
end

local function aliveCount(state)
  local n = 0
  for i = 1, #state.rats do
    if state.rats[i].alive then n = n + 1 end
  end
  return n
end
game.aliveCount = aliveCount

-- ---------------------------------------------------------------- setup

function game.new(seed)
  seed = math.floor(tonumber(seed) or 1)
  local b = balance
  local state = {
    seed = seed,
    rng = rng.new(seed),
    tick = 0,
    width = b.room.width,
    height = b.room.height,
    pillars = {},
    player = {
      x = b.player.startX,
      y = b.player.startY,
      health = b.player.maxHealth,
      maxHealth = b.player.maxHealth,
      fish = b.player.startFish,
      readyAt = 0,
    },
    rats = {},
    over = nil, -- nil | "won" | "lost"
    stats = { damageTaken = 0, actions = 0 },
  }
  for i = 1, #b.room.pillars do
    local p = b.room.pillars[i]
    state.pillars[i] = { x = p.x, y = p.y }
  end

  -- Candidate spawn tiles in fixed scan order.
  local dist = game.distances(state, state.player.x, state.player.y)
  local candidates = {}
  for y = 1, state.height do
    for x = 1, state.width do
      local d = dist[y][x]
      if d and d >= b.rat.minSpawnDistance then
        candidates[#candidates + 1] = { x = x, y = y }
      end
    end
  end

  for i = 1, b.rat.count do
    local k = rng.int(state.rng, 1, #candidates)
    local c = table.remove(candidates, k)
    state.rats[i] = game.makeRat(i, c.x, c.y)
  end
  for i = 1, #state.rats do
    game.declareIntent(state, state.rats[i], 0)
  end
  return state
end

-- ---------------------------------------------------------------- actions

-- What would this action do, and what does it cost? Never changes state.
function game.describe(state, action)
  if state.over then return nil, "The game is over." end
  if type(action) ~= "table" then return nil, "Unknown action." end
  local p = state.player
  local c = balance.costs

  if action.type == "move" then
    local d = DIRS[action.dir]
    if not d then return nil, "Unknown direction." end
    local nx, ny = p.x + d[1], p.y + d[2]
    if game.ratAt(state, nx, ny) then return "stab", c.stab end
    if game.isWall(state, nx, ny) then return nil, "A wall blocks the way." end
    return "step", c.step
  elseif action.type == "eat" then
    if p.fish <= 0 then return nil, "You have no fish." end
    if p.health >= p.maxHealth then return nil, "You are already at full health." end
    return "eat", c.eat
  elseif action.type == "wait" then
    return "wait", c.wait
  end
  return nil, "Unknown action."
end

-- Apply a player action. Illegal actions return false and cost nothing.
function game.apply(state, action)
  local kind, cost = game.describe(state, action)
  if not kind then return false, cost end

  local p = state.player
  local events = {}
  local now = state.tick

  if kind == "step" then
    local d = DIRS[action.dir]
    p.x, p.y = p.x + d[1], p.y + d[2]
    events[#events + 1] = { type = "step", tick = now, text = "You step " .. action.dir .. "." }
  elseif kind == "stab" then
    local d = DIRS[action.dir]
    local r = game.ratAt(state, p.x + d[1], p.y + d[2])
    r.health = r.health - balance.stabDamage
    events[#events + 1] = { type = "stab", rat = r.id, damage = balance.stabDamage, tick = now,
      text = "You stab the " .. r.name .. " for " .. balance.stabDamage .. "." }
    if r.health <= 0 then
      r.health = 0
      r.alive = false
      events[#events + 1] = { type = "kill", rat = r.id, tick = now, text = "The " .. r.name .. " dies." }
    end
  elseif kind == "eat" then
    local healed = math.min(balance.fishHeal, p.maxHealth - p.health)
    p.health = p.health + healed
    p.fish = p.fish - 1
    events[#events + 1] = { type = "eat", healed = healed, tick = now,
      text = "You eat a cooked fish and heal " .. healed .. "." }
  elseif kind == "wait" then
    events[#events + 1] = { type = "wait", tick = now, text = "You wait." }
  end

  state.stats.actions = state.stats.actions + 1
  p.readyAt = now + cost

  if aliveCount(state) == 0 then
    state.over = "won"
    state.tick = p.readyAt
    events[#events + 1] = { type = "win", tick = state.tick, text = "Both rats are dead. You win." }
    return true, events
  end

  advance(state, events)
  return true, events
end

-- Every legal action in a fixed order (for bots and UI hints).
function game.legalActions(state)
  local out = {}
  local candidates = {
    { type = "move", dir = "up" }, { type = "move", dir = "down" },
    { type = "move", dir = "left" }, { type = "move", dir = "right" },
    { type = "eat" }, { type = "wait" },
  }
  for i = 1, #candidates do
    if game.describe(state, candidates[i]) then out[#out + 1] = candidates[i] end
  end
  return out
end

-- ---------------------------------------------------------------- read-only views

-- Tiles a pending bite will hit if the player is standing there when it lands.
function game.threatenedTiles(state)
  local out = {}
  for i = 1, #state.rats do
    local r = state.rats[i]
    if r.alive and r.intent == "bite" then
      for j = 1, #DIR_ORDER do
        local d = DIRS[DIR_ORDER[j]]
        local x, y = r.x + d[1], r.y + d[2]
        if not game.isWall(state, x, y) then
          out[#out + 1] = { x = x, y = y, rat = r.id }
        end
      end
    end
  end
  return out
end

-- Who acts next, in resolution order (rats before the player on ties).
function game.timeline(state)
  local entries = {}
  for i = 1, #state.rats do
    local r = state.rats[i]
    if r.alive then
      entries[#entries + 1] = { who = r.name, actor = r, readyAt = r.readyAt,
        ticksLeft = r.readyAt - state.tick, order = i }
    end
  end
  local p = state.player
  entries[#entries + 1] = { who = "you", actor = p, readyAt = p.readyAt,
    ticksLeft = p.readyAt - state.tick, order = #state.rats + 1 }
  table.sort(entries, function(a, b)
    if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
    return a.order < b.order
  end)
  return entries
end

return game

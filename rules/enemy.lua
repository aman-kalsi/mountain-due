-- Building enemies from data/enemies.lua. Pure Lua 5.1.
local enemyDefs = require("data.enemies")

local enemy = {}

local function round(v) return math.floor(v + 0.5) end

-- An enemy with no intent yet. `n` numbers it ("rat 2"); nil for a lone one.
-- `scale` (default 1) multiplies its health and attack damage, for deeper floors.
function enemy.make(kind, n, x, y, scale)
  local def = enemyDefs[kind]
  assert(def, "unknown enemy kind: " .. tostring(kind))
  scale = scale or 1
  local health = round(def.health * scale)
  local suffix = n and (" " .. n) or ""
  return {
    kind = kind,
    name = string.lower(def.name) .. suffix,
    title = def.name .. suffix, -- name at the start of a sentence
    x = x,
    y = y,
    health = health,
    maxHealth = health,
    damage = round(def.attack.damage * scale), -- what its attack does when it lands
    armor = def.armor,
    alive = true,
    intent = nil,    -- "step" | "attack"
    readyAt = 0,
    targets = nil,   -- fixed tiles of a declared line attack
    stunned = false,
    wetUntil = nil,  -- moves are slower until this tick
  }
end

-- Number a line-up: { "rat", "rat", "imp" } -> rat 1, rat 2, imp.
function enemy.names(kinds)
  local total, seen, out = {}, {}, {}
  for i = 1, #kinds do total[kinds[i]] = (total[kinds[i]] or 0) + 1 end
  for i = 1, #kinds do
    local k = kinds[i]
    seen[k] = (seen[k] or 0) + 1
    out[i] = total[k] > 1 and seen[k] or nil
  end
  return out
end

return enemy

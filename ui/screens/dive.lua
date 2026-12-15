-- The dive screen: room, side panels, log, minimap, and the pause/help/use/end overlays.
-- Game state only changes through game.apply.
local balance = require("data.balance")
local display = require("data.display")
local weapons = require("data.weapons")
local stationDefs = require("data.stations")
local game = require("rules.game")
local roomlib = require("rules.room")
local input = require("ui.input")
local render = require("ui.render")
local screens = require("ui.screens")
local view = require("ui.view")
local W = require("ui.widgets")
local sprites = require("ui.sprites")

local dive = {}
local roomSeen -- defined with the minimap
local C = W.colors

-- UI-side state.
local S = {
  state = nil,
  log = {},         -- { text, color }
  lookIndex = 1,    -- which living enemy Tab has selected
  overlay = nil,    -- nil | "pause" | "help" | "use"
  useOptions = {},  -- the choices shown in the "use" overlay
  aiming = false,   -- F pressed: the next direction uses the weapon ability
  flash = 0,        -- seconds of red hit flash left
  popups = {},      -- floating numbers/words: { x, y, text, color, age }
  tileFlashes = {}, -- { x, y, color, age }
}

-- Layout, in virtual pixels.
local TOP_H = 44
local COL_A_X, COL_A_W = 758, 246   -- health, weapon, inventory, looking at
local COL_B_X, COL_B_W = 1014, 242  -- actions
local PANEL_Y, PANEL_H = 56, 534
local LOG_Y, LOG_H = 604, 106
local LOG_W = 1000
local MAP_X, MAP_W = 1036, 220

local DIR_LABEL = { up = "Up", down = "Down", left = "Left", right = "Right" }
local DIR_KEY = { up = "W", down = "S", left = "A", right = "D" }
local FIRE = { 1.0, 0.55, 0.20 }
local GOLD = { 1.0, 0.82, 0.30 }
local AMBER = { 0.98, 0.72, 0.25 }
local WATER = { 0.45, 0.75, 1.0 }

-- How events are shown on the board, over whoever or wherever they happened.
local POPUP = {
  hit = { color = C.bad, flash = true },                     -- "-4" over you
  attack = { color = { 1.0, 0.85, 0.35 }, flash = true },     -- "-3" over the enemy
  miss = { color = C.dim, text = "miss" },
  kill = { color = C.good, text = "dead" },
  stun = { color = C.accent, text = "stunned" },
  pushBlocked = { color = C.dim, text = "blocked" },
  wet = { color = WATER, text = "wet" },
  mine = { color = { 0.80, 0.62, 0.40 }, text = "+1 ore", onPlayer = true },
  fish = { color = WATER, text = "+1 fish", onPlayer = true },
  cook = { color = C.good, text = "cooked", onPlayer = true },
  heat = { color = FIRE, text = "Fire x3", onPlayer = true },
  craft = { color = C.player, text = "forged!", onPlayer = true },
  eat = { color = C.good, onPlayer = true },
  regen = { color = C.good, text = "+1", onPlayer = true },
}

local EVENT_COLOR = {
  hit = C.bad, lose = C.bad, attack = C.accent, kill = C.good, win = C.good, stun = C.accent,
  push = C.accent, pushBlocked = C.dim, swap = C.text, door = C.player, roomCleared = C.good,
  miss = C.dim, eat = C.good, mine = C.text, craft = C.player, fish = C.text, cook = C.good,
  heat = FIRE, dustFire = FIRE, wet = WATER, descend = C.good,
  clockWarning = AMBER, overtime = C.bad, banked = GOLD, deeper = C.player, leave = C.good,
}

-- Routine movement is visible on the board, so it stays out of the log.
local QUIET = { step = true, wait = true, enemyStep = true, enemyBlocked = true, regen = true }

local MAP_LABEL = {
  entrance = "Entry", fight = "Fight", ore = "Ore", fishing = "Fish",
  campfire = "Fire", stairway = "Stairs",
}

local function ticks(n) return n .. (n == 1 and " tick" or " ticks") end

-- ------------------------------------------------------------------ helpers

local function pushLog(text, color)
  S.log[#S.log + 1] = { text = text, color = color or C.text }
  if #S.log > 200 then table.remove(S.log, 1) end
end

local function livingEnemies()
  local out = {}
  local list = game.enemies(S.state)
  for i = 1, #list do
    if list[i].alive then out[#out + 1] = list[i] end
  end
  return out
end

local function newGame(opts)
  if type(opts) ~= "table" then opts = { seed = opts } end
  S.opts = { seed = opts.seed or os.time(), floors = opts.floors, preset = opts.preset }
  S.state = game.new(S.opts.seed, S.opts)
  S.log = {}
  S.lookIndex = 1
  S.overlay = nil
  S.aiming = false
  S.flash = 0
  S.popups = {}
  S.tileFlashes = {}
  local dv = S.state.dive
  pushLog("Seed " .. S.state.seed .. ". Floor 1 of " .. dv.floors .. ", " .. dv.clock
    .. " ticks on the clock. Mine ore (C), forge a weapon, beat the stair guard. ? for help.", C.dim)
end

local function popup(x, y, text, color, delay)
  S.popups[#S.popups + 1] = { x = x, y = y, text = text, color = color, age = -(delay or 0) }
end

local function showEvents(events)
  local perTile = {} -- stagger popups that land on the same tile in one action
  for i = 1, #events do
    local e = events[i]
    if e.type == "door" then
      S.popups, S.tileFlashes = {}, {}
      S.lookIndex = 1
    end
    local dup = e.type == "hit" and i > 1 and events[i - 1].type == "overtime"
    if not QUIET[e.type] and not dup then pushLog("[" .. e.tick .. "] " .. e.text, EVENT_COLOR[e.type]) end
    if e.type == "hit" then S.flash = display.hitFlashSeconds end
    if e.type == "dustFire" then
      for j = 1, #e.tiles do
        S.tileFlashes[#S.tileFlashes + 1] = { x = e.tiles[j].x, y = e.tiles[j].y, color = FIRE, age = 0 }
      end
    end
    local pop = POPUP[e.type]
    if pop then
      local x, y = e.x, e.y
      if pop.onPlayer then x, y = S.state.player.x, S.state.player.y end
      if x then
        local key = x .. "," .. y
        local n = perTile[key] or 0
        perTile[key] = n + 1
        local color = (e.type == "attack" and e.fire) and FIRE or pop.color
        local text = pop.text or (e.type == "eat" and ("+" .. e.healed) or ("-" .. e.damage))
        popup(x, y, text, color, n * display.popupStagger)
        if e.type == "kill" and (e.marks or 0) > 0 then
          perTile[key] = n + 2
          popup(x, y, "+" .. e.marks, GOLD, (n + 1) * display.popupStagger)
        end
        if pop.flash then
          S.tileFlashes[#S.tileFlashes + 1] = { x = x, y = y, color = color, age = 0 }
        end
      end
    end
  end
end

local function doAction(action)
  if S.state.over then return end
  local ok, result = game.apply(S.state, action)
  if not ok then
    pushLog("Can't: " .. result, C.bad)
    return
  end
  showEvents(result)
end

-- C: do the only thing available, or open the choice menu.
local function useStation()
  local kind, _, detail = game.describe(S.state, { type = "use" })
  if kind and detail.choose then
    S.useOptions = game.useOptions(S.state)
    S.overlay = "use"
  elseif kind then
    doAction({ type = "use" })
  else
    -- Several stations but nothing available: still show the menu so the reasons are visible.
    local opts = game.useOptions(S.state)
    if #opts > 1 then S.useOptions = opts; S.overlay = "use"
    else doAction({ type = "use" }) end
  end
end

local function chooseUse(i)
  local o = S.useOptions[i]
  if not o then return end
  S.overlay = nil
  doAction({ type = "use", station = o.station, option = o.option })
end

-- A direction was chosen (key, pad button or click): ability if aiming, else move/attack.
local function act(dir)
  if S.aiming then
    S.aiming = false
    doAction({ type = "ability", dir = dir })
  else
    doAction({ type = "move", dir = dir })
  end
end

local function toggleAim()
  if S.aiming then S.aiming = false return end
  local ok, reason = game.describe(S.state, { type = "ability" })
  if ok then S.aiming = true else pushLog("Can't: " .. reason, C.bad) end
end

local function cycleLook()
  local list = livingEnemies()
  if #list == 0 then return end
  S.lookIndex = S.lookIndex % #list + 1
end

local function hoveredTile()
  local mx, my = view.mouse()
  return render.screenToTile(S.state, mx, my)
end

-- What the look box shows: whatever is under the mouse, else the Tab-selected enemy.
-- Returns { kind = "enemy" | "player" | "station" | "tile" | "door", ... }
local function lookTarget()
  local rm = game.room(S.state)
  local hx, hy = hoveredTile()
  if hx then
    local e = game.enemyAt(S.state, hx, hy)
    if e then return { kind = "enemy", enemy = e } end
    local p = S.state.player
    if p.x == hx and p.y == hy then return { kind = "player" } end
    local st = roomlib.stationAt(rm, hx, hy)
    if st then return { kind = "station", station = st } end
    local door = roomlib.doorAt(rm, hx, hy)
    if door then return { kind = "door", room = S.state.floor.rooms[rm.doors[door]] } end
    if roomlib.hasDust(rm, hx, hy) or roomlib.hasWater(rm, hx, hy) then
      return { kind = "tile", dust = roomlib.hasDust(rm, hx, hy), water = roomlib.hasWater(rm, hx, hy) }
    end
  end
  local list = livingEnemies()
  if #list == 0 then return nil end
  if S.lookIndex > #list then S.lookIndex = 1 end
  return { kind = "enemy", enemy = list[S.lookIndex] }
end

-- Direction from the player to a clicked tile in a straight line, and how far.
local function lineDir(tx, ty)
  local p = S.state.player
  local dx, dy = tx - p.x, ty - p.y
  if (dx ~= 0) == (dy ~= 0) then return nil end
  local dist = math.abs(dx) + math.abs(dy)
  for i = 1, #game.DIR_ORDER do
    local d = game.DIR_ORDER[i]
    local v = game.DIRS[d]
    if v[1] * dist == dx and v[2] * dist == dy then return d, dist end
  end
  return nil
end

-- Enemies the ability could hit right now, for highlighting while aiming.
local function aimTargets()
  if not S.aiming then return nil end
  local out = {}
  for i = 1, #game.DIR_ORDER do
    local k, _, d = game.describe(S.state, { type = "ability", dir = game.DIR_ORDER[i] })
    if k and d then out[#out + 1] = d.target end
  end
  return out
end

local function goTitle() screens.switch("title") end
local function replay() newGame(S.opts) end
local function newDive() screens.switch("setup") end

-- Go deeper / leave, from the floor-cleared screen.
local function phaseAction(kind)
  local ok, events = game.apply(S.state, { type = kind })
  if not ok then return end
  if kind == "deeper" then
    S.popups, S.tileFlashes, S.lookIndex, S.aiming = {}, {}, 1, false
  end
  showEvents(events)
end

local function testSwitch()
  local ok, events = game.apply(S.state, { type = "testSwitch" })
  if ok then showEvents(events) end
end

-- ------------------------------------------------------------------ drawing

local function drawTopBar()
  local st = S.state
  W.color(C.panel)
  love.graphics.rectangle("fill", 0, 0, 1280, TOP_H)
  local dv = st.dive
  W.text("Floor " .. dv.depth .. " / " .. dv.floors, 24, 12, "ui", C.text)
  W.text(game.room(st).name, 150, 12, "ui", C.player)
  -- The clock: plain, amber near the end, red in overtime.
  local left = dv.clock - (st.tick - dv.floorStart)
  if st.phase ~= "floor" then
    W.text("Clock stopped", 340, 12, "ui", C.dim)
  elseif left > 0 then
    W.text("Clock " .. left, 340, 12, "ui", left <= balance.dive.warnAt and AMBER or C.text)
  else
    W.text("OVERTIME " .. (-left), 340, 12, "ui", C.bad)
  end
  W.text("Banked " .. dv.banked, 520, 12, "ui", GOLD)
  W.text("This floor " .. dv.floorMarks, 660, 14, "small", dv.floorMarks > 0 and AMBER or C.faint)
  W.text("Tick " .. st.tick .. "    Seed " .. st.seed, 820, 15, "small", C.faint)
  W.button(1150, 6, 110, 32, "[Esc] Pause", { align = "center", onClick = function() S.overlay = "pause" end })
end

local function healthBar(x, y, w, h, cur, max)
  W.color(C.buttonOff)
  love.graphics.rectangle("fill", x, y, w, h, 3, 3)
  local frac = max > 0 and cur / max or 0
  if frac <= 0 then return end
  W.color(frac > 0.5 and C.good or (frac > 0.25 and { 0.95, 0.75, 0.30 } or C.bad))
  love.graphics.rectangle("fill", x, y, math.max(w * frac, h), h, 3, 3)
end

local SHAPE_HINT = {
  adjacent = "Hits the 4 tiles beside it when it lands. Step away to dodge.",
  around = "Hits all 8 tiles around it when it lands. Get 2 tiles away to dodge.",
  line = "Throws along the marked line. The line is fixed: step off it to dodge. Walls block it.",
}

local STATION_HINT = {
  vein = "C: mine 1 ore (5 ticks). Leaves Dust on the tiles around it.",
  anvil = "C: forge a dagger (2 ore), spear (3) or hammer (4). 6 ticks.",
  fishing = "C: catch a raw fish (4 ticks).",
  campfire = "C: cook a fish (4 ticks), or heat your weapon so the next 3 hits are Fire (3 ticks).",
  stairs = "C: go down once the stair guard is dead.",
}

local function drawLookBox(x, y, w, h)
  W.panel(x, y, w, h)
  W.text("Looking at", x + 14, y + 10, "small", C.dim)
  local t = lookTarget()
  local ty = y + 32
  if not t then
    W.text("Nothing. Hover a tile or press Tab.", x + 14, ty, "small", C.faint, w - 28)
    return
  end
  if t.kind == "player" then
    local p = S.state.player
    sprites.draw(sprites.data.player, x + w - 50, y + 6, 32)
    W.text("You", x + 14, ty, "title", C.player)
    W.text("Health " .. p.health .. " / " .. p.maxHealth, x + 14, ty + 40, "ui")
    healthBar(x + 14, ty + 64, w - 28, 8, p.health, p.maxHealth)
    local where = roomlib.hasDust(game.room(S.state), p.x, p.y) and " You are standing in Dust." or ""
    W.text("Holding: " .. string.lower(game.weapon(S.state).name) .. "." .. where, x + 14, ty + 82, "small", C.dim, w - 28)
    return
  end
  if t.kind == "station" then
    local def = stationDefs[t.station.kind]
    sprites.draw(def.sprite, x + w - 50, y + 6, 32)
    W.text(def.name, x + 14, ty, "title", def.color)
    if t.station.uses then
      W.text(t.station.uses .. " use" .. (t.station.uses == 1 and "" or "s") .. " left", x + 14, ty + 40, "ui")
    end
    W.text(STATION_HINT[t.station.kind] or "", x + 14, ty + 70, "small", C.dim, w - 28)
    return
  end
  if t.kind == "door" then
    W.text("Door", x + 14, ty, "title", C.accent)
    local name = t.room.visited and t.room.name or "an unexplored room"
    W.text("Leads to " .. name .. ". Stepping through costs " .. ticks(balance.costs.door) .. ".",
      x + 14, ty + 40, "small", C.dim, w - 28)
    return
  end
  if t.kind == "tile" then
    local ly = ty
    if t.dust then
      W.text("Dust", x + 14, ly, "title", { 0.85, 0.70, 0.45 })
      W.text("A Fire hit on someone standing here burns everyone in this patch for "
        .. balance.combos.dustFireDamage .. ", you included, then clears it.", x + 14, ly + 40, "small", C.dim, w - 28)
      ly = ly + 120
    end
    if t.water then
      W.text("Shallow water", x + 14, ly, "title", WATER)
      W.text("Shove an enemy in: its moves take " .. balance.combos.wetExtraTicks .. " ticks longer for "
        .. balance.combos.wetDuration .. " ticks.", x + 14, ly + 40, "small", C.dim, w - 28)
    end
    return
  end

  local e = t.enemy
  local def = game.def(e)
  local info = game.intentInfo(S.state, e)
  sprites.draw(def.sprite, x + w - 50, y + 6, 32)
  W.text(e.title, x + 14, ty, "title", def.color)
  W.text("Health " .. e.health .. " / " .. e.maxHealth .. "    Armor " .. e.armor, x + 14, ty + 40, "small")
  healthBar(x + 14, ty + 62, w - 28, 8, e.health, e.maxHealth)
  local status = info.name
  if info.stunned then status = status .. " (stunned)" end
  if info.wet then status = status .. " (wet)" end
  local rows = {
    { "Intent", status, e.intent == "attack" and C.bad or C.text },
    { "Damage", info.damage > 0 and tostring(info.damage) or "-", C.text },
    { "Ticks left", tostring(info.ticksLeft), C.text },
  }
  for i = 1, #rows do
    local ry = ty + 76 + (i - 1) * 20
    W.text(rows[i][1], x + 14, ry, "small", C.dim)
    W.text(rows[i][2], x + 110, ry, "small", rows[i][3])
  end
  local hint
  if e.intent == "attack" then
    hint = def.attack.name:gsub("^%l", string.upper) .. " lands in " .. ticks(info.ticksLeft) .. ". "
      .. SHAPE_HINT[def.attack.shape]
  else
    hint = "Moves one tile toward you every " .. ticks(game.moveCost(e, S.state.tick)) .. ". Attacks with "
      .. def.attack.name .. " (" .. (e.damage or def.attack.damage) .. " damage, " .. def.attack.warning .. "-tick warning)."
  end
  W.text(hint, x + 14, ty + 140, "tiny", C.dim, w - 28)
end

-- A little fish, since the sprite pack has none. Drawn in a size x size box.
local function drawFish(x, y, size, col, alpha)
  local cx, cy = x + size * 0.42, y + size * 0.5
  local bw, bh = size * 0.30, size * 0.17
  local tx = cx + bw * 0.75
  love.graphics.setColor(0.24, 0.14, 0.20, alpha)
  love.graphics.ellipse("fill", cx, cy, bw + 2, bh + 2)
  love.graphics.polygon("fill", tx - 2, cy, tx + size * 0.22 + 2, cy - bh - 3, tx + size * 0.22 + 2, cy + bh + 3)
  love.graphics.setColor(col[1], col[2], col[3], alpha)
  love.graphics.ellipse("fill", cx, cy, bw, bh)
  love.graphics.polygon("fill", tx, cy, tx + size * 0.22, cy - bh, tx + size * 0.22, cy + bh)
  love.graphics.setColor(0.10, 0.08, 0.10, alpha)
  love.graphics.circle("fill", cx - bw * 0.55, cy - bh * 0.2, math.max(1.5, size * 0.04))
end

local RAW_FISH = { 0.60, 0.80, 0.92 }
local COOKED_FISH = { 0.90, 0.55, 0.28 }

-- Weapons in three slots (click or 1-3 to hold one), what the held weapon does,
-- and the item counts. Returns the panel height.
local function drawGear(x, y, w)
  local p = S.state.player
  local h = 222
  W.panel(x, y, w, h)
  W.text("Gear", x + 14, y + 10, "small", C.dim)
  W.text("1-3 swap, " .. ticks(balance.costs.swap), x, y + 12, "tiny", C.faint, w - 14, "right")

  -- Weapon slots.
  local inner = w - 28
  local sw, sh, gap = math.floor((inner - 16) / 3), 64, 8
  local sy = y + 32
  for slot = 1, 3 do
    local id = p.weapons[slot]
    local def = id and weapons[id]
    local sx = x + 14 + (slot - 1) * (sw + gap)
    local held = id ~= nil and id == p.weapon
    local kind = game.describe(S.state, { type = "swap", slot = slot })
    W.button(sx, sy, sw, sh, "", { enabled = kind ~= nil and not S.state.over,
      onClick = function() doAction({ type = "swap", slot = slot }) end })
    if held then
      love.graphics.setColor(C.player[1], C.player[2], C.player[3], 0.10)
      love.graphics.rectangle("fill", sx, sy, sw, sh, 4, 4)
    end
    W.text(tostring(slot), sx + 5, sy + 3, "tiny", held and C.player or C.dim)
    if def then
      local fire = held and p.fireHits > 0
      sprites.draw(def.sprite, sx + (sw - 48) / 2, sy, 48, fire and FIRE or nil)
      W.text(def.name, sx, sy + sh - 17, "tiny", held and C.player or C.text, sw, "center")
      if fire then
        love.graphics.setColor(0.35, 0.12, 0.03, 0.95)
        love.graphics.rectangle("fill", sx + sw - 24, sy + 3, 21, 15, 3, 3)
        W.text(tostring(p.fireHits), sx + sw - 24, sy + 3, "tiny", FIRE, 21, "center")
      end
    else
      W.text("empty", sx, sy + sh / 2 - 8, "tiny", C.faint, sw, "center")
    end
    if held then
      W.color(C.player)
      love.graphics.setLineWidth(2)
      love.graphics.rectangle("line", sx + 1, sy + 1, sw - 2, sh - 2, 4, 4)
      love.graphics.setLineWidth(1)
    end
  end

  -- What you are holding.
  local wpn = game.weapon(S.state)
  local hy = sy + sh + 8
  local fire = p.fireHits > 0 and ("  Fire x" .. p.fireHits) or ""
  W.text(wpn.name, x + 14, hy, "small", C.player)
  if fire ~= "" then W.text(fire, x + 14, hy + 1, "tiny", FIRE, inner, "right") end
  local stats = wpn.damage .. " dmg, " .. wpn.cost .. "t"
  if wpn.reach > 1 then stats = stats .. ", reach " .. wpn.reach .. " (" .. wpn.closeDamage .. " close)" end
  W.text(stats, x + 14, hy + 20, "tiny", C.text)
  local a = wpn.ability
  if a then
    local cd = p.abilityReadyAt - S.state.tick
    W.text("[F] " .. a.name .. ", " .. a.cost .. "t", x + 14, hy + 36, "tiny", C.accent)
    W.text(cd > 0 and ("in " .. cd .. "t") or "ready", x + 14, hy + 36, "tiny", cd > 0 and C.faint or C.good,
      inner, "right")
  else
    W.text("No ability: forge a weapon.", x + 14, hy + 36, "tiny", C.faint)
  end

  -- Items.
  local items = {
    { n = p.ore, label = "Ore", heal = "", icon = function(ix, iy, a2) sprites.draw(sprites.data.ore, ix, iy, 32, nil, a2) end },
    { n = p.rawFish, label = "Raw fish", heal = "+" .. balance.food.raw,
      icon = function(ix, iy, a2) drawFish(ix, iy, 32, RAW_FISH, a2) end },
    { n = p.cookedFish, label = "Cooked", heal = "+" .. balance.food.cooked,
      icon = function(ix, iy, a2) drawFish(ix, iy, 32, COOKED_FISH, a2) end },
  }
  local iy = hy + 58
  for i = 1, #items do
    local it = items[i]
    local ix = x + 14 + (i - 1) * (sw + gap)
    local has = it.n > 0
    love.graphics.setColor(0.07, 0.07, 0.09)
    love.graphics.rectangle("fill", ix, iy, sw, 52, 4, 4)
    W.color(C.panelEdge)
    love.graphics.rectangle("line", ix + 0.5, iy + 0.5, sw - 1, 51, 4, 4)
    it.icon(ix + 6, iy + 2, has and 1 or 0.3)
    W.text(tostring(it.n), ix, iy + 2, "ui", has and C.text or C.faint, sw - 7, "right")
    if it.heal ~= "" then W.text(it.heal, ix, iy + 20, "tiny", has and C.good or C.faint, sw - 7, "right") end
    W.text(it.label, ix, iy + 35, "tiny", has and C.dim or C.faint, sw, "center")
  end
  return h
end

local function drawColumnA()
  local p = S.state.player
  local x, y, w = COL_A_X, PANEL_Y, COL_A_W

  -- Health
  W.panel(x, y, w, 64)
  W.text("Health", x + 14, y + 10, "small", C.dim)
  local every = balance.player.regenTicks
  if every and every > 0 and p.health < p.maxHealth then
    W.text("+1 in " .. math.max(0, p.regenAt - S.state.tick) .. "t", x + 70, y + 12, "tiny", C.good)
  end
  W.text(p.health .. " / " .. p.maxHealth, x + w - 114, y + 8, "ui", C.text, 100, "right")
  healthBar(x + 14, y + 38, w - 28, 14, p.health, p.maxHealth)

  local gy = y + 74
  local gh = drawGear(x, gy, w)
  local ly = gy + gh + 10
  drawLookBox(x, ly, w, PANEL_Y + PANEL_H - ly)
end

-- One action row: a button plus its cost, or the reason it is unavailable.
local function actionRow(x, y, w, key, name, action, onClick, highlight)
  local kind, costOrReason, detail = game.describe(S.state, action)
  local enabled = kind ~= nil and not S.state.over
  W.button(x, y, w, 32, "[" .. key .. "] " .. name, { enabled = enabled, onClick = onClick })
  if highlight then
    W.color(C.player)
    love.graphics.rectangle("line", x - 1.5, y - 1.5, w + 3, 35, 5, 5)
  end
  if enabled then
    local right = costOrReason and ticks(costOrReason) or (detail and detail.choose and "choose..." or "")
    W.text(right, x, y + 8, "small", C.accent, w - 10, "right")
  else
    W.text(S.state.over and "Game over" or costOrReason, x + 4, y + 34, "tiny", C.faint, w - 8)
  end
  return y + 54
end

local function useLabel()
  local kind, _, detail = game.describe(S.state, { type = "use" })
  if kind and detail.option then return detail.option.label end
  local opts = game.useOptions(S.state)
  if #opts > 0 then return stationDefs[game.room(S.state).stations[opts[1].station].kind].name end
  return "Use"
end

local function drawColumnB()
  local x, y, w = COL_B_X, PANEL_Y, COL_B_W
  local p = S.state.player
  W.panel(x, y, w, PANEL_H)
  local wpn = game.weapon(S.state)
  if S.aiming then
    W.text("Aim " .. wpn.ability.name .. ": pick a direction", x + 14, y + 10, "small", C.player)
  else
    W.text("Actions", x + 14, y + 10, "small", C.dim)
  end

  -- Direction pad: Up on top, Left/Down/Right below. Shows what the key would do.
  local bw, bh, gap = 74, 40, 6
  local px = x + (w - (3 * bw + 2 * gap)) / 2
  local py = y + 36
  local slots = {
    up = { px + bw + gap, py },
    left = { px, py + bh + gap },
    down = { px + bw + gap, py + bh + gap },
    right = { px + 2 * (bw + gap), py + bh + gap },
  }
  for i = 1, #game.DIR_ORDER do
    local d = game.DIR_ORDER[i]
    local a = S.aiming and { type = "ability", dir = d } or { type = "move", dir = d }
    local kind, cost, detail = game.describe(S.state, a)
    local enabled = kind ~= nil and not S.state.over
    local what
    if not enabled then what = S.aiming and "no target" or "blocked"
    elseif detail and detail.damage then what = "hit " .. detail.damage .. " (" .. cost .. "t)"
    else what = kind .. " (" .. cost .. "t)" end
    W.button(slots[d][1], slots[d][2], bw, bh, DIR_KEY[d] .. " " .. DIR_LABEL[d] .. "\n" .. what,
      { enabled = enabled, font = "tiny", align = "center", onClick = function() act(d) end })
  end

  local ry = py + 2 * bh + gap + 14
  local rw = w - 28
  local abilityName = wpn.ability and wpn.ability.name or "Ability"
  ry = actionRow(x + 14, ry, rw, "F", abilityName, { type = "ability" }, toggleAim, S.aiming)
  ry = actionRow(x + 14, ry, rw, "C", useLabel(), { type = "use" }, useStation)
  ry = actionRow(x + 14, ry, rw, "E", "Eat", { type = "eat" }, function() doAction({ type = "eat" }) end)

  ry = actionRow(x + 14, ry, rw, "Space", "Wait", { type = "wait" }, function() doAction({ type = "wait" }) end)
  W.button(x + 14, ry, rw, 32, "[Tab] Look next", { onClick = cycleLook })
  W.text(ticks(balance.costs.look), x + 14, ry + 8, "small", C.accent, rw - 10, "right")
end

local function drawLog()
  W.panel(24, LOG_Y, LOG_W, LOG_H)
  local n = display.logLines
  local first = math.max(1, #S.log - n + 1)
  local y = LOG_Y + 8
  for i = first, #S.log do
    local alpha = (i == #S.log) and 1 or 0.75
    local e = S.log[i]
    W.text(e.text, 38, y, "small", { e.color[1], e.color[2], e.color[3], alpha }, LOG_W - 28)
    y = y + 19
  end
end

-- A room you have not entered, but have seen through a door of a room you have.
roomSeen = function(fl, rm)
  if rm.visited then return true end
  for i = 1, #game.DIR_ORDER do
    local nb = rm.doors[game.DIR_ORDER[i]]
    if nb and fl.rooms[nb].visited then return true end
  end
  return false
end

-- 3x3 minimap: current room, visited rooms (with type), cleared rooms (green),
-- rooms seen through a door ("?"), and the stairway once seen.
local function drawMinimap()
  local fl = S.state.floor
  W.panel(MAP_X, LOG_Y, MAP_W, LOG_H)
  local cw, ch, gap = 60, 26, 8
  local ox = MAP_X + (MAP_W - (fl.gridW * cw + (fl.gridW - 1) * gap)) / 2
  local oy = LOG_Y + (LOG_H - (fl.gridH * ch + (fl.gridH - 1) * gap)) / 2
  local function seen(rm) return roomSeen(fl, rm) end
  local function cellXY(rm) return ox + (rm.gx - 1) * (cw + gap), oy + (rm.gy - 1) * (ch + gap) end

  -- Doors between seen rooms.
  for id = 1, #fl.rooms do
    local rm = fl.rooms[id]
    if rm.visited then
      local cx, cy = cellXY(rm)
      W.color(C.dim)
      if rm.doors.right then love.graphics.rectangle("fill", cx + cw, cy + ch / 2 - 2, gap, 4) end
      if rm.doors.left then love.graphics.rectangle("fill", cx - gap, cy + ch / 2 - 2, gap, 4) end
      if rm.doors.down then love.graphics.rectangle("fill", cx + cw / 2 - 2, cy + ch, 4, gap) end
      if rm.doors.up then love.graphics.rectangle("fill", cx + cw / 2 - 2, cy - gap, 4, gap) end
    end
  end

  for id = 1, #fl.rooms do
    local rm = fl.rooms[id]
    if seen(rm) then
      local cx, cy = cellXY(rm)
      local cleared = rm.visited and roomlib.isCleared(rm)
      if rm.visited then
        W.color(cleared and { 0.16, 0.30, 0.20 } or C.button)
        love.graphics.rectangle("fill", cx, cy, cw, ch, 3, 3)
      end
      local current = id == S.state.roomId
      W.color(current and C.player or (rm.visited and C.panelEdge or C.faint))
      love.graphics.setLineWidth(current and 2 or 1)
      love.graphics.rectangle("line", cx + 0.5, cy + 0.5, cw - 1, ch - 1, 3, 3)
      love.graphics.setLineWidth(1)
      local label
      if rm.visited or rm.kind == "stairway" then label = MAP_LABEL[rm.kind] or rm.kind else label = "?" end
      local col = rm.kind == "stairway" and C.player or (rm.visited and C.text or C.faint)
      W.text(label, cx, cy + 6, "tiny", col, cw, "center")
    end
  end
end


local function drawHitFlash()
  if S.flash <= 0 then return end
  local w, h = render.roomSize(S.state)
  love.graphics.setColor(0.9, 0.1, 0.1, display.hitFlashAlpha * S.flash / display.hitFlashSeconds)
  love.graphics.rectangle("fill", render.ROOM_X, render.ROOM_Y, w, h)
end

local function drawTileFlashes()
  local T = render.TILE
  for i = 1, #S.tileFlashes do
    local f = S.tileFlashes[i]
    local k = 1 - f.age / display.tileFlashSeconds
    if k > 0 then
      local sx, sy = render.tileToScreen(f.x, f.y)
      love.graphics.setColor(f.color[1], f.color[2], f.color[3], 0.45 * k)
      love.graphics.rectangle("fill", sx + 2, sy + 2, T - 4, T - 4, 3, 3)
    end
  end
end

local function drawPopups()
  local T = render.TILE
  local font = W.fonts.title
  love.graphics.setFont(font)
  for i = 1, #S.popups do
    local p = S.popups[i]
    if p.age >= 0 then
      local t = p.age / display.popupSeconds
      local alpha = t < 0.6 and 1 or math.max(0, 1 - (t - 0.6) / 0.4)
      local sx, sy = render.tileToScreen(p.x, p.y)
      local w, h = font:getWidth(p.text) + 14, font:getHeight() + 2
      local cx = sx + (T - w) / 2
      local cy = sy + (T - h) / 2 - display.popupRise * t
      love.graphics.setColor(0.05, 0.05, 0.07, 0.85 * alpha)
      love.graphics.rectangle("fill", cx, cy, w, h, 5, 5)
      love.graphics.setColor(p.color[1], p.color[2], p.color[3], alpha)
      love.graphics.rectangle("line", cx + 0.5, cy + 0.5, w - 1, h - 1, 5, 5)
      love.graphics.print(p.text, cx + 7, cy + 1)
    end
  end
end

local function ageAll(list, dt, life)
  local keep = {}
  for i = 1, #list do
    list[i].age = list[i].age + dt
    if list[i].age < life then keep[#keep + 1] = list[i] end
  end
  return keep
end

local function modal(w, h)
  W.color(C.shade)
  love.graphics.rectangle("fill", 0, 0, 1280, 720)
  local x, y = (1280 - w) / 2, (720 - h) / 2
  W.panel(x, y, w, h)
  return x, y
end

local function statRows(x, y, rows, labelW)
  for i = 1, #rows do
    local ry = y + (i - 1) * 26
    W.text(rows[i][1], x, ry, "ui", C.dim)
    W.text(rows[i][2], x + labelW, ry, "ui", rows[i][3] or C.text)
  end
end

local function drawCleared()
  local st = S.state
  local dv = st.dive
  local lf = dv.lastFloor
  local last = dv.depth >= dv.floors
  local x, y = modal(560, 380)
  W.text("Floor " .. lf.depth .. " cleared", x, y + 24, "big", C.good, 560, "center")
  statRows(x + 150, y + 96, {
    { "Ticks", lf.ticks .. " of " .. dv.clock },
    { "Kills", tostring(lf.kills) },
    { "Damage taken", tostring(lf.damageTaken) },
    { "Marks banked", "+" .. lf.marks, GOLD },
    { "Total banked", tostring(dv.banked), GOLD },
  }, 160)
  if last then
    W.button(x + 180, y + 310, 200, 48, "Finish dive  [Enter]", { font = "ui", align = "center",
      onClick = function() phaseAction("leave") end })
  else
    W.button(x + 30, y + 310, 240, 48, "[G] Go deeper (+" .. balance.dive.healOnDescend .. " hp)",
      { font = "ui", align = "center", onClick = function() phaseAction("deeper") end })
    W.button(x + 290, y + 310, 240, 48, "[L] Leave with " .. dv.banked, { font = "ui", align = "center",
      onClick = function() phaseAction("leave") end })
    W.text("Floor " .. (dv.depth + 1) .. ": " .. game.clockFor(dv.depth + 1) .. " ticks, enemies +"
      .. math.floor(balance.dive.scalePerFloor * 100 * dv.depth + 0.5) .. "%", x, y + 278, "small", C.dim, 560,
      "center")
  end
end

local END_TITLE = {
  died = { "You died", C.bad },
  left = { "You left the mountain", C.player },
  completed = { "Dive complete", C.good },
}

local function drawEnd()
  local st = S.state
  local dv = st.dive
  local x, y = modal(560, 470)
  local t = END_TITLE[dv.result] or END_TITLE.died
  W.text(t[1], x, y + 22, "big", t[2], 560, "center")
  local rows = {}
  if dv.result == "died" then
    rows[#rows + 1] = { "Killed by", st.killedBy or "?" }
    rows[#rows + 1] = { "Died on", "floor " .. dv.depth }
  end
  rows[#rows + 1] = { "Floors cleared", dv.floorsCleared .. " of " .. dv.floors }
  rows[#rows + 1] = { "Marks banked", tostring(dv.banked), GOLD }
  if dv.lost > 0 then rows[#rows + 1] = { "Marks lost", tostring(dv.lost), C.bad } end
  rows[#rows + 1] = { "Ticks", tostring(st.tick) }
  rows[#rows + 1] = { "Kills", tostring(st.stats.kills) }
  rows[#rows + 1] = { "Damage taken", tostring(st.stats.damageTaken) }
  rows[#rows + 1] = { "Training", balance.presets[dv.preset].name }
  rows[#rows + 1] = { "Seed", tostring(st.seed) }
  statRows(x + 140, y + 86, rows, 170)
  W.button(x + 20, y + 400, 166, 48, "[R] Replay seed", { font = "ui", align = "center", onClick = replay })
  W.button(x + 197, y + 400, 166, 48, "[N] New dive", { font = "ui", align = "center", onClick = newDive })
  W.button(x + 374, y + 400, 166, 48, "[T] Title", { font = "ui", align = "center", onClick = goTitle })
end

local function drawUseMenu()
  local opts = S.useOptions
  local h = 90 + #opts * 52
  local x, y = modal(460, h)
  W.text("Use", x, y + 16, "title", C.text, 460, "center")
  for i = 1, #opts do
    local o = opts[i]
    local by = y + 60 + (i - 1) * 52
    W.button(x + 30, by, 400, 34, "[" .. i .. "] " .. o.label,
      { enabled = o.ok, onClick = function() chooseUse(i) end })
    if o.ok then
      W.text(ticks(o.cost), x + 30, by + 8, "small", C.accent, 390, "right")
    else
      W.text(o.reason, x + 34, by + 35, "tiny", C.faint, 392)
    end
  end
  W.text("Esc to cancel", x, y + h - 26, "tiny", C.dim, 460, "center")
end

local function drawPause()
  local x, y = modal(380, 340)
  W.text("Paused", x, y + 22, "title", C.text, 380, "center")
  local function item(i, label, fn)
    W.button(x + 50, y + 28 + i * 52, 280, 42, label, { font = "ui", align = "center", onClick = fn })
  end
  item(1, "Resume  [Esc]", function() S.overlay = nil end)
  item(2, "Controls  [?]", function() S.overlay = "help" end)
  item(3, "Test: switch weapon  [X]", testSwitch)
  item(4, "Quit to title  [Q]", goTitle)
  W.text("Holding: " .. game.weapon(S.state).name, x, y + 300, "tiny", C.dim, 380, "center")
end

local HELP = {
  { "Arrows / WASD", "Move 1 tile (1 tick). Toward an enemy in reach: attack. Into a door: next room." },
  { "C", "Use the station next to you: mine, forge, fish, cook, heat, stairs." },
  { "F, then a direction", "Weapon ability (12-tick cooldown). F again or Esc cancels." },
  { "1 - 3", "Swap to the weapon in that slot (2 ticks)." },
  { "E", "Eat a fish: cooked +" .. balance.food.cooked .. ", raw +" .. balance.food.raw .. " (3 ticks)." },
  { "Space", "Wait 1 tick." },
  { "Tab / mouse hover", "Look at enemies, stations, doors, Dust and water. Free." },
  { "Mouse", "Click an enemy in reach to attack, a station to use it, a tile next to you to step." },
  { "?", "This help.    Esc: pause.    F11: fullscreen." },
  { "Time", "Time only moves when you act; only your room moves. Past the clock, the mountain takes floor marks." },
  { "Goal", "Beat the stair guard and take the stairs: that banks the floor's marks. Dying loses unbanked marks." },
  { "Dust fire", "Mining leaves Dust. A Fire hit (heat at a campfire) on someone in Dust burns the patch." },
  { "Wet", "Shove an enemy into shallow water: its moves are slower for a while." },
}

local function drawHelp()
  local x, y = modal(880, 480)
  W.text("Controls", x, y + 18, "title", C.text, 880, "center")
  local ly = y + 66
  for i = 1, #HELP do
    W.text(HELP[i][1], x + 30, ly, "small", C.accent)
    W.text(HELP[i][2], x + 200, ly, "small", C.text, 660)
    ly = ly + 28
  end
  W.button(x + 360, y + 432, 160, 36, "Close  [?] [Esc]", { align = "center",
    onClick = function() S.overlay = nil end })
end

-- ------------------------------------------------------------------ callbacks

-- opts: { seed, floors, preset } from the setup screen (or just a seed).
function dive.enter(opts)
  newGame(opts)
end

function dive.update(dt)
  if S.flash > 0 then S.flash = math.max(0, S.flash - dt) end
  S.popups = ageAll(S.popups, dt, display.popupSeconds)
  S.tileFlashes = ageAll(S.tileFlashes, dt, display.tileFlashSeconds)
end

function dive.draw()
  local modalOpen = S.overlay ~= nil or S.state.over ~= nil
  W.setInteractive(not modalOpen)

  local hx, hy = nil, nil
  if not modalOpen then hx, hy = hoveredTile() end
  local look = lookTarget()
  drawTopBar()
  render.room(S.state, { hoverX = hx, hoverY = hy, look = look and look.enemy, aimTargets = aimTargets() })
  drawHitFlash()
  drawTileFlashes()
  drawPopups()
  drawColumnA()
  drawColumnB()
  drawLog()
  drawMinimap()

  W.setInteractive(true)
  if S.overlay == "pause" then drawPause()
  elseif S.overlay == "help" then drawHelp()
  elseif S.overlay == "use" then drawUseMenu()
  elseif S.state.phase == "cleared" then drawCleared()
  elseif S.state.over then drawEnd() end
end

function dive.keypressed(key)
  if S.overlay == "help" then
    if key == "escape" then S.overlay = nil end
    return
  end
  if S.overlay == "pause" then
    if key == "escape" then S.overlay = nil
    elseif key == "q" then goTitle()
    elseif key == "x" then testSwitch() end
    return
  end
  if S.overlay == "use" then
    local n = tonumber(key)
    if key == "escape" or key == "c" then S.overlay = nil
    elseif n and S.useOptions[n] and S.useOptions[n].ok then chooseUse(n) end
    return
  end

  if S.aiming and key == "escape" then S.aiming = false return end

  local cmd = input.keypressed(key)
  if cmd and cmd.kind == "ui" then
    if cmd.cmd == "pause" then S.overlay = "pause"
    elseif cmd.cmd == "look" then cycleLook() end
    return
  end

  if S.state.phase == "cleared" then
    local last = S.state.dive.depth >= S.state.dive.floors
    if (key == "g" or key == "return") and not last then phaseAction("deeper")
    elseif key == "l" or ((key == "return" or key == "kpenter") and last) then phaseAction("leave") end
    return
  end
  if S.state.over then
    if key == "r" then replay()
    elseif key == "n" then newDive()
    elseif key == "t" then goTitle() end
    return
  end

  if not cmd then return end
  local a = cmd.action
  if a.type == "move" then act(a.dir)
  elseif a.type == "ability" then toggleAim()
  elseif a.type == "use" then S.aiming = false; useStation()
  else
    S.aiming = false
    doAction(a)
  end
end

function dive.textinput(t)
  local cmd = input.textinput(t)
  if cmd and cmd.cmd == "help" then
    if S.overlay == "help" then S.overlay = nil
    elseif S.overlay == nil then S.overlay = "help" end
  end
end

function dive.mousepressed(mx, my, button)
  if button == 2 then S.aiming = false return end
  if button ~= 1 then return end
  if W.click(mx, my) then return end
  if S.overlay or S.state.over then return end
  local tx, ty = render.screenToTile(S.state, mx, my)
  if not tx then return end
  local d, dist = lineDir(tx, ty)
  if not d then return end
  if dist == 1 and not S.aiming and game.stationAt(S.state, tx, ty) then
    useStation()
    return
  end
  -- Adjacent tiles always count; farther ones only if something there is in reach.
  if dist == 1 then act(d) return end
  local a = S.aiming and { type = "ability", dir = d } or { type = "move", dir = d }
  local kind, _, detail = game.describe(S.state, a)
  if kind and detail and detail.target and detail.target.x == tx and detail.target.y == ty then act(d) end
end

return dive

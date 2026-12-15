-- Room drawing. Reads state, never changes it.
local game = require("rules.game")
local roomlib = require("rules.room")
local stationDefs = require("data.stations")
local W = require("ui.widgets")
local sprites = require("ui.sprites")

local render = {}

-- The room is fitted into this area (virtual pixels). Tiles are a whole multiple of the
-- 16 px sprites when they fit, so pixel art stays crisp. Map floor is 1..width; walls sit
-- at 0 and width+1.
render.AREA_X, render.AREA_Y, render.AREA_W, render.AREA_H = 24, 56, 720, 534
render.ROOM_X, render.ROOM_Y, render.TILE = 24, 56, 48

function render.layout(state)
  local rm = game.room(state)
  local cols, rows = rm.width + 2, rm.height + 2
  local T = math.floor(math.min(render.AREA_W / cols, render.AREA_H / rows))
  local ts = sprites.data.tileSize
  if T >= ts then T = math.floor(T / ts) * ts end
  render.TILE = T
  render.ROOM_X = render.AREA_X + math.floor((render.AREA_W - cols * T) / 2)
  render.ROOM_Y = render.AREA_Y + math.floor((render.AREA_H - rows * T) / 2)
end

function render.tileToScreen(x, y)
  return render.ROOM_X + x * render.TILE, render.ROOM_Y + y * render.TILE
end

-- Map tile under a virtual-pixel point, or nil if outside the room (walls included).
function render.screenToTile(state, mx, my)
  render.layout(state)
  local x = math.floor((mx - render.ROOM_X) / render.TILE)
  local y = math.floor((my - render.ROOM_Y) / render.TILE)
  local rm = game.room(state)
  if x < 0 or y < 0 or x > rm.width + 1 or y > rm.height + 1 then return nil end
  return x, y
end

function render.roomSize(state)
  local rm = game.room(state)
  return (rm.width + 2) * render.TILE, (rm.height + 2) * render.TILE
end

local function glyph(ch, x, y, c)
  local T = render.TILE
  local sx, sy = render.tileToScreen(x, y)
  local f = W.font(math.floor(T * 0.72))
  love.graphics.setFont(f)
  W.color(c)
  love.graphics.printf(ch, sx, sy + (T - f:getHeight()) / 2 - 2, T, "center")
end

-- A sprite on a map tile, falling back to a letter if there is no sprite.
local function actor(index, ch, x, y, c)
  local sx, sy = render.tileToScreen(x, y)
  if not sprites.draw(index, sx, sy, render.TILE) then glyph(ch, x, y, c) end
end

local function outline(x, y, c, inset, width)
  local T = render.TILE
  local sx, sy = render.tileToScreen(x, y)
  W.color(c)
  love.graphics.setLineWidth(width or 2)
  love.graphics.rectangle("line", sx + inset, sy + inset, T - 2 * inset, T - 2 * inset, 3, 3)
  love.graphics.setLineWidth(1)
end

-- opts: hoverX, hoverY (tile under mouse), look (enemy shown in the look box),
--       aimTargets (enemies the ability can hit, while aiming)
function render.room(state, opts)
  opts = opts or {}
  render.layout(state)
  local T = render.TILE
  local C = W.colors

  local rm = game.room(state)
  for y = 0, rm.height + 1 do
    for x = 0, rm.width + 1 do
      local sx, sy = render.tileToScreen(x, y)
      local door = roomlib.doorAt(rm, x, y)
      if door then
        sprites.draw(sprites.data.floor[1], sx, sy, T)
        sprites.draw(sprites.data.door, sx, sy, T)
      elseif not roomlib.inBounds(rm, x, y) or roomlib.isPillar(rm, x, y) then
        if not sprites.draw(sprites.data.wall, sx, sy, T) then
          W.color(C.wall)
          love.graphics.rectangle("fill", sx + 1, sy + 1, T - 2, T - 2, 2, 2)
        end
      else
        if not sprites.draw(sprites.floorAt(x, y), sx, sy, T) then
          W.color(C.floor)
          love.graphics.rectangle("fill", sx, sy, T, T)
        end
        if roomlib.hasWater(rm, x, y) then
          love.graphics.setColor(0.18, 0.45, 0.85, 0.75)
          love.graphics.rectangle("fill", sx + 1, sy + 1, T - 2, T - 2, 4, 4)
          love.graphics.setColor(0.75, 0.90, 1.0, 0.8)
          love.graphics.line(sx + T * 0.2, sy + T * 0.55, sx + T * 0.4, sy + T * 0.45,
            sx + T * 0.6, sy + T * 0.55, sx + T * 0.8, sy + T * 0.45)
        end
        if roomlib.hasDust(rm, x, y) then
          -- Speckled sandy dots.
          love.graphics.setColor(0.45, 0.30, 0.15, 0.85)
          for i = 0, 8 do
            local dx = ((i * 37 + x * 13 + y * 7) % 100) / 100
            local dy = ((i * 61 + x * 5 + y * 17) % 100) / 100
            love.graphics.circle("fill", sx + 5 + dx * (T - 10), sy + 5 + dy * (T - 10), 1.6)
          end
        end
        love.graphics.setColor(0, 0, 0, 0.08)
        love.graphics.rectangle("line", sx + 0.5, sy + 0.5, T - 1, T - 1)
      end
    end
  end

  -- Stations: their sprite (greyed out once used up), with uses left in a corner badge.
  for i = 1, #rm.stations do
    local st = rm.stations[i]
    local def = stationDefs[st.kind]
    local sx, sy = render.tileToScreen(st.x, st.y)
    local spent = st.uses == 0
    if not sprites.draw(def.sprite, sx, sy, T, spent and { 0.45, 0.45, 0.45 } or nil) then
      glyph(def.glyph, st.x, st.y, spent and C.faint or def.color)
    end
    if st.uses then
      love.graphics.setColor(0.05, 0.05, 0.07, 0.85)
      love.graphics.rectangle("fill", sx + T - 15, sy + T - 16, 13, 14, 3, 3)
      W.text(tostring(st.uses), sx + T - 15, sy + T - 16, "tiny", st.uses > 0 and C.text or C.faint, 13, "center")
    end
  end

  -- Tiles a pending attack will hit. Faint fill plus outline so overlapping attacks read.
  local threats = game.threatenedTiles(state)
  for i = 1, #threats do
    local sx, sy = render.tileToScreen(threats[i].x, threats[i].y)
    love.graphics.setColor(C.bad[1], C.bad[2], C.bad[3], 0.10)
    love.graphics.rectangle("fill", sx + 3, sy + 3, T - 6, T - 6, 3, 3)
    outline(threats[i].x, threats[i].y, C.bad, 3, 2)
  end

  -- Hovered tile.
  if opts.hoverX and not game.isWall(state, opts.hoverX, opts.hoverY) then
    outline(opts.hoverX, opts.hoverY, C.accent, 7, 1)
  end

  local aim = opts.aimTargets or {}
  for i = 1, #aim do outline(aim[i].x, aim[i].y, C.player, 1, 3) end

  for i = 1, #rm.enemies do
    local e = rm.enemies[i]
    if e.alive then
      local def = game.def(e)
      if opts.look == e then outline(e.x, e.y, C.accent, 1, 2) end
      actor(def.sprite, def.glyph, e.x, e.y, def.color)
    end
  end
  actor(sprites.data.player, "@", state.player.x, state.player.y, C.player)

  -- Intent labels above each enemy, drawn last so they sit on top.
  for i = 1, #rm.enemies do
    local e = rm.enemies[i]
    if e.alive then
      local info = game.intentInfo(state, e)
      local attacking = e.intent == "attack"
      local label = info.name .. " " .. info.ticksLeft .. (info.stunned and " (stun)" or "")
        .. (info.wet and " (wet)" or "")
      local f = W.fonts.tiny
      local w = f:getWidth(label) + 10
      local sx, sy = render.tileToScreen(e.x, e.y)
      local lx, ly = sx + (T - w) / 2, sy - 9
      if info.stunned then W.color({ 0.15, 0.25, 0.45 })
      elseif attacking then W.color({ 0.45, 0.10, 0.10 })
      else W.color({ 0.20, 0.20, 0.23 }) end
      love.graphics.rectangle("fill", lx, ly, w, f:getHeight() + 2, 3, 3)
      love.graphics.setFont(f)
      W.color(attacking and C.text or C.dim)
      love.graphics.print(label, lx + 5, ly + 1)
    end
  end
end

return render

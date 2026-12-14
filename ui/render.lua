-- Drawing only. Reads state, never changes it.
local balance = require("data.balance")
local game = require("rules.game")

local render = {}

-- Screen layout (pixels). Game balance numbers live in data/balance.lua.
local TILE = 56
local GRID_X, GRID_Y = 16, 40
local PANEL_X = 656
local CONTROLS_Y = 612

local COLORS = {
  bg      = { 0.07, 0.07, 0.09 },
  floor   = { 0.15, 0.14, 0.13 },
  grid    = { 0.21, 0.20, 0.18 },
  wall    = { 0.45, 0.45, 0.47 },
  player  = { 0.98, 0.92, 0.55 },
  rat     = { 0.85, 0.55, 0.35 },
  text    = { 0.90, 0.90, 0.90 },
  dim     = { 0.60, 0.60, 0.62 },
  bad     = { 0.95, 0.40, 0.40 },
}

local fonts = {}

function render.load()
  fonts.glyph = love.graphics.newFont(38)
  fonts.ui = love.graphics.newFont(16)
  fonts.small = love.graphics.newFont(14)
end

local function color(c) love.graphics.setColor(c[1], c[2], c[3], c[4] or 1) end

-- Screen position of a map tile. Map floor is 1..width, walls sit at 0 and width+1.
function render.tileToScreen(x, y)
  return GRID_X + x * TILE, GRID_Y + y * TILE
end

local function glyph(ch, x, y, c)
  local sx, sy = render.tileToScreen(x, y)
  color(c)
  love.graphics.setFont(fonts.glyph)
  love.graphics.printf(ch, sx, sy + (TILE - fonts.glyph:getHeight()) / 2 - 2, TILE, "center")
end

local function drawGrid(state)
  for y = 0, state.height + 1 do
    for x = 0, state.width + 1 do
      local sx, sy = render.tileToScreen(x, y)
      if game.isWall(state, x, y) then
        color(COLORS.wall)
        love.graphics.rectangle("fill", sx + 1, sy + 1, TILE - 2, TILE - 2)
      else
        color(COLORS.floor)
        love.graphics.rectangle("fill", sx, sy, TILE, TILE)
        color(COLORS.grid)
        love.graphics.rectangle("line", sx + 0.5, sy + 0.5, TILE - 1, TILE - 1)
      end
    end
  end

  for i = 1, #state.rats do
    local r = state.rats[i]
    if r.alive then glyph("r", r.x, r.y, COLORS.rat) end
  end
  glyph("@", state.player.x, state.player.y, COLORS.player)
end

local function drawPanel(state, app)
  local p = state.player
  local x, y = PANEL_X, GRID_Y
  love.graphics.setFont(fonts.ui)
  color(COLORS.text)
  love.graphics.print("Health  " .. p.health .. " / " .. p.maxHealth, x, y)
  love.graphics.print("Fish    " .. p.fish, x, y + 24)
  love.graphics.print("Tick    " .. state.tick, x, y + 48)
  color(COLORS.dim)
  love.graphics.print("Seed    " .. state.seed, x, y + 72)

  y = y + 120
  love.graphics.setFont(fonts.small)
  if app.error then
    color(COLORS.bad)
    love.graphics.printf(app.error, x, y, 960 - x - 16)
    y = y + 40
  end
  color(COLORS.text)
  for i = 1, #app.lastEvents do
    love.graphics.printf(app.lastEvents[i], x, y, 960 - x - 16)
    y = y + 20
  end
end

local function drawControls()
  local c = balance.costs
  love.graphics.setFont(fonts.small)
  color(COLORS.dim)
  love.graphics.print(string.format(
    "Arrows/WASD: move (%d) or stab a rat (%d)    E: eat (%d)    Space: wait (%d)    Esc: quit",
    c.step, c.stab, c.eat, c.wait), GRID_X, CONTROLS_Y)
end

function render.draw(state, app)
  love.graphics.clear(COLORS.bg[1], COLORS.bg[2], COLORS.bg[3])
  love.graphics.setFont(fonts.ui)
  color(COLORS.text)
  love.graphics.print("The Mountain's Due", GRID_X, 12)
  drawGrid(state)
  drawPanel(state, app)
  drawControls()
  love.graphics.setColor(1, 1, 1, 1)
end

return render

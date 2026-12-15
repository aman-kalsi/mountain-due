-- Headless UI smoke test: stubs the love API, then drives every screen with
-- random keys and clicks to catch runtime errors in ui/. Not a visual check.
-- Run from the repo root:  luajit tests/ui_smoke.lua
package.path = "./?.lua;" .. package.path
local rng = require("rules.rng")

local mouseX, mouseY = 0, 0
local quitCalled = false
local fullscreen = true
local font = {
  getHeight = function() return 16 end,
  getWidth = function(_, s) return #tostring(s) * 8 end,
}
local noop = function() end
local image = { setFilter = noop, getDimensions = function() return 192, 176 end }
local graphics = setmetatable({
  newFont = function() return font end,
  newImage = function() return image end,
  newQuad = function() return {} end,
  getDimensions = function() return 1920, 1080 end,
}, { __index = function() return noop end })

love = {
  graphics = graphics,
  event = { quit = function() quitCalled = true end },
  mouse = { getPosition = function() return mouseX, mouseY end },
  keyboard = { isDown = function() return false end, setKeyRepeat = noop },
  window = {
    getFullscreen = function() return fullscreen end,
    setFullscreen = function(v) fullscreen = v end,
  },
}

local conf = { window = {}, modules = {} }
dofile("conf.lua")
love.conf(conf)
assert(conf.window.width == 1280 and conf.window.height == 720, "window size")
assert(conf.window.resizable and conf.window.fullscreen, "resizable + fullscreen")

dofile("main.lua")
love.load()

local screens = require("ui.screens")
local view = require("ui.view")
assert(screens.name == "title")
assert(math.abs(view.scale - 1.5) < 1e-9, "1920x1080 should scale 1.5")
love.draw()

-- Title -> setup -> dive with Enter; typing a seed on the way.
love.keypressed("return")
assert(screens.name == "setup", "Enter on title should open the dive setup")
love.draw()
love.textinput("4"); love.textinput("2"); love.keypressed("down"); love.keypressed("right")
love.keypressed("down"); love.keypressed("right"); love.draw()
love.keypressed("return")
assert(screens.name == "dive", "Enter on setup should start a dive")
local game = require("rules.game")
local roomlib = require("rules.room")
local diveScreen = require("ui.screens.dive")
local S
for i = 1, 80 do
  local n, v = debug.getupvalue(diveScreen.update, i)
  if n == "S" then S = v end
end
assert(S and S.state.seed == 42 and S.state.dive.floors == 5 and S.state.dive.preset == "trained",
  "setup choices reach the dive")

-- Clear the current floor through the rules (as if the guard were beaten), to reach the
-- floor-cleared screen.
local function forceClear()
  local st = S.state
  if st.phase ~= "floor" then return end
  S.overlay, S.aiming = nil, false
  st.roomId = st.floor.stairway
  local rm = game.room(st)
  for i = 1, #rm.enemies do rm.enemies[i].alive = false end
  for i = 1, #rm.stations do
    local stn = rm.stations[i]
    if stn.kind == "stairs" then
      for _, d in ipairs(game.DIR_ORDER) do
        local v = game.DIRS[d]
        if not roomlib.isWall(rm, stn.x + v[1], stn.y + v[2]) then
          st.player.x, st.player.y = stn.x + v[1], stn.y + v[2]
          break
        end
      end
    end
  end
  love.keypressed("c")
end
local sawCleared, sawEnded = false, false

local KEYS = { "up", "down", "left", "right", "w", "a", "s", "d", "e", "c", "f",
  "1", "2", "3", "space", "tab", "escape", "q", "r", "n", "t", "return", "x", "f11", "g", "l",
  "backspace" }
local r = rng.new(7)
local frames = 0
for i = 1, 20000 do
  local roll = rng.int(r, 1, 10)
  if roll <= 6 then
    love.keypressed(KEYS[rng.int(r, 1, #KEYS)])
  elseif roll == 7 then
    love.textinput(rng.int(r, 1, 2) == 1 and "?" or tostring(rng.int(r, 0, 9)))
  else
    mouseX, mouseY = rng.int(r, 0, 1920), rng.int(r, 0, 1080)
    love.mousepressed(mouseX, mouseY, 1)
  end
  if screens.name ~= "dive" and rng.int(r, 1, 3) == 1 then
    -- keep most of the time in the dive screen
    if screens.name == "title" or screens.name == "setup" then love.keypressed("return")
    else love.keypressed("escape") end
  end
  if screens.name == "dive" then
    if i % 1500 == 0 then forceClear() end
    S = S or {}
    local st = S.state
    if st and st.phase == "cleared" then sawCleared = true end
  end
  love.update(0.016)
  love.draw()
  frames = frames + 1
end
love.resize(800, 600)
love.draw()
assert(sawCleared, "never reached the floor-cleared screen")

-- Each way a dive ends, driven by keys: go deeper, leave early, die, finish.
local function freshDive(floors)
  screens.switch("dive", { seed = 9, floors = floors, preset = "novice" })
  love.draw()
end
freshDive(3)
forceClear(); love.draw()
assert(S.state.phase == "cleared", "stairs should clear the floor")
love.keypressed("g"); love.draw()
assert(S.state.phase == "floor" and S.state.dive.depth == 2, "G goes deeper")
forceClear(); love.keypressed("l"); love.draw()
assert(S.state.phase == "ended" and S.state.dive.result == "left", "L leaves")
love.keypressed("n")
assert(screens.name == "setup", "N opens the dive setup")

freshDive(3)
do -- a rat next to you, and 1 health
  local st = S.state
  local rm = game.room(st)
  rm.enemies = { game.makeEnemy("rat", nil, st.player.x + 1, st.player.y) }
  game.declareIntent(st, rm.enemies[1], st.tick)
  st.player.health = 1
end
for _ = 1, 20 do love.keypressed("space") end
love.draw()
assert(S.state.phase == "ended" and S.state.dive.result == "died", "a rat kills an idle player")
love.keypressed("r"); love.draw()
assert(S.state.phase == "floor" and S.state.seed == 9, "R replays the seed")

freshDive(3)
for depth = 1, 3 do
  forceClear(); love.draw()
  if depth < 3 then love.keypressed("return") end
end
love.keypressed("return"); love.draw()
assert(S.state.dive.result == "completed", "Enter on the last cleared floor finishes the dive")
love.keypressed("t")
assert(screens.name == "title", "T goes to the title")
print("ui smoke ok: " .. frames .. " frames, ended on screen '" .. screens.name .. "'")

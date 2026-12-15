-- LÖVE callbacks only: scale the view, then hand input and drawing to the current screen.
local screens = require("ui.screens")
local view = require("ui.view")
local W = require("ui.widgets")
local sprites = require("ui.sprites")

local function refreshScale()
  local old = view.scale
  view.resize(love.graphics.getDimensions())
  if old ~= view.scale or not W.fonts.ui then W.loadFonts() end
end

function love.load()
  love.keyboard.setKeyRepeat(false) -- one key press = one action
  refreshScale()
  sprites.load()
  screens.register("title", require("ui.screens.title"))
  screens.register("setup", require("ui.screens.setup"))
  screens.register("dive", require("ui.screens.dive"))
  screens.switch("title")
end

function love.resize()
  refreshScale()
end

function love.update(dt)
  screens.call("update", dt)
end

function love.draw()
  love.graphics.clear(0, 0, 0)
  view.begin()
  W.color(W.colors.bg)
  love.graphics.rectangle("fill", 0, 0, view.W, view.H)
  W.beginFrame()
  screens.call("draw")
  view.finish()
end

function love.keypressed(key)
  local alt = love.keyboard.isDown("lalt", "ralt")
  if key == "f11" or (key == "return" and alt) then
    view.toggleFullscreen()
    refreshScale()
    return
  end
  screens.call("keypressed", key)
end

function love.textinput(t)
  screens.call("textinput", t)
end

function love.mousepressed(x, y, button)
  local vx, vy = view.toVirtual(x, y)
  screens.call("mousepressed", vx, vy, button)
end

-- LÖVE callbacks only: input -> rules -> render.

local game = require("rules.game")
local input = require("ui.input")
local render = require("ui.render")

-- UI-side state. The game state itself is only changed through game.apply.
local app = {
  state = nil,
  lastEvents = {}, -- sentences from the most recent action
  error = nil,     -- why the last key was rejected
}

local function newGame(seed)
  app.state = game.new(seed)
  app.lastEvents = { "Kill both rats." }
  app.error = nil
end

function love.load()
  render.load()
  newGame(os.time())
end

function love.keypressed(key)
  local cmd = input.keypressed(key)
  if not cmd then return end

  if cmd.kind == "ui" then
    if cmd.cmd == "quit" then love.event.quit() end
    return
  end

  local ok, result = game.apply(app.state, cmd.action)
  if ok then
    app.error = nil
    app.lastEvents = {}
    for i = 1, #result do app.lastEvents[i] = result[i].text end
  else
    app.error = result
  end
end

function love.draw()
  render.draw(app.state, app)
end

-- Fixed virtual resolution scaled to the window, keeping its shape (letterboxed).
local display = require("data.display")

local view = { W = display.width, H = display.height, scale = 1, ox = 0, oy = 0 }

function view.resize(w, h)
  view.scale = math.min(w / view.W, h / view.H)
  view.ox = math.floor((w - view.W * view.scale) / 2)
  view.oy = math.floor((h - view.H * view.scale) / 2)
end

function view.begin()
  love.graphics.push()
  love.graphics.translate(view.ox, view.oy)
  love.graphics.scale(view.scale)
end

function view.finish()
  love.graphics.pop()
end

function view.toVirtual(x, y)
  return (x - view.ox) / view.scale, (y - view.oy) / view.scale
end

function view.mouse()
  return view.toVirtual(love.mouse.getPosition())
end

function view.toggleFullscreen()
  love.window.setFullscreen(not love.window.getFullscreen(), "desktop")
  view.resize(love.graphics.getDimensions())
end

return view

local W = require("ui.widgets")
local screens = require("ui.screens")
local sprites = require("ui.sprites")
local enemies = require("data.enemies")

local title = {}
local selected = 1

local ITEMS = {
  { label = "New dive", run = function() screens.switch("setup") end },
  { label = "Quit", run = function() love.event.quit() end },
}

function title.enter() selected = 1 end

function title.draw()
  W.text("The Mountain's Due", 0, 170, "big", W.colors.text, 1280, "center")
  W.text("A dive in ticks", 0, 228, "ui", W.colors.dim, 1280, "center")
  -- A little line-up: you, then everything waiting below.
  local cast = { sprites.data.player, enemies.rat.sprite, enemies.beetle.sprite, enemies.imp.sprite,
    enemies.guard.sprite }
  local size = 48
  local x0 = (1280 - #cast * (size + 16) + 16) / 2
  for i = 1, #cast do sprites.draw(cast[i], x0 + (i - 1) * (size + 16), 540, size) end
  for i = 1, #ITEMS do
    local y = 320 + (i - 1) * 64
    local hot = W.button(520, y, 240, 48, ITEMS[i].label,
      { font = "ui", align = "center", onClick = ITEMS[i].run })
    if hot then selected = i end
    if i == selected then
      W.color(W.colors.accent)
      love.graphics.rectangle("line", 516.5, y - 3.5, 247, 55, 6, 6)
    end
  end
  W.text("Up/Down and Enter, or click.   F11: fullscreen", 0, 660, "small", W.colors.faint, 1280, "center")
end

function title.keypressed(key)
  if key == "up" or key == "w" then selected = (selected - 2) % #ITEMS + 1
  elseif key == "down" or key == "s" then selected = selected % #ITEMS + 1
  elseif key == "return" or key == "kpenter" or key == "space" then ITEMS[selected].run()
  elseif key == "escape" then love.event.quit()
  end
end

return title

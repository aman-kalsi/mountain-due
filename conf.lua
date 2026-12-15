function love.conf(t)
  local display = require("data.display")
  t.identity = "mountains-due"
  t.version = "11.3"
  t.window.title = "The Mountain's Due"
  t.window.width = display.width
  t.window.height = display.height
  t.window.minwidth = display.minWidth
  t.window.minheight = display.minHeight
  t.window.resizable = true
  t.window.fullscreen = display.fullscreen
  t.window.fullscreentype = "desktop"
  t.modules.audio = false
  t.modules.sound = false
  t.modules.joystick = false
  t.modules.physics = false
  t.modules.video = false
end

-- Minimal screen manager. Screens are tables with optional
-- enter(...), update(dt), draw(), keypressed(key), textinput(t), mousepressed(x, y, button).
local screens = { list = {}, current = nil, name = nil }

function screens.register(name, screen)
  screens.list[name] = screen
end

function screens.switch(name, ...)
  local s = screens.list[name]
  assert(s, "unknown screen: " .. tostring(name))
  screens.current, screens.name = s, name
  if s.enter then s.enter(...) end
end

function screens.call(fn, ...)
  local s = screens.current
  if s and s[fn] then return s[fn](...) end
end

return screens

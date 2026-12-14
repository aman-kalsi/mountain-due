-- Keys -> commands. Never touches game state; main.lua decides what to do.
-- Returns one of:
--   { kind = "action", action = <game action> }   -> pass to game.apply
--   { kind = "ui", cmd = "quit" | "look" }        -> UI only
--   nil                                           -> key not bound
local input = {}

local MOVE_KEYS = {
  up = "up", w = "up",
  down = "down", s = "down",
  left = "left", a = "left",
  right = "right", d = "right",
}

function input.keypressed(key)
  local dir = MOVE_KEYS[key]
  if dir then return { kind = "action", action = { type = "move", dir = dir } } end
  if key == "e" then return { kind = "action", action = { type = "eat" } } end
  if key == "space" then return { kind = "action", action = { type = "wait" } } end
  if key == "tab" then return { kind = "ui", cmd = "look" } end
  if key == "escape" then return { kind = "ui", cmd = "quit" } end
  return nil
end

return input

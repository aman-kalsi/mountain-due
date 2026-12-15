-- Keys -> commands for the dive screen. Never touches game state.
-- Returns one of:
--   { kind = "action", action = <game action> }   -> pass to game.apply
--   { kind = "ui", cmd = <string> }               -> handled by the UI
--   nil                                           -> key not bound
local input = {}

local MOVE_KEYS = {
  up = "up", w = "up",
  down = "down", s = "down",
  left = "left", a = "left",
  right = "right", d = "right",
}

local SIMPLE = {
  e = { type = "eat" },
  c = { type = "use" },
  f = { type = "ability" },
  space = { type = "wait" },
  ["1"] = { type = "swap", slot = 1 },
  ["2"] = { type = "swap", slot = 2 },
  ["3"] = { type = "swap", slot = 3 },
}

local UI_KEYS = {
  tab = "look",
  escape = "pause",
  f11 = "fullscreen",
}

function input.keypressed(key)
  local dir = MOVE_KEYS[key]
  if dir then return { kind = "action", action = { type = "move", dir = dir } } end
  local a = SIMPLE[key]
  if a then
    local copy = {}
    for k, v in pairs(a) do copy[k] = v end
    return { kind = "action", action = copy }
  end
  if UI_KEYS[key] then return { kind = "ui", cmd = UI_KEYS[key] } end
  return nil
end

-- Typed characters (layout-independent), used for "?".
function input.textinput(t)
  if t == "?" then return { kind = "ui", cmd = "help" } end
  return nil
end

return input

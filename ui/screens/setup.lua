-- Dive setup: seed (random or typed), length, and skill preset. Keyboard and mouse.
local balance = require("data.balance")
local W = require("ui.widgets")
local screens = require("ui.screens")

local setup = {}
local C = W.colors

local MAX_DIGITS = 9
local ROWS = { "seed", "length", "preset", "start" }

-- typed: false while the seed is a fresh random one (typing a digit replaces it)
local S = { row = 1, seed = "", typed = false, floors = balance.dive.defaultLength, preset = "novice" }

local function randomSeed()
  -- The UI may use the wall clock; the rules never do.
  S.seed = tostring(os.time() % 1000000000)
  S.typed = false
end

local function start()
  if S.seed == "" then randomSeed() end
  screens.switch("dive", { seed = tonumber(S.seed), floors = S.floors, preset = S.preset })
end

local function back() screens.switch("title") end

local function cycle(list, current, step)
  for i = 1, #list do
    if list[i] == current then return list[(i - 1 + step) % #list + 1] end
  end
  return list[1]
end

local function change(step)
  local row = ROWS[S.row]
  if row == "length" then S.floors = cycle(balance.dive.lengths, S.floors, step)
  elseif row == "preset" then S.preset = cycle(balance.presets.order, S.preset, step) end
end

function setup.enter()
  S.row = 1
  randomSeed()
end

local LX, VX, ROW_H = 330, 520, 86

local function rowFrame(i, y)
  if S.row == i then
    W.color(C.accent)
    love.graphics.rectangle("line", LX - 20.5, y - 12.5, 660, ROW_H - 4, 6, 6)
  end
end

-- A choice button: highlighted when chosen.
local function choice(x, y, w, label, chosen, onClick)
  W.button(x, y, w, 44, label, { font = "ui", align = "center", onClick = onClick })
  if chosen then
    W.color(C.player)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", x + 1, y + 1, w - 2, 42, 4, 4)
    love.graphics.setLineWidth(1)
  end
end

function setup.draw()
  W.text("New dive", 0, 70, "big", C.text, 1280, "center")

  -- Seed
  local y = 160
  rowFrame(1, y)
  W.text("Seed", LX, y + 10, "ui", C.dim)
  love.graphics.setColor(0.06, 0.06, 0.08)
  love.graphics.rectangle("fill", VX, y, 260, 44, 4, 4)
  W.color(S.row == 1 and C.accent or C.panelEdge)
  love.graphics.rectangle("line", VX + 0.5, y + 0.5, 259, 43, 4, 4)
  W.text(S.seed .. (S.row == 1 and "_" or ""), VX + 14, y + 11, "ui", S.typed and C.text or C.dim)
  W.button(VX + 272, y, 140, 44, "[R] Random", { font = "ui", align = "center", onClick = randomSeed })
  W.text("Type digits. The same seed always gives the same floors.", VX, y + 50, "tiny", C.faint)

  -- Length
  y = y + ROW_H
  rowFrame(2, y)
  W.text("Floors", LX, y + 10, "ui", C.dim)
  local lengths = balance.dive.lengths
  for i = 1, #lengths do
    local n = lengths[i]
    choice(VX + (i - 1) * 110, y, 100, tostring(n), S.floors == n, function() S.floors = n; S.row = 2 end)
  end

  -- Preset
  y = y + ROW_H
  rowFrame(3, y)
  W.text("Training", LX, y + 10, "ui", C.dim)
  local order = balance.presets.order
  for i = 1, #order do
    local id = order[i]
    choice(VX + (i - 1) * 140, y, 130, balance.presets[id].name, S.preset == id,
      function() S.preset = id; S.row = 3 end)
  end
  W.text(balance.presets[S.preset].text, VX, y + 50, "tiny", C.dim, 460)

  -- Start / back
  y = y + ROW_H + 20
  W.button(VX, y, 260, 52, "Start dive  [Enter]", { font = "ui", align = "center", onClick = start })
  if S.row == 4 then
    W.color(C.accent)
    love.graphics.rectangle("line", VX - 3.5, y - 3.5, 267, 59, 6, 6)
  end
  W.button(LX - 20, y + 4, 150, 44, "Back  [Esc]", { font = "ui", align = "center", onClick = back })

  local d = balance.dive
  W.text("Each floor has a clock: " .. d.clockFirst .. " ticks on floor 1, " .. d.clockStep
    .. " fewer on each floor after. Clearing a floor banks its marks; past the clock, the mountain takes them.",
    240, 600, "small", C.faint, 800, "center")
  W.text("Up/Down: choose a row.   Left/Right: change it.   Enter: start.   Esc: back.",
    0, 668, "small", C.faint, 1280, "center")
end

function setup.keypressed(key)
  if key == "escape" then back()
  elseif key == "return" or key == "kpenter" then start()
  elseif key == "up" or key == "w" then S.row = (S.row - 2) % #ROWS + 1
  elseif key == "down" or key == "s" or key == "tab" then S.row = S.row % #ROWS + 1
  elseif key == "left" or key == "a" then change(-1)
  elseif key == "right" or key == "d" then change(1)
  elseif key == "r" then randomSeed()
  elseif key == "backspace" then
    if not S.typed then S.seed = "" end
    S.seed = S.seed:sub(1, -2); S.row = 1; S.typed = true
  end
end

function setup.textinput(t)
  if not t:match("^%d$") then return end
  if not S.typed then S.seed = "" end
  S.typed = true
  S.row = 1
  if #S.seed < MAX_DIGITS then S.seed = S.seed .. t end
end

return setup

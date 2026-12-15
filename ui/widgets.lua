-- Shared look and immediate-mode buttons.
-- Each frame, screens call W.beginFrame(), then W.button(...) while drawing.
-- Clicks are tested against the buttons registered during the last draw.
local view = require("ui.view")

local W = {}

W.colors = {
  bg       = { 0.07, 0.07, 0.09 },
  panel    = { 0.11, 0.11, 0.13 },
  panelEdge= { 0.22, 0.22, 0.25 },
  floor    = { 0.15, 0.14, 0.13 },
  grid     = { 0.21, 0.20, 0.18 },
  wall     = { 0.45, 0.45, 0.47 },
  player   = { 0.98, 0.92, 0.55 },
  rat      = { 0.85, 0.55, 0.35 },
  text     = { 0.90, 0.90, 0.90 },
  dim      = { 0.55, 0.55, 0.58 },
  faint    = { 0.35, 0.35, 0.38 },
  bad      = { 0.95, 0.38, 0.38 },
  good     = { 0.45, 0.85, 0.50 },
  accent   = { 0.55, 0.75, 0.95 },
  button   = { 0.18, 0.19, 0.22 },
  buttonHi = { 0.26, 0.28, 0.33 },
  buttonOff= { 0.12, 0.12, 0.14 },
  shade    = { 0, 0, 0, 0.72 },
}

local SIZES = { big = 44, title = 28, ui = 18, small = 15, tiny = 13 }
W.fonts = {}

-- Fonts are rasterised at the current scale so text stays sharp when scaled.
local sized = {}

function W.loadFonts()
  local s = view.scale > 0 and view.scale or 1
  sized = {}
  for name, size in pairs(SIZES) do
    W.fonts[name] = love.graphics.newFont(size, "normal", s)
  end
end

-- A font of any pixel size (e.g. glyphs that follow the tile size), cached per scale.
function W.font(size)
  if not sized[size] then
    sized[size] = love.graphics.newFont(size, "normal", view.scale > 0 and view.scale or 1)
  end
  return sized[size]
end

function W.color(c, alpha)
  love.graphics.setColor(c[1], c[2], c[3], alpha or c[4] or 1)
end

function W.text(str, x, y, font, c, width, align)
  love.graphics.setFont(W.fonts[font or "ui"])
  W.color(c or W.colors.text)
  if width then
    love.graphics.printf(str, x, y, width, align or "left")
  else
    love.graphics.print(str, x, y)
  end
end

function W.panel(x, y, w, h)
  W.color(W.colors.panel)
  love.graphics.rectangle("fill", x, y, w, h, 6, 6)
  W.color(W.colors.panelEdge)
  love.graphics.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1, 6, 6)
end

function W.inside(mx, my, x, y, w, h)
  return mx >= x and my >= y and mx < x + w and my < y + h
end

local registered = {}
local interactive = true

function W.beginFrame()
  registered = {}
  interactive = true
end

-- While false, buttons are drawn but cannot be hovered or clicked (under a modal).
function W.setInteractive(v) interactive = v end

-- opts: enabled (default true), onClick, font, align, pad (inner padding, default 8)
function W.button(x, y, w, h, label, opts)
  opts = opts or {}
  local enabled = opts.enabled ~= false
  local mx, my = view.mouse()
  local hot = interactive and enabled and W.inside(mx, my, x, y, w, h)

  if not enabled then W.color(W.colors.buttonOff)
  elseif hot then W.color(W.colors.buttonHi)
  else W.color(W.colors.button) end
  love.graphics.rectangle("fill", x, y, w, h, 4, 4)
  W.color(enabled and W.colors.panelEdge or W.colors.buttonOff)
  love.graphics.rectangle("line", x + 0.5, y + 0.5, w - 1, h - 1, 4, 4)

  local font = W.fonts[opts.font or "small"]
  love.graphics.setFont(font)
  W.color(enabled and W.colors.text or W.colors.faint)
  local _, lines = label:gsub("\n", "")
  local ty = y + (h - font:getHeight() * (lines + 1)) / 2
  local pad = opts.pad or 8
  love.graphics.printf(label, x + pad, ty, w - 2 * pad, opts.align or "left")

  if interactive and enabled and opts.onClick then
    registered[#registered + 1] = { x = x, y = y, w = w, h = h, onClick = opts.onClick }
  end
  return hot
end

-- Returns true if a button took the click.
function W.click(mx, my)
  for i = #registered, 1, -1 do
    local b = registered[i]
    if W.inside(mx, my, b.x, b.y, b.w, b.h) then
      b.onClick()
      return true
    end
  end
  return false
end

return W

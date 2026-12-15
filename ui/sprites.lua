-- Draws tiles from the sprite sheet named in data/sprites.lua.
-- Pixel art: nearest-neighbour filtering, drawn at whole multiples where the layout allows.
local data = require("data.sprites")

local sprites = { image = nil, quads = {} }

function sprites.load()
  local image = love.graphics.newImage(data.sheet)
  image:setFilter("nearest", "nearest")
  sprites.image = image
  local sw, sh = image:getDimensions()
  local ts = data.tileSize
  local rows = math.floor(sh / ts)
  for i = 0, data.columns * rows - 1 do
    local cx, cy = i % data.columns, math.floor(i / data.columns)
    sprites.quads[i] = love.graphics.newQuad(cx * ts, cy * ts, ts, ts, sw, sh)
  end
end

-- Draw sprite `index` filling a size x size box at (x, y). Tint with an optional colour.
function sprites.draw(index, x, y, size, tint, alpha)
  local q = index and sprites.quads[index]
  if not (sprites.image and q) then return false end
  if tint then
    love.graphics.setColor(tint[1], tint[2], tint[3], alpha or 1)
  else
    love.graphics.setColor(1, 1, 1, alpha or 1)
  end
  local s = size / data.tileSize
  love.graphics.draw(sprites.image, q, x, y, 0, s, s)
  return true
end

-- A floor tile that varies by position but never changes for a given tile.
function sprites.floorAt(x, y)
  local list = data.floor
  return list[((x * 7 + y * 13 + x * y) % #list) + 1]
end

sprites.data = data

return sprites

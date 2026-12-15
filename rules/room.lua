-- One room of a floor: map queries that need no other game state. Pure Lua 5.1.
--
-- A room is a table:
--   { id, gx, gy, kind, name, width, height,
--     pillars = { {x,y}, ... }, stations = { {kind,x,y,uses}, ... },
--     doors = { up = roomId, down = ..., left = ..., right = ... },  (only those that exist)
--     enemies = { ... }, dust = { [y] = { [x] = true } }, water = { [y] = { [x] = true } },
--     visited = bool }
-- Floor tiles are 1..width x 1..height. Walls ring them at 0 and width+1 / height+1;
-- doors sit in that ring, in the middle of a wall.
local room = {}

room.DIRS = {
  up    = { 0, -1 },
  down  = { 0, 1 },
  left  = { -1, 0 },
  right = { 1, 0 },
}
room.DIR_ORDER = { "up", "down", "left", "right" }
room.OPPOSITE = { up = "down", down = "up", left = "right", right = "left" }

function room.new(id, kind, width, height)
  local r = {
    id = id, kind = kind, name = kind,
    width = width, height = height,
    pillars = {}, stations = {}, doors = {}, enemies = {},
    dust = {}, water = {},
    visited = false,
  }
  for y = 1, height do r.dust[y] = {}; r.water[y] = {} end
  return r
end

function room.inBounds(r, x, y)
  return x >= 1 and y >= 1 and x <= r.width and y <= r.height
end

function room.isPillar(r, x, y)
  for i = 1, #r.pillars do
    if r.pillars[i].x == x and r.pillars[i].y == y then return true end
  end
  return false
end

function room.stationAt(r, x, y)
  for i = 1, #r.stations do
    local s = r.stations[i]
    if s.x == x and s.y == y then return s, i end
  end
  return nil
end

-- Blocked for walking, throws and reach: outside the floor, a pillar or a station.
-- (Doors are in the outer ring, so they count as wall here; only the player uses them.)
function room.isWall(r, x, y)
  return not room.inBounds(r, x, y) or room.isPillar(r, x, y) or room.stationAt(r, x, y) ~= nil
end

function room.enemyAt(r, x, y)
  for i = 1, #r.enemies do
    local e = r.enemies[i]
    if e.alive and e.x == x and e.y == y then return e end
  end
  return nil
end

-- The door tile (in the wall ring) and the floor tile just inside it.
function room.doorTile(r, dir)
  local cx, cy = math.ceil(r.width / 2), math.ceil(r.height / 2)
  if dir == "up" then return cx, 0 end
  if dir == "down" then return cx, r.height + 1 end
  if dir == "left" then return 0, cy end
  return r.width + 1, cy
end

function room.entryTile(r, dir)
  local cx, cy = math.ceil(r.width / 2), math.ceil(r.height / 2)
  if dir == "up" then return cx, 1 end
  if dir == "down" then return cx, r.height end
  if dir == "left" then return 1, cy end
  return r.width, cy
end

-- The direction of the door at (x, y), if there is one.
function room.doorAt(r, x, y)
  for i = 1, #room.DIR_ORDER do
    local d = room.DIR_ORDER[i]
    if r.doors[d] then
      local dx, dy = room.doorTile(r, d)
      if dx == x and dy == y then return d end
    end
  end
  return nil
end

function room.hasDust(r, x, y)
  return room.inBounds(r, x, y) and r.dust[y][x] == true
end

function room.hasWater(r, x, y)
  return room.inBounds(r, x, y) and r.water[y][x] == true
end

-- Walking distances from (sx, sy) over open floor (ignores actors).
-- Returns dist[y][x], nil for unreachable.
function room.distances(r, sx, sy)
  local dist = {}
  for y = 1, r.height do dist[y] = {} end
  if not room.inBounds(r, sx, sy) then return dist end
  dist[sy][sx] = 0
  local queue, head = { { sx, sy } }, 1
  while head <= #queue do
    local cx, cy = queue[head][1], queue[head][2]
    head = head + 1
    for i = 1, #room.DIR_ORDER do
      local d = room.DIRS[room.DIR_ORDER[i]]
      local nx, ny = cx + d[1], cy + d[2]
      if not room.isWall(r, nx, ny) and dist[ny][nx] == nil then
        dist[ny][nx] = dist[cy][cx] + 1
        queue[#queue + 1] = { nx, ny }
      end
    end
  end
  return dist
end

-- The 4-connected patch of Dust containing (x, y), as an array of {x, y}.
function room.dustPatch(r, x, y)
  local out = {}
  if not room.hasDust(r, x, y) then return out end
  local seen = {}
  for yy = 1, r.height do seen[yy] = {} end
  local queue, head = { { x, y } }, 1
  seen[y][x] = true
  while head <= #queue do
    local cx, cy = queue[head][1], queue[head][2]
    head = head + 1
    out[#out + 1] = { x = cx, y = cy }
    for i = 1, #room.DIR_ORDER do
      local d = room.DIRS[room.DIR_ORDER[i]]
      local nx, ny = cx + d[1], cy + d[2]
      if room.hasDust(r, nx, ny) and not seen[ny][nx] then
        seen[ny][nx] = true
        queue[#queue + 1] = { nx, ny }
      end
    end
  end
  return out
end

function room.livingEnemies(r)
  local n = 0
  for i = 1, #r.enemies do if r.enemies[i].alive then n = n + 1 end end
  return n
end

function room.isCleared(r)
  return room.livingEnemies(r) == 0
end

return room

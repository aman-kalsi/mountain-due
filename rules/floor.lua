-- Floor generation from the seed. Pure Lua 5.1; all randomness comes from the
-- Park-Miller state passed in, so the same seed always builds the same floor.
--
-- floor.generate(rngState, depth) -> floor   (depth 1 = the first floor; picks line-ups and scaling)
--   floor = { rooms = { [id] = room }, cells = { [gy] = { [gx] = id } },
--             entrance = id, stairway = id, gridW, gridH }
local balance = require("data.balance")
local stationDefs = require("data.stations")
local rng = require("rules.rng")
local room = require("rules.room")
local enemy = require("rules.enemy")

local floor = {}

local GRID_DIRS = room.DIR_ORDER
local GRID_STEP = room.DIRS

local function pick(r, list)
  return list[rng.int(r, 1, #list)]
end

local function shuffle(r, list)
  for i = #list, 2, -1 do
    local j = rng.int(r, 1, i)
    list[i], list[j] = list[j], list[i]
  end
  return list
end

local function connect(rooms, a, b, dir)
  rooms[a].doors[dir] = b
  rooms[b].doors[room.OPPOSITE[dir]] = a
end

-- Grow `count` rooms on the grid from a random start cell. Every new room gets a door
-- to the room it grew from, so all rooms are connected.
local function layout(r, cfg)
  local cells, rooms = {}, {}
  for gy = 1, cfg.gridH do cells[gy] = {} end

  local function add(gx, gy)
    local id = #rooms + 1
    local rm = room.new(id, "?", balance.room.width, balance.room.height)
    rm.gx, rm.gy = gx, gy
    rooms[id] = rm
    cells[gy][gx] = id
    return id
  end

  add(rng.int(r, 1, cfg.gridW), rng.int(r, 1, cfg.gridH))

  while #rooms < cfg.rooms do
    -- Empty cells next to the rooms so far, in scan order.
    local frontier = {}
    for gy = 1, cfg.gridH do
      for gx = 1, cfg.gridW do
        if not cells[gy][gx] then
          local parents = {}
          for i = 1, #GRID_DIRS do
            local d = GRID_STEP[GRID_DIRS[i]]
            local ny, nx = gy + d[2], gx + d[1]
            if cells[ny] and cells[ny][nx] then
              parents[#parents + 1] = { id = cells[ny][nx], dir = room.OPPOSITE[GRID_DIRS[i]] }
            end
          end
          if #parents > 0 then frontier[#frontier + 1] = { gx = gx, gy = gy, parents = parents } end
        end
      end
    end
    local cell = pick(r, frontier)
    local parent = pick(r, cell.parents)
    local id = add(cell.gx, cell.gy)
    connect(rooms, parent.id, id, parent.dir)
  end

  -- A few extra doors between neighbouring rooms, for loops.
  for gy = 1, cfg.gridH do
    for gx = 1, cfg.gridW do
      local a = cells[gy][gx]
      if a then
        local right = cells[gy][gx + 1]
        if right and not rooms[a].doors.right and rng.int(r, 1, 100) <= cfg.extraDoorPercent then
          connect(rooms, a, right, "right")
        end
        local below = cells[gy + 1] and cells[gy + 1][gx]
        if below and not rooms[a].doors.down and rng.int(r, 1, 100) <= cfg.extraDoorPercent then
          connect(rooms, a, below, "down")
        end
      end
    end
  end
  return rooms, cells
end

-- Room-graph distances (in doors) from room `from`.
function floor.roomDistances(rooms, from)
  local dist = { [from] = 0 }
  local queue, head = { from }, 1
  while head <= #queue do
    local id = queue[head]
    head = head + 1
    for i = 1, #GRID_DIRS do
      local nb = rooms[id].doors[GRID_DIRS[i]]
      if nb and dist[nb] == nil then
        dist[nb] = dist[id] + 1
        queue[#queue + 1] = nb
      end
    end
  end
  return dist
end

-- Chebyshev distance.
local function cheb(ax, ay, bx, by)
  return math.max(math.abs(ax - bx), math.abs(ay - by))
end

-- Tiles that must stay clear of stations: next to doors, and around the start.
local function keepClear(rm, x, y, isEntrance)
  for i = 1, #GRID_DIRS do
    local d = GRID_DIRS[i]
    if rm.doors[d] then
      local ex, ey = room.entryTile(rm, d)
      if cheb(x, y, ex, ey) <= 1 then return true end
    end
  end
  if isEntrance and cheb(x, y, balance.player.startX, balance.player.startY) <= 1 then return true end
  return false
end

-- Every open floor tile is connected, and every station has an open neighbour.
function floor.roomIsSound(rm)
  local sx, sy
  local open = 0
  for y = 1, rm.height do
    for x = 1, rm.width do
      if not room.isWall(rm, x, y) then
        open = open + 1
        if not sx then sx, sy = x, y end
      end
    end
  end
  local dist = room.distances(rm, sx, sy)
  local reached = 0
  for y = 1, rm.height do
    for x = 1, rm.width do
      if dist[y][x] then reached = reached + 1 end
    end
  end
  if reached ~= open then return false end
  for i = 1, #rm.stations do
    local s = rm.stations[i]
    local ok = false
    for j = 1, #GRID_DIRS do
      local d = GRID_STEP[GRID_DIRS[j]]
      local nx, ny = s.x + d[1], s.y + d[2]
      if room.inBounds(rm, nx, ny) and dist[ny][nx] then ok = true end
    end
    if not ok then return false end
  end
  return true
end

local function placeStations(r, rm, kinds, isEntrance)
  for _ = 1, 200 do
    rm.stations = {}
    for i = 1, #kinds do
      local cand = {}
      for y = 1, rm.height do
        for x = 1, rm.width do
          if not room.isWall(rm, x, y) and not keepClear(rm, x, y, isEntrance) then
            cand[#cand + 1] = { x = x, y = y }
          end
        end
      end
      local c = pick(r, cand)
      local def = stationDefs[kinds[i]]
      rm.stations[i] = { kind = kinds[i], x = c.x, y = c.y, uses = def.uses }
    end
    if floor.roomIsSound(rm) then return end
  end
  error("could not place stations in room " .. rm.id)
end

local function placeWater(r, rm, count, isEntrance)
  local cand = {}
  for y = 1, rm.height do
    for x = 1, rm.width do
      if not room.isWall(rm, x, y) and not keepClear(rm, x, y, isEntrance) then
        cand[#cand + 1] = { x = x, y = y }
      end
    end
  end
  for _ = 1, math.min(count, #cand) do
    local c = table.remove(cand, rng.int(r, 1, #cand))
    rm.water[c.y][c.x] = true
  end
end

local function placeEnemies(r, rm, kinds, clearance, scale)
  -- Distance from the nearest door (the door tile itself is step 0).
  local near = {}
  for y = 1, rm.height do near[y] = {} end
  for i = 1, #GRID_DIRS do
    local d = GRID_DIRS[i]
    if rm.doors[d] then
      local ex, ey = room.entryTile(rm, d)
      local dist = room.distances(rm, ex, ey)
      for y = 1, rm.height do
        for x = 1, rm.width do
          if dist[y][x] and (near[y][x] == nil or dist[y][x] + 1 < near[y][x]) then
            near[y][x] = dist[y][x] + 1
          end
        end
      end
    end
  end
  local cand = {}
  for y = 1, rm.height do
    for x = 1, rm.width do
      if not room.isWall(rm, x, y) and (near[y][x] == nil or near[y][x] > clearance) then
        cand[#cand + 1] = { x = x, y = y }
      end
    end
  end
  assert(#cand >= #kinds, "no room for enemies in room " .. rm.id)
  local nums = enemy.names(kinds)
  for i = 1, #kinds do
    local c = table.remove(cand, rng.int(r, 1, #cand))
    rm.enemies[i] = enemy.make(kinds[i], nums[i], c.x, c.y, scale)
  end
end

-- Enemy health and damage multiplier on floor `depth`.
function floor.scale(depth)
  return 1 + balance.dive.scalePerFloor * ((depth or 1) - 1)
end

-- The enemy line-ups used on floor `depth`.
function floor.lineups(depth)
  local list = balance.floor.enemies
  return list[math.min(depth or 1, #list)]
end

function floor.generate(r, depth)
  depth = depth or 1
  local cfg = balance.floor
  local lineupsByKind = floor.lineups(depth)
  local scale = floor.scale(depth)
  local rooms, cells = layout(r, cfg)

  -- Room 1 is the entrance; the stairway is the room farthest from it.
  local entrance = 1
  local dist = floor.roomDistances(rooms, entrance)
  local stairway, best = entrance, -1
  for id = 1, #rooms do
    if dist[id] > best then stairway, best = id, dist[id] end
  end

  local others = {}
  for i = 1, #cfg.otherRooms do others[i] = cfg.otherRooms[i] end
  shuffle(r, others)
  local k = 1
  for id = 1, #rooms do
    local rm = rooms[id]
    if id == entrance then rm.kind = "entrance"
    elseif id == stairway then rm.kind = "stairway"
    else rm.kind = others[k]; k = k + 1 end
    rm.name = cfg.names[rm.kind] or rm.kind
  end

  for id = 1, #rooms do
    local rm = rooms[id]
    local isEntrance = id == entrance
    for i = 1, #balance.room.pillars do
      local p = balance.room.pillars[i]
      rm.pillars[i] = { x = p.x, y = p.y }
    end
    placeStations(r, rm, cfg.stations[rm.kind] or {}, isEntrance)
    placeWater(r, rm, cfg.water[rm.kind] or 0, isEntrance)
    local lineups = lineupsByKind[rm.kind]
    if lineups then placeEnemies(r, rm, pick(r, lineups), cfg.doorClearance, scale) end
  end

  return {
    rooms = rooms, cells = cells,
    entrance = entrance, stairway = stairway,
    gridW = cfg.gridW, gridH = cfg.gridH,
    depth = depth,
  }
end

return floor

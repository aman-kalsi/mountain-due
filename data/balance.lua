-- Every tunable number lives in data/. Nothing in rules/ or ui/ hardcodes balance.
return {
  room = {
    width = 13,
    height = 9,
    pillars = { { x = 3, y = 3 }, { x = 11, y = 3 }, { x = 3, y = 7 }, { x = 11, y = 7 } },
  },

  player = {
    maxHealth = 20,
    startX = 7,          -- where you start in the entrance room
    startY = 5,
    startWeapons = {},   -- a dive starts with fists only
    startRawFish = 0,
    startCookedFish = 0,
    startOre = 0,
    regenTicks = 10,     -- while hurt, heal 1 every this many ticks (0 turns it off)
  },

  costs = {
    step = 1,
    door = 1,     -- stepping through a door into the next room
    eat = 3,
    wait = 1,
    swap = 2,
    look = 0,
    testSwitch = 0, -- pause-menu weapon switch, for testing only
  },

  food = {
    raw = 3,      -- health healed by a raw fish
    cooked = 8,   -- ... and by a cooked one (eat picks cooked first)
  },

  combos = {
    dustFireDamage = 5, -- a Fire hit on someone in Dust: this much to everyone in that patch
    wetExtraTicks = 2,  -- pushed into shallow water: moves take this much longer...
    wetDuration = 20,   -- ... for this many ticks
  },

  spawnDistance = 4, -- in the single test room: enemies spawn at least this far from you

  floor = {
    gridW = 3,
    gridH = 3,
    rooms = 7,
    extraDoorPercent = 25, -- chance of an extra door between neighbouring rooms (makes loops)
    doorClearance = 3,     -- enemies never spawn within this many steps of a door
    -- Rooms other than the entrance and stairway.
    otherRooms = { "fight", "fight", "ore", "fishing", "campfire" },
    names = {
      entrance = "Entrance", fight = "Fight room", ore = "Ore room",
      fishing = "Fishing pool", campfire = "Campfire", stairway = "Stairway",
    },
    -- Stations placed in each room type (see data/stations.lua).
    stations = {
      entrance = { "vein", "anvil" },
      ore = { "vein", "anvil" },
      fishing = { "fishing" },
      campfire = { "campfire" },
      stairway = { "stairs" },
    },
    -- Enemy line-ups per floor (floors past the last entry use the last one).
    -- A room type with several line-ups picks one from the seed.
    enemies = {
      { -- floor 1
        fight = { { "rat", "rat" }, { "rat", "rat", "rat" } },
        ore = { { "rat" } },
        stairway = { { "guard" } },
      },
      { -- floor 2 adds beetles
        fight = { { "rat", "beetle" }, { "rat", "rat", "beetle" } },
        ore = { { "beetle" } },
        stairway = { { "guard" } },
      },
      { -- floor 3 and deeper add imps
        fight = { { "rat", "beetle", "imp" }, { "beetle", "imp" }, { "rat", "rat", "imp" } },
        ore = { { "imp" } },
        stairway = { { "guard" } },
      },
    },
    -- Shallow water tiles per room type.
    water = { fight = 3, ore = 2, fishing = 6, stairway = 4 },
  },

  dive = {
    lengths = { 3, 5 },       -- floors in a dive, offered on the setup screen
    defaultLength = 3,
    clockFirst = 180,         -- ticks on floor 1's clock...
    clockStep = 20,           -- ... and this many fewer on each floor after
    clockMin = 60,            -- never less than this
    warnAt = 30,              -- warn when this many ticks are left
    overtimeEvery = 10,       -- after the clock runs out: a penalty now, and every this many ticks
    overtimeDamage = 0,       -- health lost per penalty (0: overtime costs marks only, for now)
    overtimeMarks = 5,        -- floor marks lost per penalty (never below 0)
    scalePerFloor = 0.20,     -- enemy health and damage +20% per floor below the first
    floorClearMarks = 100,
    healOnDescend = 10,
  },

  -- Skill presets (stand-ins for the town). `faster` takes ticks off station actions.
  presets = {
    order = { "novice", "trained" },
    novice = { name = "Novice", text = "No bonus.", faster = {} },
    trained = { name = "Trained", text = "Mining, cooking and fishing take 1 tick less; the anvil 2 less.",
      faster = { mine = 1, cook = 1, fish = 1, craft = 2 } },
  },

  -- The single test room used by the tests (game.newRoom).
  testRoom = {
    weapons = { "dagger", "spear", "hammer" },
    cookedFish = 2,
  },
  encounters = {
    { name = "Two rats", enemies = { "rat", "rat" } },
    { name = "Mixed", enemies = { "rat", "beetle", "imp" } },
    { name = "Stair guard", enemies = { "guard" } },
  },

  rng = {
    modulus = 2147483647,
    multiplier = 16807,
  },

  bot = {
    games = 1000,
    maxActions = 500,
  },
}

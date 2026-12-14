-- Every tunable number lives here. Nothing in rules/ or ui/ hardcodes balance.
return {
  room = {
    width = 9,
    height = 7,
    pillars = { { x = 3, y = 3 }, { x = 7, y = 5 } },
  },

  player = {
    maxHealth = 20,
    startFish = 2,
    startX = 5,
    startY = 4,
  },

  costs = {
    step = 1,
    stab = 4,
    eat = 3,
    wait = 1,
    look = 0,
  },

  stabDamage = 3,
  fishHeal = 8,

  rat = {
    count = 2,
    maxHealth = 9,
    minSpawnDistance = 4,
    stepCost = 2,
    biteCost = 5,
    biteDamage = 4,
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

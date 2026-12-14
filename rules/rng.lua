-- Park-Miller "minimal standard" generator. Pure Lua 5.1, no globals.
-- The generator state is a plain table stored inside the game state,
-- so saving/copying the game state also captures the RNG.
local balance = require("data.balance")

local M = balance.rng.modulus
local A = balance.rng.multiplier

local rng = {}

-- Create a generator state from any integer seed.
function rng.new(seed)
  local s = math.floor(tonumber(seed) or 1) % M
  if s <= 0 then s = s + M - 1 end -- 0 is a fixed point; avoid it
  return { s = s }
end

-- Advance and return the raw value in [1, M-1].
-- s * A < 2^46, so double arithmetic stays exact.
function rng.next(r)
  r.s = (r.s * A) % M
  return r.s
end

-- Integer in [lo, hi] inclusive.
function rng.int(r, lo, hi)
  local n = hi - lo + 1
  return lo + (rng.next(r) - 1) % n
end

return rng

-- Display settings. Pure data, no engine calls.
return {
  width = 1280,          -- virtual resolution; everything is laid out in these units
  height = 720,
  fullscreen = true,     -- start fullscreen (F11 or Alt+Enter toggles)
  minWidth = 640,
  minHeight = 360,
  hitFlashSeconds = 0.18,  -- whole-room red flash when you are bitten
  hitFlashAlpha = 0.15,    -- its strength at the start (0-1)
  popupSeconds = 0.9,      -- floating "-4" / "miss" numbers
  popupRise = 28,          -- how far they float up, in virtual pixels
  popupStagger = 0.25,     -- delay between popups on the same tile in one action
  tileFlashSeconds = 0.35, -- the hit actor's tile flashes
  logLines = 5,
}

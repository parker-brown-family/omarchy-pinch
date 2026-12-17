-- Softens and drips downward like warm wax before gathering into your hand.
local ease = kit.ease
local pi, sin, cos = math.pi, math.sin, math.cos

return {
  name = "Melt", order = 80,
  about = "Drips and slumps downward like warm wax into your hand",
  knobs = {
    { id = "droop", name = "Droop", min = .2, max = 2.5, step = .1, default = 1.2 },
    { id = "ooze", name = "Ooze", min = 0, max = 1.5, step = .1, default = .9 },
  },
  frame = function(m)
    local a, b, q = m.full, m.tiny, m.u
    local droop_px = a.h * .30 * m.set.droop
    local ooze = m.set.ooze
    local spread = .42 * ooze
    local phase = m.grab.x * 2.4
    local acx, bcx = a.x + a.w * .5, b.x + b.w * .5

    return { cols = 28, rows = 16, at = function(u, v)
      -- Smooth, rounded organic wax drips across the width (no sharp jitter).
      local w1 = .5 + .5 * sin(u * pi * 4.2 + phase)
      local w2 = .5 + .5 * cos(u * pi * 7.6 - phase * .8)
      local drip = .18 + .82 * (.68 * w1 * w1 + .32 * w2 * w2)
      local delay = kit.clamp((1 - drip) * .45 + v * .45)
      local lq = kit.clamp(q * (1 + spread) - delay * spread)
      local s = ease.inout3(lq)
      local env = sin(pi * lq)
      local top_sag = (.22 + .78 * w1) * (1 - v) * .28
      local bot_drip = (v ^ 1.45) * drip
      local droop = droop_px * env * (top_sag + bot_drip)
      local fx, fy = a.x + a.w * u, a.y + a.h * v
      local tx, ty = b.x + b.w * u, b.y + b.h * v
      -- Upper waist narrows softly like warm taffy; bottom drip lobes stay plump.
      local neck = .24 * ooze * env * (1 - .65 * v)
      local x = kit.mix(kit.mix(fx, tx, s), kit.mix(acx, bcx, s), neck)
      local y = kit.mix(fy, ty, s) + droop
      return x, y
    end }
  end,
}

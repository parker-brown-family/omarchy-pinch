-- Fractures into translucent jagged shards drifting in the wind, then reassembles in your hand.
local ease = kit.ease
local pi, sin, cos, min = math.pi, math.sin, math.cos, math.min

return {
  name = "Shatter", order = 110,
  about = "Fractures into translucent shards that drift and reassemble",
  knobs = {
    { id = "scatter", name = "Scatter", min = .2, max = 2, step = .1, default = 1.0 },
    { id = "mist", name = "Fade depth", min = .3, max = .95, step = .05, default = .82 },
    { id = "drift", name = "Drift", min = -1.5, max = 1.5, step = .1, default = .7 },
  },
  frame = function(m)
    local a, b, q = m.full, m.tiny, m.u
    local side = min(a.w, a.h)
    local scatter = side * .18 * m.set.scatter
    local drift = m.set.drift
    local gx, gy = m.grab.x, m.grab.y

    local env = sin(pi * q)
    local fade = kit.clamp(1 - m.set.mist * (env ^ 1.15), .05, 1)
    local rim = kit.clamp((q - .74) / .26)

    return { cols = 22, rows = 18, fade = fade, glow = 0, rim = rim, at = function(u, v)
      local h1 = sin(u * 37.3 + v * 91.7) * 43758.5453
      local n1 = h1 - math.floor(h1)
      local h2 = sin(u * 73.1 - v * 53.9 + 1.7) * 29143.1337
      local n2 = h2 - math.floor(h2)

      local dx, dy = u - gx, v - gy
      local edge = kit.clamp((dx * dx + dy * dy) * 1.4)
      local delay = kit.clamp(.48 * (1 - edge) + .52 * n1)
      local sp = .75
      local lq = kit.clamp(q * (1 + sp) - delay * sp)
      local s = ease.inout3(lq)
      local lenv = sin(pi * lq)

      local ang = n2 * 2 * pi + lq * 2.2
      local jx = (cos(ang) * (.35 + .65 * n1) + drift * .85 * (1 - .3 * v)) * scatter * lenv
      local jy = (sin(ang) * (.35 + .65 * n1) - drift * .65 - .35) * scatter * lenv

      local fx, fy = a.x + a.w * u, a.y + a.h * v
      local tx, ty = b.x + b.w * u, b.y + b.h * v
      return kit.mix(fx, tx, s) + jx, kit.mix(fy, ty, s) + jy
    end }
  end,
}

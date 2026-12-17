-- Pinned at the corners while pulled inward from the center, then pops rapidly into your hand.
local ease = kit.ease
local pi, sin = math.pi, math.sin

return {
  name = "Pop", order = 90,
  about = "Stretches from the center while pinned at the corners, then pops inward",
  knobs = {
    { id = "stretch", name = "Stretch", min = .2, max = 1, step = .05, default = .78 },
    { id = "snap", name = "Snap point", min = .35, max = .8, step = .05, default = .62 },
    { id = "bounce", name = "Bounce", min = 0, max = .3, step = .02, default = .14 },
  },
  frame = function(m)
    local a, b, h = m.full, m.tiny, m.hand
    local stretch, snap, bounce = m.set.stretch, m.set.snap, m.set.bounce
    local acx, acy = a.x + a.w * .5, a.y + a.h * .5

    -- Smooth corner pin weight: 1 at all 4 corners, low at edge midpoints (smooth curves, no V-kink), 0 at center.
    local function pull_at(u, v)
      local dx, dy = 2 * u - 1, 2 * v - 1
      local dx2, dy2 = dx * dx, dy * dy
      local corner = (dx2 * dy2) ^ .85
      local edge = 1 - (1 - dx2) * (1 - dy2)
      local pin = .82 * corner + .18 * edge * edge
      return 1 - pin
    end

    if m.landing then
      local t = 1 - m.u
      local wind = .2
      if t <= wind then
        local p = t / wind
        local sc = 1 - bounce * .85 * sin(pi * p * .5)
        return { cols = 20, rows = 20, at = function(u, v)
          local tx, ty = b.x + b.w * u, b.y + b.h * v
          return h.x + (tx - h.x) * sc, h.y + (ty - h.y) * sc
        end }
      end
      local p = (t - wind) / (1 - wind)
      local sc = 1 - bounce * .85 * (1 - ease.out3(p))
      local lead = .40 * stretch
      local glow = sin(pi * p) * (1 - p) * .2
      return { cols = 20, rows = 20, glow = glow, at = function(u, v)
        local pull = pull_at(u, v)
        local op = kit.clamp(p * (1 + lead) - pull * lead)
        local s = 1 - ease.out4(op)
        local fx, fy = a.x + a.w * u, a.y + a.h * v
        local tx = h.x + (b.x + b.w * u - h.x) * sc
        local ty = h.y + (b.y + b.h * v - h.y) * sc
        return kit.mix(fx, tx, s), kit.mix(fy, ty, s)
      end }
    end

    local q = m.u
    -- Target for the inward center-pull while corners are pinned: blended between window center and pointer.
    local mcx, mcy = kit.mix(acx, h.x, .45), kit.mix(acy, h.y, .45)

    if q <= snap then
      local p = q / snap
      -- Smooth elastic tension build that tightens steadily right up to the snap point.
      local tension = ease.inout3(p) * .85 + p * .15
      local creep = .025 * (p ^ 4)
      return { cols = 20, rows = 20, at = function(u, v)
        local pull = pull_at(u, v)
        local s = creep + (1 - creep) * tension * stretch * pull
        local fx, fy = a.x + a.w * u, a.y + a.h * v
        local mx, my = mcx + (u - .5) * b.w, mcy + (v - .5) * b.h
        return kit.mix(fx, mx, s), kit.mix(fy, my, s)
      end }
    end

    local p = (q - snap) / (1 - snap)
    local pop_t = ease.out4(p)
    local sc = 1 - bounce * sin(pi * p) * (1 - p) * 2.2
    local glow = sin(pi * p) * (1 - p) * .22
    return { cols = 20, rows = 20, glow = glow, at = function(u, v)
      local pull = pull_at(u, v)
      local s0 = .025 + .975 * stretch * pull
      local fx, fy = a.x + a.w * u, a.y + a.h * v
      local mx, my = mcx + (u - .5) * b.w, mcy + (v - .5) * b.h
      local sx, sy = kit.mix(fx, mx, s0), kit.mix(fy, my, s0)
      local tx = h.x + (b.x + b.w * u - h.x) * sc
      local ty = h.y + (b.y + b.h * v - h.y) * sc
      return kit.mix(sx, tx, pop_t), kit.mix(sy, ty, pop_t)
    end }
  end,
}

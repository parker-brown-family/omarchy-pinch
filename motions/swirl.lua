-- Twists into a spiral vortex around the pointer and unwinds open where you drop it.
local ease = kit.ease
local pi, sin, cos, sqrt, max, floor = math.pi, math.sin, math.cos, math.sqrt, math.max, math.floor

return {
  name = "Swirl", order = 70,
  about = "Twists into a spiral vortex around your hand",
  knobs = {
    { id = "turns", name = "Turns", min = 1, max = 3, step = 1, default = 1 },
    { id = "twist", name = "Twist", min = 0, max = 3, step = .1, default = 1.8 },
    { id = "pull", name = "Vortex pull", min = 0, max = 1, step = .05, default = .6 },
  },
  frame = function(m)
    local a, b, q = m.full, m.tiny, m.u
    local gx = kit.clamp(m.grab.x, .18, .82)
    local gy = kit.clamp(m.grab.y, .18, .82)
    local fpx, fpy = a.x + a.w * gx, a.y + a.h * gy
    local tpx, tpy = b.x + b.w * gx, b.y + b.h * gy
    local mx, my = max(gx, 1 - gx), max(gy, 1 - gy)
    local maxr = sqrt(mx * mx + my * my)
    local sc = ease.inout3(q)
    local cx, cy = kit.mix(fpx, tpx, sc), kit.mix(fpy, tpy, sc)
    local turns = floor(m.set.turns + .5) * 2 * pi
    local twist = m.set.twist
    local ang_sp = m.set.pull * 1.25
    local rad_sp = m.set.pull * .65

    return { cols = 20, rows = 20, at = function(u, v)
      local rx, ry = u - gx, v - gy
      local r = sqrt(rx * rx + ry * ry) / maxr
      local sr = ease.inout3(kit.clamp(q * (1 + rad_sp) - r * rad_sp))
      local sa = ease.inout3(kit.clamp(q * (1 + ang_sp) - r * ang_sp))
      local fx, fy = a.x + a.w * u - fpx, a.y + a.h * v - fpy
      local tx, ty = b.x + b.w * u - tpx, b.y + b.h * v - tpy
      local vx, vy = kit.mix(fx, tx, sr), kit.mix(fy, ty, sr)
      local ang = turns * sa + twist * (1 - r) * sin(pi * sa)
      local c, s = cos(ang), sin(ang)
      return cx + vx * c - vy * s, cy + vx * s + vy * c
    end }
  end,
}

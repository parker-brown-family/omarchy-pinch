-- Turns into a small model rocket that banks, boosts, and flies around your pointer.
local ease = kit.ease
local pi, sin, cos, atan, sqrt, max, min = math.pi, math.sin, math.cos, math.atan, math.sqrt, math.max, math.min

return {
  name = "Rocket", order = 120,
  about = "Turns into a small model rocket that flies around your hand",
  knobs = {
    { id = "scale", name = "Rocket size", min = .8, max = 2.4, step = .1, default = 1.5 },
    { id = "swoop", name = "Swoop", min = 0, max = 2, step = .1, default = 1.0 },
    { id = "thrust", name = "Flame", min = 0, max = 2, step = .1, default = 1.2 },
  },
  frame = function(m)
    local a, b, h, mem = m.full, m.tiny, m.hand, m.mem
    local swoop = m.set.swoop
    local unit = max(b.w, b.h) * .58 * m.set.scale

    -- Smooth 1 ms substep flight physics so 60 Hz and 240 Hz fly identically.
    if not mem.init then
      mem.init = true
      mem.rx, mem.ry = h.x, h.y
      mem.vx, mem.vy = 0, -260
      mem.ang = 0
      mem.t = 0
      mem.thrust = .7
    end

    local dt = min(m.dt, .1)
    if dt > 0 then
      local n = max(1, math.ceil(dt / .001))
      local step = dt / n
      local orbit_r = unit * .75 * swoop
      for _ = 1, n do
        mem.t = mem.t + step
        -- Gentle figure-8 / circular cruise loop around the pointer so it actively flies around!
        local ox = cos(mem.t * 3.1) * orbit_r * 1.15
        local oy = sin(mem.t * 6.2) * orbit_r * .55 - unit * .15 * swoop
        local tx, ty = h.x + ox, h.y + oy
        local k_spring, k_damp = 56, 8.2
        local ax = (tx - mem.rx) * k_spring - mem.vx * k_damp
        local ay = (ty - mem.ry) * k_spring - mem.vy * k_damp
        mem.vx = mem.vx + ax * step
        mem.vy = mem.vy + ay * step
        mem.rx = mem.rx + mem.vx * step
        mem.ry = mem.ry + mem.vy * step

        -- Point nose into velocity direction (0 rad = straight up -y).
        local spd = sqrt(mem.vx * mem.vx + mem.vy * mem.vy)
        if spd > 18 then
          local target_ang = atan(mem.vx, -mem.vy)
          local diff = target_ang - mem.ang
          while diff > pi do diff = diff - 2 * pi end
          while diff < -pi do diff = diff + 2 * pi end
          mem.ang = mem.ang + diff * min(1, step * 13)
        end
        local want_thrust = kit.clamp(.45 + spd / 900, .4, 1.45)
        mem.thrust = mem.thrust + (want_thrust - mem.thrust) * min(1, step * 14)
      end
    end

    local morph = ease.out3(m.u)
    local rx, ry = kit.mix(h.x, mem.rx, morph), kit.mix(h.y, mem.ry, morph)
    local ca, sa = cos(mem.ang), sin(mem.ang)
    local flame_knob = m.set.thrust
    local flame_len = (.42 + .55 * mem.thrust + .14 * sin(mem.t * 48)) * flame_knob
    local flicker = sin(mem.t * 62) * .05 * flame_knob
    local rim = 0

    return { cols = 14, rows = 26, glow = 0, rim = rim, at = function(u, v)
      local fx, fy = a.x + a.w * u, a.y + a.h * v
      if morph <= 1e-4 then return fx, fy end

      local side = 2 * u - 1
      local lx, ly
      if v < .24 then
        -- Pointed ogive nosecone.
        local k = v / .24
        local hw = .02 + .26 * (sin(k * pi * .5) ^ .75)
        lx, ly = side * hw, -1.08 + k * .56
      elseif v < .62 then
        -- Sleek cylindrical fuselage.
        local k = (v - .24) / .38
        lx, ly = side * .28, -.52 + k * .82
      elseif v < .80 then
        -- Swept model-rocket delta fins flaring out, then cutting back to nozzle.
        local k = (v - .62) / .18
        local hw = k < .78 and (.28 + .48 * (k / .78)) or kit.mix(.76, .18, (k - .78) / .22)
        lx, ly = side * hw, .30 + k * .36
      else
        -- Flickering booster exhaust flame behind the nozzle.
        local k = (v - .80) / .20
        local hw = .18 * ((1 - k) ^ .85) * (1 + .22 * sin(mem.t * 54 - k * 9))
        lx = side * hw + flicker * k
        ly = .66 + k * flame_len
      end

      -- Rotate rocket into flight heading and place at (rx, ry).
      local px = rx + (lx * ca - ly * sa) * unit
      local py = ry + (lx * sa + ly * ca) * unit
      return kit.mix(fx, px, morph), kit.mix(fy, py, morph)
    end }
  end,
}

-- Quickly turns into an expressive almond eye with a tracking circular pupil that blinks.
local ease = kit.ease
local pi, sin, cos, abs, max, min = math.pi, math.sin, math.cos, math.abs, math.max, math.min

return {
  name = "Eye", order = 130,
  about = "Turns into an eye with a tracking pupil that blinks",
  knobs = {
    { id = "scale", name = "Eye size", min = .8, max = 2.4, step = .1, default = 1.45 },
    { id = "pupil", name = "Pupil size", min = .3, max = 1.4, step = .05, default = .85 },
    { id = "blinks", name = "Blink rate", min = .4, max = 2.5, step = .1, default = 1.2 },
  },
  frame = function(m)
    local a, b, h, mem = m.full, m.tiny, m.hand, m.mem
    local rate = m.set.blinks

    if not mem.init then
      mem.init = true
      mem.t = 0
      mem.px, mem.py, mem.pvx, mem.pvy = h.x, h.y, 0, 0
      mem.lx, mem.ly = 0, 0
    end

    local dt = min(m.dt, .1)
    if dt > 0 then
      local n = max(1, math.ceil(dt / .001))
      local step = dt / n
      local hx, hy = h.x, h.y
      local CHASE = 40
      for _ = 1, n do
        mem.t = mem.t + step
        local pax = CHASE * CHASE * (hx - mem.px) - 2 * CHASE * mem.pvx
        local pay = CHASE * CHASE * (hy - mem.py) - 2 * CHASE * mem.pvy
        mem.pvx = mem.pvx + pax * step
        mem.pvy = mem.pvy + pay * step
        mem.px = mem.px + mem.pvx * step
        mem.py = mem.py + mem.pvy * step
      end
      -- Smooth gaze tracking toward filtered pointer motion so the pupil looks where you drag.
      local want_x = kit.clamp(mem.pvx / 950, -.36, .36)
      local want_y = kit.clamp(mem.pvy / 1100, -.22, .22)
      local k = 1 - math.exp(-dt * 12)
      mem.lx = kit.mix(mem.lx, want_x, k)
      mem.ly = kit.mix(mem.ly, want_y, k)
    end

    -- Periodic crisp blink: first blink arrives early (~0.32 s) so you see it even on a quick drag.
    local period = 1.25 / rate
    local phase = ((mem.t + period - .32 / rate) % period)
    local blink_dur = .22
    local open = 1
    if phase < blink_dur then
      local bp = phase / blink_dur
      if bp < .38 then
        open = 1 - ease.out3(bp / .38)
      elseif bp < .48 then
        open = 0
      else
        open = ease.out3((bp - .48) / .52)
      end
    end

    local morph = m.landing and ease.out3(m.u) or ease.out4(m.u)
    local eff_open = kit.mix(1, max(.015, open), morph)
    local unit = max(b.w, b.h) * .62 * m.set.scale
    local rx, ry = unit * 1.18, unit * .64
    local r_p = ry * .50 * m.set.pupil
    local lx_px, ly_px = mem.lx * rx, mem.ly * ry

    -- Annular topology: u wraps 0..2pi around the eye, v goes 0 (circular pupil cutout) to 1 (almond eyelid).
    return { cols = 36, rows = 10, glow = 0, rim = 0, at = function(u, v)
      local fx, fy = a.x + a.w * u, a.y + a.h * v
      if morph <= 1e-4 then return fx, fy end

      local theta = u * 2 * pi
      local ct, st = cos(theta), sin(theta)

      -- Outer almond eyelid outline.
      local arch = abs(st) ^ 1.64
      local y_open = st < 0 and (-1.04 * arch) or (.84 * arch)
      local ox = ct * rx
      local oy = kit.mix(.12 * arch, y_open, eff_open) * ry

      -- Inner circular pupil ring, clipped smoothly by the closing upper/lower eyelids during blinks.
      local ix = kit.clamp(lx_px + ct * r_p, -rx * .94, rx * .94)
      local xnp = ix / rx
      local arch_p = max(0, 1 - xnp * xnp) ^ .82
      local lid_top = kit.mix(.12 * arch_p, -1.04 * arch_p, eff_open) * ry
      local lid_bot = kit.mix(.12 * arch_p,  .84 * arch_p, eff_open) * ry
      local iy = kit.clamp(ly_px + st * r_p, lid_top, lid_bot)

      local ex = h.x + kit.mix(ix, ox, v)
      local ey = h.y + kit.mix(iy, oy, v)
      return kit.mix(fx, ex, morph), kit.mix(fy, ey, morph)
    end }
  end,
}

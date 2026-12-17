-- Pulls straight into a floating zero-gravity blob of water that smoothly wobbles, stretches, and sloshes as you drag.
local ease = kit.ease
local sin, cos, exp, sqrt, atan, max, min = math.sin, math.cos, math.exp, math.sqrt, math.atan, math.max, math.min

local function soft(x, lim) return lim * x / (lim + math.abs(x)) end

return {
  name = "Blob", order = 118,
  about = "Turns into a floating blob of water that sloshes and splashes as you drag",
  knobs = {
    { id = "size", name = "Blob size", min = .7, max = 2.2, step = .1, default = 1.15 },
    { id = "splash", name = "Splash", min = .2, max = 2.2, step = .1, default = 1.15 },
    { id = "jiggle", name = "Jiggle", min = .3, max = 2, step = .1, default = 1.0 },
  },
  frame = function(m)
    local a, b, h, mem = m.full, m.tiny, m.hand, m.mem
    local splash = m.set.splash
    local jiggle = m.set.jiggle

    if not mem.init then
      mem.init = true
      mem.t = 0
      -- Noise-free critically-damped pointer follower (same principle as kit.pendulum: never differentiate noisy h.vx).
      mem.px, mem.py, mem.pvx, mem.pvy = h.x, h.y, 0, 0
      -- Floating blob center & velocity chasing the smoothed pointer.
      mem.bx, mem.by, mem.bvx, mem.bvy = h.x, h.y, 0, 0
      -- Smooth Cartesian liquid oscillators (no discontinuously snapping angles!).
      mem.qx, mem.qvx = 0, 0       -- quadrupole squash/stretch along x-y
      mem.qd, mem.qvd = 0, 0       -- diagonal quadrupole shear
      mem.c3, mem.vc3 = 0, 0       -- 3-lobe splash mode (cos 3a)
      mem.s3, mem.vs3 = 0, 0       -- 3-lobe splash mode (sin 3a)
      mem.c4, mem.vc4 = 0, 0       -- 4-lobe ripple mode (cos 4a)
      mem.s4, mem.vs4 = 0, 0       -- 4-lobe ripple mode (sin 4a)
    end

    local dt = min(m.dt, .1)
    if dt > 0 then
      local n = max(1, math.ceil(dt / .001))
      local step = dt / n
      local hx, hy = h.x, h.y
      local CHASE = 45
      local damp_scale = 1 / (.5 + .5 * jiggle)
      local k_q, d_q = 190 * (.75 + .25 * jiggle), 8.2 * damp_scale
      local k_3, d_3 = 250 * (.75 + .25 * jiggle), 7.8 * damp_scale
      local k_4, d_4 = 330 * (.75 + .25 * jiggle), 8.6 * damp_scale

      for _ = 1, n do
        mem.t = mem.t + step
        -- 1. Smoothly filter raw pointer jumps into clean velocity & acceleration (same CHASE as kit.pendulum).
        local pax = CHASE * CHASE * (hx - mem.px) - 2 * CHASE * mem.pvx
        local pay = CHASE * CHASE * (hy - mem.py) - 2 * CHASE * mem.pvy
        mem.pvx = mem.pvx + pax * step
        mem.pvy = mem.pvy + pay * step
        mem.px = mem.px + mem.pvx * step
        mem.py = mem.py + mem.pvy * step

        -- 2. Keep the blob center tightly locked to the real cursor (only subtle ~15 ms elastic give) so mouse feel stays 1:1.
        local ax = (hx - mem.bx) * 900 - mem.bvx * 52
        local ay = (hy - mem.by) * 900 - mem.bvy * 52
        mem.bvx = mem.bvx + ax * step
        mem.bvy = mem.bvy + ay * step
        mem.bx = mem.bx + mem.bvx * step
        mem.by = mem.by + mem.bvy * step

        -- 3. Drive volume-preserving quadrupole & multi-lobe surface-tension modes from the filtered pointer acceleration.
        local nx = soft(-pax / 12000, .42) * splash
        local ny = soft(-pay / 12000, .42) * splash
        local dq_x = (nx * nx - ny * ny) * 1.6 + (nx - ny) * .25
        local dq_d = (2 * nx * ny) * 1.6
        mem.qvx = mem.qvx + ((dq_x - mem.qx) * k_q - mem.qvx * d_q) * step
        mem.qvd = mem.qvd + ((dq_d - mem.qd) * k_q - mem.qvd * d_q) * step
        mem.qx = mem.qx + mem.qvx * step
        mem.qd = mem.qd + mem.qvd * step

        -- 3-lobe & 4-lobe Cartesian splash harmonics (100% continuous rotation, zero angle snaps).
        local d3c = (nx * .48)
        local d3s = (ny * .48)
        mem.vc3 = mem.vc3 + ((d3c - mem.c3) * k_3 - mem.vc3 * d_3) * step
        mem.vs3 = mem.vs3 + ((d3s - mem.s3) * k_3 - mem.vs3 * d_3) * step
        mem.c3 = mem.c3 + mem.vc3 * step
        mem.s3 = mem.s3 + mem.vs3 * step

        local d4c = (nx * nx - ny * ny) * .9
        local d4s = (2 * nx * ny) * .9
        mem.vc4 = mem.vc4 + ((d4c - mem.c4) * k_4 - mem.vc4 * d_4) * step
        mem.vs4 = mem.vs4 + ((d4s - mem.s4) * k_4 - mem.vs4 * d_4) * step
        mem.c4 = mem.c4 + mem.vc4 * step
        mem.s4 = mem.s4 + mem.vs4 * step
      end
    end

    local morph = m.landing and ease.out3(m.u) or ease.out4(m.u)
    local t = mem.t
    local bx, by = kit.mix(h.x, mem.bx, morph), kit.mix(h.y, mem.by, morph)
    local blob_r = sqrt(b.w * b.h) * .56 * m.set.size

    -- Softly bounded modes so the blob never folds over itself or spikes its bounding box.
    local qx = soft(mem.qx, .26)
    local qd = soft(mem.qd, .24)
    local sx, sy = exp(qx), exp(-qx)
    local c3, s3 = soft(mem.c3, .16), soft(mem.s3, .16)
    local c4, s4 = soft(mem.c4, .11), soft(mem.s4, .11)

    -- Smooth velocity-aligned droplet elongation (no threshold jump when slowing to 0).
    local spd = sqrt(mem.bvx * mem.bvx + mem.bvy * mem.bvy)
    local inv = 1 / (spd + 340)
    local vx_u, vy_u = mem.bvx * inv, mem.bvy * inv
    local vmag = sqrt(vx_u * vx_u + vy_u * vy_u)
    local stretch = soft(spd / 2200 * splash, .28)
    local cap_amp = (.45 + .35 * splash)

    return { cols = 22, rows = 22, glow = 0, rim = 0, at = function(u, v)
      local fx, fy = a.x + a.w * u, a.y + a.h * v
      if morph <= 1e-4 then return fx, fy end

      -- Elliptical square-to-disc mapping: smooth round blob with even texture distribution.
      local dx, dy = 2 * u - 1, 2 * v - 1
      local cx = dx * sqrt(max(0, 1 - .5 * dy * dy))
      local cy = dy * sqrt(max(0, 1 - .5 * dx * dx))
      local rad = sqrt(cx * cx + cy * cy)
      local ang = atan(cy, cx)

      -- Gentle living capillary ripples + continuous Cartesian splash harmonics (bounded to prevent any self-overlap).
      local cap = (.052 * sin(3 * ang + t * 3.8) + .038 * cos(4 * ang - t * 5.2) + .024 * sin(2 * ang - t * 2.6)) * cap_amp
      local slosh = c3 * cos(3 * ang) + s3 * sin(3 * ang) + c4 * cos(4 * ang) + s4 * sin(4 * ang)
      local r_mod = kit.clamp(1 + (cap + slosh) * (rad ^ .75), .74, 1.28)

      -- Volume-preserving quadrupole squash/stretch + shear.
      local x1 = cx * r_mod * sx + cy * r_mod * qd * .5
      local y1 = cy * r_mod * sy + cx * r_mod * qd * .5

      -- Smooth, crease-free teardrop stretch along velocity (trailing side pulls gently, leading side rounds).
      if vmag > 1e-4 then
        local ux, uy = vx_u / vmag, vy_u / vmag
        local along = x1 * ux + y1 * uy
        local perp = -x1 * uy + y1 * ux
        local tail_shift = -stretch * .22 * (1 - along * along)
        local along2 = along * (1 + stretch) + tail_shift
        local perp2 = perp / (1 + stretch * .45)
        x1 = along2 * ux - perp2 * uy
        y1 = along2 * uy + perp2 * ux
      end

      return kit.mix(fx, bx + x1 * blob_r, morph), kit.mix(fy, by + y1 * blob_r, morph)
    end }
  end,
}

-- Peels from the grabbed corner all the way across, unrolls into a small box, then glides smoothly to your cursor held by that corner.
local ease = kit.ease
local pi, sin, cos, sqrt, min, max = math.pi, math.sin, math.cos, math.sqrt, math.min, math.max

return {
  name = "Peel", order = 60,
  about = "Curls off from the corner you grab, unrolls, and glides into your hand",
  knobs = {
    { id = "time", name = "Peel time", min = .25, max = 1.4, step = .05, default = .55 },
    { id = "curl", name = "Curl size", min = .4, max = 2, step = .1, default = 1.1 },
    { id = "lift", name = "Lift", min = 0, max = 1.5, step = .1, default = .85 },
  },
  frame = function(m)
    local a, b, h, mem = m.full, m.tiny, m.hand, m.mem
    local dur = m.set.time
    local p

    if not mem.init then
      mem.init = true
      mem.p, mem.prev_u = m.u, m.u
    end

    if m.landing then
      if mem.land_p == nil then mem.land_p = mem.p or m.u end
      p = mem.land_p * m.u
    else
      mem.land_p = nil
      if m.u <= 0 then
        mem.p = 0
      elseif m.u < (mem.prev_u or 0) then
        mem.p = mem.p * (m.u / max(1e-6, mem.prev_u))
      elseif m.dt > 0 then
        mem.p = min(1, mem.p + m.dt / dur)
        if m.u < 1 then mem.p = min(mem.p, m.u) end
      end
      mem.prev_u = m.u
      p = mem.p
    end

    local cx = m.grab.x < .5 and 0 or 1
    local cy = m.grab.y < .5 and 0 or 1
    local ox, oy = a.x + cx * a.w, a.y + cy * a.h
    local dx = (cx == 0 and 1 or -1) * a.w
    local dy = (cy == 0 and 1 or -1) * a.h
    local diag = sqrt(dx * dx + dy * dy)
    local nx, ny = dx / diag, dy / diag
    local side = min(a.w, a.h)
    local R = side * .115 * m.set.curl
    local lift_s = .55 * m.set.lift

    -- Three clean phases:
    --   0.00 -> 0.62: peel curls steadily from grabbed corner almost all the way to the opposite corner
    --   0.62 -> 0.80: opposite corner lifts and unrolls into the small box right where the peel ended
    --   0.80 -> 1.00: once it's a box, smoothly glide it back to the cursor (held by the peeled corner)
    local t_peel, t_box = .62, .80
    local peel_u = kit.clamp(p / t_peel)
    local front = (peel_u * .86 + ease.inout3(peel_u) * .14) * diag * .94
    local unroll = ease.inout3(kit.clamp((p - t_peel) / (t_box - t_peel)))
    local back = ease.inout3(kit.clamp((p - t_box) / (1 - t_box)))

    -- End-of-peel resting box corner (inside the tile) -> glides back to cursor (h.x, h.y) once unrolled.
    local pad = 10
    local end_x = cx == 0 and max(a.x + pad, a.x + a.w - b.w - pad) or min(a.x + a.w - pad, a.x + b.w + pad)
    local end_y = cy == 0 and max(a.y + pad, a.y + a.h - b.h - pad) or min(a.y + a.h - pad, a.y + b.h + pad)
    local anchor_x = kit.mix(end_x, h.x, back)
    local anchor_y = kit.mix(end_y, h.y, back)
    local held_x = anchor_x - cx * b.w
    local held_y = anchor_y - cy * b.h
    local rim = kit.clamp((p - .72) / .16)

    return { cols = 24, rows = 24, rim = rim, at = function(u, v)
      local fx, fy = a.x + a.w * u, a.y + a.h * v
      local tx, ty = held_x + b.w * u, held_y + b.h * v
      if p <= 0 then return fx, fy end
      if p >= t_box then return tx, ty end

      local proj = (fx - ox) * nx + (fy - oy) * ny
      local px, py = fx, fy
      if proj < front then
        local arc = front - proj
        local theta = arc / R
        local turns = theta / (2 * pi)
        local r_cur = R * (.86 ^ turns)
        local proj_new = front - r_cur * sin(theta)
        local z = r_cur * (1 - cos(theta)) + R * .12 * min(turns, 2.5)
        local shift = proj_new - proj
        px = fx + nx * shift
        py = fy + ny * shift - z * lift_s
      end

      if unroll > 0 then
        local pop_lift = sin(pi * unroll) * side * .06 * m.set.lift
        px = kit.mix(px, tx, unroll)
        py = kit.mix(py, ty, unroll) - pop_lift
      end
      return px, py
    end }
  end,
}

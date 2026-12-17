-- Pops into a winged dragon that stays as you carry the window and breathes fire in the direction you drag.
local ease = kit.ease
local pi, sin, abs, max, min = math.pi, math.sin, math.abs, math.max, math.min

return {
  name = "Dragon", order = 100,
  about = "Turns into a dragon that breathes fire in the direction you drag",
  knobs = {
    { id = "scale", name = "Size", min = .8, max = 2.4, step = .1, default = 1.45 },
    { id = "fire", name = "Fire", min = .4, max = 2.2, step = .1, default = 1.35 },
    { id = "flap", name = "Wing flap", min = .4, max = 2, step = .1, default = 1.0 },
  },
  frame = function(m)
    local a, b, h, mem = m.full, m.tiny, m.hand, m.mem

    if not mem.init then
      mem.init = true
      mem.t = 0
      mem.want_dir = 1
      mem.dir = 1
      mem.roar = .75
      mem.aim_y = 0
    end

    local dt = min(m.dt, .1)
    if dt > 0 then
      mem.t = mem.t + dt
      -- Turn smoothly left or right to match drag direction (deadzone avoids jitter when still).
      if h.vx > 80 then mem.want_dir = 1 elseif h.vx < -80 then mem.want_dir = -1 end
      local turn_k = 1 - math.exp(-dt * 16)
      mem.dir = mem.dir + (mem.want_dir - mem.dir) * turn_k
      -- Flame intensifies as you drag faster and simmers with lively puffs while hovering.
      local spd = abs(h.vx)
      local idle_puff = .55 + .22 * sin(mem.t * 5.2)
      local target_roar = kit.clamp(idle_puff + spd / 750, .4, 1.4)
      mem.roar = mem.roar + (target_roar - mem.roar) * (1 - math.exp(-dt * 12))
      local target_aim = kit.clamp(h.vy / 1800, -.32, .32)
      mem.aim_y = mem.aim_y + (target_aim - mem.aim_y) * (1 - math.exp(-dt * 10))
    end

    local t = mem.t
    local dragon_amt = m.landing and ease.out3(m.u) or ease.out4(m.u)
    local dir = mem.dir
    local fire = mem.roar * dragon_amt
    local fire_len = m.set.fire
    local unit = max(b.w, b.h) * .95 * m.set.scale
    local flap = sin(t * 16 * m.set.flap) * .26 * dragon_amt
    local tail_wave = t * 13
    local fire_wave = t * 34
    local head_rear = -.07 * min(1, fire)
    local aim_y = mem.aim_y

    return { cols = 36, rows = 14, glow = 0, rim = 0, at = function(u, v)
      local fx, fy = a.x + a.w * u, a.y + a.h * v
      if dragon_amt <= 1e-4 then return fx, fy end

      -- Sculpt (u, v) into a side-profile winged dragon (u: 0=tail -> 0.74=snout -> 1=fire cone).
      local dx, y_top, y_bot
      if u < .24 then
        local k = u / .24
        dx = -1.25 + k * .72
        local spine = .24 + .15 * sin(k * 4.8 - tail_wave) * (1 - k * .65)
        local barb = (k > .02 and k < .12) and (.14 * sin((k - .02) / .10 * pi)) or 0
        local hh = .02 + .16 * (k ^ 1.2) + barb
        y_top, y_bot = spine - hh, spine + hh * .9
      elseif u < .54 then
        local k = (u - .24) / .30
        dx = -.53 + k * .78
        local body_y = .14 - .16 * sin(k * pi)
        local wing_span = sin(k * pi) ^ .68
        local finger = .16 * sin(k * pi * 3.5) * wing_span
        local wing_h = (wing_span * .96 + finger) * (1 + flap)
        y_top = body_y - .18 - wing_h
        local leg1 = max(0, 1 - ((k - .20) / .15) ^ 2) * .30
        local leg2 = max(0, 1 - ((k - .80) / .15) ^ 2) * .28
        y_bot = body_y + .24 + max(leg1, leg2)
      elseif u < .74 then
        local k = (u - .54) / .20
        dx = .25 + k * .52
        local neck = -.02 - .34 * sin(k * pi * .68) + head_rear * k
        local horn = max(0, 1 - ((k - .36) / .18) ^ 2) * .32
        local snout_taper = k > .50 and (1 - (k - .50) / .50 * .42) or 1
        local jaw_open = k > .46 and ((k - .46) / .54 * .26 * min(1.2, fire)) or 0
        y_top = neck - .17 * snout_taper - horn - jaw_open * .35
        y_bot = neck + .16 * snout_taper + jaw_open
      else
        local k = (u - .74) / .26
        local mouth_x = .77
        local mouth_y = -.28 + head_rear
        dx = mouth_x + k * (1.42 * fire_len * fire)
        local flutter = sin(fire_wave - k * 10) * .13 * k * fire
        local cone = (.06 + .52 * (k ^ .72) * (1 - .26 * k * k)) * fire
        local lick = .12 * sin(fire_wave * 1.4 - k * 14 + v * 6) * k * fire
        local pitch = aim_y * k * 1.1
        y_top = mouth_y + pitch - .04 * (1 - min(1, fire)) - cone + flutter + lick
        y_bot = mouth_y + pitch + .04 * (1 - min(1, fire)) + cone + flutter - lick
      end

      -- Mirror horizontally by smooth `dir` so dragon & flames shoot left or right with your drag.
      local dy = kit.mix(y_top, y_bot, v)
      local drx = h.x + dx * dir * unit
      local dry = h.y + dy * unit - .06 * unit * dragon_amt
      return kit.mix(fx, drx, dragon_amt), kit.mix(fy, dry, dragon_amt)
    end }
  end,
}

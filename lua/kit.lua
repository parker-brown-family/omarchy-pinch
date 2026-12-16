-- The kit: what a motion file can call. Every position is in desktop pixels, y grows downward.
local kit = {}

function kit.clamp(v, lo, hi) return math.max(lo or 0, math.min(hi or 1, v)) end
function kit.mix(a, b, t) return a + (b - a) * t end
function kit.mixbox(a, b, t)
  return { x = kit.mix(a.x, b.x, t), y = kit.mix(a.y, b.y, t), w = kit.mix(a.w, b.w, t), h = kit.mix(a.h, b.h, t) }
end

-- Easings take 0..1 and return 0..1. The "out" ones start fast and settle, which is what a drag wants.
kit.ease = {
  line = function(t) return t end,
  out3 = function(t) return 1 - (1 - t) ^ 3 end,
  out4 = function(t) return 1 - (1 - t) ^ 4 end,
  inout3 = function(t) return t < .5 and 4 * t ^ 3 or 1 - (2 - 2 * t) ^ 3 / 2 end,
}

-- How far the current half of the move has run: 0 to 1 while it is picked up, and 0 to 1 again while it lands.
function kit.elapsed(m) return m.landing and 1 - m.u or m.u end

-- How shut the tile is, eased so that both halves start fast and settle. 0 is the full tile, 1 is tiny.
function kit.shut(m, ease, t)
  ease, t = ease or kit.ease.out4, t or kit.elapsed(m)
  if m.landing then return 1 - ease(t) end
  return ease(t)
end

-- The tiny tile hung by the middle of its top edge from the pointer, instead of centred on it.
function kit.hung(m) return { x = m.hand.x - m.tiny.w / 2, y = m.hand.y, w = m.tiny.w, h = m.tiny.h } end

-- A weight on a rigid string whose top is the pointer. Call it once a frame; it returns the turn in degrees.
--   period   seconds for one full swing when it is left alone
--   length   pixels of string: shorter means the same flick of the hand throws it further
--   damping  0 swings forever, 1 comes straight to rest
--   chase    how closely it follows the pointer: less is a softer start when the hand jerks
--   air      how hard the air holds it back: more keeps it further behind a moving hand, 0 is a vacuum
--   start    degrees it begins at
--   push     degrees a shove at the start would carry it to; it begins still and gets there in a quarter of a swing
-- Solved in steps of a millisecond, so a 60 Hz and a 240 Hz screen get the same swing.
function kit.pendulum(o)
  local w = 2 * math.pi / (o.period or .65)
  local len = o.length or 220
  local g, drag, air = w * w * len, 2 * (o.damping or .12) * w, o.air or 10
  local angle, spin = -math.rad(o.start or 0), -math.rad(o.push or 0) * w
  -- The string hangs from a point that chases the pointer, because what we are told about the pointer is jumps: a
  -- mouse reports at its own rate, and Hyprland's frames can be microseconds apart, so "distance over time" from one
  -- frame to the next is mostly noise. Nothing may cap the pull this makes: a cap cuts the jolt and lets the rebound
  -- through, and the tile then swings the wrong way. A hard flick is held by the swing getting stiff past FREE instead.
  local CHASE, FREE, STIFF = o.chase or 45, .8, 25 * w * w
  local px, py, vx, vy
  return function(m)
    local x, y, dt = m.hand.x, m.hand.y, math.min(m.dt, .1)
    if not px then px, py, vx, vy = x, y, 0, 0 end
    if dt > 0 then
      local n = math.max(1, math.ceil(dt / .001))
      local h = dt / n
      for _ = 1, n do
        local ax, ay = CHASE * CHASE * (x - px) - 2 * CHASE * vx, CHASE * CHASE * (y - py) - 2 * CHASE * vy
        vx, vy = vx + ax * h, vy + ay * h
        px, py = px + vx * h, py + vy * h
        -- Two things pull on the weight: the hand changing speed, and the air pushing back against the way it is going.
        -- Without the air the tile swings ahead of a hand that is still moving, which looks backwards.
        local wind = math.min(air, .6 * g / math.max(1, math.sqrt(vx * vx + vy * vy)))
        local fx = -ax - wind * vx
        local fy = math.max(-ay - wind * vy, -.7 * g)     -- a pull straight down never outdoes gravity, or it would turn over
        local over = math.max(0, math.abs(angle) - FREE)
        local hold = over > 0 and (angle > 0 and -1 or 1) * STIFF * over - 30 * math.min(1, over * 4) * spin or 0
        spin = spin + ((fx * math.cos(angle) - (g + fy) * math.sin(angle)) / len - drag * spin + hold) * h
        angle = angle + spin * h
      end
    end
    return -math.deg(angle)
  end
end

return kit

-- Three squeezes, each at its own angle, like a can in a fist.
local ease = kit.ease
return {
  name = "Crunch", order = 50,
  about = "Three squeezes, like a can in a fist",
  frame = function(m)
    local a, b, q = m.full, m.tiny, m.u
    local poses = { { 1, 1, 0 }, { .7, .4, -5 }, { .26, .34, 7 }, { b.w / a.w, b.h / a.h, 0 } }
    local i = math.min(2, math.floor(q * 3))
    local from, to, t, c = poses[i + 1], poses[i + 2], ease.out3(q * 3 - i), ease.out3(q)
    local w, h = a.w * kit.mix(from[1], to[1], t), a.h * kit.mix(from[2], to[2], t)
    local x, y = kit.mix(a.x + a.w / 2, m.hand.x, c), kit.mix(a.y + a.h / 2, m.hand.y, c)
    return { box = { x = x - w / 2, y = y - h / 2, w = w, h = h }, turn = kit.mix(from[3], to[3], t) }
  end,
}

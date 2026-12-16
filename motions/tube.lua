-- An old television switched off: the picture collapses to a bright line, the line to a spot.
local io = kit.ease.inout3
return {
  name = "Tube off", order = 40,
  about = "Collapses to a bright line, like an old television",
  frame = function(m)
    local a, b, q = m.full, m.tiny, m.u
    local w = kit.mix(a.w, b.w, io(kit.clamp((q - .42) / .3)))
    local h = q < .72 and kit.mix(a.h, 4, io(kit.clamp(q / .42))) or kit.mix(4, b.h, io((q - .72) / .28))
    local c = io(kit.clamp(q / .7))
    local x, y = kit.mix(a.x + a.w / 2, m.hand.x, c), kit.mix(a.y + a.h / 2, m.hand.y, c)
    local hot = kit.clamp(1 - math.abs(q - .57) / .3)
    return { box = { x = x - w / 2, y = y - h / 2, w = w, h = h }, glow = hot * .9 }
  end,
}

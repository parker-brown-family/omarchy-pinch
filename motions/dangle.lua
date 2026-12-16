-- The tile hangs from the pointer by its top edge and swings with the hand: a real pendulum.
local ease = kit.ease
return {
  name = "Dangle", order = 10,
  about = "Hangs from the pointer and swings with your hand",
  knobs = {
    { id = "swing", name = "Swing", min = .3, max = 2.5, step = .1, default = 1.2 },
    { id = "weight", name = "Weight", min = 1, max = 2.5, step = .05, default = 2.15 },
    { id = "settle", name = "Settle", min = .03, max = .6, step = .01, default = .22 },
  },
  frame = function(m)
    -- Where you took hold decides the first swing: grab the left side and the weight goes out to the right.
    -- Weight makes every swing slower to start and slower to turn, and leaves how far it goes alone.
    local swing, w = m.mem.swing, m.set.weight
    if not swing then
      swing = kit.pendulum { period = .65 * w, length = 220 * w / m.set.swing, damping = m.set.settle, air = 10 / w, chase = 45 / w,
                             push = (m.grab.x - .5) * 82 }
      m.mem.swing = swing
    end
    local s, turn = kit.shut(m, ease.out4), swing(m)
    return { box = kit.mixbox(m.full, kit.hung(m), s), turn = turn * s, about = m.hand, pin = s }
  end,
}

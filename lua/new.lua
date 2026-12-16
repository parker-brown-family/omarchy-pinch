-- What this motion feels like, in a line. motions/README.md says what m holds and what you can return.
return {
  name = "@NAME@", order = 100,
  about = "Say what it does in a few words",
  knobs = {
    { id = "spin", name = "Spin", min = -2, max = 2, step = .1, default = 1 },
  },
  frame = function(m)
    local s = kit.shut(m)                             -- 0 is the full tile, 1 is tiny
    return { box = kit.mixbox(m.full, m.tiny, s), turn = 180 * m.set.spin * s * (1 - s) }
  end,
}

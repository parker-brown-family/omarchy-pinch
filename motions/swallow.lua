-- The part under the pointer goes first and drags the rest in after it, row by row. Landing is the same thing backwards.
return {
  name = "Swallow", order = 30,
  about = "The part you hold goes first and pulls the rest in",
  frame = function(m)
    local a, b, g, t = m.full, m.tiny, m.grab.y, kit.elapsed(m)
    local far = math.max(g, 1 - g)
    return { cols = 2, rows = 48, at = function(u, v)
      local late = math.abs(v - g) / far
      if m.landing then late = 1 - late end
      local s = kit.shut(m, kit.ease.out3, kit.clamp(t * 1.75 - .75 * late))
      return kit.mix(a.x + a.w * u, b.x + b.w * u, s), kit.mix(a.y + a.h * v, b.y + b.h * v, s)
    end }
  end,
}

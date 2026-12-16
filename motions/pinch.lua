-- The whole tile shrinks straight into the hand.
return {
  name = "Pinch", order = 20,
  about = "Shrinks straight into your hand",
  frame = function(m) return { box = kit.mixbox(m.full, m.tiny, kit.shut(m)) } end,
}

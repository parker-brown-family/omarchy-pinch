-- The swing is physics, so it has to obey some. lua tests/pendulum.lua from the repo root.
local kit = assert(loadfile("lua/kit.lua"))()
local function run(hz, path, secs, o)
  local p, peak, t, last, cross = kit.pendulum(o or {}), 0, 0, nil, {}
  while t < secs do
    local x, y = path(t)
    local a = p { hand = { x = x, y = y }, dt = t == 0 and 0 or 1 / hz }
    peak = math.max(peak, math.abs(a))
    if last and last < 0 and a >= 0 then cross[#cross + 1] = t end
    last, t = a, t + 1 / hz
  end
  return last, peak, cross
end
local function near(what, got, want, by) assert(math.abs(got - want) <= by, ("%s: got %.3f, wanted %.3f"):format(what, got, want)); print(("ok  %-46s %.3f"):format(what, got)) end
local still = function() return 500, 500 end
local throw = function(t) return 300 + 900 * kit.ease.inout3(kit.clamp(t / .5)), 500 end
local _, _, c = run(240, still, 3, { start = 10, damping = 0 })
near("a small free swing takes its period, seconds", (c[#c] - c[1]) / (#c - 1), .65, .01)
near("a still hand and a still tile stay still, degrees", select(2, run(60, still, 2)), 0, 1e-9)
near("it comes to rest, degrees", run(60, still, 8, { start = 40 }), 0, .05)
local first; do local p = kit.pendulum {}; p { hand = { x = 0, y = 0 }, dt = 0 }; first = p { hand = { x = 20, y = 0 }, dt = 1 / 60 } end
assert(first > 0, "hand goes right, so the bottom of the tile must trail left (a clockwise turn)"); print("ok  the tile trails behind the hand")
-- In a vacuum it would swing back past a hand that is still moving, and that looks like the swing is backwards.
near("a steady hand at 1000 px a second leaves it behind, degrees", run(60, function(t) return 1000 * t, 500 end, 8), 26, 1)
for _, way in ipairs { 1, -1 } do for _, secs in ipairs { .3, .5, .8, 1.2 } do
  local p, lead = kit.pendulum {}, 0
  for i = 0, math.floor(secs * 120) do
    local k = i / 120 / secs
    local a = p { hand = { x = way * 900 * k * k * (3 - 2 * k), y = 0 }, dt = i == 0 and 0 or 1 / 120 }
    if k < .85 then lead = math.max(lead, -way * a) end      -- after that the hand is stopping, and swinging on is right
  end
  assert(lead < 6, ("%.1f s: it swings %.0f degrees ahead of a hand that is still moving %s"):format(secs, lead, way > 0 and "right" or "left"))
end end
print("ok  it stays behind a moving hand, left and right")
for _, w in ipairs { { .05, 1 }, { .7, .7 }, { 1, 0 }, { .05, -1 } } do
  local _, k = run(120, function(t) local k = 1800 * kit.ease.inout3(kit.clamp(t / .35)); return w[1] * k, w[2] * k end, 2)
  assert(k < 95, ("a flick turned it over: %.0f degrees"):format(k))
end
print("ok  no flick turns it over")
-- Hyprland's frames do not come evenly and a mouse reports at its own rate. This once turned the whole swing around.
math.randomseed(4)
for name, tick in pairs { ["240 Hz"] = function() return 1 / 240 end, ["two screens"] = function(i) return i % 2 == 0 and .0001 or 1 / 60 - .0001 end,
                          bunched = function(i) return i % 5 == 0 and .016 or .00002 end, random = function() return math.random() * .016 end } do
  for _, mouse in ipairs { 60, 125, 1000 } do
    local p, t, prev, i, sum, n = kit.pendulum { damping = .29 }, 0, 0, 0, 0, 0
    while t < .9 do
      local a = p { hand = { x = 1000 * math.floor(t * mouse) / mouse, y = 0 }, dt = t - prev }
      if t > .1 then sum, n = sum + a * (t - prev), n + t - prev end
      assert(a > -1.5, ("%s frames and a %d Hz mouse: it swings %.0f degrees the wrong way at %.2f s"):format(name, mouse, -a, t))   -- an average can hide this
      prev, i = t, i + 1; t = t + tick(i)
    end
    assert(math.abs(sum / n - 28) < 4, ("%s frames and a %d Hz mouse: it leans %.0f degrees"):format(name, mouse, sum / n))
  end
end
print("ok  uneven frames and slow mice make no difference")
local _, a = run(60, throw, 2); local _, b = run(240, throw, 2)
near("60 Hz and 240 Hz swing alike, degrees apart", math.abs(a - b), 0, 3)
for _, px in ipairs { 100, 300, 900, 1800 } do
  local _, k = run(120, function(t) return px * kit.ease.inout3(kit.clamp(t / .35)), 500 end, 2)
  print(("    thrown %4d px in 0.35 s: swings to %.0f degrees"):format(px, k))
end
-- Dangle has weight: taking hold of it starts a swing, not a jump, and more weight must not mean a smaller swing.
local H = assert(loadfile("lua/host.lua"))(kit)
local dangle = assert(H.read("dangle", io.open("motions/dangle.lua"):read("a")))
local function pickup(weight)
  local s, last, fast, far = H.begin(dangle, 75, 0, 0, 800, 600, 0, 300, { weight = weight }), nil, 0, 0
  for i = 0, 240 do
    local _, _, p = H.step(s, kit.clamp(i / 48), false, i == 0 and 0 or 1 / 240, 0, 0, 800, 600, 0, 300)
    local a = math.deg(math.atan(p[4] - p[2], p[3] - p[1]))
    if last then fast = math.max(fast, math.abs(a - last) * 240) end
    last, far = a, math.max(far, math.abs(a))
  end
  return fast, far
end
local f1, a1 = pickup(1.25); local f2, a2 = pickup(2)
assert(f1 < 350, ("picking a tile up jerks it: %.0f degrees a second"):format(f1))
assert(f2 < f1 and math.abs(a1 - a2) < 6, ("weight changed how far it swings: %.0f and %.0f degrees"):format(a1, a2))
print(("ok  picked up by its edge it swings out to %.0f degrees, at %.0f a second at the most"):format(a1, f1))

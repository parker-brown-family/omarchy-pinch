-- Runs one motion for one drag. The plugin inside Hyprland and bin/pinch on the command line
-- both load this same file, so a motion that passes `bin/pinch check` is the motion you get.
local load, type, pairs, ipairs, tostring, tonumber, assert, error, next, select = load, type, pairs, ipairs, tostring, tonumber, assert, error, next, select
local math, table = math, table
local kit = ...            -- the table lua/kit.lua returns
local H = {}

-- What a motion file can see: no files and no processes. It gets copies of math and table, so it cannot change
-- the ones used here, and no table.move, which can run forever inside one step where the time limit cannot see it.
local function copy(t) local o = {}; for k, v in pairs(t) do o[k] = v end; return o end
local function world()
  local tables = copy(table); tables.move = nil
  return { kit = kit, math = copy(math), table = tables, type = type, pairs = pairs, ipairs = ipairs, next = next,
           tostring = tostring, tonumber = tonumber, assert = assert, error = error, select = select }
end

local function finite(n) return type(n) == "number" and n == n and n > -1e5 and n < 1e5 end

-- Reads a motion's source. Returns the motion, or nil and what is wrong with it.
function H.read(id, source)
  local chunk, why = load(source, "@" .. id .. ".lua", "t", world())
  if not chunk then return nil, why end
  local m = chunk()
  if type(m) ~= "table" then return nil, id .. ".lua must return a table" end
  if type(m.name) ~= "string" or #m.name > 40 then return nil, id .. ".lua needs a name, of 40 letters at most" end
  if type(m.frame) ~= "function" then return nil, id .. ".lua needs a frame function" end
  m.id, m.about, m.order, m.knobs = id, m.about or "", m.order or 100, m.knobs or {}
  if type(m.about) ~= "string" or #m.about > 200 or not finite(m.order) then return nil, id .. ".lua: about is a line of text, and order is a number" end
  if type(m.knobs) ~= "table" or #m.knobs > 12 then return nil, id .. ".lua: knobs is a list, of 12 at most" end
  for _, k in ipairs(m.knobs) do
    if type(k) ~= "table" or type(k.id) ~= "string" or #k.id > 40 or type(k.name) ~= "string" or #k.name > 40 or not (finite(k.min) and finite(k.max) and finite(k.default) and k.min < k.max) then
      return nil, id .. ".lua has a knob without id, name, min, max and default"
    end
    if k.step ~= nil and not finite(k.step) then return nil, id .. ".lua: the step of the knob " .. k.id .. " is not a number" end
    if k.default < k.min or k.default > k.max then return nil, id .. ".lua: the knob " .. k.id .. " starts outside its own range" end
  end
  return m
end

-- One drag. size is the long side of the tiny tile, set the values of the motion's own knobs.
function H.begin(motion, size, fx, fy, fw, fh, hx, hy, set)
  local long = math.max(fw, fh)
  local m = { size = size, mem = {}, set = {}, time = 0, dt = 0, u = 0, landing = false,
    full = { x = fx, y = fy, w = fw, h = fh }, hand = { x = hx, y = hy, vx = 0, vy = 0 },
    grab = { x = kit.clamp((hx - fx) / fw), y = kit.clamp((hy - fy) / fh) } }
  m.tiny = { w = math.max(12, fw * size / long), h = math.max(12, fh * size / long) }
  for _, k in ipairs(motion.knobs) do m.set[k.id] = kit.clamp((set or {})[k.id] or k.default, k.min, k.max) end
  return { motion = motion, m = m }
end

-- One frame. Returns cols, rows, the points as x1, y1, x2, y2, …, then rim (nil means "decide for me"), glow, fade, pin.
function H.step(s, u, landing, dt, fx, fy, fw, fh, hx, hy)
  local m = s.m
  local h, f, t = m.hand, m.full, m.tiny
  if dt > 0 then                    -- averaged over 15 ms: frames come unevenly, and one jump over one frame is not a speed
    local k = 1 - math.exp(-dt / .015)
    h.vx, h.vy = kit.mix(h.vx, (hx - h.x) / dt, k), kit.mix(h.vy, (hy - h.y) / dt, k)
  end
  h.x, h.y = hx, hy
  f.x, f.y, f.w, f.h = fx, fy, fw, fh
  t.x, t.y = hx - t.w / 2, hy - t.h / 2
  m.u, m.landing, m.dt, m.time = u, landing, dt, m.time + dt

  local r = s.motion.frame(m)
  if type(r) ~= "table" then error("frame must return a table") end
  local pts, cols, rows = {}, 2, 2
  if r.at then
    cols, rows = math.floor(r.cols or 2), math.floor(r.rows or 24)
    if cols < 2 or rows < 2 or cols * rows > 2500 then error("cols and rows must be 2 or more, and at most 2500 points together") end
    for j = 0, rows - 1 do
      for i = 0, cols - 1 do
        local x, y = r.at(i / (cols - 1), j / (rows - 1))
        pts[#pts + 1], pts[#pts + 2] = x, y
      end
    end
  else
    local b = r.box or error("frame must return a box or an at function")
    local a = math.rad(r.turn or 0)
    local c, sn, o = math.cos(a), math.sin(a), r.about or { x = b.x + b.w / 2, y = b.y + b.h / 2 }
    for _, p in ipairs { { b.x, b.y }, { b.x + b.w, b.y }, { b.x, b.y + b.h }, { b.x + b.w, b.y + b.h } } do
      local dx, dy = p[1] - o.x, p[2] - o.y
      pts[#pts + 1], pts[#pts + 2] = o.x + dx * c - dy * sn, o.y + dx * sn + dy * c
    end
  end
  for i = 1, cols * rows * 2 do if not finite(pts[i]) then error("a point came out as " .. tostring(pts[i])) end end
  local function part(v, d) return v and kit.clamp(v) or d end
  return cols, rows, pts, part(r.rim, nil), part(r.glow, 0), part(r.fade, 1), part(r.pin, 0)
end

return H

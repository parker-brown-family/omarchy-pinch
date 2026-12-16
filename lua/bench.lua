-- bin/pinch's other half: the settings file, and everything about a motion that needs no desktop.
-- lua bench.lua ROOT get | set KEY VALUE | list | check [ID] | draw ID OUT.svg
local here, cmd, id, out = arg[1], arg[2], arg[3], arg[4]
local dirs = { here .. "/motions", (os.getenv("XDG_CONFIG_HOME") or os.getenv("HOME") .. "/.config") .. "/omarchy-pinch/motions" }
local kit = assert(loadfile(here .. "/lua/kit.lua"))()
local H = assert(loadfile(here .. "/lua/host.lua"))(kit)
-- A motion is held back here as it is inside Hyprland. bin/pinch limits the memory and the whole run's time.
local clock, held, HOOK, BUDGET = os.clock, collectgarbage, debug.sethook, .05
local timing = false             -- watching costs more than most motions do, so one that has passed is timed without it
for k, f in pairs(H) do          -- inside Hyprland there is no string library, so s:upper() has to fail here too
  H[k] = function(...)
    local mt = getmetatable(""); local had = mt.__index; mt.__index = nil
    local stop = clock() + BUDGET
    local most = held("count") + 32 * 1024
    if not timing then HOOK(function() if clock() > stop then error("took too long", 0) elseif held("count") > most then error("uses too much memory", 0) end end, "", 20) end
    local fine, r = pcall(function(...) return table.pack(f(...)) end, ...); HOOK(); mt.__index = had
    if not fine then held(); error(r, 0) end     -- what it took is given back before the next one is read
    return table.unpack(r, 1, r.n)
  end
end

local function quote(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local function slurp(path, kb)   -- an ordinary file of at most so many KB, or nothing: a pipe would be waited on for ever
  local find = io.popen(("find -L %s -maxdepth 0 -type f -size -%d 2>/dev/null"):format(quote(path), kb * 2 + 1)); local there = find:read(1); find:close()
  local f = there and io.open(path); if not f then return nil end
  local s = f:read(kb * 1024 + 1) or ""; f:close()
  return #s <= kb * 1024 and s or nil
end
local function files()           -- a file of yours with the same name replaces the one that ships
  local at, count = {}, 0
  for _, d in ipairs(dirs) do
    for f in io.popen("ls " .. quote(d) .. " 2>/dev/null"):lines() do
      local name = f:match("^([%w-]+)%.lua$")
      if name and count < 100 then at[name], count = d .. "/" .. f, count + 1 end
    end
  end
  return at
end
local function read(n, path) local s = slurp(path, 1024); if not s then return nil, n .. ".lua is not an ordinary file of at most 1 MB" end; local ok, m, why = pcall(H.read, n, s); if ok then return m, why end; return nil, m end

local FULL, LAND = { x = 20, y = 30, w = 780, h = 940 }, { x = 805, y = 505, w = 775, h = 465 }
-- A whole drag at 60 frames a second: pick up at 200 ms, a throw to the right, a stop, a landing.
local function drag(motion, see, size)
  local s = H.begin(motion, size or 75, FULL.x, FULL.y, FULL.w, FULL.h, 320, 330)
  local dt, t = 1 / 60, 0
  local function go(n, u, landing, box)
    for i = 1, n do
      t = t + dt
      local k = kit.ease.inout3(kit.clamp((t - .12) / .6))
      local hx, hy = 320 + 880 * k, 330 + 420 * k
      local r = { H.step(s, u(i / n), landing, dt, box.x, box.y, box.w, box.h, hx, hy) }
      see { u = u(i / n), landing = landing, box = box, hx = hx, hy = hy, r = r }
    end
  end
  see { u = 0, landing = false, box = FULL, hx = 320, hy = 330, r = { H.step(s, 0, false, 0, FULL.x, FULL.y, FULL.w, FULL.h, 320, 330) } }
  go(12, function(x) return x end, false, FULL)
  go(78, function() return 1 end, false, FULL)
  see { u = 1, landing = true, box = LAND, hx = 1200, hy = 750, still = true, r = { H.step(s, 1, true, 0, LAND.x, LAND.y, LAND.w, LAND.h, 1200, 750) } }
  go(12, function(x) return 1 - x end, true, LAND)
end

local function check(n, path)
  local m, why = read(n, path); if not m then return why end
  local last
  local ok, err = pcall(drag, m, function(f)
    local c, r, p = f.r[1], f.r[2], f.r[3]
    local function corner(i) return p[2 * i - 1], p[2 * i] end
    local x0, y0 = corner(1); local x1, y1 = corner(c * r)
    if f.u == 0 then
      local b = f.box
      local off = math.max(math.abs(x0 - b.x), math.abs(y0 - b.y), math.abs(x1 - b.x - b.w), math.abs(y1 - b.y - b.h))
      if off > 1 then error(("at u = 0 the shape must be the full tile, and it is %.0f pixels off while %s"):format(off, f.landing and "landing" or "picking up"), 0) end
    end
    if f.still and last then
      local off = math.max(math.abs(x0 - last[1]), math.abs(y0 - last[2]), math.abs(x1 - last[3]), math.abs(y1 - last[4]))
      if off > 1 then error(("the tile jumps %.0f pixels at the moment you let go: at u = 1, landing and carrying must look the same"):format(off), 0) end
    end
    last = { x0, y0, x1, y1 }
  end)
  if not ok then return err end
  timing = true; local a = os.clock(); local fine, oops = pcall(function() for _ = 1, 10 do drag(m, function() end) end end)
  local ms = (os.clock() - a) / 1040 * 1000; timing = false
  if not fine then return oops end
  if ms > 1 then return ("a frame takes %.1f ms of Hyprland's time, and the limit is 1"):format(ms) end
  return nil, ms, m
end

local function js(v)
  if type(v) == "table" then
    if #v > 0 or next(v) == nil then local o = {}; for _, x in ipairs(v) do o[#o + 1] = js(x) end; return "[" .. table.concat(o, ",") .. "]" end
    local o = {}; for k, x in pairs(v) do o[#o + 1] = js(tostring(k)) .. ":" .. js(x) end; return "{" .. table.concat(o, ",") .. "}"
  elseif type(v) == "string" then return '"' .. v:gsub('[%c"\\]', function(c) return ("\\u%04x"):format(c:byte()) end) .. '"' end
  return tostring(v)
end

local function list()
  local all, broken = {}, {}
  for n, p in pairs(files()) do
    local m, why = read(n, p)
    if m then
      local knobs = {}; for i, k in ipairs(m.knobs) do knobs[i] = { id = k.id, name = k.name, min = k.min, max = k.max, step = k.step, default = k.default } end
      all[#all + 1] = { id = n, name = m.name, about = m.about, order = m.order, knobs = knobs, file = p }
    else broken[#broken + 1] = { id = n, why = why } end
  end
  table.sort(all, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.name < b.name end)
  return all, broken
end

-- The settings, with their limits. native/pinch.cpp holds the same limits for a file edited by hand.
local FIRST = { on = false, motion = "dangle", size = 215, ms = 360, light = true, slow = 1 }
local LIMIT = { size = { 32, 400 }, ms = { 40, 2000 }, slow = { 1, 20 } }
local STATE = (os.getenv("XDG_STATE_HOME") or os.getenv("HOME") .. "/.local/state") .. "/omarchy-pinch"
-- The file is data and is never run: native/lua_host.hpp has the rules, and reads it by the same ones.
local function parse(s)
  local o, n, at = {}, 0, s:match("^%s*return%s*{%s*()")
  while at and s:sub(at, at) ~= "}" do
    local k, v = s:match('^%["([%w._-]+)"%]%s*=%s*()', at); if not k then k, v = s:match("^([%w._-]+)%s*=%s*()", at) end
    if not k or #k > 80 or n >= 256 then return {} end
    local word, after = s:match('^"([%w_-]+)"()', v)
    if word then if #word > 80 then return {} end; o[k] = word
    else
      word, after = s:match("^([%w.+-]+)()", v); local x = tonumber(word)
      if word == "true" then o[k] = true elseif word == "false" then o[k] = false
      elseif x and word:match("^%-?[%d.][%d.eE+-]*$") and math.abs(x) < math.huge then o[k] = x else return {} end
    end
    n = n + 1; local comma, rest = s:match("^%s*(,?)%s*()", after); at = rest
    if comma == "" and s:sub(at, at) ~= "}" then return {} end
  end
  return at and s:match("^}%s*$", at) and o or {}
end
local function settings()        -- only what Pinch knows, and only where it may be
  local raw, s = parse(slurp(STATE .. "/settings.lua", 16) or ""), {}
  for k, v in pairs(FIRST) do if type(raw[k]) == type(v) then s[k] = raw[k] else s[k] = v end end
  for k, at in pairs(LIMIT) do s[k] = kit.clamp(s[k], at[1], at[2]) end
  for k, v in pairs(raw) do if type(v) == "number" and k:match("^[%w-]+%.[%w_-]+$") then s[k] = v end end
  return s
end

if cmd == "get" then
  local all, broken = list()
  print(js { settings = settings(), motions = all, broken = broken })
elseif cmd == "set" then
  local key, raw = id, out
  local s, value = settings(), tonumber(raw)
  local known = {}; for _, m in ipairs((list())) do known[m.id] = m end
  if type(FIRST[key]) == "boolean" then value = ({ ["true"] = true, on = true, ["false"] = false, off = false })[raw]
  elseif key == "motion" then value = known[raw] and raw
  elseif LIMIT[key] then value = value and kit.clamp(value, LIMIT[key][1], LIMIT[key][2])
  else
    local m, knob = key:match("^([%w-]+)%.([%w-]+)$"); local found
    for _, k in ipairs(known[m] and known[m].knobs or {}) do if k.id == knob then found = k end end
    value = found and value and kit.clamp(value, found.min, found.max)
  end
  if value == nil or value == false and type(FIRST[key]) ~= "boolean" then io.stderr:write(("cannot set %s to %s\n"):format(key, tostring(raw))); os.exit(1) end
  s[key] = value
  local keys, o = {}, { "return {" }
  for k in pairs(s) do keys[#keys + 1] = k end; table.sort(keys)
  for _, k in ipairs(keys) do o[#o + 1] = ("  [%q] = %s,"):format(k, type(s[k]) == "string" and ("%q"):format(s[k]) or tostring(s[k])) end
  o[#o + 1] = "}\n"
  local f = assert(io.open(STATE .. "/settings.lua.new", "w")); assert(f:write(table.concat(o, "\n"))); f:close()
  assert(os.rename(STATE .. "/settings.lua.new", STATE .. "/settings.lua"))
elseif cmd == "list" then
  for _, m in ipairs((list())) do
    print(("%-10s %s"):format(m.id, m.about))
    for _, k in ipairs(m.knobs) do print(("             %s.%s  %g to %g, %g to begin with"):format(m.id, k.id, k.min, k.max, k.default)) end
  end
elseif cmd == "check" then
  local bad, names, at = 0, {}, files()
  for n in pairs(at) do if not id or n == id then names[#names + 1] = n end end
  table.sort(names)
  if #names == 0 then print("no motion called " .. tostring(id)); os.exit(1) end
  for _, n in ipairs(names) do
    local why, ms = check(n, at[n]); if why then bad = bad + 1 end
    print(why and ("%-10s NO    %s"):format(n, why) or ("%-10s good  %.3f ms a frame"):format(n, ms))
  end
  os.exit(bad == 0 and 0 or 1)
elseif cmd == "draw" then
  local path = files()[id] or error("no motion called " .. tostring(id))
  local m = assert(read(id, path))
  local shots, n = {}, 0
  drag(m, function(f) shots[#shots + 1] = f end, 110)
  local pick = { 2, 4, 6, 8, 10, 13, 18, 24, 32, 40, 52, 64, 94, 95, 97, 99, 101, 104 }
  local o = { '<svg xmlns="http://www.w3.org/2000/svg" width="1800" height="640" viewBox="0 0 9600 3414" font-family="sans-serif">', '<rect width="9600" height="3414" fill="#14161a"/>' }
  for k, i in ipairs(pick) do
    local f = shots[i]; local ox, oy = ((k - 1) % 6) * 1600, ((k - 1) // 6) * 1138
    local c, r, p = f.r[1], f.r[2], f.r[3]
    o[#o + 1] = ('<g transform="translate(%d %d)"><rect x="10" y="10" width="1580" height="1000" rx="30" fill="#20242b"/><rect x="%g" y="%g" width="%g" height="%g" rx="14" fill="none" stroke="#4a5160" stroke-width="6" stroke-dasharray="24 18"/>'):format(ox, oy, f.box.x, f.box.y, f.box.w, f.box.h)
    for j = 1, r - 1 do for q = 1, c - 1 do
      local function at(a, b) local z = ((b - 1) * c + a) * 2; return ("%.1f,%.1f"):format(p[z - 1], p[z]) end
      o[#o + 1] = ('<polygon points="%s %s %s %s" fill="hsl(%d 70%% 60%%)" stroke="#edb35c" stroke-width="%d"/>'):format(at(q, j), at(q + 1, j), at(q + 1, j + 1), at(q, j + 1), math.floor(30 + 200 * j / r), r == 2 and 6 or 0)
    end end
    o[#o + 1] = ('<circle cx="%g" cy="%g" r="14" fill="#fff"/><text x="40" y="1100" font-size="76" fill="#cfd3da">%s %d ms</text></g>'):format(f.hx, f.hy, f.landing and "landing" or f.u < 1 and "picking up" or "carried", math.floor((f.landing and (i - 92) or (i - 1)) * 1000 / 60 + .5))
  end
  o[#o + 1] = "</svg>"
  local f = assert(io.open(out, "w")); f:write(table.concat(o, "\n")); f:close()
else error("get, set, list, check or draw") end

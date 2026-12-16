// The motion host and the mesh, with no Hyprland: good motions, broken ones, and ones that never finish.
#include "../native/mesh.hpp"
#include <cassert>
#include <chrono>
#include <cstdio>
#include <iostream>
namespace fs = std::filesystem;
int n = 0;
void ok(bool c, const std::string& what) { std::cout << (c ? "ok  " : "NO  ") << what << "\n"; if (!c) ++n; }
int main(int, char** v) {
    const std::string root = v[1], cfg = v[2];
    if (root == "settings") {              // tests/files.py: what the compositor makes of a settings file
        std::map<std::string, double> num; std::map<std::string, std::string> str;
        std::cout << (MotionHost::settings(cfg, num, str) ? "read" : "refused");
        for (const auto& [k, x] : num) std::cout << "\n" << k << " " << x;
        for (const auto& [k, x] : str) std::cout << "\n" << k << " " << x;
        return 0;
    }
    setenv("XDG_CONFIG_HOME", cfg.c_str(), 1);
    fs::create_directories(cfg + "/omarchy-pinch/motions");
    const auto put = [&](const std::string& id, const std::string& body) { std::ofstream(cfg + "/omarchy-pinch/motions/" + id + ".lua") << body; };
    const double F[4] = {100, 50, 800, 600}; Shape s;
    for (const char* id : {"dangle", "pinch", "swallow", "tube", "crunch"}) {
        MotionHost h(root);
        const bool b = h.begin(id, 75, F, 300, 200, {}) && h.step(0, false, 0, F, 300, 200, s);
        const auto p = place(s, 0, 0), q = place(s, 1, 1);
        ok(b && std::abs(p.x - 100) < .5 && std::abs(p.y - 50) < .5 && std::abs(q.x - 900) < .5 && std::abs(q.y - 650) < .5, std::string(id) + " starts exactly on the tile " + h.error);
        ok(h.step(1, false, .016, F, 300, 200, s) && std::abs(std::sqrt(area(s)) - std::sqrt(75 * 75 * .75)) < 1, std::string(id) + " ends at the size asked for " + h.error);
    }
    const auto bad = [&](const char* id, const std::string& body, const char* want) {
        put(id, body); MotionHost h(root); const auto t = std::chrono::steady_clock::now();
        const bool r = h.begin(id, 75, F, 300, 200, {}) && h.step(.5, false, .016, F, 300, 200, s);
        const double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t).count();
        ok(!r && h.error.find(want) != std::string::npos && ms < 60, std::string(id) + ": \"" + h.error + "\" after " + std::to_string((int)ms) + " ms");
    };
    const std::string F0 = "return { name = 'x', frame = function(m) ", F1 = " end }";
    bad("forever", F0 + "while true do end" + F1, "too long");
    bad("forever-on-load", "while true do end", "too long");
    bad("hungry", F0 + "local t = {} for i = 1, 1e9 do t[i] = { i } end" + F1, "");
    bad("typo", "retrun {}", "retrun");
    bad("nameless", "return { frame = function() end }", "name");
    bad("nan", F0 + "return { box = { x = 0/0, y = 0, w = 1, h = 1 } }" + F1, "came out as");
    bad("too-fine", F0 + "return { rows = 900, cols = 900, at = function() return 0, 0 end }" + F1, "2500");
    bad("endless-call", F0 + "table.move({}, 1, math.maxinteger - 1, 2)" + F1, "nil value");
    bad("slow-calls", F0 + "local t = {} for i = 1, 9000 do t[i] = i end for i = 1, 1e6 do table.insert(t, 1, i) end" + F1, "too long");
    { put("plodding", "return { name = 'x', frame = function(m) for i = 1, 150000 do local x = i * 2 end return { box = m.full } end }"); MotionHost h(root); int n = 0;
      const bool b = h.begin("plodding", 75, F, 300, 200, {}); while (b && n < 2000 && h.step(.5, false, .016, F, 300, 200, s)) ++n;
      double t = 0; { lua_State* L = luaL_newstate(); const auto a = std::chrono::steady_clock::now(); (void)luaL_dostring(L, "for i = 1, 150000 do local x = i * 2 end"); t = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - a).count(); lua_close(L); }
      ok(b && n < 60, "a motion that is slow every time is dropped after " + std::to_string(n) + " frames of about " + std::to_string(t) + " ms: " + h.error); }
    { const std::string d = cfg + "/omarchy-pinch/motions/"; fs::remove(d + "pipe.lua"); mkfifo((d + "pipe.lua").c_str(), 0600); MotionHost h(root); ok(!h.begin("pipe", 75, F, 0, 0, {}), "a pipe in place of a motion does not hold anything up: " + h.error);
      fs::remove(d + "linked.lua"); fs::create_symlink(root + "/motions/pinch.lua", d + "linked.lua"); MotionHost g(root); ok(g.begin("linked", 75, F, 0, 0, {}), "a linked motion still works"); }
    bad("no-number", F0 + "return { cols = 0/0, rows = 2, at = function() return 1, 1 end }" + F1, "cols and rows");
    bad("wrapped", F0 + "return { cols = 1 << 62, rows = 4, at = function() return 1, 1 end }" + F1, "");
    bad("vandal", "kit.clamp = function() return 0/0 end " + F0 + "return { box = m.full, glow = 1 }" + F1, "");
    bad("brim-full", "local k = {} for i = 1, 1e9 do k[i] = table.create(20000) end " + F0 + F1, "memory");
    // A motion that leaves almost nothing free: whatever runs next may fail, and must never abort.
    std::map<std::string, double> knobs; for (int i = 0; i < 40; ++i) knobs["brim.k" + std::to_string(i)] = i;
    const auto brim = [&](int size) {
        put("brim", "local k = table.create(" + std::to_string(size) + ") " + F0 + "return { box = k and m.full }" + F1);
        MotionHost h(root); return h.begin("brim", 75, F, 300, 200, knobs) && h.step(.5, false, .016, F, 300, 200, s);
    };
    int lo = 1000, hi = 1000000, full = 0, fine = 0;
    while (hi - lo > 1) { const int mid = (lo + hi) / 2; (brim(mid) ? lo : hi) = mid; }
    for (int size = lo - 600; size < lo + 2400; size += 6) (brim(size) ? fine : full)++;
    std::cout << "    " << fine << " fitted, " << full << " ran out\n";
    ok(fine && full, "running out of memory at any moment leaves Hyprland standing");
    bad("files", F0 + "return io.open('/etc/passwd')" + F1, "nil value");
    { MotionHost h(root); ok(!h.begin("../lua/kit", 75, F, 0, 0, {}), "a path is not a motion name: " + h.error); }
    put("knobby", "return { name = 'x', knobs = { { id = 'k', name = 'K', min = 0, max = 1, default = .5 } }, frame = function(m) return { box = { x = m.set.k, y = 0, w = 1, h = 1 } } end }");
    { MotionHost h(root); ok(h.begin("knobby", 75, F, 0, 0, {{"knobby.k", .25}}) && h.step(1, false, 0, F, 0, 0, s) && s.pts[0] == .25, "a knob reaches its motion"); }
    { MotionHost h(root); ok(h.begin("knobby", 75, F, 0, 0, {{"knobby.k", 9}}) && h.step(1, false, 0, F, 0, 0, s) && s.pts[0] == 1, "a knob stays inside its range"); }
    { Shape t{2, 2, {10, 10, 110, 10, 10, 60, 110, 60}}; auto p = place(t, -.1, 1.1); ok(std::abs(p.x) < 1e-9 && std::abs(p.y - 65) < 1e-9, "the shadow outside the window is carried along");
      auto m = mesh(t, 0, 0, 1, 1, .1, .2, [](P2 p) { return p; }, [](double u, double v) { return P2{u, v}; }); double a = 0;
      for (size_t i = 0; i < m.size(); i += 3) a += std::abs((m[i + 1].x - m[i].x) * (m[i + 2].y - m[i].y) - (m[i + 2].x - m[i].x) * (m[i + 1].y - m[i].y)) / 2;
      ok(std::abs(a - (5000 - (4 - M_PI) * 100)) < 4, "round corners are cut, and nothing else is: area " + std::to_string(a)); 
      auto e = mesh(t, -.1, -.1, 1.1, 1.1, 0, 0, [](P2 p) { return p; }, [](double u, double v) { return P2{u, v}; }); a = 0;
      for (size_t i = 0; i < e.size(); i += 3) a += std::abs((e[i + 1].x - e[i].x) * (e[i + 2].y - e[i].y) - (e[i + 2].x - e[i].x) * (e[i + 1].y - e[i].y)) / 2;
      ok(std::abs(a - 120 * 60) < .1, "the border and shadow are covered too: area " + std::to_string(a)); }
    std::cout << (n ? "FAILED\n" : "all good\n"); return n != 0;
}

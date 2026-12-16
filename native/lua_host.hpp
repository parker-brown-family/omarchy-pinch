// The motions run in a Lua of their own, apart from the one that holds the Hyprland config.
// A motion cannot open files, cannot run for more than a few milliseconds, and cannot use more than 4 MB.
#pragma once
#include <algorithm>
#include <cerrno>
#include <charconv>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <cmath>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <vector>
#include <time.h>
#include <lua.hpp>

struct Shape {
    int                   cols = 2, rows = 2;
    std::vector<double>   pts;             // x, y in desktop pixels, row by row
    std::optional<double> rim;             // nothing means "work it out from how small it is"
    double                glow = 0, fade = 1, pin = 0;
};

class MotionHost {
  public:
    explicit MotionHost(std::string root) : m_root(std::move(root)) {}
    ~MotionHost() { close(); }

    std::string error;                     // what went wrong last, for the settings panel

    // Starts a drag with this motion, reading its file again so an edit shows on the next drag.
    bool begin(const std::string& id, double size, const double full[4], double hx, double hy, const std::map<std::string, double>& knobs) {
        error.clear();
        if (!open()) return false;
        std::string src; bool found = false;
        for (const auto& d : {user() + "/" + id + ".lua", m_root + "/motions/" + id + ".lua"})
            if (id.find_first_of("/.") == std::string::npos && slurp(d, src)) { found = true; break; }
        if (!found) return fail("there is no motion called " + id);
        lua_rawgeti(L, LUA_REGISTRYINDEX, m_host);
        lua_getfield(L, -1, "read");
        lua_pushstring(L, id.c_str()); lua_pushlstring(L, src.data(), src.size());
        if (!call(2, 2)) return fail();
        if (lua_isnil(L, -2)) return fail(lua_isstring(L, -1) ? lua_tostring(L, -1) : "could not be read");
        lua_pop(L, 1);                     // host, motion
        lua_getfield(L, -2, "begin"); lua_insert(L, -2);
        lua_pushnumber(L, size);
        for (int i = 0; i < 4; ++i) lua_pushnumber(L, full[i]);
        lua_pushnumber(L, hx); lua_pushnumber(L, hy);
        lua_newtable(L);
        for (const auto& [k, v] : knobs)
            if (k.starts_with(id + ".")) { lua_pushnumber(L, v); lua_setfield(L, -2, k.c_str() + id.size() + 1); }
        if (!call(9, 1)) return fail();
        luaL_unref(L, LUA_REGISTRYINDEX, m_session);
        m_session = luaL_ref(L, LUA_REGISTRYINDEX);
        lua_settop(L, 0);
        return true;
    }

    bool step(double u, bool landing, double dt, const double full[4], double hx, double hy, Shape& out) {
        if (!L || m_session == LUA_NOREF) return false;
        lua_rawgeti(L, LUA_REGISTRYINDEX, m_host); lua_getfield(L, -1, "step");
        lua_rawgeti(L, LUA_REGISTRYINDEX, m_session);
        lua_pushnumber(L, u); lua_pushboolean(L, landing); lua_pushnumber(L, dt);
        for (int i = 0; i < 4; ++i) lua_pushnumber(L, full[i]);
        lua_pushnumber(L, hx); lua_pushnumber(L, hy);
        const double t0 = cpu();
        if (!call(10, 7)) return fail();
        m_pace += (cpu() - t0 - m_pace) * .1;      // inside the limit every time can still be too much, every time
        if (m_pace > .002) return fail("takes too long to draw, frame after frame");
        if (!lua_istable(L, -5)) return fail("the frame has no points");   // a motion can break what host.lua relies on, so nothing it returns is taken on trust
        Shape s;
        s.cols = lua_tointeger(L, -7); s.rows = lua_tointeger(L, -6);
        if (s.cols < 2 || s.rows < 2 || s.cols > 1250 || s.rows > 1250 || s.cols * s.rows > 2500) return fail("cols and rows must be 2 or more, and at most 2500 points together");
        s.pts.resize((size_t)s.cols * s.rows * 2);
        for (size_t i = 0; i < s.pts.size(); ++i) { lua_rawgeti(L, -5, i + 1); s.pts[i] = lua_tonumber(L, -1); lua_pop(L, 1); if (!(std::abs(s.pts[i]) < 1e5)) return fail("a point is not a place on the desktop"); }
        if (!lua_isnil(L, -4)) s.rim = lua_tonumber(L, -4);
        s.glow = lua_tonumber(L, -3); s.fade = lua_tonumber(L, -2); s.pin = lua_tonumber(L, -1);
        for (const double v : {s.rim.value_or(0), s.glow, s.fade, s.pin}) if (!(v >= 0 && v <= 1)) return fail("rim, glow, fade and pin go from 0 to 1");
        lua_settop(L, 0);
        out = std::move(s);
        return true;
    }

    // The settings file is written as a Lua table and is only ever read as data, never run: `return { ["key"] = value, … }`,
    // where a value is a number, true, false or a short name in quotes. Anything else in it, or too much, and none of it counts.
    // lua/bench.lua reads it by the same rules.
    static bool settings(const std::string& path, std::map<std::string, double>& num, std::map<std::string, std::string>& str) {
        std::string src;
        if (!slurp(path, src, 16 << 10)) return false;
        std::string_view s = src;
        const auto skip = [&] { s.remove_prefix(std::min(s.find_first_not_of(" \t\r\n"), s.size())); };
        const auto take = [&](std::string_view t) { skip(); if (!s.starts_with(t)) return false; s.remove_prefix(t.size()); return true; };
        const auto word = [&](std::string_view extra) {      // a key, or a short name
            size_t n = 0;
            while (n < s.size() && ((s[n] >= 'a' && s[n] <= 'z') || (s[n] >= 'A' && s[n] <= 'Z') || (s[n] >= '0' && s[n] <= '9') || extra.contains(s[n]))) ++n;
            const std::string w(s.substr(0, n)); s.remove_prefix(n);
            return n <= 80 ? w : std::string();
        };
        std::map<std::string, double> n; std::map<std::string, std::string> t;
        if (!take("return") || !take("{")) return false;
        while (!take("}")) {
            if (n.size() + t.size() >= 256) return false;
            const bool boxed = take("[\"");
            if (!boxed) skip();
            const std::string k = word("._-");
            if (k.empty() || (boxed && !take("\"]")) || !take("=")) return false;
            if (take("\"")) { const std::string v = word("_-"); if (v.empty() || !s.starts_with('"')) return false; s.remove_prefix(1); t[k] = v; }
            else if (take("true")) n[k] = 1;
            else if (take("false")) n[k] = 0;
            else {
                double v = 0; const auto [end, bad] = std::from_chars(s.data(), s.data() + s.size(), v);
                if (bad != std::errc{} || !std::isfinite(v)) return false;
                s.remove_prefix(end - s.data()); n[k] = v;
            }
            if (!take(",")) { if (!take("}")) return false; break; }
        }
        skip();
        if (!s.empty()) return false;
        num = std::move(n); str = std::move(t);
        return true;
    }

    static std::string dir(const char* xdg, const char* fallback) {
        const char* x = getenv(xdg); const char* h = getenv("HOME");
        return (x && *x ? std::string(x) : std::string(h ? h : "") + fallback) + "/omarchy-pinch";
    }

  private:
    static std::string user() { return dir("XDG_CONFIG_HOME", "/.config") + "/motions"; }
    // Opened once and checked by what was opened, so a pipe or a file that keeps growing cannot hold Hyprland up.
    static bool slurp(const std::string& p, std::string& out, const size_t MOST = 1 << 20) {
        const int f = ::open(p.c_str(), O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOCTTY);
        if (f < 0) return false;
        struct stat st{};
        bool ok = fstat(f, &st) == 0 && S_ISREG(st.st_mode) && (size_t)st.st_size <= MOST;
        out.clear();
        char buf[16384];
        for (ssize_t n; ok && (n = ::read(f, buf, sizeof buf)) != 0;) {
            if (n < 0) { ok = errno == EINTR; continue; }
            out.append(buf, n);
            ok = out.size() <= MOST;
        }
        ::close(f);
        return ok;
    }
    // Measured in processor time, so a busy machine does not count against a motion. Looked at every 100
    // steps, because one step can be a call into table.sort, which no step count sees inside.
    static constexpr double BUDGET = .008;
    static double cpu() { timespec t{}; clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return t.tv_sec + t.tv_nsec / 1e9; }
    static inline double s_until = 0;
    static void  stop(lua_State* S, lua_Debug*) { if (cpu() <= s_until) return; luaL_where(S, 0); lua_pushstring(S, "took too long"); lua_concat(S, 2); lua_error(S); }
    static void  watch(lua_State* S) { s_until = cpu() + BUDGET; lua_sethook(S, stop, LUA_MASKCOUNT, 100); }
    static void* alloc(void* ud, void* p, size_t old, size_t now) {
        auto& [used, limited] = *static_cast<Memory*>(ud);
        if (!p) old = 0;
        if (!now) { used -= old; free(p); return nullptr; }
        if (limited && now > old && used + now - old > (4u << 20)) return nullptr;
        void* q = realloc(p, now);
        if (q) used += now - old;
        return q;
    }
    bool call(int args, int rets) {
        watch(L);
        m_mem.limited = true;              // only in here: a refusal outside a protected call makes Lua abort, and Hyprland with it
        const bool ok = lua_pcall(L, args, rets, 0) == LUA_OK;
        m_mem.limited = false;
        return ok;
    }
    bool fail(std::string why = "") {
        error = !why.empty() ? why : L && lua_isstring(L, -1) ? lua_tostring(L, -1) : "unknown error";
        close();
        return false;
    }
    void close() { if (L) lua_close(L); L = nullptr; m_session = m_host = LUA_NOREF; m_mem = {}; m_pace = 0; }
    // A fresh Lua per drag: an edited kit is picked up too, and nothing a motion did outlives its drag.
    bool open() {
        close();
        L = lua_newstate(alloc, &m_mem, luaL_makeseed(nullptr));
        if (!L) return fail("Lua would not start");
        luaL_requiref(L, LUA_GNAME, luaopen_base, 1); luaL_requiref(L, LUA_MATHLIBNAME, luaopen_math, 1); luaL_requiref(L, LUA_TABLIBNAME, luaopen_table, 1);
        lua_settop(L, 0);
        for (const char* n : {"dofile", "loadfile", "print", "collectgarbage", "pcall", "xpcall", "setmetatable"}) { lua_pushnil(L); lua_setglobal(L, n); }
        std::string src;
        if (!slurp(m_root + "/lua/host.lua", src)) return fail("lua/host.lua is missing");
        if (luaL_loadbufferx(L, src.data(), src.size(), "@host.lua", "t") != LUA_OK) return fail();
        if (!slurp(m_root + "/lua/kit.lua", src)) return fail("lua/kit.lua is missing");
        if (luaL_loadbufferx(L, src.data(), src.size(), "@kit.lua", "t") != LUA_OK || !call(0, 1)) return fail();
        if (!call(1, 1)) return fail();
        m_host = luaL_ref(L, LUA_REGISTRYINDEX);
        return true;
    }

    std::string m_root;
    lua_State*  L = nullptr;
    int         m_host = LUA_NOREF, m_session = LUA_NOREF;
    double      m_pace = 0;                // processor seconds a step, averaged over the last ten or so
    struct Memory { size_t used = 0; bool limited = false; } m_mem;
};

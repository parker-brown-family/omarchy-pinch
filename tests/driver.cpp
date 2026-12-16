// Test only, for the private Hyprland tests/rig.py starts: a mouse and a keyboard that are not there,
// and a camera that reads finished frames. Refuses to load anywhere else.
#define WLR_USE_UNSTABLE
#include <chrono>
#include <cstdio>
#include <map>
#include <stdexcept>
#include <string>
#include <vector>
#include <GLES3/gl32.h>
#include <linux/input-event-codes.h>
#include <lua.hpp>
#include <cmath>
#include <EGL/egl.h>
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/devices/IKeyboard.hpp>
#include <hyprland/src/devices/IPointer.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/pass/PassElement.hpp>
#include <hyprland/src/render/pass/RectPassElement.hpp>
#include <hyprland/src/state/MonitorState.hpp>
using namespace Render;
using Clock = std::chrono::steady_clock;
namespace {
uint32_t ms() { return std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now().time_since_epoch()).count(); }
class Keys : public IKeyboard {
  public:
    Keys() { m_hlName = m_deviceName = "rig-keyboard"; }
    static SP<Keys> make() { auto k = SP<Keys>(new Keys()); k->m_self = k; return k; }
    bool isVirtual() const override { return false; }
    SP<Aquamarine::IKeyboard> aq() override { return nullptr; }
    void super(bool down) {
        updatePressed(KEY_LEFTMETA, down); updateModifiers(down ? 64 : 0, 0, 0, 0);
        m_keyboardEvents.key.emit(SKeyEvent{.timeMs = ms(), .keycode = KEY_LEFTMETA, .state = down ? WL_KEYBOARD_KEY_STATE_PRESSED : WL_KEYBOARD_KEY_STATE_RELEASED});
        g_pInputManager->m_lastMods = down ? Input::HL_MODIFIER_META : Input::HL_MODIFIER_NONE;
    }
};
class Mouse : public IPointer {
  public:
    Mouse() { m_hlName = m_deviceName = "rig-mouse"; }
    static SP<Mouse> make() { auto m = SP<Mouse>(new Mouse()); m->m_self = m; return m; }
    bool isVirtual() const override { return false; }
    SP<Aquamarine::IPointer> aq() override { return nullptr; }
};
SP<Keys> g_keys; SP<Mouse> g_mouse;
int luaMove(lua_State* L) {
    const Vector2D d = Vector2D{luaL_checknumber(L, 1), luaL_checknumber(L, 2)} - g_pInputManager->getMouseCoordsInternal();
    g_mouse->m_pointerEvents.motion.emit(IPointer::SMotionEvent{.timeMs = ms(), .delta = d, .unaccel = d, .mouse = true, .device = g_mouse});
    g_mouse->m_pointerEvents.frame.emit(); return 0;
}
int luaButton(lua_State* L) {
    g_mouse->m_pointerEvents.button.emit(IPointer::SButtonEvent{.timeMs = ms(), .button = BTN_LEFT, .state = lua_toboolean(L, 1) ? WL_POINTER_BUTTON_STATE_PRESSED : WL_POINTER_BUTTON_STATE_RELEASED, .mouse = true});
    g_mouse->m_pointerEvents.frame.emit(); return 0;
}
int luaSuper(lua_State* L) { g_keys->super(lua_toboolean(L, 1)); return 0; }

std::string g_film; std::map<std::string, std::string> g_snap; Clock::time_point g_t0, g_last; int g_n = 0; FILE* g_times = nullptr; int g_gap = 60;
int luaSnap(lua_State* L) { g_snap[luaL_checkstring(L, 1)] = luaL_checkstring(L, 2); for (auto& m : State::monitorState()->monitors()) g_pHyprRenderer->damageMonitor(m); return 0; }
int luaFilm(lua_State* L) { if (g_times) fclose(g_times); g_times = nullptr; g_film = luaL_checkstring(L, 1); g_gap = luaL_optinteger(L, 2, 60); if (!g_film.empty()) { g_t0 = Clock::now(); g_n = 0; g_times = fopen((g_film + "/times.txt").c_str(), "w"); } return 0; }
// peek: what is on the screen now, without having it all drawn again first, so anything left behind shows up.
std::map<std::string, std::string> g_peek; std::string g_seek, g_seekOn; int g_seekN = 0;
int luaPeek(lua_State* L) { const std::string n = luaL_checkstring(L, 1); g_peek[n] = luaL_checkstring(L, 2); for (auto& m : State::monitorState()->monitors()) if (m->m_name == n) g_pHyprRenderer->damageBox(CBox{m->m_position.x, m->m_position.y, 2, 2}); return 0; }
int g_stain = 0;                           // a mark drawn for a few frames and never cleaned up, to prove that a peek can see one
int luaStain(lua_State*) { g_stain = 8; g_pHyprRenderer->damageBox(CBox{700, 400, 60, 60}); return 0; }
int luaSeek(lua_State* L) { g_seekOn = luaL_checkstring(L, 1); g_seek = luaL_checkstring(L, 2); g_seekN = luaL_checkinteger(L, 3); return 0; }
class Camera : public IPassElement {
  public:
    explicit Camera(std::string f, bool full = true, bool seek = false) : m_f(std::move(f)), m_full(full), m_seek(seek) {}
    std::vector<UP<IPassElement>> draw(CRenderContext& ctx) override {
        const int w = ctx.m_data.pMonitor->m_pixelSize.x, h = ctx.m_data.pMonitor->m_pixelSize.y;
        static std::vector<unsigned char> px; px.resize((size_t)w * h * 4);
        glPixelStorei(GL_PACK_ALIGNMENT, 1); glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, px.data());
        if (m_seek) {                      // where the magenta tile and the green dot are, one line a frame
            int x0 = w, y0 = h, x1 = -1, y1 = -1; double gx = 0, gy = 0, gn = 0; for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x) { const auto* p = &px[((size_t)y * w + x) * 4]; if (p[0] < 40 && p[1] > 220 && p[2] < 40) { gx += x + .5; gy += y + .5; ++gn; } }
            for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x) { const auto* p = &px[((size_t)y * w + x) * 4]; if (p[0] > 190 && p[1] < 60 && p[2] > 190) { x0 = std::min(x0, x); x1 = std::max(x1, x); y0 = std::min(y0, y); y1 = std::max(y1, y); } }
            if (FILE* f = fopen(m_f.c_str(), "a")) { fprintf(f, "%.2f %.2f %d %d %d %d\n", gn ? gx / gn : -1, gn ? gy / gn : -1, x0, y0, x1 + 1, y1 + 1); fclose(f); }
            return {};
        }
        if (FILE* f = fopen((m_f + ".part").c_str(), "wb")) { fwrite(px.data(), 1, px.size(), f); fclose(f); rename((m_f + ".part").c_str(), m_f.c_str()); }
        return {};
    }
    bool needsLiveBlur(CRenderContext&) override { return false; }
    bool needsPrecomputeBlur(CRenderContext&) override { return false; }
    const char* passName() override { return "camera"; }
    ePassElementType type() override { return EK_CUSTOM; }
    bool undiscardable(CRenderContext&) override { return true; }
    bool requiresFullDamage(CRenderContext&) override { return m_full; }
    std::string m_f; bool m_full, m_seek;
};
Hyprutils::Signal::CHyprSignalListener g_stage;

// A hand that moves by itself: round an ellipse, a lap every `lap` seconds, reported at `hz` like a real mouse.
struct Sweep { double cx, cy, rx, ry, lap, hz, until; Clock::time_point t0; } g_sweep; SP<CEventLoopTimer> g_hand;
double now(Clock::time_point t0) { return std::chrono::duration<double>(Clock::now() - t0).count(); }
int luaSweep(lua_State* L) {
    g_sweep = {luaL_checknumber(L, 1), luaL_checknumber(L, 2), luaL_checknumber(L, 3), luaL_checknumber(L, 4), luaL_checknumber(L, 5), luaL_checknumber(L, 6), luaL_checknumber(L, 7), Clock::now()};
    if (g_hand) g_pEventLoopManager->removeTimer(g_hand);
    g_hand = makeShared<CEventLoopTimer>(std::chrono::milliseconds(1), [](SP<CEventLoopTimer> self, void*) {
        const double t = now(g_sweep.t0); if (t > g_sweep.until) return;
        const double a = t / g_sweep.lap * 2 * M_PI; const Vector2D to{g_sweep.cx + g_sweep.rx * std::sin(a), g_sweep.cy + g_sweep.ry * (1 - std::cos(a))};
        const Vector2D d = to - g_pInputManager->getMouseCoordsInternal();
        self->updateTimeout(std::chrono::microseconds((long)(1e6 / g_sweep.hz)));
        g_mouse->m_pointerEvents.motion.emit(IPointer::SMotionEvent{.timeMs = ms(), .delta = d, .unaccel = d, .mouse = true, .device = g_mouse}); g_mouse->m_pointerEvents.frame.emit();
    }, nullptr);
    g_pEventLoopManager->addTimer(g_hand); return 0;
}

// What each frame costs: "SCREEN started-ms cpu-ms gpu-ms redrawn-share", one line a frame.
struct Frame { std::string screen; double at, cpu, area, gpu; };
FILE* g_cost = nullptr; Clock::time_point g_c0; std::vector<Frame> g_frames; std::map<std::string, Frame> g_open;
int luaCost(lua_State* L) {
    if (g_cost) {
        for (auto& f : g_frames) fprintf(g_cost, "%s %.3f %.3f %.3f %.4f\n", f.screen.c_str(), f.at, f.cpu, f.gpu, f.area);
        fclose(g_cost); g_cost = nullptr; g_frames.clear(); g_open.clear();
    }
    if (const char* p = luaL_checkstring(L, 1); *p) { g_cost = fopen(p, "w"); g_c0 = Clock::now(); }
    return 0;
}
void cost(const Event::SRenderStageEvent& e) {
    if (!g_cost || !e.monitor) return;
    const auto n = e.monitor->m_name;
    if (e.stage == RENDER_BEGIN && e.context) {
        glFinish(); Frame f{n, now(g_c0) * 1000, 0, 0, 0};   // emptied first, so the wait at the end is this frame's own
        e.context->get().m_data.finalDamage.forEachRect([&](const auto& r) { f.area += (double)(r.x2 - r.x1) * (r.y2 - r.y1); });
        f.area /= e.monitor->m_pixelSize.x * e.monitor->m_pixelSize.y; g_open[n] = f;
    } else if (e.stage == RENDER_POST && g_open.contains(n)) { auto f = g_open[n]; g_open.erase(n); f.cpu = now(g_c0) * 1000 - f.at; glFinish(); f.gpu = now(g_c0) * 1000 - f.at; g_frames.push_back(f); }
}
}
APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }
APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE h) {
    if (!getenv("PINCH_RIG")) throw std::runtime_error("[pinch] the test driver only runs in the rig");
    g_keys = Keys::make(); g_mouse = Mouse::make();
    g_pInputManager->newKeyboard(g_keys); g_pInputManager->newMouse(g_mouse); g_pInputManager->updateCapabilities();
    g_stage = Event::bus()->m_events.render.stage.listen([](const Event::SRenderStageEvent& e) {
        cost(e);
        if (e.stage != RENDER_LAST_MOMENT || !e.context || !e.monitor) return;
        const auto name = e.monitor->m_name;
        if (g_stain > 0 && name == "RIG") {
            CRectPassElement::SRectData r; r.box = CBox{1120, 640, 96, 96}; r.color = CHyprColor(1, 1, 0, 1); e.context->get().m_pass.add(makeUnique<CRectPassElement>(r));
            if (--g_stain) g_pHyprRenderer->damageBox(CBox{700, 400, 60, 60});
        }
        if (const auto it = g_snap.find(name); it != g_snap.end()) { e.context->get().m_pass.add(makeUnique<Camera>(it->second)); g_snap.erase(it); }
        else if (const auto p = g_peek.find(name); p != g_peek.end()) { e.context->get().m_pass.add(makeUnique<Camera>(p->second, false)); g_peek.erase(p); }
        else if (g_seekN > 0 && name == g_seekOn) { --g_seekN;
            // A green dot at the hand, in the same frame as the tile: what is read back is a frame or two old, so a hand position noted here would not match it.
            const auto h = g_pInputManager->getMouseCoordsInternal(); const double S = e.monitor->m_scale; CRectPassElement::SRectData r; r.box = CBox{(h.x - 4 - e.monitor->m_position.x) * S, (h.y - 4 - e.monitor->m_position.y) * S, 8 * S, 8 * S}; r.color = CHyprColor(0, 1, 0, 1); e.context->get().m_pass.add(makeUnique<CRectPassElement>(r)); g_pHyprRenderer->damageBox(CBox{h.x - 60, h.y - 60, 120, 120});
            e.context->get().m_pass.add(makeUnique<Camera>(g_seek, false, true)); }
        else if (!g_film.empty() && name == "RIG" && Clock::now() - g_last >= std::chrono::milliseconds(g_gap)) {
            g_last = Clock::now(); char n[32]; snprintf(n, sizeof n, "/%05d.rgba", g_n);
            fprintf(g_times, "%d %.1f\n", g_n++, std::chrono::duration<double, std::milli>(g_last - g_t0).count()); fflush(g_times);
            e.context->get().m_pass.add(makeUnique<Camera>(g_film + n));
        }
    });
    for (const auto& [n, f] : {std::pair{"move", luaMove}, {"button", luaButton}, {"super", luaSuper}, {"snap", luaSnap}, {"film", luaFilm}, {"sweep", luaSweep}, {"cost", luaCost}, {"peek", luaPeek}, {"seek", luaSeek}, {"stain", luaStain}}) HyprlandAPI::addLuaFunction(h, "rig", n, f);
    return {"pinch-rig", "Test driver", "Parker Brown", "0"};
}
APICALL EXPORT void PLUGIN_EXIT() { if (g_hand) g_pEventLoopManager->removeTimer(g_hand); g_hand.reset(); g_stage.reset(); g_keys->m_events.destroy.emit(); g_mouse->m_events.destroy.emit(); g_keys.reset(); g_mouse.reset(); }

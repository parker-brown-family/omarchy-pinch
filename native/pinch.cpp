// Omarchy Pinch, the half that lives inside Hyprland: a tile you drag is drawn tiny, at your pointer.
// The drag itself stays Hyprland's. Nothing here moves a window, so where a tile lands is never our doing.
// What the tile does on the way is a motion: a small Lua file in motions/. This file only plays them.
#define WLR_USE_UNSTABLE
#include <chrono>
#include <cmath>
#include <fcntl.h>
#include <filesystem>
#include <format>
#include <stdexcept>
#include <string>
#include <unistd.h>
#include <vector>
#include <GLES3/gl32.h>
#include <drm_fourcc.h>
#include "mesh.hpp"
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/animation/AnimationManager.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/desktop/state/ViewHitTester.hpp>
#include <hyprland/src/desktop/state/ViewState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowEffectsController.hpp>
#include <hyprland/src/desktop/view/window/WindowGroupMembership.hpp>
#include <hyprland/src/desktop/view/Group.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/ipc/s1/S1.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/layout/algorithm/Algorithm.hpp>
#include <hyprland/src/layout/algorithm/tiled/dwindle/DwindleAlgorithm.hpp>
#include <hyprland/src/layout/space/Space.hpp>
#include <hyprland/src/layout/supplementary/DragController.hpp>
#include <hyprland/src/layout/target/Target.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/pointer/cursor/CursorShapeOverrideController.hpp>
#include <hyprland/src/render/OpenGL.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/pass/BorderPassElement.hpp>
#include <hyprland/src/render/pass/ClearPassElement.hpp>
#include <hyprland/src/render/pass/RectPassElement.hpp>
#include <hyprland/src/render/transformer/TransformerList.hpp>
#include <hyprland/src/state/MonitorState.hpp>

#if !defined(PINCH_DIR) || !defined(PINCH_BUILD)
#error "build with native/build.sh, which says where the motions are"
#endif

using namespace Render;
using Clock = std::chrono::steady_clock;

namespace {
HANDLE g_handle = nullptr;

struct Settings {
    bool                          on = true, light = true;
    std::string                   motion = "dangle";
    double                        size = 215, ms = 360, slow = 1;
    std::map<std::string, double> all;     // the knobs are in here as "motion.knob"
} g_set;

void readSettings() {
    std::map<std::string, double> n; std::map<std::string, std::string> s;
    MotionHost::settings(MotionHost::dir("XDG_STATE_HOME", "/.local/state") + "/settings.lua", n, s);
    Settings d;
    const auto num = [&](const char* k, double& to, double lo, double hi) { if (n.contains(k) && std::isfinite(n[k])) to = std::clamp(n[k], lo, hi); };
    if (n.contains("on")) d.on = n["on"] != 0;
    if (n.contains("light")) d.light = n["light"] != 0;
    if (s.contains("motion")) d.motion = s["motion"];
    num("size", d.size, 32, 400); num("ms", d.ms, 40, 2000); num("slow", d.slow, 1, 20);
    d.all = std::move(n);
    g_set = std::move(d);
}

std::string g_error;                       // the last thing a motion did wrong
void complain(const std::string& why) {
    if (why == g_error) return;
    g_error = why;
    HyprlandAPI::addNotification(g_handle, "Pinch: " + why, CHyprColor(1.0, 0.6, 0.2, 1.0), 6000);
}

// Present while a tile is in the air. If Hyprland dies with it there, `bin/pinch start` finds it and stays off.
const std::string& marker() { static const std::string p = MotionHost::dir("XDG_STATE_HOME", "/.local/state") + "/carrying"; return p; }
void mark(bool up) {
    if (!up) { unlink(marker().c_str()); return; }
    if (const int f = open(marker().c_str(), O_CREAT | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0600); f >= 0) close(f);
}

std::optional<bool> g_invisible;           // what cursor:invisible was before we hid the pointer
void hidePointer(bool hide) {
    if (hide == g_invisible.has_value()) return;
    static auto VALUE = CConfigValue<Config::BOOL>("cursor:invisible");
    if (hide) { g_invisible = *VALUE; *VALUE.ptr() = true; }
    else { *VALUE.ptr() = *g_invisible; g_invisible.reset(); }
    g_pHyprRenderer->ensureCursorRenderingMode();
}

Config::CGradientValueData accent() {      // the theme's own border colours
    static auto VALUE = CConfigValue<Config::IComplexConfigValue>("general:col.active_border");
    const auto* g = dynamic_cast<Config::CGradientValueData*>(VALUE.ptr());
    return g && !g->m_colors.empty() ? *g : Config::CGradientValueData(CHyprColor(1, 1, 1, 1));
}

Rect rect(const CBox& b) { return {b.x, b.y, b.w, b.h}; }
CBox box(const Rect& r) { return {r.x, r.y, r.w, r.h}; }
CBox mixed(const CBox& a, const CBox& b, double t) { return {a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.w + (b.w - a.w) * t, a.h + (b.h - a.h) * t}; }

// A lit edge with a soft shadow outside it. A dark window on a dark desktop disappears without one.
constexpr double PAD = 20, EDGE = 2, CORNER = 7;
SP<ITexture> frameTexture(int w, int h, double S, const CHyprColor& c) {
    std::vector<uint8_t> px((size_t)w * h * 4);
    const double pad = PAD * S, r = CORNER * S, hw = w / 2.0 - pad, hh = h / 2.0 - pad;
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x) {
            const double qx = std::abs(x + .5 - w / 2.0) - hw + r, qy = std::abs(y + .5 - h / 2.0) - hh + r;
            const double d = std::hypot(std::max(qx, 0.0), std::max(qy, 0.0)) + std::min(std::max(qx, qy), 0.0) - r;  // distance to the tile's edge
            const double line = std::clamp(.5 + d + .75 * S, 0.0, 1.0) * std::clamp(.5 + EDGE * S - d, 0.0, 1.0);
            const double dark = d > 0 ? .5 * std::pow(std::clamp(1 - d / pad, 0.0, 1.0), 2) : 0;
            const double a = line + dark * (1 - line);
            uint8_t*     p = &px[((size_t)y * w + x) * 4];
            p[0] = c.b * line * 255; p[1] = c.g * line * 255; p[2] = c.r * line * 255; p[3] = a * 255;
        }
    return g_pHyprRenderer->createTexture(DRM_FORMAT_ARGB8888, px.data(), w * 4, Vector2D(w, h));
}
SP<ITexture> whiteTexture() {
    static std::vector<uint8_t> px(4 * 4 * 4, 255);
    return g_pHyprRenderer->createTexture(DRM_FORMAT_ARGB8888, px.data(), 16, Vector2D(4, 4));
}

// Where the tile would land if you let go now, or nothing when this layout cannot say.
// These are the rules in DwindleAlgorithm.cpp's addTarget, for a window that is being dragged.
std::optional<CBox> landing(const PHLWINDOW& w) {
    const auto mon = w->m_monitor.lock();
    const auto ws  = w->m_workspace;
    if (!ws || !mon || !ws->space() || !ws->space()->algorithm()) return {};
    auto* dwindle = dynamic_cast<Layout::Tiled::CDwindleAlgorithm*>(ws->space()->algorithm()->tiledAlgo().get());
    if (!dwindle) return {};
    static auto ACTIVE = CConfigValue<Config::INTEGER>("dwindle:use_active_for_splits"), SMART = CConfigValue<Config::INTEGER>("dwindle:smart_split"),
                PRECISE = CConfigValue<Config::INTEGER>("dwindle:precise_mouse_move"), GROUP = CConfigValue<Config::INTEGER>("group:drag_into_group");
    static auto WIDER = CConfigValue<Config::FLOAT>("dwindle:split_width_multiplier");
    const auto  hand = g_pInputManager->getMouseCoordsInternal();
    const auto  gap  = [](CBox b) { return b.expand(-6); };

    const auto over = Desktop::viewState()->hitTest().windowAt(hand, Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS | Desktop::View::ALLOW_FLOATING, w);
    if (over && over->grouping().group() && *GROUP == 1 && w->grouping().canBeGroupedInto(over->grouping().group())) return gap(over->getWindowMainSurfaceBox());

    std::optional<CBox> best; double far = 0; bool any = false;
    for (const auto& o : Desktop::windowState()->windows()) {
        if (!o || o == w || o->m_workspace != ws || o->isFloating() || !o->mapped() || o->isHidden()) continue;
        const auto node = dwindle->getNodeFromWindow(o);
        if (!node) continue;
        any = true;
        const CBox&  b = node->box;
        const double d = std::pow(std::max({b.x - hand.x, hand.x - b.x - b.w, 0.0}), 2) + std::pow(std::max({b.y - hand.y, hand.y - b.y - b.h, 0.0}), 2);
        if (!best || d < far) { best = b; far = d; }
    }
    if (!any) return gap(ws->space()->workArea());
    if (!*ACTIVE && far > 400) return {};  // out over nothing: Hyprland falls back to whichever window is first
    const CBox b = *best;
    bool       across = b.w > b.h * *WIDER, first;
    if (*SMART || *PRECISE) {
        const double dx = hand.x - b.x - b.w / 2, dy = hand.y - b.y - b.h / 2;
        across = std::abs(dy / dx) < b.h / b.w;
        first  = across ? dx <= 0 : dy <= 0;
    } else
        first = across ? hand.x < b.x + b.w / 2 : hand.y < b.y + b.h / 2;
    return gap(across ? CBox{b.x + (first ? 0 : b.w / 2), b.y, b.w / 2, b.h} : CBox{b.x, b.y + (first ? 0 : b.h / 2), b.w, b.h / 2});
}

class CCarry;
std::vector<CCarry*> g_carries;            // owned by their windows

// How smooth the last carry was, for `pinch status`: frames drawn, frames that came late, the longest gap, and the
// furthest the tile was drawn from where the hand really was.
struct Pace { int moves = 0, frames = 0, late = 0; double busy = 0, worst = 0, off = 0; std::map<std::string, Clock::time_point> last; } g_pace;

class CCarry : public IWindowTransformer {
  public:
    CCarry(PHLWINDOW w, CBox from) : m_w(w), m_from(from), m_host(PINCH_DIR), m_last(Clock::now()) {
        const auto h = g_pInputManager->getMouseCoordsInternal();
        const double f[4] = {from.x, from.y, from.w, from.h};
        m_motion = g_set.motion; m_size = g_set.size;
        m_ok = m_host.begin(m_motion, m_size, f, h.x, h.y, g_set.all);
        if (!m_ok) complain(m_motion + ": " + m_host.error);
        shape(0);
        g_carries.push_back(this);
    }
    ~CCarry() override {                   // also how a carry ends when its window closes under it
        std::erase(g_carries, this);
        if (g_pHyprRenderer && g_pCompositor && !g_pCompositor->m_isShuttingDown) {      // nobody else knows we drew out here
            g_pHyprRenderer->damageBox(m_bounds); if (m_glow > 0) g_pHyprRenderer->damageBox(m_light.copy().expand(4));
        }
        if (g_carries.empty()) { mark(false); if (g_pCompositor && !g_pCompositor->m_isShuttingDown) hidePointer(false); }
    }

    void grab(const CBox& from) { m_from = from; m_held = true; m_warp = false; }   // caught again while it was still landing
    void drop() {
        if (!m_held) return;
        m_held = false; m_warp = true; m_dropped = m_u;
        if (m_u >= 1) m_landing = true;    // let go early and the pick-up simply runs backwards
    }

    void finish() { m_over = true; }
    bool over() const { return m_over; }
    bool held() const { return m_held; }
    PHLWINDOW window() const { return m_w.lock(); }
    std::string aim() const {              // for the tests: where this would land
        const auto w = m_w.lock(); const auto b = w && m_held ? landing(w) : std::nullopt;
        return b ? std::format("[{:.0f},{:.0f},{:.0f},{:.0f}]", b->x, b->y, b->w, b->h) : "null";
    }

    std::string drawn() const {            // for the tests: the hand, then the middles of the tile's top and bottom edges
        const P2 t = place(m_shape, .5, 0), b = place(m_shape, .5, 1);
        return std::format("[{:.0f},{:.0f},{:.0f},{:.0f},{:.0f},{:.0f}]", m_hand.x, m_hand.y, t.x, t.y, b.x, b.y);
    }

    void pace(const PHLMONITOR& m) const {
        if (!m_held || m_u < 1 || m_bounds.intersection(m->logicalBox()).empty()) { g_pace.last.erase(m->m_name); return; }
        const auto now = Clock::now();
        if (const auto it = g_pace.last.find(m->m_name); it != g_pace.last.end()) {
            const double gap = std::chrono::duration<double, std::milli>(now - it->second).count();
            ++g_pace.frames; g_pace.worst = std::max(g_pace.worst, gap);
            if (gap > 1500 / std::max(1.F, m->m_refreshRate)) ++g_pace.late;
        }
        g_pace.last[m->m_name] = now; const double off = m_hand.distance(g_pInputManager->getMouseCoordsInternal()); g_pace.off = std::max(g_pace.off, off);
    }

    // Places the tile for this moment. `drawing` is the last chance before a frame: Hyprland's own tick may already have
    // run, and then read a whole frame's worth of mouse, and it will not run twice in a millisecond. Left at that, one
    // frame in ten shows the tile a full frame behind the hand.
    void tick(bool drawing) {
        const auto w = m_w.lock();
        if (!w || m_over) return;
        const auto   now = Clock::now();
        if (drawing ? m_warp || m_hand == g_pInputManager->getMouseCoordsInternal() && now - m_last < std::chrono::milliseconds(1)
                    : !m_warp && now - m_last < std::chrono::milliseconds(4)) { Animation::mgr()->requestTick(); return; }   // ticks come every millisecond; frames do not
        ++g_pace.moves;
        const double dt  = std::chrono::duration<double>(now - m_last).count() / g_set.slow;
        m_last = now;
        if (!w->mapped()) { m_over = true; return; }
        if (m_warp) { m_warp = false; if (const auto t = w->layoutTarget()) t->warpPositionSize(); }   // the zoop is the only motion
        const double step = dt * 1000 / g_set.ms;
        m_u = std::clamp(m_u + (m_held ? step : -step), 0.0, 1.0);
        if (m_held && m_u >= 1) m_landing = false;
        const CBox was = m_bounds;
        shape(dt);
        lightUp(w, dt);
        if (!m_held && m_u <= 0) m_over = true;
        g_pHyprRenderer->damageBox(was); g_pHyprRenderer->damageBox(m_bounds);
        if (m_over) g_pHyprRenderer->damageWindow(w, true);
        Animation::mgr()->requestTick();
        g_pace.busy += std::chrono::duration<double, std::milli>(Clock::now() - now).count();
    }

    // ---- drawing ----
    int  priority() const override { return 5; }
    bool active() const override { return !m_over && !m_w.expired(); }
    CBox transformedExtents(const CBox& b) const override {     // b is the whole window in some monitor's coordinates
        const auto w = m_w.lock();
        return w ? whole(m_bounds.copy().translate(b.pos() - w->getFullWindowBoundingBox().pos())) : b;
    }
    // How much of the window has to be drawn at full size first. Once it is tiny its border and shadow are not shown.
    CBox sourceBoxForOutput(const CBox&, const CBox& in) const override {
        const auto w = m_w.lock();
        if (!w || m_small < 1) return in;
        const CBox F = w->getWindowMainSurfaceBox();
        return whole(steady(F.copy().translate(in.pos() - w->getFullWindowBoundingBox().pos()), 5, F.size()));
    }
    CBox transformBoxForDamage(const CBox&) const override { return m_bounds; }

    SWindowTransformBuffer transform(CRenderContext& ctx, const SWindowTransformBuffer& in, const SWindowTransformContext& c) override {
        const auto w = m_w.lock();
        if (!w || c.standalone || c.renderingSnapshot || !c.monitor || !in.framebuffer || !in.framebuffer->getTexture()) return in;
        const double   S   = c.monitor->m_scale;
        const Vector2D mon = c.monitor->m_position;
        const CBox     canvas = pixelBoxForLogical(c.outputBox.copy().expand(1 / S), S);
        if (canvas.empty() || in.box.empty()) return in;
        const auto out = g_pHyprRenderer->getWorkBuffer(ctx, canvas.size());
        if (!out) return {.framebuffer = in.framebuffer, .box = in.box, .success = false};
        GL::CFramebufferBindingGuard bindings{g_pHyprRenderer->glBackend()};
        auto state = ctx.saveDrawState();
        g_pHyprRenderer->bindFB(ctx, out);
        ctx.m_data.damage = CRegion{CBox{0, 0, canvas.w, canvas.h}};
        ctx.m_data.fbSize = canvas.size();
        g_pHyprRenderer->setProjectionType(ctx, RPT_EXPORT);
        g_pHyprRenderer->draw(ctx, CClearPassElement::SClearData{CHyprColor(0, 0, 0, 0)});

        const CBox F    = w->getWindowMainSurfaceBox();
        const CBox whole{0, 0, canvas.w, canvas.h};
        const auto to   = [&](P2 p) { return P2{((p.x - mon.x) * S - canvas.x) / canvas.w, ((p.y - mon.y) * S - canvas.y) / canvas.h}; };
        const auto tex  = [&](double u, double v) { return P2{((F.x + u * F.w - mon.x) * S - in.box.x) / in.box.w, ((F.y + v * F.h - mon.y) * S - in.box.y) / in.box.h}; };
        const auto draw = [&](const SP<ITexture>& t, const std::vector<Vert>& m, double a) {
            std::vector<SMeshRenderVertex> v; v.reserve(m.size());
            for (const auto& p : m) v.push_back({p.x, p.y, p.u, p.v});
            GL::g_pHyprOpenGL->renderTextureMesh(ctx, t, whole, v, {.damage = &ctx.m_data.damage, .a = (float)a, .allowDim = false});
        };
        const double fade = m_shape.fade, k = 1 - m_small;       // the shadow and border outside the window let go as it shrinks
        const double cw = tiny().x, ch = tiny().y;
        const auto   content = mesh(m_shape, -m_ext[0] * k, -m_ext[1] * k, 1 + m_ext[2] * k, 1 + m_ext[3] * k, m_small * CORNER / cw, m_small * CORNER / ch, to, tex);

        const auto t = in.framebuffer->getTexture();
        if (m_small > 0) {                 // ten times smaller: without mipmaps the text boils as it moves
            t->bind(); glGenerateMipmap(GL_TEXTURE_2D); t->unbind();
            t->minFilter = GL_LINEAR_MIPMAP_LINEAR;
        }
        draw(t, content, fade);
        t->minFilter = GL_LINEAR;
        if (m_shape.glow > 0) {
            if (!m_white) m_white = whiteTexture();
            draw(m_white, mesh(m_shape, 0, 0, 1, 1, 0, 0, to, [](double, double) { return P2{.5, .5}; }), m_shape.glow * fade);
        }
        if (const double rim = m_shape.rim.value_or(m_small); rim > 0) {
            const int pw = std::lround((cw + 2 * PAD) * S), ph = std::lround((ch + 2 * PAD) * S);
            auto&     frame = m_frames[{pw, ph}];           // one for each screen's scale, so crossing between them does not rebuild it every frame
            if (!frame) frame = frameTexture(pw, ph, S, accent().m_colors.front());
            const double du = PAD / cw, dv = PAD / ch;
            draw(frame, mesh(m_shape, -du, -dv, 1 + du, 1 + dv, 0, 0, to, [&](double u, double v) { return P2{(u + du) / (1 + 2 * du), (v + dv) / (1 + 2 * dv)}; }), rim * fade);
        }
        if (m_shape.pin > 0) {
            CBox p{(m_hand.x - 3 - mon.x) * S - canvas.x, (m_hand.y - 3 - mon.y) * S - canvas.y, 6 * S, 6 * S};
            auto col = accent().m_colors.front(); col.a = m_shape.pin * fade;
            GL::g_pHyprOpenGL->renderRect(ctx, p, col, {.round = (int)std::lround(3 * S)});
        }
        return {.framebuffer = out, .box = canvas};
    }

    // Under the carried tile and over everything else on that screen.
    void drawLight(CRenderContext& ctx, const PHLMONITOR& mon) {
        if (m_glow <= 0.01 || !mon) return;
        CBox b = m_light.copy().translate(-mon->m_position).scale(mon->m_scale).round();
        static auto ROUND = CConfigValue<Config::INTEGER>("decoration:rounding"); static auto POWER = CConfigValue<Config::FLOAT>("decoration:rounding_power");
        const auto  g = accent();
        CRectPassElement::SRectData r;
        r.box = b; r.color = g.m_colors.front(); r.color.a = .16 * m_glow; r.round = std::lround(*ROUND * mon->m_scale); r.roundingPower = *POWER;
        ctx.m_pass.add(makeUnique<CRectPassElement>(r));
        CBorderPassElement::SBorderData e;
        e.box = b; e.grad1 = g; e.a = m_glow; e.round = r.round; e.roundingPower = *POWER; e.borderSize = std::max(1L, std::lround(2 * mon->m_scale));
        ctx.m_pass.add(makeUnique<CBorderPassElement>(e));
    }

  private:
    // Hyprland draws us through buffers it reuses only when their size is exactly the same, and it keeps eight. A box that
    // is a pixel wider or narrower every frame has it allocating all the time, which shows up as late frames. So: a box on
    // a coarse grid, with room to move inside it, whose size stays put. 20 and 5 are whole pixels at the usual scales.
    static CBox steady(const CBox& b, double grid, const Vector2D& atLeast) {
        const auto side = [&](double v) { return (std::ceil(v / grid) + 1) * grid; };
        return {std::floor(b.x / grid) * grid, std::floor(b.y / grid) * grid, side(std::max(b.w, atLeast.x)), side(std::max(b.h, atLeast.y))};
    }
    static CBox whole(CBox b) {            // 320.0000001 would round up to a pixel more
        for (double* v : {&b.x, &b.y, &b.w, &b.h}) if (std::abs(*v - std::round(*v)) < 1e-3) *v = std::round(*v);
        return b;
    }
    P2 tiny() const { const double l = std::max(m_first.w, m_first.h); return {std::max(12.0, m_first.w * m_size / l), std::max(12.0, m_first.h * m_size / l)}; }

    void shape(double dt) {
        const auto w = m_w.lock();
        if (!w) return;
        m_hand = g_pInputManager->getMouseCoordsInternal();
        const CBox F = w->getWindowMainSurfaceBox(), A = w->getFullWindowBoundingBox();
        if (F.w < 1 || F.h < 1) { m_over = true; return; }
        CBox full = m_held ? m_from : F;
        if (!m_held && !m_landing && m_dropped > 0) full = mixed(m_from, F, 1 - m_u / m_dropped);
        const double f[4] = {full.x, full.y, full.w, full.h};
        if (m_ok && !m_host.step(m_u, m_landing, dt, f, m_hand.x, m_hand.y, m_shape)) { m_ok = false; complain(m_motion + ": " + m_host.error); }
        if (!m_ok) {                       // a broken motion must not cost you the drag: shrink plainly instead
            const P2     t = tiny();
            const double q = m_landing ? std::pow(m_u, 4) : 1 - std::pow(1 - m_u, 4);
            const CBox   b = mixed(full, CBox{m_hand.x - t.x / 2, m_hand.y - t.y / 2, t.x, t.y}, q);
            m_shape = Shape{2, 2, {b.x, b.y, b.x + b.w, b.y, b.x, b.y + b.h, b.x + b.w, b.y + b.h}};
        }
        m_ext[0] = std::max(0.0, (F.x - A.x) / F.w); m_ext[1] = std::max(0.0, (F.y - A.y) / F.h);
        m_ext[2] = std::max(0.0, (A.x + A.w - F.x - F.w) / F.w); m_ext[3] = std::max(0.0, (A.y + A.h - F.y - F.h) / F.h);
        const P2 t = tiny();
        m_small = std::clamp(1 - (std::sqrt(area(m_shape) / (t.x * t.y)) - 1) / 3, 0.0, 1.0) * std::min(1.0, m_u * 4);
        const double l = std::max(m_ext[0] * (1 - m_small), m_small > 0 ? PAD / t.x : 0), u = std::max(m_ext[1] * (1 - m_small), m_small > 0 ? PAD / t.y : 0);
        const double r = std::max(m_ext[2] * (1 - m_small), m_small > 0 ? PAD / t.x : 0), b = std::max(m_ext[3] * (1 - m_small), m_small > 0 ? PAD / t.y : 0);
        const CBox tight = box(bounds(m_shape, -l, -u, 1 + r, 1 + b, 6));
        if (m_held && m_u >= 1) m_room = {std::max(m_room.x, tight.w), std::max(m_room.y, tight.h)};      // as it swings its outline grows and shrinks; the room does not
        else m_room = {};
        m_bounds = steady(tight, std::max(tight.w, tight.h) > 600 ? 100 : 20, m_room);
    }

    void lightUp(const PHLWINDOW& w, double dt) {
        const auto   want = m_held && g_set.light ? landing(w) : std::nullopt;
        const double near = 1 - std::exp(-dt / .045);
        const CBox   was = m_light; const double glow = m_glow;
        if (want) m_light = m_glow <= 0.01 ? *want : mixed(m_light, *want, near);
        m_glow += ((want ? 1.0 : 0.0) - m_glow) * near;
        if (!want && m_glow < .01) m_glow = 0;
        const auto moved = [](const CBox& a, const CBox& b) { return std::abs(a.x - b.x) + std::abs(a.y - b.y) + std::abs(a.w - b.w) + std::abs(a.h - b.h) > .1; };
        if (want && !moved(m_light, *want)) m_light = *want;
        if (want && m_glow > .995) m_glow = 1;
        if (std::abs(glow - m_glow) > 1e-4 || moved(was, m_light)) {   // this can be half a screen under blur
            g_pHyprRenderer->damageBox(was.copy().expand(4)); g_pHyprRenderer->damageBox(m_light.copy().expand(4));
        }
    }

    PHLWINDOWREF      m_w;
    CBox              m_from, m_first = m_from, m_bounds, m_light;
    MotionHost        m_host;
    Clock::time_point m_last;
    std::string       m_motion;
    Shape             m_shape;
    Vector2D          m_hand, m_room;
    SP<ITexture>      m_white;
    std::map<std::pair<int, int>, SP<ITexture>> m_frames;
    double            m_size = 215, m_u = 0, m_dropped = 0, m_small = 0, m_glow = 0, m_ext[4] = {};
    bool              m_ok = false, m_held = true, m_landing = false, m_warp = false, m_over = false;
};

// ---- when a drag starts and stops ----
struct { PHLWINDOWREF w; CBox box; } g_pressed;   // the tile under the pointer when the button went down, before the drag moved it

void began() {
    const auto& drag = g_layoutManager->dragController();
    if (!g_set.on || drag->mode() != MBIND_MOVE || !drag->draggingTiled() || !drag->target()) return;
    const auto w = drag->target()->window();
    if (!w || !w->mapped()) return;
    const CBox from = g_pressed.w.lock() == w ? g_pressed.box : w->getWindowMainSurfaceBox();
    if (from.w < 1 || from.h < 1) return;
    for (auto* c : g_carries) if (c->window() == w) { if (!c->held()) c->grab(from); hidePointer(true); return; }
    mark(true);
    if (g_carries.empty()) g_pace = {};
    w->effects().transformers()->emplace<CCarry>(w, from);
    hidePointer(true);
    Animation::mgr()->requestTick();
}

void ended() {
    hidePointer(false);
    for (auto* c : g_carries) c->drop();
    Animation::mgr()->requestTick();
}

void ticked() {
    if (g_carries.empty()) return;
    const auto all = g_carries;
    for (auto* c : all) c->tick(false);
    std::vector<PHLWINDOW> done;
    for (auto* c : all) if (c->over()) if (const auto w = c->window()) done.push_back(w);
    for (const auto& w : done) w->effects().transformers()->removeInactive();   // frees the carry
}

Hyprutils::Signal::CHyprSignalListener g_listen[6];
SP<IPC::Socket1::SCommand>             g_command;
}

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    g_handle = handle;
    if (std::string(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash()) throw std::runtime_error("[pinch] built for another Hyprland; run bin/pinch build");
    readSettings();
    g_listen[0] = Event::bus()->m_events.input.mouse.button.listen([](const IPointer::SButtonEvent& e, Event::SCallbackInfo&) {
        if (e.state != WL_POINTER_BUTTON_STATE_PRESSED || !g_set.on) return;
        const auto w = Desktop::viewState()->hitTest().windowAt(g_pInputManager->getMouseCoordsInternal(), Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS | Desktop::View::ALLOW_FLOATING);
        g_pressed = {w, w ? w->getWindowMainSurfaceBox() : CBox{}};
    });
    // Hyprland has no signal for "a drag began", but it always changes the cursor to a closed hand when one does.
    g_listen[1] = Pointer::Cursor::overrideController->m_events.overrideChanged.listen([](const std::string& s) { if (s == "grabbing") began(); });
    g_listen[2] = g_layoutManager->dragController()->m_events.motion.listen([] { began(); });   // with binds:drag_threshold it begins here
    g_listen[3] = g_layoutManager->dragController()->m_events.ended.listen([] { ended(); });
    g_listen[4] = Event::bus()->m_events.tick.listen([] { ticked(); });
    g_listen[5] = Event::bus()->m_events.render.stage.listen([](const Event::SRenderStageEvent& e) {
        if (e.stage == RENDER_PRE && e.monitor) for (auto* c : g_carries) { c->tick(true); c->pace(e.monitor); }
        if (e.stage != RENDER_PRE_WINDOW || g_carries.empty() || !e.context) return;
        auto& ctx = e.context->get();
        const auto w = ctx.m_data.currentWindow.lock();
        for (auto* c : g_carries) if (w && c->window() == w) c->drawLight(ctx, e.monitor);
    });
    g_command = HyprlandAPI::registerHyprCtlCommand(handle, {.name = "pinch", .match = IPC::Socket1::COMMAND_MATCH_PREFIX, .handler = [](const IPC::Socket1::SRequest& r) -> IPC::Socket1::SResponse {
        if (std::string(r.command).ends_with("reload")) { readSettings(); g_error.clear(); }
        std::string why; for (const char c : g_error) if (c == '"' || c == '\\') { why += '\\'; why += c; } else why += (unsigned char)c < 32 ? ' ' : c;
        return {"{\"on\":" + std::string(g_set.on ? "true" : "false") + ",\"motion\":\"" + g_set.motion + "\",\"carrying\":" + std::to_string(g_carries.size()) + ",\"landing\":" + (g_carries.empty() ? "null" : g_carries.back()->aim()) + ",\"build\":\"" PINCH_BUILD "\",\"drawn\":" + (g_carries.empty() || g_carries.back()->over() ? "null" : g_carries.back()->drawn()) + std::format(",\"pace\":{{\"moves\":{},\"frames\":{},\"late\":{},\"worst_ms\":{:.1f},\"busy_ms\":{:.1f},\"off_px\":{:.1f}}}", g_pace.moves, g_pace.frames, g_pace.late, g_pace.worst, g_pace.busy, g_pace.off) + ",\"error\":\"" + why + "\"}"};
    }});
    return {"pinch", "Dragged tiles shrink into your hand", "Parker Brown", "0.1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    for (auto& l : g_listen) l.reset();
    hidePointer(false);
    // Every carry has to be gone before this code is.
    const auto all = g_carries;
    std::vector<PHLWINDOW> held;
    for (auto* c : all) { c->finish(); if (const auto w = c->window()) held.push_back(w); }
    for (const auto& w : held) { w->effects().transformers()->removeInactive(); g_pHyprRenderer->damageWindow(w, true); }
    mark(false);
    if (g_command) HyprlandAPI::unregisterHyprCtlCommand(g_handle, g_command);
    g_command.reset();
}

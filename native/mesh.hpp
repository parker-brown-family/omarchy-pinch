// Turns a motion's grid of points into triangles. No Hyprland in here, so tests/mesh.cpp can run it alone.
#pragma once
#include "lua_host.hpp"
#include <cmath>

struct P2 { double x, y; };
struct Vert { float x, y, u, v; };
struct Rect { double x, y, w, h; };

inline P2 grid(const Shape& s, int i, int j) { const size_t k = ((size_t)j * s.cols + i) * 2; return {s.pts[k], s.pts[k + 1]}; }

// Where the window's own point (u, v) is drawn. 0..1 is the window; beyond that is its border and shadow,
// carried along in a straight line from the nearest edge.
inline P2 place(const Shape& s, double u, double v) {
    const double gx = u * (s.cols - 1), gy = v * (s.rows - 1);
    const int    i = std::clamp((int)std::floor(gx), 0, s.cols - 2), j = std::clamp((int)std::floor(gy), 0, s.rows - 2);
    const double a = gx - i, b = gy - j;
    const P2     p = grid(s, i, j), q = grid(s, i + 1, j), r = grid(s, i, j + 1), t = grid(s, i + 1, j + 1);
    return {(p.x * (1 - a) + q.x * a) * (1 - b) + (r.x * (1 - a) + t.x * a) * b, (p.y * (1 - a) + q.y * a) * (1 - b) + (r.y * (1 - a) + t.y * a) * b};
}

inline double area(const Shape& s) {
    double sum = 0;
    for (int j = 0; j + 1 < s.rows; ++j)
        for (int i = 0; i + 1 < s.cols; ++i) {
            const P2 a = grid(s, i, j), b = grid(s, i + 1, j), c = grid(s, i + 1, j + 1), d = grid(s, i, j + 1);
            sum += std::abs((c.x - a.x) * (d.y - b.y) - (d.x - b.x) * (c.y - a.y)) / 2;
        }
    return sum;
}

// The part of the window from (l, t) to (r, b), with corners cut round by cx across and cy down, all as
// fractions of the window. `to` maps a drawn point into the target, `tex` maps (u, v) into the texture.
template <typename To, typename Tex>
std::vector<Vert> mesh(const Shape& s, double l, double t, double r, double b, double cx, double cy, To&& to, Tex&& tex) {
    std::vector<double> vs{t, b};
    for (int j = 0; j < s.rows; ++j) if (const double v = (double)j / (s.rows - 1); v > t && v < b) vs.push_back(v);
    constexpr int ARC = 6;
    if (cx > 0 && cy > 0)
        for (int k = 1; k <= ARC; ++k) { const double d = cy * (1 - std::cos(k * M_PI_2 / ARC)); vs.push_back(t + d); vs.push_back(b - d); }
    std::ranges::sort(vs);
    vs.erase(std::unique(vs.begin(), vs.end(), [](double x, double y) { return y - x < 1e-6; }), vs.end());
    std::vector<double> us{0, 1};
    for (int i = 1; i + 1 < s.cols; ++i) us.push_back((double)i / (s.cols - 1));
    if (l < 0) us.push_back(-1);           // the strip outside the window, then the strip on the far side
    if (r > 1) us.push_back(2);
    std::ranges::sort(us);
    const auto inset = [&](double v) {     // how far the round corner pulls this row in
        const double d = std::min(v - t, b - v);
        return cx > 0 && cy > 0 && d < cy ? cx * (1 - std::sqrt(std::max(0.0, 1 - std::pow(1 - d / cy, 2)))) : 0.0;
    };
    std::vector<Vert> out;
    out.reserve(vs.size() * us.size() * 6);
    const auto vert = [&](double v, double in, double u) {
        const double k = std::clamp(u < 0 ? l : u > 1 ? r : u, l + in, r - in);
        const P2 p = to(place(s, k, v)), q = tex(k, v);
        return Vert{(float)p.x, (float)p.y, (float)q.x, (float)q.y};
    };
    for (size_t j = 0; j + 1 < vs.size(); ++j) {
        const double i0 = inset(vs[j]), i1 = inset(vs[j + 1]);
        for (size_t i = 0; i + 1 < us.size(); ++i) {
            const Vert a = vert(vs[j], i0, us[i]), c = vert(vs[j], i0, us[i + 1]), d = vert(vs[j + 1], i1, us[i]), e = vert(vs[j + 1], i1, us[i + 1]);
            for (const auto& x : {a, d, c, c, d, e}) out.push_back(x);
        }
    }
    return out;
}

// Everything the shape can touch, with `pad` pixels of room.
inline Rect bounds(const Shape& s, double l, double t, double r, double b, double pad) {
    double x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
    const auto add = [&](P2 p) { x0 = std::min(x0, p.x); y0 = std::min(y0, p.y); x1 = std::max(x1, p.x); y1 = std::max(y1, p.y); };
    for (int j = 0; j < s.rows; ++j)
        for (int i = 0; i < s.cols; ++i) {
            const double u = (double)i / (s.cols - 1), v = (double)j / (s.rows - 1);
            add(place(s, i == 0 ? l : i == s.cols - 1 ? r : u, j == 0 ? t : j == s.rows - 1 ? b : v));
        }
    return {x0 - pad, y0 - pad, x1 - x0 + 2 * pad, y1 - y0 + 2 * pad};
}

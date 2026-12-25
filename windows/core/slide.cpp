#include "core/slide.hpp"
#include <cmath>

namespace glow {
std::vector<bool> topTaken(std::span<const Rect> screens, std::span<const Rect> work, std::span<const WindowInfo> windows) {
    std::vector<bool> taken(screens.size()), done(screens.size());
    for (const WindowInfo& w : windows) {
        // Dialogs, menus and pinned windows lie over the window the person works in.
        if (w.shell || w.clickThrough || w.owned || w.tool || w.topmost || w.frame.w < 64 || w.frame.h < 32) continue;
        for (std::size_t i = 0; i < screens.size(); ++i) {
            const Rect part = intersect(w.frame,screens[i]);
            const Rect area = i < work.size() ? work[i] : screens[i];
            if (done[i] || part.empty()) continue;
            if (w.desktop) { done[i] = true; continue; }
            if (std::abs(w.frame.y-area.y) <= 4 && part.w > area.w*.85) taken[i] = done[i] = true;
            // A small window in the middle does not free the tabs of the maximized one behind it, but a
            // large one hides them.
            else if (std::int64_t(part.w)*part.h*2 >= std::int64_t(area.w)*area.h) done[i] = true;
        }
    }
    return taken;
}

Slide::Slide(double depth, const Rect& work, double scale)
    : travel_(std::max(0.,std::round(depth*.92-15*scale))), top_(work.y),
      reach_(std::min(int(travel_*5),work.h/2)) {
    // Squeezed by a fifth, on a low display with a large scale more. On a tiny one the way is shorter.
    travel_ = std::min(travel_,reach_*.4);
}
double Slide::source(double y, double up) const {
    const double at = y-top_;
    return at < 0 || at >= reach_ ? y : top_+up+at*(reach_-up)/reach_;
}
void Slide::draw(std::span<Pixel> out, std::span<const PanelCanvas> panels, std::size_t index,
                 std::span<const Image> pictures, double up) {
    const Rect r = panels[index].rect;
    row_.resize(std::size_t(r.w)*4);
    for (int y = 0; y < r.h; ++y) {
        Pixel* line = &out[std::size_t(y)*std::size_t(r.w)];
        if (r.y+y >= bottom()) {
            std::copy_n(&pictures[index].at(0,y),std::size_t(r.w)*std::size_t(r.h-y),line);
            return;
        }
        std::fill(row_.begin(),row_.end(),std::uint16_t(0));
        const double from = source(r.y+y+.5,up)-.5;
        const int first = int(std::floor(from));
        const unsigned second = unsigned(std::lround((from-first)*256));
        for (int n = 0; n < 2; ++n) {
            const unsigned k = n ? second : 256-second;
            if (!k) continue;
            // At the sides the lower rows come from the side windows.
            for (std::size_t p = 0; p < panels.size() && p < pictures.size(); ++p) {
                const Rect part = intersect({r.x,first+n,r.w,1},panels[p].rect);
                if (part.empty() || !panels[p].edge || pictures[p].px.empty()) continue;
                const Pixel* in = &pictures[p].at(part.x-panels[p].rect.x,part.y-panels[p].rect.y);
                std::uint16_t* q = &row_[std::size_t(part.x-r.x)*4];
                for (int x = 0; x < part.w; ++x, ++in, q += 4) {
                    q[0] = std::uint16_t(q[0]+in->b*k); q[1] = std::uint16_t(q[1]+in->g*k);
                    q[2] = std::uint16_t(q[2]+in->r*k); q[3] = std::uint16_t(q[3]+in->a*k);
                }
            }
        }
        const std::uint16_t* q = row_.data();
        for (int x = 0; x < r.w; ++x, q += 4)
            line[x] = {std::uint8_t(q[0]>>8),std::uint8_t(q[1]>>8),std::uint8_t(q[2]>>8),std::uint8_t(q[3]>>8)};
    }
}
}

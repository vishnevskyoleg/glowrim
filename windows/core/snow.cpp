#include "core/snow.hpp"
#include <cmath>
#include <stdexcept>

namespace glow {
Snow::Snow(int w, int h, double dpi, int index, int level, bool eco, const Image& atlas)
    : w_(w), h_(h), maxAlpha_(level == 0 ? 61 : 255), atlas_(atlas) {
    if (atlas.w != 192 || atlas.h != 192 || dpi <= 0 || level < 0 || level > 2)
        throw std::invalid_argument("snow field");
    constexpr double density[] = {44,115,230}, opacity[] = {.34,.74,.92};
    const double scale = dpi*std::clamp(h/dpi/1080,.7,1.34);
    const int count = std::clamp(int(std::lround(double(w)*h*density[level]/dpi/dpi/1e6)),6,520);
    // Most of each tile is transparent. Include the bilinear filter's
    // one-texel reach, clipped to the original [0,23) sampling domain.
    double extents[64]{};
    for (int tile = 0; tile < 64; ++tile) {
        for (int y = 0; y < 24; ++y) for (int x = 0; x < 24; ++x) {
            if (!atlas.at(tile%8*24+x,tile/8*24+y).a) continue;
            const double reach = std::max(std::abs(x-11.5),std::abs(y-11.5))+1;
            extents[tile] = std::max(extents[tile],std::min(11.5,reach));
        }
    }
    SplitMix rng(std::uint64_t(index)^0xF1A4E);
    for (int i = 0; i < count; ++i) {
        const double depth = rng.next();
        Flake f{};
        f.tile = int(depth*48+rng.next()*16);
        f.extent = extents[f.tile];
        f.size = scale*(.48+depth*.62)*(.72+rng.next()*.57);
        f.alpha = (.26+rng.next()*.44)*opacity[level];
        f.speed = (62+depth*177)*(.72+rng.next()*.56)*scale*.51;
        f.y = rng.next();
        f.phase = rng.next()*6.283;
        f.spin = .7+rng.next()*1.3;
        f.drift = rng.next()*.75-.375;
        f.x = rng.next();
        flakes_.push_back(f);
    }
    setEco(eco);
}

void Snow::setEco(bool eco) {
    eco_ = eco;
    // Reduce the capped population, including on large 1x displays. Retain each
    // particle's position, so unplugging never restarts the field.
    active_ = eco ? std::max<std::size_t>(6,(flakes_.size()*2+2)/5) : flakes_.size();
}

Rect Snow::draw(std::span<Pixel> pixels, double now) {
    if (pixels.size() != std::size_t(w_)*std::size_t(h_)) throw std::invalid_argument("snow surface");
    Rect changed = previous_ < 0 ? Rect{0,0,w_,h_} : Rect{};
    if (previous_ < 0) std::fill(pixels.begin(),pixels.end(),Pixel{});
    const double step = previous_ < 0 ? 0 : std::clamp(now-previous_,0.,.12);
    previous_ = now;
    time_ += step;
    const bool whole = !changed.empty();
    changes_.clear();
    // Clear only the previous footprints before compositing any new flakes.
    for (const auto& f : std::span(flakes_).first(drawn_)) {
        if (!whole) changes_.push_back(f.last);
        if (f.last.empty()) continue;
        changed = unite(changed,f.last);
        for (int y = f.last.y; y < f.last.bottom(); ++y)
            std::fill_n(pixels.data()+std::size_t(y)*w_+f.last.x,f.last.w,Pixel{});
    }
    const std::size_t before = drawn_;
    drawn_ = active_;
    const double wind = .72+.21*std::sin(time_*1.48)+.16*std::sin(time_*.63);
    for (std::size_t n = 0; n < active_; ++n) {
        Flake& f = flakes_[n];
        const double turn = f.phase+time_*f.spin, flutter = std::sin(turn);
        const double down = step*f.speed*(eco_ ? .35/.51 : 1.)*(1+.11*flutter), pad = std::ceil(20*f.size);
        const double width = w_+2*pad, height = h_+2*pad;
        f.y += down/height; f.y -= std::floor(f.y);
        const double gust = wind+.16*std::sin(time_*2.1+f.y*5)+.16*flutter+f.drift;
        f.x -= down*gust/width; f.x -= std::floor(f.x);
        const double x = f.x*width-pad, y = f.y*height-pad;
        const double angle = .47*flutter+.22*gust, size = f.size*(1+.09*flutter);
        const double cosine = std::cos(angle), sine = std::sin(angle);
        const double c = cosine/size, s = sine/size;
        // Project the nontransparent sample square onto the screen axes.
        const int radius = int(std::ceil(f.extent*size*(std::abs(cosine)+std::abs(sine))+.5));
        f.last = intersect({int(x)-radius,int(y)-radius,2*radius+1,2*radius+1},{0,0,w_,h_});
        if (f.last.empty()) continue;
        changed = unite(changed,f.last);
        // A flake moves a few pixels, so both places are one. Over the edge of the display they are two.
        if (!whole) {
            if (n < before && !intersect(changes_[n],f.last).empty()) changes_[n] = unite(changes_[n],f.last);
            else changes_.push_back(f.last);
        }
        const double alpha = f.alpha*(.82+.18*std::cos(turn*1.9));
        const int tx = (f.tile%8)*24, ty = (f.tile/8)*24;
        for (int j = f.last.y; j < f.last.bottom(); ++j) {
            double u = 11.5+c*(f.last.x+.5-x)+s*(j+.5-y);
            double v = 11.5-s*(f.last.x+.5-x)+c*(j+.5-y);
            for (int i = f.last.x; i < f.last.right(); ++i, u+=c, v-=s) {
                if (u < 0 || v < 0 || u >= 23 || v >= 23) continue;
                const Pixel* p = &atlas_.at(tx+int(u),ty+int(v));
                const double a = u-int(u), b = v-int(v);
                const double sample = (1-b)*((1-a)*p[0].a+a*p[1].a)+b*((1-a)*p[192].a+a*p[193].a);
                auto& out = pixels[std::size_t(j)*w_+i];
                if (sample == 0) continue;
                const auto white = std::uint8_t(std::min(maxAlpha_,int(out.a+(255-out.a)*alpha*sample/255+.5)));
                out = {white,std::uint8_t((white*239+127)/255),std::uint8_t((white*222+127)/255),white};
            }
        }
    }
    return changed;
}
}

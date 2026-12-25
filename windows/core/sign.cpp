#include "core/sign.hpp"
#include "models.inc"
#include <cmath>

namespace glow {
namespace {
const generated::SignInfo* find(int id) {
    for (const auto& s : generated::signs) if (s.id == id) return &s;
    return nullptr;
}
// Weights of a triangle filter: averages when the picture gets smaller, interpolates when it grows.
struct Tap { int first; std::vector<float> weight; };
std::vector<Tap> taps(int from, int to) {
    std::vector<Tap> out;
    const double step = double(from)/to, reach = std::max(1.,step);
    for (int i = 0; i < to; ++i) {
        const double c = (i+.5)*step-.5;
        Tap t{int(std::ceil(c-reach)),{}};
        double sum = 0;
        for (int n = t.first; n <= c+reach; ++n) sum += std::max(0.,1-std::abs(n-c)/reach);
        // Outside the picture everything is transparent, so that weight is lost.
        for (int n = t.first; n <= c+reach; ++n)
            t.weight.push_back(n < 0 || n >= from ? 0.f : float(std::max(0.,1-std::abs(n-c)/reach)/sum));
        out.push_back(std::move(t));
    }
    return out;
}
Image resize(const Image& in, int w, int h) { // premultiplied
    const auto across = taps(in.w,w), down = taps(in.h,h);
    std::vector<float> rows(std::size_t(w)*std::size_t(in.h)*4);
    for (int y = 0; y < in.h; ++y) for (int x = 0; x < w; ++x) {
        const Tap& t = across[std::size_t(x)];
        float* q = &rows[(std::size_t(y)*std::size_t(w)+std::size_t(x))*4];
        for (std::size_t n = 0; n < t.weight.size(); ++n) if (t.weight[n] > 0) {
            const Pixel p = in.at(t.first+int(n),y);
            const float k = t.weight[n];
            q[0] += k*p.b; q[1] += k*p.g; q[2] += k*p.r; q[3] += k*p.a;
        }
    }
    Image out(w,h);
    for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x) {
        const Tap& t = down[std::size_t(y)];
        float v[4]{};
        for (std::size_t n = 0; n < t.weight.size(); ++n) if (t.weight[n] > 0) {
            const float* p = &rows[(std::size_t(t.first+int(n))*std::size_t(w)+std::size_t(x))*4];
            for (int c = 0; c < 4; ++c) v[c] += t.weight[n]*p[c];
        }
        auto byte = [&](int c) { return std::uint8_t(std::clamp(v[c],0.f,std::min(v[3],255.f))+.5f); };
        out.at(x,y) = {byte(0),byte(1),byte(2),byte(3)};
    }
    return out;
}
}

int signResource(Sign style, bool russian) {
    switch (style) {
    case Sign::Marquee: return 800;
    case Sign::Neon: return 810;
    case Sign::Wire: return russian ? 830 : 820;
    case Sign::None: break;
    }
    return 0;
}

Rect signRect(const Layout& plan, const ScreenSpec& screen, const Look& look) {
    const auto* s = find(look.sign);
    if (!s || !screen.sign || !(look.edges & EdgeTop)) return {};
    const double k = screen.work.w*.26/s->signWidth; // the letters take 26% of the display
    const int w = int(std::lround(s->width*k)), h = int(std::lround(s->height*k));
    const int left = screen.work.x-screen.bounds.x, top = screen.work.y-screen.bounds.y;
    // The letters without the border start at the lower side of the thick part of the branch.
    return {left+(screen.work.w-w)/2,top+int(std::lround(plan.depth*.78-s->pad*k)),w,h};
}

void addSign(Layout& plan, Canvas& canvas, const ScreenSpec& screen, const Look& look, ArtSource& art) {
    const Rect r = signRect(plan,screen,look);
    if (r.empty()) return;
    PanelCanvas panel;
    panel.rect = r;
    {
        Image base = art.load(look.sign);
        for (auto& p : base.px) p = premultiply(p);
        panel.still = resize(base,r.w,r.h);
    }
    const Image light = resize(art.load(look.sign+1),r.w,r.h);
    SplitMix random(std::uint64_t(screen.index+1)*7919+900'000);
    constexpr int slices = 16;
    for (int i = 0; i < slices; ++i) {
        const int a = r.w*i/slices, b = r.w*(i+1)/slices;
        Image slice(b-a,r.h);
        for (int y = 0; y < r.h; ++y) std::copy_n(&light.at(a,y),b-a,&slice.at(0,y));
        Lamp lamp;
        lamp.placement = -1; // not on a branch
        lamp.x = r.x+(a+b)/2.;
        lamp.y = r.y+r.h/2.;
        lamp.s = (lamp.x-(screen.work.x-screen.bounds.x))/screen.scale;
        lamp.family = 900'000+i/2; // two slices together are about one letter
        lamp.j = random.next();
        lamp.channel = i%4;
        panel.lamps.push_back({int(plan.lamps.size()),int(canvas.sprites.size()),-1,a,0,0,0});
        plan.lamps.push_back(lamp);
        canvas.sprites.push_back(std::move(slice));
    }
    canvas.panels.push_back(std::move(panel));
}
}

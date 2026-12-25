#include "core/blend.hpp"
#include <cmath>
#include <tuple>
#include <utility>
#if defined(__SSE2__) || defined(_M_X64)
#include <immintrin.h>
#define GLOW_SSE2
#ifdef _MSC_VER
#include <intrin.h>
#define GLOW_AVX2
#else
#define GLOW_AVX2 __attribute__((target("avx2")))
#endif
#endif

namespace glow {
namespace {
constexpr int tileSize = 64;
std::uint8_t level(double v) { return std::uint8_t(std::clamp(v,0.,1.)*255+.5); }

// Every operation rounds c*a/255 to the nearest number, like multiply() in models.hpp. The SSE2
// and AVX2 paths do 4 and 8 pixels at a time and give the same bytes, tests/unit/blend.cpp compares them.
Pixel scaled(Pixel p, unsigned k) { return {multiply(p.b,k),multiply(p.g,k),multiply(p.r,k),multiply(p.a,k)}; }
Pixel over(Pixel p, Pixel q) {
    const unsigned rest = 255u-p.a;
    auto add = [&](unsigned a, unsigned b) { return std::uint8_t(std::min(255u,a+multiply(b,rest))); };
    return {add(p.b,q.b),add(p.g,q.g),add(p.r,q.r),add(p.a,q.a)};
}
#ifdef GLOW_SSE2
__m128i divide(__m128i x) { // rounded x / 255 for 16-bit lanes
    x = _mm_add_epi16(x,_mm_set1_epi16(128));
    return _mm_srli_epi16(_mm_add_epi16(x,_mm_srli_epi16(x,8)),8);
}
__m128i scaled(__m128i p, __m128i k) {
    const __m128i zero = _mm_setzero_si128();
    return _mm_packus_epi16(divide(_mm_mullo_epi16(_mm_unpacklo_epi8(p,zero),k)),
                            divide(_mm_mullo_epi16(_mm_unpackhi_epi8(p,zero),k)));
}
__m128i over(__m128i p, __m128i q) {
    const __m128i zero = _mm_setzero_si128(), full = _mm_set1_epi16(255);
    auto rest = [&](__m128i half) {
        const __m128i a = _mm_shufflehi_epi16(_mm_shufflelo_epi16(half,0xFF),0xFF);
        return _mm_sub_epi16(full,a);
    };
    const __m128i lo = divide(_mm_mullo_epi16(_mm_unpacklo_epi8(q,zero),rest(_mm_unpacklo_epi8(p,zero))));
    const __m128i hi = divide(_mm_mullo_epi16(_mm_unpackhi_epi8(q,zero),rest(_mm_unpackhi_epi8(p,zero))));
    return _mm_adds_epu8(p,_mm_packus_epi16(lo,hi));
}
__m128i load(const Pixel* p) { return _mm_loadu_si128(reinterpret_cast<const __m128i*>(p)); }
void store(Pixel* p, __m128i v) { _mm_storeu_si128(reinterpret_cast<__m128i*>(p),v); }

// Every processor on the Windows 11 list has AVX2, but Windows also starts on older ones.
bool wideRegisters() {
#ifdef _MSC_VER
    int r[4]{};
    __cpuid(r,0);
    if (r[0] < 7) return false;
    __cpuid(r,1);
    if ((r[2] & (1 << 27)) == 0 || (_xgetbv(0) & 6) != 6) return false; // the system saves the registers
    __cpuidex(r,7,0);
    return (r[1] & (1 << 5)) != 0;
#else
    __builtin_cpu_init();
    return __builtin_cpu_supports("avx2");
#endif
}
const bool avx2 = wideRegisters();

// The same as over(scaled(p,k),q) without packing in between. Returns the number of pixels done.
GLOW_AVX2 int rowOver8(Pixel* q, const Pixel* p, unsigned k, int n) {
    const __m256i zero = _mm256_setzero_si256(), half = _mm256_set1_epi16(128), full = _mm256_set1_epi16(255);
    const __m256i m = _mm256_set1_epi16(short(k));
    const __m256i alpha = _mm256_setr_epi8(6,-1,6,-1,6,-1,6,-1,14,-1,14,-1,14,-1,14,-1,6,-1,6,-1,6,-1,6,-1,14,-1,14,-1,14,-1,14,-1);
    int i = 0;
    for (; i+8 <= n; i += 8) {
        const __m256i a = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(p+i));
        const __m256i b = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(q+i));
        __m256i lo = _mm256_add_epi16(_mm256_mullo_epi16(_mm256_unpacklo_epi8(a,zero),m),half);
        __m256i hi = _mm256_add_epi16(_mm256_mullo_epi16(_mm256_unpackhi_epi8(a,zero),m),half);
        lo = _mm256_srli_epi16(_mm256_add_epi16(lo,_mm256_srli_epi16(lo,8)),8);
        hi = _mm256_srli_epi16(_mm256_add_epi16(hi,_mm256_srli_epi16(hi,8)),8);
        __m256i u = _mm256_mullo_epi16(_mm256_unpacklo_epi8(b,zero),_mm256_sub_epi16(full,_mm256_shuffle_epi8(lo,alpha)));
        __m256i v = _mm256_mullo_epi16(_mm256_unpackhi_epi8(b,zero),_mm256_sub_epi16(full,_mm256_shuffle_epi8(hi,alpha)));
        u = _mm256_add_epi16(u,half);
        v = _mm256_add_epi16(v,half);
        u = _mm256_add_epi16(lo,_mm256_srli_epi16(_mm256_add_epi16(u,_mm256_srli_epi16(u,8)),8));
        v = _mm256_add_epi16(hi,_mm256_srli_epi16(_mm256_add_epi16(v,_mm256_srli_epi16(v,8)),8));
        _mm256_storeu_si256(reinterpret_cast<__m256i*>(q+i),_mm256_packus_epi16(u,v));
    }
    return i;
}
#endif

// q = top over glow * k
void rowGround(Pixel* q, const Pixel* top, const Pixel* glow, unsigned k, int n) {
    int i = 0;
#ifdef GLOW_SSE2
    const __m128i m = _mm_set1_epi16(short(k));
    for (; i+4 <= n; i += 4) store(q+i,over(load(top+i),scaled(load(glow+i),m)));
#endif
    for (; i < n; ++i) q[i] = over(top[i],scaled(glow[i],k));
}
// q = p * k over q
void rowOver(Pixel* q, const Pixel* p, unsigned k, int n) {
    int i = 0;
#ifdef GLOW_SSE2
    if (avx2) i = rowOver8(q,p,k,n);
    const __m128i m = _mm_set1_epi16(short(k));
    for (; i+4 <= n; i += 4) store(q+i,over(scaled(load(p+i),m),load(q+i)));
#endif
    for (; i < n; ++i) q[i] = over(scaled(p[i],k),q[i]);
}
void rowScale(Pixel* q, unsigned k, int n) {
    int i = 0;
#ifdef GLOW_SSE2
    const __m128i m = _mm_set1_epi16(short(k));
    for (; i+4 <= n; i += 4) store(q+i,scaled(load(q+i),m));
#endif
    for (; i < n; ++i) q[i] = scaled(q[i],k);
}
}
double hoverOpacity(double d) {
    d = std::abs(d);
    return d <= 60 ? .25 : d >= 150 ? 1 : .25+.75*(d-60)/90;
}
double HoverFade::update(bool close, double t) {
    const double dt = last_ < 0 ? 0 : t-last_;
    last_ = t;
    if (close) left_ = t;
    if (close) value_ = std::min(1.,value_+dt/.2);
    else if (t-left_ > .6) value_ = std::max(0.,value_-dt/.35);
    return value_;
}

Blender::Blender(const Canvas& canvas, int panel) : canvas_(&canvas), panel_(panel) {
    const PanelCanvas& p = canvas.panels[std::size_t(panel)];
    alongX_ = p.rect.w > p.rect.h;
    const int length = alongX_ ? p.rect.w : p.rect.h;
    for (int at = 0; at < length; at += tileSize) {
        const int n = std::min(tileSize,length-at);
        tiles_.push_back({alongX_ ? Rect{at,0,n,p.rect.h} : Rect{0,at,p.rect.w,n},{},{}});
    }
    lampLevel_.resize(p.lamps.size());
    bucketLevel_.resize(p.buckets.size());
    for (const BucketDraw& b : p.buckets) {
        int peak = 1;
        for (int y = b.rect.y; y < b.rect.bottom(); ++y) for (int x = b.rect.x; x < b.rect.right(); ++x)
            peak = std::max(peak,int(p.glow.at(x,y).a));
        bucketPeak_.push_back(peak);
    }
    for (Tile& tile : tiles_) {
        for (std::size_t i = 0; i < p.buckets.size(); ++i)
            if (!intersect(p.buckets[i].rect,tile.rect).empty()) tile.buckets.push_back(int(i));
        // Drawing order: all embers, then all cores.
        for (bool core : {false,true}) for (std::size_t i = 0; i < p.lamps.size(); ++i) {
            const LampDraw& l = p.lamps[i];
            const int id = core ? l.core : l.ember;
            if (id < 0) continue;
            const Image& image = canvas.sprites[std::size_t(id)];
            const int x = core ? l.coreX : l.emberX, y = core ? l.coreY : l.emberY;
            if (!intersect({x,y,image.w,image.h},tile.rect).empty()) tile.sprites.push_back({&image,x,y,int(i)});
        }
    }
}

void Blender::mark(const Rect& r) {
    const int from = alongX_ ? r.x : r.y, to = alongX_ ? r.right() : r.bottom();
    if (to <= 0) return;
    for (int i = std::max(0,from/tileSize); i <= (to-1)/tileSize && i < int(tiles_.size()); ++i) tiles_[std::size_t(i)].dirty = true;
}

void Blender::paint(std::span<Pixel> out, const Tile& tile, const Hover& hover) const {
    const PanelCanvas& p = canvas_->panels[std::size_t(panel_)];
    const Rect& t = tile.rect;
    const auto at = [&](int x, int y) { return out.data()+std::size_t(y)*std::size_t(p.rect.w)+std::size_t(x); };
    for (int y = t.y; y < t.bottom(); ++y) std::copy_n(&p.still.at(t.x,y),t.w,at(t.x,y));
    for (int b : tile.buckets) {
        const Rect r = intersect(p.buckets[std::size_t(b)].rect,t);
        const unsigned k = bucketLevel_[std::size_t(b)];
        for (int y = r.y; y < r.bottom(); ++y) rowGround(at(r.x,y),&p.still.at(r.x,y),&p.glow.at(r.x,y),k,r.w);
    }
    for (const Sprite& s : tile.sprites) {
        const unsigned k = lampLevel_[std::size_t(s.draw)];
        if (!k) continue;
        const Rect r = intersect({s.x,s.y,s.image->w,s.image->h},t);
        for (int y = r.y; y < r.bottom(); ++y) rowOver(at(r.x,y),&s.image->at(r.x-s.x,y-s.y),k,r.w);
    }
    if (hover.strength <= 0) return;
    const auto opacity = [&](double d) { return unsigned(level(1-(1-hoverOpacity(d/hover.scale))*hover.strength)); };
    if (alongX_) for (int x = t.x; x < t.right(); ++x) {
        const unsigned k = opacity(x-hover.x);
        if (k < 255) for (int y = t.y; y < t.bottom(); ++y) *at(x,y) = scaled(*at(x,y),k);
    } else for (int y = t.y; y < t.bottom(); ++y) {
        const unsigned k = opacity(y-hover.y);
        if (k < 255) rowScale(at(t.x,y),k,t.w);
    }
}

Rect Blender::draw(std::span<Pixel> out, std::span<const float> lamps, std::span<const float> buckets, const Hover& hover) {
    const PanelCanvas& p = canvas_->panels[std::size_t(panel_)];
    for (std::size_t i = 0; i < p.buckets.size(); ++i) {
        const std::uint8_t v = level(buckets[std::size_t(p.buckets[i].bucket)]);
        // The glow is faint: its alpha stays below 30, so most steps change no pixel by a whole unit.
        if (!full_ && v != 0 && std::abs(v-bucketLevel_[i])*bucketPeak_[i] < 255) continue;
        if (v != bucketLevel_[i]) mark(p.buckets[i].rect);
        bucketLevel_[i] = v;
    }
    for (std::size_t i = 0; i < p.lamps.size(); ++i) {
        const LampDraw& l = p.lamps[i];
        const std::uint8_t v = level(lamps[std::size_t(l.lamp)]);
        if (v == lampLevel_[i]) continue;
        lampLevel_[i] = v;
        for (auto [id,x,y] : {std::tuple{l.ember,l.emberX,l.emberY},{l.core,l.coreX,l.coreY}}) if (id >= 0) {
            const Image& image = canvas_->sprites[std::size_t(id)];
            mark(intersect({x,y,image.w,image.h},{0,0,p.rect.w,p.rect.h}));
        }
    }
    if (hover != lastHover_) for (const Hover* h : {&std::as_const(lastHover_),&hover}) if (h->strength > 0) {
        const int reach = int(std::ceil(150*h->scale))+1, center = int(alongX_ ? h->x : h->y);
        mark(alongX_ ? Rect{center-reach,0,2*reach,p.rect.h} : Rect{0,center-reach,p.rect.w,2*reach});
    }
    lastHover_ = hover;
    Rect changed;
    for (Tile& tile : tiles_) if (tile.dirty || full_) {
        paint(out,tile,hover);
        changed = unite(changed,tile.rect);
        tile.dirty = false;
    }
    full_ = false;
    return changed;
}
}

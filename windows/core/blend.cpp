#include "core/blend.hpp"
#include <array>
#include <cmath>
#include <cstring>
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
constexpr int blockWidth = 32, blockHeight = 16;
// A block is drawn again when its layers together have moved by one and a half units of 255.
// Most lamps change on most frames, but far from a bulb its light is too faint to show that.
constexpr int visibleStep = 382;
std::uint8_t level(double v) { return std::uint8_t(std::clamp(v,0.,1.)*255+.5); }

// Layers are put together in 16 bits per channel, 65535 is one, and rounded to 8 bits once at the end.
// The scalar, SSE2 and AVX2 paths give the same bytes.
using Wide = std::uint16_t;
constexpr int stride = blockWidth*4;
constexpr unsigned high(unsigned a, unsigned b) { return a*b >> 16; }

// Kernels: a layer times k over the sum. It starts at and is as wide as a multiple of 4 pixels, one register.
#ifdef GLOW_SSE2
void overSse2(Wide* q, const Pixel* p, unsigned k, int w, int h) {
    const __m128i m = _mm_set1_epi16(short(k));
    for (; h > 0; --h, q += stride, p += w) for (int x = 0; x < w; x += 2) {
        const auto to = reinterpret_cast<__m128i*>(q+4*x);
        __m128i v = _mm_loadl_epi64(reinterpret_cast<const __m128i*>(p+x));
        v = _mm_mulhi_epu16(_mm_unpacklo_epi8(v,v),m);
        const __m128i a = _mm_shufflehi_epi16(_mm_shufflelo_epi16(v,0xFF),0xFF), under = _mm_loadu_si128(to);
        _mm_storeu_si128(to,_mm_adds_epu16(_mm_sub_epi16(under,_mm_mulhi_epu16(under,a)),v));
    }
}
void tintSse2(Wide* q, const std::uint8_t* p, const Wide* color, int w, int h) {
    const __m128i one = _mm_loadl_epi64(reinterpret_cast<const __m128i*>(color)), m = _mm_unpacklo_epi64(one,one);
    for (; h > 0; --h, q += stride) for (int x = 0; x < w; x += 2, p += 2) {
        const auto to = reinterpret_cast<__m128i*>(q+4*x);
        const __m128i s = _mm_shufflelo_epi16(_mm_cvtsi32_si128(int((p[0] | unsigned(p[1]) << 16)*257)),0x50);
        const __m128i v = _mm_mulhi_epu16(_mm_shuffle_epi32(s,0x50),m);
        const __m128i a = _mm_shufflehi_epi16(_mm_shufflelo_epi16(v,0xFF),0xFF), under = _mm_load_si128(to);
        _mm_store_si128(to,_mm_adds_epu16(_mm_sub_epi16(under,_mm_mulhi_epu16(under,a)),v));
    }
}
void finishSse2(Pixel* to, const Wide* q, int n) {
    const __m128i half = _mm_set1_epi16(128);
    for (int i = 0; i < n; i += 4) {
        __m128i a = _mm_loadu_si128(reinterpret_cast<const __m128i*>(q+4*i));
        __m128i b = _mm_loadu_si128(reinterpret_cast<const __m128i*>(q+4*i+8));
        a = _mm_srli_epi16(_mm_add_epi16(_mm_sub_epi16(a,_mm_srli_epi16(a,8)),half),8);
        b = _mm_srli_epi16(_mm_add_epi16(_mm_sub_epi16(b,_mm_srli_epi16(b,8)),half),8);
        _mm_storeu_si128(reinterpret_cast<__m128i*>(to+i),_mm_packus_epi16(a,b));
    }
}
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

// v times m over the four pixels at to; bytes of v are already in place, each one twice.
GLOW_AVX2 inline void overFour(__m256i* to, __m256i v, __m256i m) {
    const __m256i alpha = _mm256_setr_epi8(6,7,6,7,6,7,6,7,14,15,14,15,14,15,14,15,6,7,6,7,6,7,6,7,14,15,14,15,14,15,14,15);
    v = _mm256_mulhi_epu16(v,m);
    const __m256i under = _mm256_load_si256(to);
    const __m256i left = _mm256_sub_epi16(under,_mm256_mulhi_epu16(under,_mm256_shuffle_epi8(v,alpha)));
    _mm256_store_si256(to,_mm256_adds_epu16(left,v));
}
GLOW_AVX2 inline __m256i twice(const Pixel* p) {
    return _mm256_shuffle_epi8(_mm256_broadcastsi128_si256(_mm_loadu_si128(reinterpret_cast<const __m128i*>(p))),
        _mm256_setr_epi8(0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13,14,14,15,15));
}
GLOW_AVX2 void overAvx2(Wide* q, const Pixel* p, unsigned k, int w, int h) {
    const __m256i m = _mm256_set1_epi16(short(k));
    for (; h > 0; --h, q += stride, p += w) {
        const auto to = reinterpret_cast<__m256i*>(q);
        int x = 0;
        for (; x+16 <= w; x += 16) {
            overFour(to+x/4,twice(p+x),m);
            overFour(to+x/4+1,twice(p+x+4),m);
            overFour(to+x/4+2,twice(p+x+8),m);
            overFour(to+x/4+3,twice(p+x+12),m);
        }
        for (; x < w; x += 4) overFour(to+x/4,twice(p+x),m);
    }
}
GLOW_AVX2 void tintAvx2(Wide* q, const std::uint8_t* p, const Wide* color, int w, int h) {
    const __m256i m = _mm256_broadcastq_epi64(_mm_loadl_epi64(reinterpret_cast<const __m128i*>(color)));
    const __m256i first = _mm256_setr_epi8(0,0,0,0,0,0,0,0,1,1,1,1,1,1,1,1,2,2,2,2,2,2,2,2,3,3,3,3,3,3,3,3);
    const __m256i four = _mm256_set1_epi8(4);
    const __m256i second = _mm256_add_epi8(first,four), third = _mm256_add_epi8(second,four), last = _mm256_add_epi8(third,four);
    for (; h > 0; --h, q += stride, p += w) {
        const auto to = reinterpret_cast<__m256i*>(q);
        int x = 0;
        for (; x+16 <= w; x += 16) {
            const __m256i s = _mm256_broadcastsi128_si256(_mm_loadu_si128(reinterpret_cast<const __m128i*>(p+x)));
            overFour(to+x/4,_mm256_shuffle_epi8(s,first),m);
            overFour(to+x/4+1,_mm256_shuffle_epi8(s,second),m);
            overFour(to+x/4+2,_mm256_shuffle_epi8(s,third),m);
            overFour(to+x/4+3,_mm256_shuffle_epi8(s,last),m);
        }
        for (; x < w; x += 4) {
            int s;
            std::memcpy(&s,p+x,4);
            overFour(to+x/4,_mm256_shuffle_epi8(_mm256_set1_epi32(s),first),m);
        }
    }
}
GLOW_AVX2 void finishAvx2(Pixel* to, const Wide* q, int n) {
    const __m256i half = _mm256_set1_epi16(128);
    for (int i = 0; i < n; i += 8) {
        __m256i a = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(q+4*i));
        __m256i b = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(q+4*i+16));
        a = _mm256_srli_epi16(_mm256_add_epi16(_mm256_sub_epi16(a,_mm256_srli_epi16(a,8)),half),8);
        b = _mm256_srli_epi16(_mm256_add_epi16(_mm256_sub_epi16(b,_mm256_srli_epi16(b,8)),half),8);
        _mm256_storeu_si256(reinterpret_cast<__m256i*>(to+i),_mm256_permute4x64_epi64(_mm256_packus_epi16(a,b),0xD8));
    }
}
const bool avx2 = wideRegisters();
const auto over = avx2 ? overAvx2 : overSse2;
const auto tinted = avx2 ? tintAvx2 : tintSse2;
const auto finish = avx2 ? finishAvx2 : finishSse2;
#else
std::uint8_t narrow(unsigned v) { return std::uint8_t((v-(v >> 8)+128) >> 8); } // rounded v / 257
void over(Wide* q, const Pixel* p, unsigned k, int w, int h) {
    for (; h > 0; --h, q += stride, p += w) for (int x = 0; x < w; ++x) {
        const unsigned a = high(p[x].a*257u,k);
        const auto put = [&](Wide& to, unsigned v) { to = Wide(std::min(65535u,to-high(to,a)+high(v*257u,k))); };
        put(q[4*x],p[x].b); put(q[4*x+1],p[x].g); put(q[4*x+2],p[x].r); put(q[4*x+3],p[x].a);
    }
}
void tinted(Wide* q, const std::uint8_t* p, const Wide* color, int w, int h) {
    for (; h > 0; --h, q += stride, p += w) for (int x = 0; x < w; ++x) {
        const unsigned a = high(p[x]*257u,color[3]);
        for (int c = 0; c < 4; ++c) {
            Wide& to = q[4*x+c];
            to = Wide(std::min(65535u,to-high(to,a)+high(p[x]*257u,color[c])));
        }
    }
}
void finish(Pixel* to, const Wide* q, int n) {
    for (int i = 0; i < n; ++i) to[i] = {narrow(q[4*i]),narrow(q[4*i+1]),narrow(q[4*i+2]),narrow(q[4*i+3])};
}
#endif

// The hue of a part of a picture: every pixel is close to a shade times it.
std::array<double,4> channels(Pixel p) { return {double(p.b),double(p.g),double(p.r),double(p.a)}; }
struct Hue {
    std::array<double,4> color{};  // of shade 255
    bool good = false;
};
Hue hue(std::span<const Pixel> part) {
    // Least squares: the main direction of the pixels as points of four coordinates.
    unsigned long long sums[4][4]{};
    for (const Pixel p : part) {
        const unsigned v[4]{p.b,p.g,p.r,p.a};
        for (int i = 0; i < 4; ++i) for (int j = i; j < 4; ++j) sums[i][j] += v[i]*v[j];
    }
    std::array<double,4> d{1,1,1,1};
    for (int n = 0; n < 6; ++n) {
        std::array<double,4> next{};
        double length = 0;
        for (std::size_t i = 0; i < 4; ++i) {
            for (std::size_t j = 0; j < 4; ++j) next[i] += double(sums[std::min(i,j)][std::max(i,j)])*d[j];
            length += next[i]*next[i];
        }
        for (std::size_t i = 0; i < 4; ++i) d[i] = next[i]/std::sqrt(length);
    }
    double most = 0;
    for (const Pixel p : part) most = std::max(most,p.b*d[0]+p.g*d[1]+p.r*d[2]+p.a*d[3]);
    Hue h;
    for (std::size_t i = 0; i < 4; ++i) h.color[i] = std::min(d[i],d[3])*most;
    h.good = h.color[3] <= 255;
    return h;
}
std::uint8_t shade(const Hue& h, Pixel p) {
    const auto v = channels(p);
    double along = 0, length = 0;
    for (std::size_t i = 0; i < 4; ++i) { along += v[i]*h.color[i]; length += h.color[i]*h.color[i]; }
    return level(along/length);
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

Blender::Blender(const Canvas& canvas, int panel) {
    const PanelCanvas& p = canvas.panels[std::size_t(panel)];
    size_ = {0,0,p.rect.w,p.rect.h};
    for (const BucketDraw& b : p.buckets) bucketOf_.push_back(b.bucket);
    for (const LampDraw& l : p.lamps) lampOf_.push_back(l.lamp);
    alongX_ = p.rect.w > p.rect.h;
    const int needles = int(p.buckets.size()), columns = (p.rect.w+blockWidth-1)/blockWidth;
    levels_.resize(p.buckets.size()+1+p.lamps.size());
    levels_[std::size_t(needles)] = 255;
    for (int y = 0; y < p.rect.h; y += blockHeight) for (int x = 0; x < p.rect.w; x += blockWidth)
        blocks_.push_back({{x,y,std::min(blockWidth,p.rect.w-x),std::min(blockHeight,p.rect.h-y)},0,0,0,0,0,0});
    // Drawing order: all embers, then all cores.
    struct Sprite { const Image* image; int x, y, source; };
    std::vector<std::vector<Sprite>> sprites(blocks_.size());
    for (bool core : {false,true}) for (std::size_t i = 0; i < p.lamps.size(); ++i) {
        const LampDraw& l = p.lamps[i];
        const int id = core ? l.core : l.ember;
        if (id < 0) continue;
        const Image& image = canvas.sprites[std::size_t(id)];
        const int x = core ? l.coreX : l.emberX, y = core ? l.coreY : l.emberY;
        const Rect r = intersect({x,y,image.w,image.h},size_);
        if (r.empty()) continue;
        for (int row = r.y/blockHeight; row <= (r.bottom()-1)/blockHeight; ++row)
            for (int column = r.x/blockWidth; column <= (r.right()-1)/blockWidth; ++column)
                sprites[std::size_t(row*columns+column)].push_back({&image,x,y,needles+1+int(i)});
    }
    for (std::size_t i = 0; i < blocks_.size(); ++i) {
        Block& block = blocks_[i];
        block.first = layers_.size();
        block.pixels = pixels_.size();
        block.shades = shades_.size();
        for (std::size_t b = 0; b < p.buckets.size(); ++b)
            if (const Rect r = intersect(p.buckets[b].rect,block.rect); !r.empty())
                add(p.glow,0,0,r,int(b),&p.still);
        add(p.still,0,0,block.rect,needles);
        for (const Sprite& s : sprites[i]) add(*s.image,s.x,s.y,block.rect,s.source);
        block.last = layers_.size();
        block.pixelsEnd = pixels_.size();
        block.shadesEnd = shades_.size();
    }
    layers_.shrink_to_fit();
    pixels_.shrink_to_fit();
    shades_.shrink_to_fit();
    changed_.reserve(blocks_.size());
}

// Copies what is visible of the image inside the part. Pixels under an opaque cover are not.
void Blender::add(const Image& image, int x, int y, const Rect& part, int source, const Image* cover) {
    const Rect r = intersect({x,y,image.w,image.h},part);
    const auto visible = [&](int u, int v) { return cover && cover->at(u,v).a == 255 ? Pixel{} : image.at(u-x,v-y); };
    int left = r.right(), top = r.bottom(), right = r.x, bottom = r.y, peak = 0;
    for (int v = r.y; v < r.bottom(); ++v) for (int u = r.x; u < r.right(); ++u) {
        const Pixel p = visible(u,v);
        const int most = std::max({p.b,p.g,p.r,p.a});
        if (!most) continue;
        peak = std::max(peak,most);
        left = std::min(left,u); right = std::max(right,u+1);
        top = std::min(top,v); bottom = v+1;
    }
    if (!peak) return;
    const int first = left/4*4, w = (right-first+3)/4*4, h = bottom-top;
    layers_.push_back({0,source,{},std::uint8_t(first%blockWidth),std::uint8_t(top%blockHeight),std::uint8_t(w),
        std::uint8_t(h),std::uint8_t(peak)});
    Layer& layer = layers_.back();
    std::array<Pixel,blockWidth*blockHeight> copy;
    std::array<std::uint8_t,blockWidth*blockHeight> shades;
    const auto cut = std::span(copy).first(std::size_t(w*h));
    for (int v = 0; v < h; ++v) for (int u = 0; u < w; ++u)
        cut[std::size_t(v*w+u)] = first+u >= left && first+u < right ? visible(first+u,top+v) : Pixel{};
    // One hue will do when it gives back every channel of every pixel within the noise of 8 bits.
    Hue one = hue(cut);
    for (std::size_t i = 0; one.good && i < cut.size(); ++i) {
        shades[i] = shade(one,cut[i]);
        const auto v = channels(cut[i]);
        for (std::size_t n = 0; n < 4; ++n) one.good = one.good && std::abs(shades[i]/255.*one.color[n]-v[n]) <= 1.5;
    }
    if (one.good) {
        layer.at = std::uint32_t(shades_.size());
        for (std::size_t n = 0; n < 4; ++n) layer.tint[n] = std::uint16_t(one.color[n]*257);
        shades_.insert(shades_.end(),shades.begin(),shades.begin()+w*h);
    } else {
        layer.at = std::uint32_t(pixels_.size());
        pixels_.insert(pixels_.end(),cut.begin(),cut.end());
    }
}

// Changed blocks lie apart, so the processor cannot guess what comes next. It loads a block
// while the one before it is drawn.
void Blender::fetch(std::span<const Pixel> out, const Block& block) const {
#ifdef GLOW_SSE2
    const auto load = [](const auto* from, const auto* to) {
        for (auto p = reinterpret_cast<const char*>(from); p < reinterpret_cast<const char*>(to); p += 64) _mm_prefetch(p,_MM_HINT_T0);
    };
    load(pixels_.data()+block.pixels,pixels_.data()+block.pixelsEnd);
    load(shades_.data()+block.shades,shades_.data()+block.shadesEnd);
    const Rect& r = block.rect;
    for (int y = r.y; y < r.bottom(); ++y) {
        const Pixel* row = out.data()+std::size_t(y)*std::size_t(size_.w)+std::size_t(r.x);
        load(row,row+r.w);
    }
#else
    (void)out; (void)block;
#endif
}

void Blender::paint(std::span<Pixel> out, const Block& block, const Hover& hover) {
    alignas(32) Wide sum[blockHeight*stride]{};
    for (std::size_t i = block.first; i < block.last; ++i) {
        Layer& l = layers_[i];
        l.drawn = levels_[std::size_t(l.source)];
        const unsigned k = l.drawn*257u;
        Wide* to = sum+l.y*stride+l.x*4;
        if (!k) continue;
        if (!l.tint[3]) { over(to,pixels_.data()+l.at,k,l.w,l.h); continue; }
        const Wide color[4]{Wide(high(l.tint[0],k)),Wide(high(l.tint[1],k)),Wide(high(l.tint[2],k)),Wide(high(l.tint[3],k))};
        tinted(to,shades_.data()+l.at,color,l.w,l.h);
    }
    const Rect& r = block.rect;
    if (hover.strength > 0) {
        const auto opacity = [&](double d) { return level(1-(1-hoverOpacity(d/hover.scale))*hover.strength)*257u; };
        unsigned column[blockWidth]{};
        for (int x = 0; x < r.w; ++x) column[x] = opacity(r.x+x-hover.x);
        for (int y = 0; y < r.h; ++y) {
            const unsigned row = alongX_ ? 0 : opacity(r.y+y-hover.y);
            for (int x = 0; x < r.w; ++x) {
                const unsigned k = alongX_ ? column[x] : row;
                if (k < 65535) for (int c = 0; c < 4; ++c) sum[y*stride+x*4+c] = Wide(high(sum[y*stride+x*4+c],k));
            }
        }
    }
    for (int y = 0; y < r.h; ++y) {
        Pixel* to = out.data()+std::size_t(r.y+y)*std::size_t(size_.w)+std::size_t(r.x);
        if (r.w == blockWidth) { finish(to,sum+y*stride,blockWidth); continue; }
        Pixel row[blockWidth]; // the kernel would write behind the edge of the panel
        finish(row,sum+y*stride,blockWidth);
        std::copy_n(row,r.w,to);
    }
}

Rect Blender::draw(std::span<Pixel> out, std::span<const float> lamps, std::span<const float> buckets, const Hover& hover) {
    for (std::size_t i = 0; i < bucketOf_.size(); ++i) levels_[i] = level(buckets[std::size_t(bucketOf_[i])]);
    for (std::size_t i = 0; i < lampOf_.size(); ++i) levels_[bucketOf_.size()+1+i] = level(lamps[std::size_t(lampOf_[i])]);
    if (hover != lastHover_) for (const Hover* h : {&std::as_const(lastHover_),&hover}) if (h->strength > 0) {
        const double reach = 150*h->scale+1, center = alongX_ ? h->x : h->y;
        for (Block& b : blocks_) {
            const int from = alongX_ ? b.rect.x : b.rect.y, to = alongX_ ? b.rect.right() : b.rect.bottom();
            if (from < center+reach && to > center-reach) b.dirty = true;
        }
    }
    lastHover_ = hover;
    Rect changed;
    changed_.clear();
    for (Block& b : blocks_) {
        int moved = full_ || b.dirty ? visibleStep : 0;
        for (std::size_t i = b.first; i < b.last && moved < visibleStep; ++i) {
            const Layer& l = layers_[i];
            const int now = levels_[std::size_t(l.source)];
            // A lamp that goes out leaves nothing behind.
            moved += !now && l.drawn ? visibleStep : std::abs(now-l.drawn)*l.peak;
        }
        if (moved < visibleStep) continue;
        changed_.push_back(&b);
        changed = unite(changed,b.rect);
        b.dirty = false;
    }
    for (std::size_t i = 0; i < changed_.size(); ++i) {
        if (i+1 < changed_.size()) fetch(out,*changed_[i+1]);
        paint(out,*changed_[i],hover);
    }
    full_ = false;
    return changed;
}
}

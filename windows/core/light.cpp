// Port of Sources/Warmwire/Blink.swift. Differences from the Mac app are marked in comments:
// the festive block fits the perimeter, and its fast speed keeps to three flashes a second.
#include "core/light.hpp"
#include <cmath>
#include <utility>

namespace glow {
namespace {
struct Curve {
    double period = 1;
    std::vector<float> values;  // evenly spaced, the last one repeats the first
    double at(double t) const {
        const int last = static_cast<int>(values.size()) - 1;
        double x = std::fmod(t, period) / period * last;
        if (x < 0) x += last;
        const int i = std::min(last, static_cast<int>(x)), next = std::min(last, i + 1);
        const double f = x - i;
        return std::max(0., values[static_cast<std::size_t>(i)] * (1 - f) + values[static_cast<std::size_t>(next)] * f);
    }
};
struct Assignment { int curve; double phase; };  // phase 0..1

constexpr double pi = 3.14159265358979323846;
constexpr double festiveBlock = 600;
constexpr int festiveSlots = 8;

double unitPhase(double x) {
    x = std::fmod(x, 1);
    return x < 0 ? x + 1 : x;
}
double smooth(double v) { return v * v * (3 - 2 * v); }

// Chase: 3-4 comets. Wave: 950 per wave. A whole number of them fits the perimeter, so the
// last bulb and the first one meet without a jump.
double chaseLength(double p) { return p / std::min(4., std::max(3., std::round(p / 1500))); }
double waveLength(double p) { return p / std::max(2., std::round(p / 950)); }
// The Mac app keeps exactly 600 here and the block jumps where the perimeter closes.
// On 16:9 screens of 1080 and 2160 lines the length is 600 as well.
double festiveLength(double p) { return p / std::max(1., std::round(p / festiveBlock)); }

// Filament inertia: the brightness follows the target, faster up than down.
template <class Target>
Curve filament(double period, double attack, double decay, double rate, Target target) {
    constexpr double dt = 1. / 240;
    const int n = std::max(2, static_cast<int>(period / dt));
    const int every = std::max(1, static_cast<int>(240 / rate));
    const double up = 1 - std::exp(-dt / attack), down = 1 - std::exp(-dt / decay);
    // Five seconds of run-up close the loop: at least 20 time constants.
    const int lead = std::min(n, 5 * 240);
    double level = target((n - lead) * dt);
    Curve c;
    c.period = period;
    c.values.reserve(static_cast<std::size_t>(n / every + 2));
    const auto step = [&](int i) {
        const double t = target(i * dt);
        level += (t - level) * (t > level ? up : down);
    };
    for (int i = n - lead; i < n; ++i) step(i);
    for (int i = 0; i < n; ++i) {
        step(i);
        if (i % every == 0) c.values.push_back(static_cast<float>(level));
    }
    c.values.push_back(c.values.front());
    return c;
}

void steady(std::vector<Curve>& out) {
    for (int i = 0; i < 6; ++i) {
        const double period = 5 + i * 0.8;
        out.push_back(filament(period, .06, .16, 8, [=](double t) {
            return 1 - .06 * (.5 - .5 * std::cos(2 * pi * t / period));
        }));
    }
}

void breathe(std::vector<Curve>& out, double sp) {
    const double period = 4 * sp, lo = .42;
    out.push_back(filament(period, .06, .16, 12, [=](double t) {
        const double x = t / period, in = 1.6 / 4, top = 1.85 / 4, end = 3.75 / 4;
        if (x < in) return lo + (1 - lo) * smooth(x / in);
        if (x < top) return 1.;
        if (x < end) return 1 - (1 - lo) * smooth((x - top) / (end - top));
        return lo;
    }));
}

void chase(std::vector<Curve>& out, double sp, double perimeter) {
    const double length = chaseLength(perimeter), period = length / (160 / sp), head = 350 / length;
    out.push_back(filament(period, .05, .18, 24, [=](double t) {
        const double x = t / period / head;
        return x < 1 ? 1 - .5 * x : .42;
    }));
}

void wave(std::vector<Curve>& out, double sp) {
    const double period = 4 * sp;
    out.push_back(filament(period, .06, .16, 16, [=](double t) {
        return .42 + .58 * std::pow(.5 - .5 * std::cos(2 * pi * t / period), 1.5);
    }));
}

void twinkle(std::vector<Curve>& out, double sp) {
    struct Event { double at, length, level; };
    constexpr double lengths[] = {23, 29, 31, 37};
    for (int i = 0; i < 24; ++i) {
        const double period = lengths[i % 4] * sp;
        SplitMix r{static_cast<std::uint64_t>(1000 + i * 7919)};
        std::vector<Event> events;
        double t = r.next() * 3;
        while (t < period - 1) {
            const bool dip = r.next() < .75;
            const double length = dip ? .5 + r.next() * .6 : .18;
            const double level = dip ? .38 + r.next() * .07 : 1;
            events.push_back({t, length, level});
            t += std::max(.6, -std::log(1 - r.next() * .999) * 1.1 * sp) + length;
        }
        out.push_back(filament(period, .05, .09, 24, [&](double x) {
            for (const auto& e : events) if (x >= e.at && x < e.at + e.length) return e.level;
            return .88;
        }));
    }
}

void sparks(std::vector<Curve>& out, double sp) {
    for (int i = 0; i < 16; ++i) {
        const double period = 14 * sp;
        SplitMix r{static_cast<std::uint64_t>(5000 + i * 104729)};
        const double at = r.next() * (period - 2);
        out.push_back(filament(period, .03, .12, 20, [=](double x) {
            return x >= at && x < at + .3 ? 1. : .55 + .03 * std::sin(2 * pi * x / 7.3);
        }));
    }
}

void candle(std::vector<Curve>& out, double sp) {
    for (int i = 0; i < 24; ++i) {
        const double period = 23 * sp;
        SplitMix r{static_cast<std::uint64_t>(9000 + i * 31337)};
        const double a = r.next() * 6.28, b = r.next() * 6.28, c = r.next() * 6.28;
        const double draft = r.next() * (period / 3);
        out.push_back(filament(period, .08, .25, 16, [=](double x) {
            // The flame ducks in a draught.
            for (int k = 0; k < 3; ++k) {
                const double d = std::fmod(draft + k * period / 3, period);
                if (x >= d && x < d + .6) return .40;
            }
            return .70 + .22 * std::sin(2 * pi * x / (2.3 * sp) + a) + .08 * std::sin(2 * pi * x / (.83 * sp) + b)
                 + .03 * std::sin(2 * pi * x / (.41 * sp) + c);
        }));
    }
}

// Six programs of a real controller on four channels, 12-20 s each.
void festive(std::vector<Curve>& out, double sp) {
    struct Program { double length; int kind; };
    constexpr Program programs[] = {{16, 0}, {14, 1}, {18, 2}, {13, 3}, {17, 4}, {15, 5}};
    constexpr int count = 6;
    constexpr double total = 93, lo = .08, v = 160;
    for (int ch = 0; ch < 4; ++ch) for (int slot = 0; slot < festiveSlots; ++slot) for (int variant = 0; variant < 2; ++variant) {
        const double pos = (slot + .5) * festiveBlock / festiveSlots;
        SplitMix r{static_cast<std::uint64_t>(777 + ch * 31 + slot * 131 + variant * 1009)};
        std::vector<double> flashes;
        for (double t = r.next() * .8; t < 20; t += .7 + r.next() * 1.4) {
            // At the fast speed a spark next to the common burst or to the next program would be the
            // fourth flash in a second (WCAG 2.3.1 allows three). The Mac app shows it, here it is left out.
            const double burst = std::abs(std::remainder(t - .125, 2));
            if (sp < 1 && (burst < .55 || t > 15 - 1.2)) continue;
            flashes.push_back(t);
        }
        const auto value = [&](int kind, double t) {
            switch (kind) {
            case 0: {  // odd and even channels with a dark pause
                const double c = std::fmod(t, 1.333);
                if (c < .36) return ch % 2 == 0 ? 1. : lo;
                if (c < .667) return lo;
                return c < 1.027 && ch % 2 == 1 ? 1. : lo;
            }
            case 1:    // a bright block runs around, channels step inside
                if (unitPhase((t * v - pos) / festiveBlock) < .33) return 1.;
                return ch == static_cast<int>(t / .25) % 4 ? .4 : lo;
            case 2:    // slow flow
                return lo + (1 - lo) * (.5 + .5 * std::cos(2 * pi * t / 2.5 + (ch % 2 == 0 ? 0 : pi / 2)));
            case 3:    // all together
                return .15 + .85 * (.5 + .5 * std::cos(2 * pi * t / 1.6));
            case 4: {  // two channels at a time, a common pause every second
                if (std::fmod(t, 1) > .75) return lo;
                const int k = static_cast<int>(t / .25) % 4;
                return ch == k || ch == (k + 1) % 4 ? 1. : lo;
            }
            default:   // sparks with a common burst every two seconds
                if (std::fmod(t, 2) < .25) return 1.;
                for (double f : flashes) if (t >= f && t < f + .16) return 1.;
                return .2;
            }
        };
        out.push_back(filament(total * sp, .035, .08, 24, [&](double x0) {
            const double x = x0 / sp;
            double begin = 0;
            for (int n = 0; n < count; ++n) {
                const auto [length, kind] = programs[n];
                if (x < begin + length) {
                    constexpr double blend = .45;
                    const double t = x - begin, a = value(kind, t);
                    if (t <= length - blend) return a;
                    // The programs flow into each other and never fall into the dark.
                    const double k = (t - (length - blend)) / blend;
                    const double b = value(programs[(n + 1) % count].kind, t - length + blend);
                    return std::max(a * (1 - k) + b * k, .5 * std::sin(pi * k));
                }
                begin += length;
            }
            return 1.;
        }));
    }
}
std::shared_ptr<const std::vector<Curve>> bakeCurves(Mode mode, Speed speed, double perimeter) {
    auto out = std::make_shared<std::vector<Curve>>();
    const double sp = factor(speed), p = std::max(perimeter, 1.);
    switch (mode) {
    case Mode::Steady: steady(*out); break;
    case Mode::Breathe: breathe(*out, sp); break;
    case Mode::Chase: chase(*out, sp, p); break;
    case Mode::Twinkle: twinkle(*out, sp); break;
    case Mode::Wave: wave(*out, sp); break;
    case Mode::Sparks: sparks(*out, sp); break;
    case Mode::Candle: candle(*out, sp); break;
    case Mode::Festive: festive(*out, sp); break;
    }
    return out;
}

Assignment assign(Mode mode, double perimeter, const Lamp& u) {
    const double p = std::max(perimeter, 1.);
    SplitMix r{static_cast<std::uint64_t>(u.j * 1e12)};
    // Wraps like the Mac code, then takes the absolute value.
    const auto product = static_cast<std::int64_t>(static_cast<std::uint64_t>(u.family) * 2654435761u);
    const auto magnitude = [](std::int64_t x) { return x < 0 ? 0 - static_cast<std::uint64_t>(x) : static_cast<std::uint64_t>(x); };
    const int family = static_cast<int>(magnitude(product) % 24);
    int curve = 0;
    double phase = 0;
    switch (mode) {
    case Mode::Steady: curve = static_cast<int>(u.j * 6) % 6; phase = r.next(); break;
    case Mode::Breathe: phase = .15 * u.s / p + (r.next() - .5) * .08; break;
    case Mode::Chase: phase = u.s / chaseLength(p) + (r.next() - .5) * .06; break;
    case Mode::Wave: phase = u.s / waveLength(p); break;
    case Mode::Twinkle:
        curve = family;
        phase = std::fmod(static_cast<double>(magnitude(u.family)) * .618, 1) + u.j * .09 / 30;
        break;
    case Mode::Sparks: curve = static_cast<int>(r.next() * 16) % 16; phase = r.next(); break;
    case Mode::Candle: curve = family; break;
    case Mode::Festive: {
        const double block = festiveLength(p);
        double x = std::fmod(u.s, block);
        if (x < 0) x += block;  // corner bulbs may sit before zero
        const int slot = std::clamp(static_cast<int>(x / (block / festiveSlots)), 0, festiveSlots - 1);
        curve = (u.channel * festiveSlots + slot) * 2 + static_cast<int>(u.j * 2) % 2;
        break;
    }
    }
    return {curve, unitPhase(phase)};
}
}

struct LightEngine::State {
    struct Track { int curve = 0; double offset = 0, ignite = 0, position = 0; };
    std::vector<Lamp> lamps;
    std::vector<Bucket> buckets;
    double perimeter = 1;
    LightStyle style;
    std::shared_ptr<const std::vector<Curve>> curves;
    std::vector<Track> tracks;
    std::vector<float> from, value, envelope;
    double start = 0;        // zero of the curves: the last change of the mode
    double since = -1;       // first frame of this mode, for the ten minutes of the festive one
    double off = -1;         // the wave of going out started here
    double last = 0;         // last calculated frame
    bool igniting = false, fresh = true, drawn = false;

    void prepare() {
        curves = style.reduceMotion ? nullptr : bakeCurves(style.mode, style.speed, perimeter);
        for (std::size_t i = 0; i < lamps.size(); ++i) {
            Track& t = tracks[i];
            t.position = std::clamp(lamps[i].s / perimeter, 0., 1.);
            t.ignite = .4 + 2 * lamps[i].s / perimeter;
            if (!curves) continue;
            const auto a = assign(style.mode, perimeter, lamps[i]);
            t.curve = a.curve;
            t.offset = (*curves)[static_cast<std::size_t>(a.curve)].period * (1 - a.phase);
        }
    }
    bool dark(double t) const { return off >= 0 && (style.reduceMotion || t - off >= 1.55); }
};

LightEngine::LightEngine(const Layout& l, LightStyle style)
    : state_(std::make_shared<State>()), lamps_(l.lamps.size(), 0.f), buckets_(l.buckets.size(), 0.f) {
    State& s = *state_;
    s.lamps = l.lamps;
    s.buckets = l.buckets;
    s.perimeter = std::max(l.perimeter, 1.);
    s.style = style;
    s.tracks.resize(l.lamps.size());
    s.value.resize(l.lamps.size());
    s.envelope.resize(l.lamps.size());
    s.prepare();
}

void LightEngine::setStyle(LightStyle style, double t) {
    State& s = *state_;
    const LightStyle before = std::exchange(s.style, style);
    // The energy saver only changes the frame rate.
    if (before.mode == style.mode && before.speed == style.speed && before.reduceMotion == style.reduceMotion) return;
    s.prepare();
    s.from.clear();
    if (!style.reduceMotion && s.drawn) s.from = lamps_;
    s.igniting = false;
    s.fresh = true;
    s.start = s.since = t;
}

void LightEngine::ignite(double t) {
    State& s = *state_;
    s.start = s.since = t;
    s.off = -1;
    s.from.clear();
    s.igniting = s.fresh = true;
}

void LightEngine::extinguish(double t) {
    if (state_->off >= 0) return;
    state_->off = t;
    state_->fresh = true;
}

bool LightEngine::still(double t) const {
    const State& s = *state_;
    return !s.fresh && (s.style.reduceMotion || s.dark(t));
}

void LightEngine::frame(double now) {
    State& s = *state_;
    // The steady light drifts by 6% in seconds. Five steps a second look the same and cost a third.
    const bool settled = s.style.mode == Mode::Steady && !s.fresh && s.off < 0 && now - s.start > 3;
    if (settled && now >= s.last && now - s.last < .19) return;
    s.last = now;
    if (s.since < 0) s.since = now;
    const double t = std::max(0., now - s.start);
    const bool move = !s.style.reduceMotion, festive = s.style.mode == Mode::Festive;
    const double power = festive ? 1 : .8;
    // After ten minutes the controller calms down: half the depth.
    const float soft = festive ? static_cast<float>(std::clamp((now - s.since - 600) / 5, 0., 1.)) : 0;
    // Steps below one level of 255 do not reach the screen, so they are not worth a repaint.
    const auto show = [&](float& shown, float v) {
        if (s.fresh || std::abs(v - shown) > .004f || (v == 0 && shown != 0)) shown = v;
    };
    for (std::size_t i = 0; i < s.lamps.size(); ++i) {
        const auto& track = s.tracks[i];
        float level = 1, envelope = 1;
        if (move) {
            level = static_cast<float>((*s.curves)[static_cast<std::size_t>(track.curve)].at(t + track.offset));
            if (soft > 0) level = level * (1 - soft) + (.5f + .5f * level) * soft;
            level = static_cast<float>(std::pow(static_cast<double>(level), power));
            if (s.igniting) envelope = static_cast<float>(std::clamp((t - track.ignite) / .25, 0., 1.));
        }
        if (s.off >= 0) envelope *= move ? static_cast<float>(1 - std::clamp((now - s.off - 1.3 * track.position) / .2, 0., 1.)) : 0.f;
        float v = level * static_cast<float>(s.lamps[i].g) * envelope;
        if (!s.from.empty() && t < .4) {
            const auto k = static_cast<float>(t / .4), e = k * k * (3 - 2 * k);
            v = s.from[i] * (1 - e) + v * e;
        }
        s.value[i] = v = std::min(v, 1.f);  // a candle peaks a little above one
        s.envelope[i] = envelope;
        show(lamps_[i], v);
    }
    for (std::size_t b = 0; b < s.buckets.size(); ++b) {
        const auto& members = s.buckets[b].lamps;
        float sum = 0, open = 0;
        for (int m : members) { sum += s.value[static_cast<std::size_t>(m)]; open += s.envelope[static_cast<std::size_t>(m)]; }
        const auto n = static_cast<float>(members.size());
        // Several lamps share a bucket, so its light never falls deeper than half.
        show(buckets_[b], members.empty() ? (s.dark(now) ? 0.f : 1.f) : std::min(1.f, .5f * open / n + .5f * sum / n));
    }
    s.fresh = false;
    s.drawn = true;
}
}

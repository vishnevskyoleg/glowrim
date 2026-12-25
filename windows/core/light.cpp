// Port of Blink.swift and LightDriver.swift from the Mac app. tests/light/mac.sh compares the two.
#include "core/light.hpp"
#include <cmath>
#include <optional>
#include <utility>

namespace glow {
namespace {
struct Curve {
    double period = 1;
    std::vector<float> values;  // evenly spaced, the last one repeats the first
    // Brightness at a moment given in periods. The whole part does not matter, negative numbers work too.
    float at(double cycles) const {
        const double x = (cycles - std::floor(cycles)) * static_cast<double>(values.size() - 1);
        const std::size_t i = std::min(values.size() - 1, static_cast<std::size_t>(x)), next = std::min(values.size() - 1, i + 1);
        const auto f = static_cast<float>(x - static_cast<double>(i));
        return values[i] * (1 - f) + values[next] * f;
    }
};
struct Assignment { int curve; double phase; };

constexpr double pi = 3.14159265358979323846;
constexpr int festiveSlots = 16;  // positions along one wave of the running block

double wrap(double x, double m) { return x - m * std::floor(x / m); }
// Place on the perimeter 0..1. Corner lamps may sit before zero.
double along(double s, double perimeter) { return wrap(s / perimeter, 1); }
double smooth(double v) { return v * v * (3 - 2 * v); }

// Filament inertia: the brightness follows the target, faster up than down.
template <class Target>
Curve filament(double period, double attack, double decay, double rate, Target target, double power = .8) {
    // The points divide the period evenly, so the loop closes without a jump.
    const int every = std::max(1, static_cast<int>(240 / rate));
    const int points = std::max(2, static_cast<int>(std::round(period * 240 / every))), n = points * every;
    const double dt = period / n, up = 1 - std::exp(-dt / attack), down = 1 - std::exp(-dt / decay);
    // Five seconds of run-up instead of a whole period: at least 20 time constants.
    const int lead = std::min(n, 5 * 240);
    double level = target((n - lead) * dt);
    Curve c;
    c.period = period;
    c.values.reserve(static_cast<std::size_t>(points) + 1);
    const auto step = [&](int i) {
        const double t = target(i * dt);
        level += (t - level) * (t > level ? up : down);
    };
    for (int i = n - lead; i < n; ++i) step(i);
    for (int i = 0; i < n; ++i) {
        step(i);
        if (i % every == 0) c.values.push_back(static_cast<float>(power == 1 ? level : std::pow(std::max(0., level), power)));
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

// Comets, one for about 1500 of the perimeter. The period is the same on every display.
void chase(std::vector<Curve>& out, double sp) {
    constexpr double head = 350. / 1500;
    const double period = 1500. / 160 * sp;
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
            return x >= at && x < at + .3 ? 1. : .55 + .03 * std::sin(4 * pi * x / period);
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
            // 10, 28 and 56 waves in the loop.
            return std::min(1., .70 + .22 * std::sin(2 * pi * x / (2.3 * sp) + a) + .08 * std::sin(2 * pi * 28 * x / period + b)
                                    + .03 * std::sin(2 * pi * 56 * x / period + c));
        }));
    }
}

// Six programs of a real controller on four channels, 12-20 s each.
void festive(std::vector<Curve>& out, double sp) {
    struct Program { double length; int kind; };
    constexpr Program programs[] = {{16, 0}, {14, 1}, {18, 2}, {13, 3}, {17, 4}, {15, 5}};
    constexpr int count = 6;
    constexpr double total = 93, lo = .08, wave = 3.75;
    for (int ch = 0; ch < 4; ++ch) for (int slot = 0; slot < festiveSlots; ++slot) {
        const double pos = (slot + .5) / festiveSlots;
        SplitMix r{static_cast<std::uint64_t>(777 + ch * 31 + slot * 131)};
        std::vector<double> flashes;
        // One spark between the common bursts and never closer than half a second to them:
        // more would be the fourth flash in a second at the fast speed.
        for (int i = 0; i < 10; ++i) flashes.push_back(2 * i + .5 + r.next());
        const auto value = [&](int kind, double t) {
            switch (kind) {
            case 0: {  // odd and even channels with a dark pause
                const double c = wrap(t, 1.333);
                if (c < .36) return ch % 2 == 0 ? 1. : lo;
                if (c < .667) return lo;
                return c < 1.027 && ch % 2 == 1 ? 1. : lo;
            }
            case 1:    // a bright block runs around, channels step inside
                if (wrap(t / wave - pos, 1) < .33) return 1.;
                return ch == static_cast<int>(wrap(t, 1) / .25) ? .4 : lo;
            case 2:    // slow flow
                return lo + (1 - lo) * (.5 + .5 * std::cos(2 * pi * t / 2.5 + (ch % 2 == 0 ? 0 : pi / 2)));
            case 3:    // all together
                return .15 + .85 * (.5 + .5 * std::cos(2 * pi * t / 1.6));
            case 4: {  // two channels at a time, a common pause every second
                if (wrap(t, 1) > .75) return lo;
                const int k = static_cast<int>(wrap(t, 1) / .25);
                return ch == k || ch == (k + 1) % 4 ? 1. : lo;
            }
            default:   // sparks with a common burst every two seconds
                if (wrap(t, 2) < .25) return 1.;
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
                    // The programs flow into each other and never fall into the dark. The next one
                    // comes in from a negative time and goes on without a jump.
                    const double k = (t - (length - blend)) / blend;
                    const double b = value(programs[(n + 1) % count].kind, t - length);
                    return std::max(a * (1 - k) + b * k, .5 * std::sin(pi * k));
                }
                begin += length;
            }
            return 1.;
        }, 1));
    }
}
using Curves = std::shared_ptr<const std::vector<Curve>>;

Curves curvesFor(const LightStyle& style) {
    // The last set is shared: a second display and a rebuilt garland calculate nothing.
    static Curves last;
    static LightStyle made;
    if (last && made.mode == style.mode && made.speed == style.speed && made.reduceMotion == style.reduceMotion) return last;
    auto out = std::make_shared<std::vector<Curve>>();
    const double sp = factor(style.speed);
    if (style.reduceMotion) out->push_back({1, {.976f, .976f}});
    else switch (style.mode) {
    case Mode::Steady: steady(*out); break;
    case Mode::Breathe: breathe(*out, sp); break;
    case Mode::Chase: chase(*out, sp); break;
    case Mode::Twinkle: twinkle(*out, sp); break;
    case Mode::Wave: wave(*out, sp); break;
    case Mode::Sparks: sparks(*out, sp); break;
    case Mode::Candle: candle(*out, sp); break;
    case Mode::Festive: festive(*out, sp); break;
    }
    made = style;
    return last = out;
}

Assignment assign(Mode mode, double p, const Lamp& u) {
    SplitMix r{static_cast<std::uint64_t>(u.j * 1e12)};
    const auto id = static_cast<std::uint64_t>(std::abs(static_cast<std::int64_t>(u.family)));
    const int family = static_cast<int>(id * 2654435761u % 24);
    const double place = along(u.s, p);
    // Chase, wave and festive fit a whole number of waves, so the last lamp and the first one meet without a jump.
    switch (mode) {
    case Mode::Steady: return {static_cast<int>(u.j * 6) % 6, r.next()};
    // The far corner is late by 0.15 of the period.
    case Mode::Breathe: return {0, .075 * (1 - std::cos(2 * pi * place)) + (r.next() - .5) * .08};
    case Mode::Chase: return {0, place * std::max(2., std::round(p / 1500)) + (r.next() - .5) * .06};
    case Mode::Wave: return {0, place * std::max(2., std::round(p / 950))};
    case Mode::Twinkle: return {family, std::fmod(static_cast<double>(id) * .618, 1) + u.j * .09 / 30};
    case Mode::Sparks: { const int curve = static_cast<int>(r.next() * 16) % 16; return {curve, r.next()}; }
    case Mode::Candle: return {family, 0};
    case Mode::Festive: break;
    }
    const double x = wrap(place * std::max(1., std::round(p / 600)), 1);
    return {u.channel * festiveSlots + std::min(festiveSlots - 1, static_cast<int>(x * festiveSlots)), 0};
}

float smooth01(double x) { const auto k = static_cast<float>(std::clamp(x, 0., 1.)); return k * k * (3 - 2 * k); }

// The time of a mode belongs to the program, not to a window: a new display or a rebuilt garland goes on in step
// with the others. It starts again with another mode and when the lamps light up in a wave. One thread draws.
struct Clock {
    bool set = false;
    int scene = 0;           // mode, -1 when Windows animations are off
    double pace = 1, epoch = 0, soft = 0;
    void advance(const LightStyle& style, bool ignite, double t) {
        const int next = style.reduceMotion ? -1 : static_cast<int>(style.mode);
        const double speed = factor(style.speed);
        if (!set) {
            *this = {true, next, speed, ignite ? t : 0, t};
        } else if (scene != next || (ignite && t - epoch > .5)) {  // displays are set up one after another in milliseconds
            *this = {true, next, speed, t, t};
        } else if (pace != speed) {
            epoch = t - (t - epoch) * speed / pace;                // another speed keeps the place: a comet does not jump
            pace = speed;
        }
    }
} shared;
constexpr double blend = .4, igniteTotal = 2.65, fadeTotal = 1.5;
}

struct LightEngine::State {
    struct Track { std::size_t curve = 0; double phase = 0, position = 0; };
    std::vector<Lamp> lamps;
    std::vector<Bucket> buckets;
    double perimeter = 1;
    LightStyle style;
    Curves curves;
    std::vector<Track> tracks;
    std::vector<float> from, value, envelope;
    double epoch = 0, soft = 0;                 // from the shared clock
    double changed = 0, last = 0;               // last change of the mode, last calculated frame
    std::optional<double> igniting, off;        // start of the wave
    bool joined = false, fresh = true, drawn = false;

    void prepare() {
        curves = curvesFor(style);
        for (std::size_t i = 0; i < lamps.size(); ++i) {
            const auto a = style.reduceMotion ? Assignment{0, 0} : assign(style.mode, perimeter, lamps[i]);
            // Without animations all lamps go on and off together.
            tracks[i] = {static_cast<std::size_t>(a.curve), a.phase, style.reduceMotion ? 0 : along(lamps[i].s, perimeter)};
        }
    }
    void join(bool ignite, double t) {
        shared.advance(style, ignite, t);
        epoch = shared.epoch;
        soft = shared.soft;
        joined = true;
    }
    bool dark() const { return off && !fresh && last - *off >= fadeTotal; }
};

void LightEngine::restartClock() { shared = {}; }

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
    s.join(false, t);
    if (s.drawn) s.from = lamps_;
    s.igniting.reset();
    s.changed = t;
    s.fresh = true;
}

void LightEngine::ignite(double t) {
    State& s = *state_;
    s.join(true, t);
    if (s.drawn) s.from = lamps_;
    s.off.reset();
    s.igniting = s.changed = t;
    s.fresh = true;
}

void LightEngine::extinguish(double t) {
    if (state_->off) return;
    state_->off = t;
    state_->fresh = true;
}

bool LightEngine::still(double) const {
    const State& s = *state_;
    return !s.fresh && (s.dark() || (s.style.reduceMotion && s.from.empty() && !s.igniting && !s.off));
}

void LightEngine::frame(double now) {
    State& s = *state_;
    if (!s.joined) s.join(false, now);
    // The steady light drifts by 6% in seconds. Five steps a second look the same and cost a third.
    const bool settled = s.style.mode == Mode::Steady && !s.fresh && s.from.empty() && !s.igniting && !s.off;
    if (settled && now >= s.last && now - s.last < .19) return;
    s.last = now;
    if (s.igniting && now - *s.igniting > igniteTotal) s.igniting.reset();
    if (!s.from.empty() && now - s.changed >= blend) s.from.clear();
    const float mix = s.from.empty() ? 1 : smooth01((now - s.changed) / blend);
    // After ten minutes the festive controller calms down: half the depth.
    const bool festive = s.style.mode == Mode::Festive && !s.style.reduceMotion;
    const float soft = festive ? static_cast<float>(std::clamp((now - s.soft - 600) / 5, 0., 1.)) : 0;
    // Steps below one level of 255 do not reach the screen, so they are not worth a repaint.
    const auto show = [&](float& shown, float v) {
        if (s.fresh || std::abs(v - shown) > .004f || (v == 0 && shown != 0)) shown = v;
    };
    for (std::size_t i = 0; i < s.lamps.size(); ++i) {
        const auto& track = s.tracks[i];
        const Curve& curve = (*s.curves)[track.curve];
        float v = curve.at((now - s.epoch) / curve.period - track.phase), envelope = 1;
        if (soft > 0) v = v * (1 - soft) + (.5f + .5f * v) * soft;
        if (s.igniting) envelope = smooth01((now - *s.igniting - .4 - 2 * track.position) / .25);
        if (s.off) envelope *= 1 - smooth01((now - *s.off - 1.3 * track.position) / .2);
        v *= static_cast<float>(s.lamps[i].g) * envelope;
        if (!s.from.empty()) v = s.from[i] * (1 - mix) + v * mix;
        s.value[i] = v;
        s.envelope[i] = envelope;
        show(lamps_[i], v);
    }
    for (std::size_t b = 0; b < s.buckets.size(); ++b) {
        const auto& members = s.buckets[b].lamps;
        float sum = 0, open = 0;
        for (int m : members) { sum += s.value[static_cast<std::size_t>(m)]; open += s.envelope[static_cast<std::size_t>(m)]; }
        const auto n = static_cast<float>(members.size());
        // Several lamps share a bucket, so its light never falls deeper than half.
        show(buckets_[b], members.empty() ? (s.off && now - *s.off >= fadeTotal ? 0.f : 1.f) : std::min(1.f, .5f * open / n + .5f * sum / n));
    }
    s.fresh = false;
    s.drawn = true;
}
}

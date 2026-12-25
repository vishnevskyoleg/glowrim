#include "core/light.hpp"
#include <cmath>

namespace glow {
struct LightEngine::State {
    std::vector<Lamp> lamps;
    std::vector<Bucket> buckets;
    double perimeter;
    LightStyle style;
};
// STUB (light): the old stage 1 twinkle for every mode except Steady, no waves and no transitions.
LightEngine::LightEngine(const Layout& l, LightStyle style)
    : state_(std::make_shared<State>(State{l.lamps,l.buckets,l.perimeter,style})),
      lamps_(l.lamps.size(),1.f), buckets_(l.buckets.size(),1.f) {}
void LightEngine::setStyle(LightStyle style, double) { state_->style = style; }
void LightEngine::ignite(double) {}
void LightEngine::extinguish(double) {}
bool LightEngine::still(double) const { return state_->style.reduceMotion || state_->style.mode == Mode::Steady; }
void LightEngine::frame(double t) {
    for (std::size_t i = 0; i < lamps_.size(); ++i) {
        const double p = state_->lamps[i].family*2.4;
        lamps_[i] = still(t) ? 1.f : float(.7+.2*std::sin(t*2.3+p)+.1*std::sin(t*4.1+p*2));
    }
    for (std::size_t i = 0; i < buckets_.size(); ++i) {
        float sum = 0;
        for (int l : state_->buckets[i].lamps) sum += lamps_[std::size_t(l)];
        const auto n = state_->buckets[i].lamps.size();
        buckets_[i] = n ? .5f+.5f*sum/float(n) : 1.f;
    }
}
}

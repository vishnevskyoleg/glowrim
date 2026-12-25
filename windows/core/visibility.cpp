#include "core/visibility.hpp"

namespace glow {
// STUB (visibility): only the switch and the pause.
Decision decide(const Settings& s, const SystemState& st) {
    Decision d;
    d.eco = st.energySaver || st.onBattery;
    d.reduceMotion = !st.animations;
    const bool paused = s.hiddenUntil > st.now;
    d.reason = !s.enabled ? Reason::Off : paused ? Reason::Paused : Reason::None;
    d.visible.assign(st.screens.size(),d.reason == Reason::None);
    if (paused) d.wakeAt = s.hiddenUntil;
    return d;
}
std::int64_t nextMorning(std::int64_t now, int offset) {
    const std::int64_t local = now+offset, day = 86400, eight = 8*3600;
    std::int64_t next = local/day*day+eight;
    if (next <= local) next += day;
    return next-offset;
}
void Fade::set(double target, double t, double seconds) {
    from_ = at(t); to_ = target; start_ = t; end_ = t+seconds;
}
double Fade::at(double t) const {
    return t >= end_ ? to_ : t <= start_ ? from_ : from_+(to_-from_)*(t-start_)/(end_-start_);
}
}

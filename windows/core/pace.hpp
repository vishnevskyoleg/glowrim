#pragma once
// How often the snow is drawn and how it is sent to Windows. Pure, the caller measures the cost.
#include <algorithm>
#include <array>
#include <utility>

namespace glow {
// Lights are fine at 15 frames a second, falling flakes are not: at that rate they move in visible steps.
// 30 a second as long as the snow takes a small part of one processor core, then 20, then 15.
// On battery always 10, together with the lights.
class SnowPace {
public:
    static constexpr double most = .12, enough = .11; // parts of one core: slow down above, speed up below
    static constexpr double calm = 2, longest = 60;   // seconds below enough before a faster rate is tried
    static constexpr double proven = 30;              // a faster rate that lasted so long was no mistake
    // Between enough and most the faster rate would do, but only just. It is tried too, much less often: if the load
    // sways over the limit, the snow must not go up and down with it.
    static constexpr double doubt = 10, longestDoubt = 600, provenDoubt = 300;
    int rate(bool eco) const { return eco ? 10 : rates[step_]; }
    // Seconds that the snow of one frame took, without the lights: they keep their own rhythm, so a slower snow
    // would only look more expensive. Not for frames on battery, there are fewer flakes in them.
    void spent(double seconds) {
        if (!(seconds >= 0)) return;
        // The middle one of three: one stuck frame, as after sleep, is not a slow computer.
        const double older = std::exchange(older_,last_), newer = std::exchange(last_,seconds);
        seconds = std::min(std::max(std::min(older,newer),std::min(std::max(older,newer),seconds)),.02);
        cost_ = cost_ < 0 ? seconds : cost_+(seconds-cost_)*.1;
        const double frame = 1./rates[step_];
        ++seen_;
        held_ += frame;
        if (tried_ == Try::Sure && held_ >= proven) wait_ = calm;
        if (tried_ == Try::Doubtful && held_ >= provenDoubt) doubt_ = doubt;
        if (step_ < 2 && seen_ >= 15 && cost_*rates[step_] > most) {
            // Back soon after a try: the load comes and goes, so the next try waits twice as long.
            if (tried_ == Try::Sure && held_ < proven) wait_ = std::min(wait_*2,longest);
            if (tried_ == Try::Doubtful && held_ < provenDoubt) doubt_ = std::min(doubt_*2,longestDoubt);
            move(step_+1,Try::No);
            return;
        }
        if (!step_) return;
        const double faster = cost_*rates[step_-1];
        quiet_ = faster < enough ? quiet_+frame : 0;
        near_ = faster < most ? near_+frame : 0;
        if (quiet_ >= wait_) move(step_-1,Try::Sure);
        else if (near_ >= std::max(doubt_,wait_)) move(step_-1,Try::Doubtful);
    }
private:
    static constexpr int rates[] = {30,20,15};
    enum class Try { No, Sure, Doubtful };
    void move(int step, Try tried) { step_ = step; tried_ = tried; seen_ = 0; held_ = quiet_ = near_ = 0; }
    int step_ = 0, seen_ = 0;
    double cost_ = -1, last_ = 0, older_ = 0, quiet_ = 0, near_ = 0, held_ = 0, wait_ = calm, doubt_ = doubt;
    Try tried_ = Try::No; // the present rate is a try after a slower one
};

// One rectangle around all flakes is almost the whole display. Several small ones carry less, but each is a call of
// its own. Which is faster depends on the computer, so both are timed in turn and the small ones have to win clearly.
class SendChoice {
public:
    static constexpr int tries = 12;       // frames of each kind
    static constexpr double better = .8;   // of the time of the whole
    bool parts() const { return decided() ? parts_ : count_%2 != 0; }
    bool decided() const { return count_ >= 2*tries; }
    // Windows did not take a part. From now on the whole picture only.
    void refused() { count_ = 2*tries; parts_ = false; }
    // How long the frame took that was sent the way parts() said.
    void took(double seconds) {
        if (decided()) return;
        times_[std::size_t(count_%2)][std::size_t(count_/2)] = seconds;
        if (++count_ < 2*tries) return;
        for (auto& t : times_) std::ranges::sort(t);
        parts_ = times_[1][tries/2] < times_[0][tries/2]*better;
    }
private:
    std::array<std::array<double,tries>,2> times_{};
    int count_ = 0;
    bool parts_ = false;
};
}

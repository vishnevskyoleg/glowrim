#pragma once
// Reads what core/visibility needs and notices when it changes.
#include "win/host.hpp"

namespace glow {
class VisibilityWatch : public Module {
public:
    // Registers hooks and notifications. Posts msg::Visibility after a change.
    explicit VisibilityWatch(Host& host);
    ~VisibilityWatch() override;
    bool message(UINT, WPARAM, LPARAM, LRESULT&) override;
    void updated() override; // sets the timers for Decision::wakeAt and Decision::recheck
    SystemState read(std::span<const Rect> screens) const;
private:
    struct State;
    Host& host_;
    std::unique_ptr<State> state_;
};
}

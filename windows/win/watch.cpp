#include "win/watch.hpp"
#include <ctime>

namespace glow {
struct VisibilityWatch::State {};
VisibilityWatch::VisibilityWatch(Host& host) : host_(host), state_(std::make_unique<State>()) {}
VisibilityWatch::~VisibilityWatch() { KillTimer(host_.window(),timer::Visibility); }
// STUB (visibility): only the pause and the animation setting.
bool VisibilityWatch::message(UINT m, WPARAM w, LPARAM, LRESULT& result) {
    if (m == WM_SETTINGCHANGE) PostMessageW(host_.window(),msg::Visibility,0,0);
    if (m != WM_TIMER || w != timer::Visibility) return false;
    PostMessageW(host_.window(),msg::Visibility,0,0);
    result = 0;
    return true;
}
void VisibilityWatch::updated() {
    if (host_.decision().wakeAt) SetTimer(host_.window(),timer::Visibility,30000,nullptr);
    else KillTimer(host_.window(),timer::Visibility);
}
SystemState VisibilityWatch::read(std::span<const Rect> screens) const {
    SystemState s;
    s.screens.assign(screens.begin(),screens.end());
    s.now = std::time(nullptr);
    BOOL on = TRUE;
    if (SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&on,0)) s.animations = on;
    return s;
}
}

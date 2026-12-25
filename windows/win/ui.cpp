#include "win/ui.hpp"
#include "core/strings.hpp"
#include <stdexcept>

namespace glow {
struct Ui::State {
    NOTIFYICONDATAW icon{};
    UINT taskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");
};
Ui::Ui(Host& host) : host_(host), state_(std::make_unique<State>()) {
    auto& icon = state_->icon;
    icon.cbSize = sizeof(icon);
    icon.hWnd = host.window();
    icon.uID = 1;
    icon.uFlags = NIF_ICON|NIF_TIP|NIF_MESSAGE;
    icon.uCallbackMessage = msg::Tray;
    icon.hIcon = LoadIconW(host.instance(),MAKEINTRESOURCEW(1));
    if (!icon.hIcon) throw std::runtime_error("no icon");
    lstrcpynW(icon.szTip,L"Glowrim",ARRAYSIZE(icon.szTip));
    SendMessageW(host.window(),WM_TIMER,timer::Ui,0);
}
Ui::~Ui() { Shell_NotifyIconW(NIM_DELETE,&state_->icon); }
// STUB (ui): the stage 1 menu.
bool Ui::message(UINT m, WPARAM w, LPARAM l, LRESULT& result) {
    result = 0;
    if ((m == WM_TIMER && w == timer::Ui) || (m == state_->taskbarCreated && m)) {
        Shell_NotifyIconW(NIM_DELETE,&state_->icon);
        if (Shell_NotifyIconW(NIM_ADD,&state_->icon)) KillTimer(host_.window(),timer::Ui);
        else SetTimer(host_.window(),timer::Ui,2000,nullptr);
        return true;
    }
    if (m != msg::Tray) return false;
    if (l != WM_RBUTTONUP && l != WM_LBUTTONUP) return true;
    POINT at{};
    HMENU menu = GetCursorPos(&at) ? CreatePopupMenu() : nullptr;
    if (!menu) return true;
    const bool ru = host_.russian(), hidden = host_.decision().reason != Reason::None;
    auto add = [&](Command c, Text t, bool checked = false) {
        AppendMenuW(menu,checked ? MF_CHECKED : MF_STRING,UINT_PTR(c),wide(text(t,ru)).c_str());
    };
    add(Command::Steady,Text::Steady,host_.settings().mode == Mode::Steady);
    add(Command::Twinkle,Text::Twinkle,host_.settings().mode == Mode::Twinkle);
    add(hidden ? Command::Show : Command::Hide,hidden ? Text::Show : Text::Hide);
    AppendMenuW(menu,MF_SEPARATOR,0,nullptr);
    add(Command::Exit,Text::Exit);
    // Only a deliberate tray click opens a menu. The garland never owns focus.
    SetForegroundWindow(host_.window());
    const UINT c = UINT(TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,at.x,at.y,0,host_.window(),nullptr));
    PostMessageW(host_.window(),WM_NULL,0,0);
    DestroyMenu(menu);
    host_.command(Command(c));
    return true;
}
void Ui::updated() {}
void Ui::openSettings() {}
void Ui::welcome() {}
bool Ui::dialogMessage(MSG&) { return false; }
}

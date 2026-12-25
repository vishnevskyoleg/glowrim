#include "win/ui.hpp"
#include "win/ui_window.hpp"
#include <array>
#include <commctrl.h>
#include <ctime>
#include <stdexcept>
#include <windowsx.h>

namespace glow {
namespace {
constexpr int hotkeyId = 1;
constexpr const wchar_t* links[] = {L"https://github.com/vishnevskyoleg/glowrim/releases",
                                    L"https://github.com/vishnevskyoleg/glowrim",
                                    L"https://github.com/vishnevskyoleg/glowrim/blob/main/LICENSE"};

std::string narrow(std::wstring_view s) {
    std::string out(std::size_t(WideCharToMultiByte(CP_UTF8,0,s.data(),int(s.size()),nullptr,0,nullptr,nullptr)),'\0');
    WideCharToMultiByte(CP_UTF8,0,s.data(),int(s.size()),out.data(),int(out.size()),nullptr,nullptr);
    return out;
}
// "16:30" the way the person set it in Windows.
std::string clock(std::int64_t unix) {
    ULARGE_INTEGER ticks;
    ticks.QuadPart = ULONGLONG(unix+11644473600)*10000000;
    const FILETIME file{ticks.LowPart,ticks.HighPart};
    SYSTEMTIME utc{}, local{};
    wchar_t out[32]{};
    if (!FileTimeToSystemTime(&file,&utc) || !SystemTimeToTzSpecificLocalTime(nullptr,&utc,&local)) return {};
    GetTimeFormatEx(LOCALE_NAME_USER_DEFAULT,TIME_NOSECONDS,&local,nullptr,out,ARRAYSIZE(out));
    return narrow(out);
}
int utcOffset() {
    TIME_ZONE_INFORMATION zone{};
    const DWORD kind = GetTimeZoneInformation(&zone);
    return -int(zone.Bias+(kind == TIME_ZONE_ID_DAYLIGHT ? zone.DaylightBias : kind == TIME_ZONE_ID_STANDARD ? zone.StandardBias : 0))*60;
}
// The number from the properties of this EXE.
std::string version() {
    const HRSRC found = FindResourceW(nullptr,MAKEINTRESOURCEW(1),MAKEINTRESOURCEW(16)); // RT_VERSION
    const HGLOBAL loaded = found ? LoadResource(nullptr,found) : nullptr;
    const auto words = loaded ? static_cast<const DWORD*>(LockResource(loaded)) : nullptr;
    const DWORD count = words ? SizeofResource(nullptr,found)/4 : 0;
    for (DWORD i = 0; i+4 < count; ++i) if (words[i] == 0xFEEF04BD)
        return std::to_string(HIWORD(words[i+2]))+"."+std::to_string(LOWORD(words[i+2]))+"."+std::to_string(HIWORD(words[i+3]));
    return {};
}
struct Menu {
    HMENU handle = CreatePopupMenu();
    ~Menu() { if (handle) DestroyMenu(handle); }
    Menu() = default;
    Menu(const Menu&) = delete;
    Menu& operator=(const Menu&) = delete;
    void add(UINT command, const std::string& name, bool checked = false, UINT more = 0) const {
        std::wstring s = wide(name);
        for (std::size_t i = 0; (i = s.find(L'&',i)) != s.npos; i += 2) s.insert(i,1,L'&');
        AppendMenuW(handle,MF_STRING|(checked ? MF_CHECKED : 0)|more,command,s.c_str());
    }
    void line() const { AppendMenuW(handle,MF_SEPARATOR,0,nullptr); }
    // The parent menu destroys the submenu.
    void sub(Menu& child, const std::string& name) const {
        if (AppendMenuW(handle,MF_POPUP,UINT_PTR(child.handle),wide(name).c_str())) child.handle = nullptr;
    }
};
}

struct Ui::State : UiActions {
    explicit State(Host& h) : host(h) {}
    ~State() override { for (HBITMAP b : pictures) if (b) DeleteObject(b); }

    Host& host;
    NOTIFYICONDATAW icon{};
    UINT taskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");
    Hotkey asked{0,0};
    bool registered = false, hotkeyTaken = false, launchFailed = false, menuOpen = false;
    std::string number = version();
    std::unique_ptr<ResourceArt> art;
    std::array<std::unique_ptr<Image>,6> previews;
    std::array<HBITMAP,6> pictures{};
    int pictureHeight = 0;
    std::unique_ptr<UiWindow> settings, welcome;

    bool paused() const { return host.settings().hiddenUntil > std::time(nullptr); }
    std::string status() const {
        const bool ru = host.russian();
        const Settings& s = host.settings();
        if (!s.enabled) return text(Text::LightsOff,ru);
        if (paused()) return text(Text::HiddenUntil,ru)+std::string(" ")+clock(s.hiddenUntil);
        switch (host.decision().reason) {
        case Reason::None: return text(Text::LightsOn,ru);
        case Reason::FullScreen: return text(Text::HiddenFullScreen,ru);
        default: return text(Text::HiddenLocked,ru);
        }
    }

    FormState formState(Page page) override {
        FormState f;
        f.page = page;
        f.settings = host.settings();
        f.russian = host.russian();
        f.hidden = !f.settings.enabled || paused();
        f.status = status();
        f.version = number;
        f.hotkeyTaken = hotkeyTaken;
        f.launchFailed = launchFailed;
        return f;
    }
    void changeSettings(const Settings& s) override {
        const bool wanted = s.autostart, before = host.settings().autostart;
        host.change(s);
        if (wanted != before) { // App puts the old value back if Windows refused
            launchFailed = host.settings().autostart != wanted;
            refresh();
        }
    }
    void open(HWND from, int link) override {
        const int i = link-id::Releases;
        if (i < 0 || i >= int(std::size(links))) return;
        if (reinterpret_cast<INT_PTR>(ShellExecuteW(from,L"open",links[i],nullptr,nullptr,SW_SHOWNORMAL)) > 32) return;
        const std::wstring message = wide(text(Text::LinkFailed,host.russian()))+L"\n"+links[i];
        MessageBoxW(from,message.c_str(),L"Glowrim",MB_OK|MB_ICONWARNING);
    }
    const Image& preview(Model m) override {
        auto& p = previews[std::size_t(m)];
        if (!p) {
            p = std::make_unique<Image>();
            try {
                if (!art) art = std::make_unique<ResourceArt>();
                *p = art->load(900+int(m));
            } catch (const std::exception&) {} // the name under an empty place is still enough to choose
        }
        return *p;
    }
    HBITMAP picture(Model m, int height) {
        if (height != pictureHeight) {
            for (HBITMAP& b : pictures) { if (b) DeleteObject(b); b = nullptr; }
            pictureHeight = height;
        }
        HBITMAP& b = pictures[std::size_t(m)];
        const Image& whole = preview(m);
        if (!b && whole.w > 0) {
            // The middle of the preview, three to one: only the branch.
            Image part(whole.w,whole.w/3), small(height*3,height);
            const int top = std::max(0,(whole.h-part.h)/2);
            for (int y = 0; y < part.h; ++y) for (int x = 0; x < part.w; ++x) part.at(x,y) = whole.at(x,std::min(whole.h-1,top+y));
            drawPicture(small,part,{0,0,small.w,small.h},0);
            b = bitmapFrom(small);
        }
        return b;
    }

    void refresh() {
        for (UiWindow* w : {settings.get(),welcome.get()}) if (w) w->refresh();
    }
    void tooltip() {
        const std::wstring tip = L"Glowrim. "+wide(status());
        if (tip == icon.szTip) return;
        lstrcpynW(icon.szTip,tip.c_str(),ARRAYSIZE(icon.szTip));
        Shell_NotifyIconW(NIM_MODIFY,&icon);
    }
    // Again: ask even if the same shortcut was refused before.
    void hotkey(bool again) {
        const Hotkey wanted = host.settings().hotkey;
        if (wanted == asked && (registered || !wanted.key || !again)) return;
        if (registered) UnregisterHotKey(host.window(),hotkeyId);
        asked = wanted;
        registered = wanted.key && RegisterHotKey(host.window(),hotkeyId,wanted.modifiers|MOD_NOREPEAT,wanted.key);
        hotkeyTaken = wanted.key && !registered;
    }
    void addIcon() {
        // TaskbarCreated also arrives after a DPI change, when the old icon is still there.
        Shell_NotifyIconW(NIM_DELETE,&icon);
        HICON sharp = nullptr;
        if (SUCCEEDED(LoadIconMetric(host.instance(),MAKEINTRESOURCEW(1),LIM_SMALL,&sharp))) {
            if (icon.hIcon) DestroyIcon(icon.hIcon);
            icon.hIcon = sharp;
        }
        if (!Shell_NotifyIconW(NIM_ADD,&icon)) {
            SetTimer(host.window(),timer::Ui,2000,nullptr); // Explorer may be not ready right after sign-in
            return;
        }
        KillTimer(host.window(),timer::Ui);
        NOTIFYICONDATAW v = icon;
        v.uVersion = NOTIFYICON_VERSION_4;
        Shell_NotifyIconW(NIM_SETVERSION,&v);
    }

    void menu(POINT at);
};

void Ui::State::menu(POINT at) {
    if (menuOpen) return;
    const bool ru = host.russian(), hidden = !host.settings().enabled || paused();
    const Settings& s = host.settings();
    const std::int64_t now = std::time(nullptr);
    Menu m, look, pattern;
    if (!m.handle || !look.handle || !pattern.handle) return;
    auto t = [ru](Text id) { return std::string(text(id,ru)); };
    auto until = [&](Text name, std::int64_t time) { return t(name)+" ("+t(Text::UntilTime)+" "+clock(time)+")"; };

    m.add(0,status(),false,MF_GRAYED);
    m.line();
    std::string toggle = t(hidden ? Text::Show : Text::Hide);
    if (registered) toggle += "\t"+keyName(asked);
    m.add(UINT(hidden ? Command::Show : Command::Hide),toggle);
    m.add(UINT(Command::PauseHour),until(Text::HideHour,now+3600));
    m.add(UINT(Command::PauseMorning),until(Text::HideMorning,nextMorning(now,utcOffset())));
    m.line();
    const UINT dpi = GetDpiForSystem();
    for (const ModelInfo& info : models()) {
        const int i = int(info.model);
        look.add(UINT(id::Model+i),title(info.model,ru),s.model == info.model);
        MENUITEMINFOW item{};
        item.cbSize = sizeof(item);
        item.fMask = MIIM_BITMAP;
        item.hbmpItem = picture(info.model,MulDiv(18,int(dpi),96));
        if (item.hbmpItem) SetMenuItemInfoW(look.handle,UINT(id::Model+i),FALSE,&item);
    }
    for (Mode mode : orderedModes) pattern.add(UINT(id::Mode+int(mode)),title(mode,ru),s.mode == mode);
    CheckMenuRadioItem(pattern.handle,id::Mode,id::Mode+8,UINT(id::Mode+int(s.mode)),MF_BYCOMMAND);
    m.sub(look,t(Text::Look));
    m.sub(pattern,t(Text::Pattern));
    m.line();
    m.add(UINT(Command::Settings),t(Text::SettingsMenu));
    m.add(UINT(id::Releases),t(Text::Releases));
    m.add(UINT(id::Tab+int(Page::About)),t(Text::AboutMenu));
    m.line();
    m.add(UINT(Command::Exit),t(Text::Exit));

    // Only a deliberate tray click opens a menu. The garland never owns focus.
    menuOpen = true;
    SetForegroundWindow(host.window());
    const UINT side = GetSystemMetrics(SM_MENUDROPALIGNMENT) ? TPM_RIGHTALIGN : TPM_LEFTALIGN;
    const int c = int(TrackPopupMenuEx(m.handle,TPM_RETURNCMD|TPM_RIGHTBUTTON|TPM_BOTTOMALIGN|side,at.x,at.y,host.window(),nullptr));
    PostMessageW(host.window(),WM_NULL,0,0);
    menuOpen = false;

    if (c >= id::Model && c < id::Mode+9) {
        Settings next = host.settings();
        if (applyItem(next,c,1)) {
            // A new look nobody sees would be a surprise, so choosing it lights the garland.
            next.enabled = true;
            next.hiddenUntil = 0;
            changeSettings(next);
        }
    } else if (c == id::Releases) open(host.window(),c);
    else if (c == id::Tab+int(Page::About)) {
        host.command(Command::Settings);
        if (settings && settings->open()) settings->page(Page::About);
    } else if (c > 0) host.command(Command(c));
}

Ui::Ui(Host& host) : host_(host), state_(std::make_unique<State>(host)) {
    allowDarkMode();
    auto& icon = state_->icon;
    icon.cbSize = sizeof(icon);
    icon.hWnd = host.window();
    icon.uID = 1;
    icon.uFlags = NIF_ICON|NIF_TIP|NIF_SHOWTIP|NIF_MESSAGE;
    icon.uCallbackMessage = msg::Tray;
    lstrcpynW(icon.szTip,L"Glowrim",ARRAYSIZE(icon.szTip));
    state_->addIcon();
    state_->hotkey(true);
}
Ui::~Ui() {
    Shell_NotifyIconW(NIM_DELETE,&state_->icon);
    if (state_->icon.hIcon) DestroyIcon(state_->icon.hIcon);
    if (state_->registered) UnregisterHotKey(host_.window(),hotkeyId);
}

bool Ui::message(UINT m, WPARAM w, LPARAM l, LRESULT& result) {
    result = 0;
    if ((m == WM_TIMER && w == timer::Ui) || (m == state_->taskbarCreated && m)) {
        state_->addIcon();
        return true;
    }
    if (m == WM_HOTKEY && w == hotkeyId) {
        host_.command(Command::Toggle);
        return true;
    }
    if (m != msg::Tray) return false;
    // Version 4: the event is in the low word, wParam has the point, also for the keyboard.
    switch (LOWORD(l)) {
    case WM_CONTEXTMENU: case NIN_SELECT: case NIN_KEYSELECT:
        state_->menu({GET_X_LPARAM(w),GET_Y_LPARAM(w)});
        break;
    }
    return true;
}

void Ui::updated() {
    state_->hotkey(false);
    state_->tooltip();
    state_->refresh();
}
void Ui::openSettings() {
    state_->hotkey(true); // the other program may be closed by now
    auto& window = state_->settings;
    if (!window || !window->open()) {
        window.reset();
        state_->launchFailed = false;
        window = std::make_unique<UiWindow>(host_,*state_,Page::Garland);
    } else window->refresh();
    window->show();
}
void Ui::welcome() {
    auto& window = state_->welcome;
    if (!window || !window->open()) {
        window.reset();
        window = std::make_unique<UiWindow>(host_,*state_,Page::Welcome);
    }
    window->show();
    Settings next = host_.settings();
    next.welcomed = true; // seen once is enough, whatever way it is closed
    host_.change(next);
}
bool Ui::dialogMessage(MSG& m) {
    for (UiWindow* w : {state_->settings.get(),state_->welcome.get()}) if (w && w->message(m)) return true;
    return false;
}
}

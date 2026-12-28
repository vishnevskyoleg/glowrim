#include "win/app.hpp"
#include "core/sign.hpp"
#include "core/strings.hpp"
#include <ctime>
#include <stdexcept>

namespace glow {
namespace {
constexpr UINT_PTR saveTimer = timer::App, retryTimer = timer::App+1, lateTimer = timer::App+2;
}
double seconds() {
    static const double period = [] { LARGE_INTEGER f; QueryPerformanceFrequency(&f); return 1./double(f.QuadPart); }();
    LARGE_INTEGER now;
    QueryPerformanceCounter(&now);
    return double(now.QuadPart)*period;
}
std::wstring wide(std::string_view s) {
    std::wstring out(std::size_t(MultiByteToWideChar(CP_UTF8,0,s.data(),int(s.size()),nullptr,0)),L'\0');
    MultiByteToWideChar(CP_UTF8,0,s.data(),int(s.size()),out.data(),int(out.size()));
    return out;
}
std::wstring windowTitle(const std::filesystem::path& profile) {
    return profile.empty() ? L"Glowrim" : L"Glowrim test "+profile.wstring();
}

App::App(HINSTANCE instance, Start start)
    : instance_(instance), start_(std::move(start)), store_(start_.profile), settings_(validate(store_.load())) {
    WNDCLASSW wc{};
    wc.hInstance = instance;
    wc.lpfnWndProc = proc;
    wc.lpszClassName = windowClass;
    if (!RegisterClassW(&wc)) throw std::runtime_error("no window class");
    window_ = CreateWindowExW(WS_EX_TOOLWINDOW,windowClass,windowTitle(start_.profile).c_str(),WS_POPUP,
                              0,0,0,0,nullptr,nullptr,instance,nullptr);
    if (!window_) throw std::runtime_error("no owner window");
    // Windows 10 1803 and later. The usual timer rounds 67 ms up to 78 ms.
    timer_ = CreateWaitableTimerExW(nullptr,nullptr,CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,TIMER_ALL_ACCESS);
    if (!timer_) timer_ = CreateWaitableTimerExW(nullptr,nullptr,0,TIMER_ALL_ACCESS);
    if (!timer_) { DestroyWindow(window_); throw std::runtime_error("no timer"); }
}
App::~App() {
    garlands_.clear();
    if (window_) SetWindowLongPtrW(window_,GWLP_USERDATA,0);
    ui_.reset();
    calm_.reset();
    watch_.reset();
    displays_.reset();
    if (window_) DestroyWindow(window_);
    if (timer_) CloseHandle(timer_);
}

Language systemLanguage() {
    wchar_t name[LOCALE_NAME_MAX_LENGTH]{};
    std::string tag;
    if (LCIDToLocaleName(MAKELCID(GetUserDefaultUILanguage(),SORT_DEFAULT),name,LOCALE_NAME_MAX_LENGTH,0))
        for (const wchar_t* c = name; *c; ++c) tag += char(*c); // only Latin letters and dashes
    return languageOf(tag);
}
Language App::language() const { return resolved(settings_.language,systemLanguage()); }
Look App::look() const {
    return {previewModel_.value_or(settings_.model),settings_.thickness,settings_.edges,lightBackdrop(settings_.backdrop),signResource(settings_.sign,language() == Language::Russian)};
}
LightStyle App::style() const { return {previewMode_.value_or(calm_ ? calm_->shown() : settings_.mode),settings_.speed,decision_.eco,decision_.reduceMotion}; }

void App::updated() {
    if (ui_) ui_->updated();
    if (watch_) watch_->updated();
    if (calm_) calm_->updated();
}

void App::change(const Settings& wanted) {
    const Settings next = validate(wanted), old = settings_;
    if (next == old) return;
    settings_ = next;
    if (next.autostart != old.autostart && !store_.setAutostart(next.autostart)) settings_.autostart = old.autostart;
    SetTimer(window_,saveTimer,400,nullptr); // a slider sends many changes, one write is enough
    rebuild(false);
    decideAgain();
    restyle();
    updated();
    wake();
}
// In a frozen frame the clock of the light stands, so a new mode has to begin with its change already over.
double App::lightTime() const { return frozen_ ? *frozen_-1 : seconds(); }
void App::restyle() {
    const double t = lightTime();
    for (auto& g : garlands_) g->setStyle(style(),t);
}
void App::preview(std::optional<Model> model, std::optional<Mode> mode) {
    if (model == previewModel_ && mode == previewMode_) return;
    previewModel_ = model;
    previewMode_ = mode;
    rebuild(false);
    restyle();
    wake();
}

void App::command(Command c, LPARAM number) {
    Settings s = settings_;
    auto on = [&] { s.enabled = true; s.hiddenUntil = 0; };
    const std::int64_t now = std::time(nullptr);
    switch (c) {
    case Command::Exit: PostQuitMessage(0); return;
    case Command::Settings:
        // The window takes messages before the tray part exists.
        if (!ui_) { start_.command = c; return; } // run opens the window as soon as everything is ready
        // Autostart may have been switched off in Task Manager since the start.
        if (start_.profile.empty() && settings_.autostart != store_.autostart()) {
            settings_.autostart = store_.autostart();
            SetTimer(window_,saveTimer,400,nullptr);
            updated();
        }
        ui_->openSettings();
        return;
    case Command::ReloadSettings: s = store_.load(); break;
    case Command::Steady: s.mode = Mode::Steady; on(); break;
    case Command::Twinkle: s.mode = Mode::Twinkle; on(); break;
    case Command::Hide: s.enabled = false; wave_ = number == 1; break;
    case Command::Show: on(); wave_ = number == 1; break;
    case Command::Toggle: if (s.enabled && s.hiddenUntil <= now) s.enabled = false; else on(); break;
    case Command::SetModel: s.model = Model(number); break;
    case Command::SetMode: s.mode = Mode(number); break;
    case Command::Freeze:
        if (number) frozen_ = seconds(); else frozen_.reset();
        wake();
        return;
    case Command::CalmHour: s.calmUntil = s.calmUntil > now ? 0 : now+calmHour; break;
    case Command::PauseHour: s.hiddenUntil = now+3600; break;
    case Command::PauseMorning: s.hiddenUntil = nextMorning(now); break;
    default: return;
    }
    change(s);
    wave_ = false;
}

LRESULT App::status(Status s) const {
    std::size_t overlays = 0, lamps = 0;
    for (const auto& g : garlands_) { overlays += g->overlays(); lamps += g->lamps(); }
    switch (s) {
    case Status::State:
        return std::ranges::none_of(garlands_,[](const auto& g) { return g->wanted(); }) ? 3 : style().mode == Mode::Steady ? 1 : 2;
    case Status::Frames: return LRESULT(frames_);
    case Status::Skipped: return LRESULT(skipped_);
    case Status::Overlays: return LRESULT(overlays);
    case Status::Lamps: return LRESULT(lamps);
    case Status::Model: return LRESULT(settings_.model);
    case Status::Mode: return LRESULT(settings_.mode);
    case Status::Reason: return LRESULT(decision_.reason);
    case Status::Screens: return LRESULT(garlands_.size());
    case Status::Ticking: return ticking_;
    case Status::ShownMode: return LRESULT(style().mode);
    case Status::LightBackdrop: return built_ && built_->lightBackdrop;
    }
    return -1;
}

// A display may vanish or memory may run out in the middle of a change. The old garland stays, then try again.
void App::rebuild(bool force) noexcept {
    try { build(force); KillTimer(window_,retryTimer); }
    catch (...) { ++skipped_; SetTimer(window_,retryTimer,2000,nullptr); }
}

void App::build(bool force) {
    const auto screens = tidyScreens(displays_->read());
    const Look next = look();
    std::vector<ScreenSpec> before;
    if (!force && built_ == next) for (const auto& g : garlands_) before.push_back(g->screen());
    const ScreenChange diff = compare(before,screens);
    if (diff.add.empty() && diff.remove.empty() && before.size() == garlands_.size()) return;
    std::vector<std::unique_ptr<Garland>> fresh(screens.size());
    // New windows appear before the old ones go, so a change of model does not blink.
    for (int i : diff.add)
        fresh[std::size_t(i)] = std::make_unique<Garland>(instance_,window_,screens[std::size_t(i)],next,style(),art_);
    // Nothing below throws: until here garlands_ is whole.
    for (auto [from,to] : diff.keep) fresh[std::size_t(to)] = std::move(garlands_[std::size_t(from)]);
    const bool blink = !garlands_.empty();
    auto old = std::exchange(garlands_,std::move(fresh));
    built_ = next;
    instant_ = blink;
    decideAgain();
    instant_ = false;
    blink ? tick() : wake();
}

void App::decideAgain() {
    std::vector<Rect> screens, work;
    for (const auto& g : garlands_) {
        screens.push_back(g->screen().bounds);
        if (displays_->standIn()) work.push_back(g->screen().work); // Windows does not know these displays
    }
    const Decision next = decide(settings_,watch_->read(screens,work));
    const double t = seconds();
    const bool styled = next.eco != decision_.eco || next.reduceMotion != decision_.reduceMotion;
    const bool changed = next != decision_;
    decision_ = next;
    for (std::size_t i = 0; i < garlands_.size(); ++i) {
        if (styled) garlands_[i]->setStyle(style(),lightTime());
        // Before show: a garland that appears is already in its place, one that goes out stays where it is.
        if (next.visible[i]) garlands_[i]->slide(i < next.topUp.size() && next.topUp[i],t,instant_ || next.reduceMotion);
        const bool turn = next.visible[i] != garlands_[i]->wanted(), wave = wave_ && turn && !next.reduceMotion;
        if (wave && next.reason == Reason::Off) garlands_[i]->putOut(t);
        else garlands_[i]->show(next.visible[i],t,instant_ || (wave && next.visible[i]));
        if ((first_ || wave) && next.visible[i]) garlands_[i]->ignite(t);
    }
    if (!garlands_.empty()) first_ = false;
    // The windows are looked at every few seconds. The same answer must not draw a frame.
    if (changed) { updated(); wake(); }
}

void App::schedule(double after) {
    LARGE_INTEGER due;
    due.QuadPart = -std::max<LONGLONG>(1,LONGLONG(after*1e7));
    ticking_ = SetWaitableTimer(timer_,&due,0,nullptr,nullptr,FALSE) != 0;
    // An open menu or a dragged window runs its own loop and does not see timer_.
    // This one fires only when the frame is late, so usually never.
    SetTimer(window_,lateTimer,UINT(std::max(0.,after)*1000)+30,nullptr);
}
void App::wake() {
    if (!ticking_ || slow_) { slow_ = false; next_ = seconds(); schedule(0); } // a slow frame is too far away to wait for
}

void App::tick() {
    const double t = seconds();
    POINT cursor{};
    const bool dim = settings_.dimAtCursor && GetCursorPos(&cursor);
    bool good = true, idle = true, hoverable = false, fading = false, settled = true;
    for (auto& g : garlands_) {
        good = g->frame(t,frozen_.value_or(t),settings_.brightness,dim ? &cursor : nullptr) && good;
        fading = fading || g->fading(t);
        idle = idle && g->idle(t);
        settled = settled && g->settled();
        hoverable = hoverable || (dim && g->wanted());
    }
    // Windows may refuse a frame while the session or a display changes. Draw again a bit later.
    good ? ++frames_ : ++skipped_;
    failures_ = good ? 0 : failures_+1;
    slow_ = settled && !hoverable && !fading;
    const double step = fading ? 1./30 : slow_ ? steadyStep : 1./framesPerSecond(style()); // a fade of 0.25 s needs more steps
    if (!good) { schedule(std::min(2.,.1*failures_)); return; }
    if (idle && !hoverable) { CancelWaitableTimer(timer_); KillTimer(window_,lateTimer); ticking_ = false; return; }
    next_ = std::max(next_+step,t+step/4); // keeps the rhythm, never tries to catch up
    schedule(next_-seconds());
}

LRESULT App::message(UINT m, WPARAM w, LPARAM l) {
    switch (m) {
    case msg::Control: command(Command(w),l); return 1;
    case msg::Query: return status(Status(w));
    case msg::Displays: rebuild(false); wake(); return 0;
    case msg::Visibility: decideAgain(); return 0;
    case msg::Calm: restyle(); updated(); wake(); return 0;
    case WM_CLOSE: PostQuitMessage(0); return 0;
    case WM_ENDSESSION: if (w) store_.save(settings_); return 0;
    case WM_TIMER:
        if (w == saveTimer) {
            // An antivirus or a backup may hold the file for a while.
            if (store_.save(settings_)) KillTimer(window_,saveTimer);
            else SetTimer(window_,saveTimer,5000,nullptr);
            return 0;
        }
        if (w == retryTimer) { rebuild(false); return 0; }
        if (w == lateTimer) { tick(); return 0; }
        break;
    case WM_SETTINGCHANGE:
        if (settings_.backdrop == Backdrop::Auto && built_ && *built_ != look()) rebuild(false);
        break;
    }
    LRESULT result = 0;
    for (Module* module : {static_cast<Module*>(displays_.get()),static_cast<Module*>(watch_.get()),static_cast<Module*>(calm_.get()),static_cast<Module*>(ui_.get())})
        if (module && module->message(m,w,l,result)) return result;
    return DefWindowProcW(window_,m,w,l);
}
LRESULT CALLBACK App::proc(HWND hwnd, UINT m, WPARAM w, LPARAM l) noexcept {
    auto app = reinterpret_cast<App*>(GetWindowLongPtrW(hwnd,GWLP_USERDATA));
    if (!app) return DefWindowProcW(hwnd,m,w,l);
    try { return app->message(m,w,l); }
    catch (...) { PostQuitMessage(1); return 0; }
}

int App::run() {
    SetWindowLongPtrW(window_,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(this));
    displays_ = std::make_unique<DisplayWatch>(*this,!start_.profile.empty());
    watch_ = std::make_unique<VisibilityWatch>(*this);
    calm_ = std::make_unique<CalmWatch>(*this);
    ui_ = std::make_unique<Ui>(*this);
    if (start_.command != Command::None && start_.command != Command::Settings) command(start_.command);
    rebuild(true);
    updated();
    if (start_.command == Command::Settings) command(Command::Settings);
    else if (!start_.background && start_.command == Command::None) {
        if (!settings_.welcomed) ui_->welcome();
        // Started by hand, but switched off or hidden last time: without a window it looks as if nothing happened.
        else if (decision_.reason == Reason::Off || decision_.reason == Reason::Paused) command(Command::Settings);
    }
    for (;;) {
        const DWORD got = MsgWaitForMultipleObjectsEx(1,&timer_,INFINITE,QS_ALLINPUT,MWMO_INPUTAVAILABLE);
        if (got == WAIT_FAILED) return 1;
        if (got == WAIT_OBJECT_0) tick();
        MSG m{};
        while (PeekMessageW(&m,nullptr,0,0,PM_REMOVE)) {
            if (m.message == WM_QUIT) {
                store_.save(settings_);
                return int(m.wParam);
            }
            if (ui_->dialogMessage(m)) continue;
            TranslateMessage(&m);
            DispatchMessageW(&m);
        }
    }
}
}

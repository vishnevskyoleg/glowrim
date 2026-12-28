#include "win/calm.hpp"
#include <ctime>
#include <utility>

namespace glow {
bool callInFront(HWND front) {
    DWORD id = 0;
    if (!front || !GetWindowThreadProcessId(front,&id) || id == GetCurrentProcessId()) return false;
    const HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,id);
    if (!process) return false;
    std::wstring path(1024,L'\0'); // the name is at the end, a longer path is not a call program
    DWORD size = DWORD(path.size());
    const bool known = QueryFullProcessImageNameW(process,0,path.data(),&size) != 0;
    CloseHandle(process);
    return known && callProgram(std::wstring_view(path).substr(0,size));
}

bool lightBackdrop(Backdrop backdrop) {
    DWORD value = 0, size = sizeof(value);
    const bool found = RegGetValueW(HKEY_CURRENT_USER,L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                                    L"AppsUseLightTheme",RRF_RT_REG_DWORD,nullptr,&value,&size) == ERROR_SUCCESS;
    return lightBackdrop(backdrop,found ? std::optional<std::uint32_t>(value) : std::nullopt);
}

CalmWatch::~CalmWatch() {
    KillTimer(host_.window(),Look);
    KillTimer(host_.window(),HourEnd);
}
Mode CalmWatch::shown() const { return shownMode(host_.settings(),std::time(nullptr),typing_.typing()); }

void CalmWatch::updated() {
    const Settings& s = host_.settings();
    const Decision& d = host_.decision();
    const HWND window = host_.window();
    const std::int64_t left = s.calmUntil-std::time(nullptr);
    if (left > 0) SetTimer(window,HourEnd,UINT(std::min<std::int64_t>(left,86400)*1000+200),nullptr);
    else KillTimer(window,HourEnd);
    // The hour may end while the PC sleeps. This call then comes before the timer and stops it.
    if (std::exchange(hour_,left > 0) && left <= 0) PostMessageW(window,msg::Calm,0,0);
    // Nobody sees the difference: no reason to wake up every second.
    const bool useful = s.calmWhileTyping && left <= 0 && (s.mode != Mode::Breathe || s.snow) && !d.reduceMotion
        && std::ranges::find(d.visible,true) != d.visible.end();
    if (useful == looking_) return;
    if (useful) looking_ = SetCoalescableTimer(window,Look,1000,nullptr,200) != 0;
    else {
        KillTimer(window,Look);
        looking_ = false;
        const bool was = typing_.typing();
        typing_.reset();
        if (was) PostMessageW(window,msg::Calm,0,0);
    }
}

bool CalmWatch::message(UINT m, WPARAM w, LPARAM, LRESULT& result) {
    if (m == WM_TIMECHANGE) { PostMessageW(host_.window(),msg::Calm,0,0); return false; }
    if (m != WM_TIMER || (w != Look && w != HourEnd)) return false;
    result = 0;
    if (w == HourEnd) { PostMessageW(host_.window(),msg::Calm,0,0); return true; }
    LASTINPUTINFO last{sizeof(last),0};
    POINT p{};
    bool changed = false;
    if (GetLastInputInfo(&last) && GetCursorPos(&p)) changed = typing_.sample(last.dwTime,GetTickCount(),p.x,p.y);
    else { // the lock screen or a secure desktop
        changed = typing_.typing();
        typing_.reset();
    }
    if (changed) PostMessageW(host_.window(),msg::Calm,0,0);
    return true;
}
}

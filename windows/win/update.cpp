#include "win/update.hpp"
#include "core/update.hpp"
#include <commctrl.h>
#include <memory>
#include <shellapi.h>
#include <thread>

namespace glow {
namespace {
constexpr wchar_t windowName[] = L"Glowrim.Update";
constexpr UINT ready = WM_APP + 1; // lParam is an Answer, the window owns it

std::wstring wideText(std::string_view s) {
    std::wstring out(std::size_t(MultiByteToWideChar(CP_UTF8,0,s.data(),int(s.size()),nullptr,0)),L'\0');
    MultiByteToWideChar(CP_UTF8,0,s.data(),int(s.size()),out.data(),int(out.size()));
    return out;
}
// From the properties of the running EXE, so there is one number for everything.
std::string ownVersion() {
    const HRSRC found = FindResourceW(nullptr,MAKEINTRESOURCEW(1),MAKEINTRESOURCEW(16)); // RT_VERSION
    const HGLOBAL loaded = found ? LoadResource(nullptr,found) : nullptr;
    const auto* bytes = static_cast<const BYTE*>(loaded ? LockResource(loaded) : nullptr);
    const DWORD size = found ? SizeofResource(nullptr,found) : 0;
    for (DWORD i = 0; bytes && i+sizeof(VS_FIXEDFILEINFO) <= size; i += 4) {
        const auto* info = reinterpret_cast<const VS_FIXEDFILEINFO*>(bytes+i);
        if (info->dwSignature == VS_FFI_SIGNATURE)
            return std::to_string(HIWORD(info->dwFileVersionMS))+"."+std::to_string(LOWORD(info->dwFileVersionMS))+"."
                +std::to_string(HIWORD(info->dwFileVersionLS));
    }
    return "0";
}

HRESULT CALLBACK opened(HWND hwnd, UINT what, WPARAM, LPARAM, LONG_PTR) noexcept {
    if (what == TDN_CREATED) SetForegroundWindow(hwnd); // the person clicked a second ago and waits for it
    return S_OK;
}

// Lives on the UI thread. One check at a time: a second click waits for the first answer.
struct Check {
    HWND window = nullptr, from = nullptr;
    bool russian = false, busy = false;

    void show(const Answer& answer) {
        const std::string own = ownVersion();
        const Update u = findUpdate(answer.status,answer.text,own);
        const UpdateText t = updateText(u,own,russian);
        const std::wstring title = wideText(t.title), details = wideText(t.details),
                           open = wideText(t.open), later = wideText(notNow[russian]);
        const TASKDIALOG_BUTTON buttons[] = {{IDYES,open.c_str()},{IDCANCEL,later.c_str()}};
        TASKDIALOGCONFIG c{};
        c.cbSize = sizeof(c);
        // The settings window may be closed by now, and the menu has only the hidden main window.
        c.hwndParent = IsWindow(from) && IsWindowVisible(from) ? from : nullptr;
        c.dwFlags = TDF_ALLOW_DIALOG_CANCELLATION | (c.hwndParent ? TDF_POSITION_RELATIVE_TO_WINDOW : 0);
        c.pszWindowTitle = L"Glowrim";
        c.hInstance = GetModuleHandleW(nullptr);
        c.pszMainIcon = MAKEINTRESOURCEW(1);
        c.pszMainInstruction = title.c_str();
        c.pszContent = details.c_str();
        if (open.empty()) c.dwCommonButtons = TDCBF_OK_BUTTON;
        else { c.pButtons = buttons; c.cButtons = 2; c.nDefaultButton = IDYES; }
        c.pfCallback = opened;
        int pressed = 0;
        if (FAILED(TaskDialogIndirect(&c,&pressed,nullptr,nullptr)) || pressed != IDYES) return;
        const std::wstring page = wideText(u.kind == Update::Available ? std::string_view(u.page) : releasesPage);
        if (reinterpret_cast<INT_PTR>(ShellExecuteW(nullptr,L"open",page.c_str(),nullptr,nullptr,SW_SHOWNORMAL)) > 32) return;
        const std::wstring sorry = (russian ? L"Windows не открыла браузер. Адрес страницы:\n"
                                            : L"Windows did not open the browser. The page address:\n")+page;
        MessageBoxW(c.hwndParent,sorry.c_str(),L"Glowrim",MB_OK|MB_ICONWARNING);
    }
};
Check check;

LRESULT CALLBACK proc(HWND hwnd, UINT m, WPARAM w, LPARAM l) noexcept {
    if (m != ready) return DefWindowProcW(hwnd,m,w,l);
    const std::unique_ptr<Answer> answer(reinterpret_cast<Answer*>(l));
    try { check.show(*answer); } catch (...) {} // out of memory: the garland goes on without the window
    check.busy = false;
    return 0;
}
}

void checkUpdates(HWND from, bool russian) {
    if (check.busy) return;
    if (!check.window) {
        WNDCLASSW c{};
        c.hInstance = GetModuleHandleW(nullptr);
        c.lpfnWndProc = proc;
        c.lpszClassName = windowName;
        RegisterClassW(&c);
        check.window = CreateWindowExW(0,windowName,L"",0,0,0,0,0,HWND_MESSAGE,nullptr,c.hInstance,nullptr);
        if (!check.window) return;
    }
    check.from = from;
    check.russian = russian;
    check.busy = true;
    const auto finish = [window = check.window](std::unique_ptr<Answer> a) noexcept {
        if (PostMessageW(window,ready,0,reinterpret_cast<LPARAM>(a.get()))) a.release();
    };
    try {
        // Nobody waits for this thread. If Glowrim exits first, Windows ends the thread with it.
        std::thread([finish,version = wideText(ownVersion())] {
            auto answer = std::make_unique<Answer>();
            try {
                *answer = download({L"api.github.com",L"/repos/vishnevskyoleg/glowrim/releases?per_page=100",
                                    443,true},version);
            } catch (...) { *answer = {}; }
            finish(std::move(answer));
        }).detach();
    } catch (...) { finish(std::make_unique<Answer>()); } // no thread: say that the check failed
}
}

#include "render.hpp"
#include <shellapi.h>
#include <cwchar>

namespace {
constexpr UINT trayMessage = WM_APP + 1;
constexpr UINT controlMessage = WM_APP + 2; // wParam is a Command, returns 1
constexpr UINT statusMessage = WM_APP + 3;  // wParam is a Status, returns a number
constexpr UINT_PTR frameTimer = 1, trayTimer = 2;
constexpr wchar_t className[] = L"Glowrim.Tray.Stage1";
enum Command : UINT { None, Steady, Twinkle, Hide, Exit, Show };
enum Status : UINT { State, Frames, Skipped };

struct App {
    glow::Renderer renderer;
    HWND overlay{}, owner{};
    POINT origin{};
    NOTIFYICONDATAW icon{};
    UINT taskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");
    bool animate = true, hidden = false;
    DWORD frames = 0, skipped = 0;

    ~App() {
        if (icon.hWnd) Shell_NotifyIconW(NIM_DELETE,&icon);
        if (overlay) DestroyWindow(overlay);
        if (owner) DestroyWindow(owner);
    }

    void frame() {
        // Direct2D or Windows may refuse one frame while the session or display changes.
        // The next timer tick draws again, in steady mode too.
        if (renderer.draw(animate,GetTickCount64()/1000.0) && renderer.show(overlay,origin)) {
            ++frames;
            if (!animate) KillTimer(owner,frameTimer);
        } else {
            ++skipped;
            if (!animate) SetTimer(owner,frameTimer,500,nullptr);
        }
    }

    void addIcon() {
        // TaskbarCreated also arrives after a DPI change, when the old icon is still there.
        Shell_NotifyIconW(NIM_DELETE,&icon);
        if (Shell_NotifyIconW(NIM_ADD,&icon)) KillTimer(owner,trayTimer);
        else SetTimer(owner,trayTimer,2000,nullptr);
    }

    void command(UINT cmd) {
        switch (cmd) {
        case Exit: PostQuitMessage(0); return;
        case Hide: hidden = true; break;
        case Show: hidden = false; break;
        case Twinkle: case Steady: animate = cmd == Twinkle; hidden = false; break;
        default: return;
        }
        apply();
    }

    LRESULT status(WPARAM what) const {
        switch (what) {
        case State: return hidden ? 3 : animate ? 2 : 1;
        case Frames: return frames;
        case Skipped: return skipped;
        default: return -1;
        }
    }

    void apply() {
        KillTimer(owner,frameTimer);
        if (hidden) {
            ShowWindow(overlay,SW_HIDE);
            return;
        }
        RECT work{};
        if (!SystemParametersInfoW(SPI_GETWORKAREA,0,&work,0)) throw E_FAIL;
        origin = {work.left,work.top};
        frame();
        if (!SetWindowPos(overlay,HWND_TOPMOST,0,0,0,0,
                          SWP_SHOWWINDOW|SWP_NOACTIVATE|SWP_NOMOVE|SWP_NOSIZE)) throw E_FAIL;
        if (animate && !SetTimer(owner,frameTimer,(1000+scene::fps/2)/scene::fps,nullptr)) throw E_FAIL;
    }

    void menu() {
        POINT cursor{};
        if (!GetCursorPos(&cursor)) return;
        HMENU menu = CreatePopupMenu();
        if (!menu) throw E_FAIL;
        AppendMenuW(menu,animate ? MF_UNCHECKED : MF_CHECKED,Steady,L"Steady");
        AppendMenuW(menu,animate ? MF_CHECKED : MF_UNCHECKED,Twinkle,L"Twinkle");
        AppendMenuW(menu,MF_STRING,hidden ? Show : Hide,hidden ? L"Show" : L"Hide");
        AppendMenuW(menu,MF_SEPARATOR,0,nullptr);
        AppendMenuW(menu,MF_STRING,Exit,L"Exit Glowrim");
        // Only a deliberate tray click opens a menu. The overlay never owns focus.
        SetForegroundWindow(owner);
        UINT cmd = TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,
                                  cursor.x,cursor.y,0,owner,nullptr);
        PostMessageW(owner,WM_NULL,0,0);
        DestroyMenu(menu);
        command(cmd);
    }

    static LRESULT CALLBACK proc(HWND hwnd,UINT msg,WPARAM w,LPARAM l) noexcept {
        auto app = reinterpret_cast<App*>(GetWindowLongPtrW(hwnd,GWLP_USERDATA));
        if (app) {
            try {
                if (msg == WM_TIMER && w == frameTimer) {
                    if (!app->hidden) app->frame();
                    return 0;
                }
                if (msg == WM_TIMER && w == trayTimer) { app->addIcon(); return 0; }
                if (msg == controlMessage) { app->command(static_cast<UINT>(w)); return 1; }
                if (msg == statusMessage) return app->status(w);
                if (msg == WM_DISPLAYCHANGE || (msg == WM_SETTINGCHANGE && w == SPI_SETWORKAREA)) {
                    app->apply();
                    return 0;
                }
                if (msg == trayMessage) {
                    if (l == WM_RBUTTONUP || l == WM_LBUTTONUP) app->menu();
                    return 0;
                }
                if (msg == WM_CLOSE) { PostQuitMessage(0); return 0; }
                if (msg == app->taskbarCreated && msg != 0) {
                    app->addIcon();
                    return 0;
                }
            } catch (...) { PostQuitMessage(1); return 0; }
        }
        return DefWindowProcW(hwnd,msg,w,l);
    }

    int run(HINSTANCE instance,UINT start) {
        // Before any window exists: a second copy may send a command while the icon is being added.
        animate = start != Steady;
        hidden = start == Hide;
        WNDCLASSW wc{};
        wc.hInstance = instance;
        wc.lpfnWndProc = proc;
        wc.lpszClassName = className;
        if (!RegisterClassW(&wc)) throw E_FAIL;
        owner = CreateWindowExW(WS_EX_TOOLWINDOW,wc.lpszClassName,L"Glowrim tray",
                                WS_POPUP,0,0,0,0,nullptr,nullptr,instance,nullptr);
        if (!owner) throw E_FAIL;
        SetWindowLongPtrW(owner,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(this));
        constexpr DWORD flags = WS_EX_LAYERED|WS_EX_TRANSPARENT|WS_EX_NOACTIVATE|WS_EX_TOOLWINDOW;
        overlay = CreateWindowExW(flags,L"STATIC",L"",WS_POPUP,
                                  0,0,scene::width,scene::height,nullptr,nullptr,instance,nullptr);
        if (!overlay) throw E_FAIL;
        icon.cbSize = sizeof(icon);
        icon.hWnd = owner;
        icon.uID = 1;
        icon.uFlags = NIF_ICON|NIF_TIP|NIF_MESSAGE;
        icon.uCallbackMessage = trayMessage;
        icon.hIcon = LoadIconW(instance,MAKEINTRESOURCEW(1));
        if (!icon.hIcon) throw E_FAIL;
        wcscpy_s(icon.szTip,ARRAYSIZE(icon.szTip),L"Glowrim stage 1");
        // Explorer may be busy or not ready right after sign-in. The branch works without
        // the icon, and addIcon keeps trying.
        addIcon();
        apply();
        MSG msg{};
        for (;;) {
            int result = GetMessageW(&msg,nullptr,0,0);
            if (result == -1) return 1;
            if (!result) return static_cast<int>(msg.wParam);
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
};

// 0 done, 3 Glowrim is not running, 4 no answer.
int forward(UINT cmd) {
    HWND running = FindWindowW(className,nullptr);
    if (!running) return 3;
    DWORD_PTR answer = 0;
    if (!SendMessageTimeoutW(running,controlMessage,cmd,0,SMTO_ABORTIFHUNG,5000,&answer) || answer != 1)
        return 4;
    return 0;
}

struct Option { const wchar_t* name; UINT cmd; };
constexpr Option options[] = {
    {L"--steady",Steady}, {L"--twinkle",Twinkle}, {L"--hide",Hide}, {L"--show",Show}, {L"--exit",Exit}
};
}

int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,PWSTR,int) {
    // DPI awareness comes from app.manifest, before any window can exist.
    UINT cmd = None;
    bool test = false;
    int count = 0;
    if (auto argv = CommandLineToArgvW(GetCommandLineW(),&count)) {
        bool known = count <= 2;
        if (count == 2) {
            test = std::wcscmp(argv[1],L"--self-test") == 0;
            for (const auto& o : options) if (std::wcscmp(argv[1],o.name) == 0) cmd = o.cmd;
            known = test || cmd != None;
        }
        LocalFree(argv);
        if (!known) return 5;
    }
    HANDLE single = nullptr;
    if (!test) {
        if (cmd == Exit) return forward(cmd);
        single = CreateMutexW(nullptr,FALSE,L"Local\\Glowrim.Stage1");
        const DWORD error = GetLastError();
        // Access denied: the first copy runs with other rights, so it does exist.
        if (!single && error != ERROR_ACCESS_DENIED) return 1;
        if (error == ERROR_ALREADY_EXISTS || !single) {
            // A second copy only passes the command on. The first one may still be starting.
            int result = 3;
            for (int i = 0; i < 50 && (result = forward(cmd == None ? Show : cmd)) == 3; ++i) Sleep(100);
            if (single) CloseHandle(single);
            return result;
        }
    }
    int result = 1;
    if (SUCCEEDED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED))) {
        try {
            if (test) result = glow::Renderer{}.test() ? 0 : 2;
            else result = App{}.run(instance,cmd);
        } catch (...) { result = 1; }
        CoUninitialize();
    }
    if (single) CloseHandle(single);
    if (result && !test) MessageBoxW(nullptr,L"Windows could not draw the branch. Glowrim has stopped.",
                                    L"Glowrim stage 1",MB_OK|MB_ICONERROR);
    return result;
}

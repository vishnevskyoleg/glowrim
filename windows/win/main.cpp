#include "win/app.hpp"
#include "core/strings.hpp"
#include <cstring>

namespace {
using namespace glow;

// 0 done, 3 Glowrim is not running, 4 no answer.
int forward(Command c, const std::wstring& title) {
    const HWND running = FindWindowW(windowClass,title.c_str());
    if (!running) return 3;
    // The window of the first copy may come to the front only if this copy allows it.
    DWORD process = 0;
    if (GetWindowThreadProcessId(running,&process)) AllowSetForegroundWindow(process);
    DWORD_PTR answer = 0;
    return SendMessageTimeoutW(running,msg::Control,WPARAM(c),0,SMTO_ABORTIFHUNG,5000,&answer) && answer == 1 ? 0 : 4;
}
// Betas 0.1.x use another window class. Two garlands at once would be a surprise.
void closeOldBeta() {
    if (const HWND old = FindWindowW(L"Glowrim.Tray.Stage1",nullptr)) {
        DWORD_PTR answer = 0;
        SendMessageTimeoutW(old,WM_APP+2,4,0,SMTO_ABORTIFHUNG,2000,&answer);
    }
}

// Draws every model without a window. 0 is good, 2 is a wrong picture.
int selfTest() {
    ResourceArt art;
    const ScreenSpec screen{{0,0,1280,720},{0,0,1280,680},1,0,true,L"test"};
    for (const auto& m : models()) {
        Look look;
        look.model = m.model;
        const Layout plan = layout(screen,look);
        const Canvas canvas = bake(plan,look,screen.scale,art);
        LightEngine light(plan,{Mode::Twinkle});
        std::size_t clear = 0, dense = 0, partly = 0;
        bool moved = false;
        for (int i = 0; i < int(canvas.panels.size()); ++i) {
            const Rect r = canvas.panels[std::size_t(i)].rect;
            std::vector<Pixel> out(std::size_t(r.w)*std::size_t(r.h));
            Blender blender(canvas,i);
            light.frame(5);
            blender.draw(out,light.lamps(),light.buckets(),{});
            const auto before = out;
            for (const Pixel p : out) {
                if (p.b > p.a || p.g > p.a || p.r > p.a) return 2;
                ++(p.a == 0 ? clear : p.a == 255 ? dense : partly);
            }
            light.frame(9);
            blender.draw(out,light.lamps(),light.buckets(),{});
            moved = moved || std::memcmp(before.data(),out.data(),out.size()*sizeof(Pixel)) != 0;
        }
        if (clear < 1000 || dense < 1000 || partly < 1000 || !moved) return 2;
    }
    return 0;
}

struct Option { const wchar_t* name; Command command; };
constexpr Option options[] = {
    {L"--steady",Command::Steady}, {L"--twinkle",Command::Twinkle}, {L"--hide",Command::Hide}, {L"--show",Command::Show},
    {L"--exit",Command::Exit}, {L"--settings",Command::Settings}, {L"--reload",Command::ReloadSettings}
};
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int) {
    // DLLs only from System32, also for the ones Windows loads later on demand.
    SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32);
    // DPI awareness comes from app.manifest, before any window can exist.
    Start start;
    bool test = false, known = true;
    int count = 0;
    if (auto argv = CommandLineToArgvW(GetCommandLineW(),&count)) {
        for (int i = 1; i < count; ++i) {
            const std::wstring_view arg = argv[i];
            if (arg == L"--self-test") test = true;
            else if (arg == L"--background") start.background = true;
            else if (arg == L"--profile" && i+1 < count) {
                std::error_code error;
                start.profile = std::filesystem::absolute(argv[++i],error);
                known = known && !error && !start.profile.empty();
            } else {
                const auto o = std::ranges::find(options,arg,[](const Option& v) { return std::wstring_view(v.name); });
                if (o == std::end(options) || start.command != Command::None) known = false;
                else start.command = o->command;
            }
        }
        LocalFree(argv);
    }
    if (!known) return 5;
    const std::wstring title = windowTitle(start.profile);
    HANDLE single = nullptr;
    if (!test) {
        if (start.command == Command::Exit || start.command == Command::ReloadSettings) return forward(start.command,title);
        // The installer waits for the mutex "Glowrim" too. A backslash is not allowed in the name.
        std::wstring name = title;
        std::ranges::replace(name,L'\\',L'/');
        single = CreateMutexW(nullptr,FALSE,(L"Local\\"+name.substr(0,240)).c_str());
        const DWORD error = GetLastError();
        // Access denied: the first copy runs with other rights, so it does exist.
        if (!single && error != ERROR_ACCESS_DENIED) return 1;
        if (error == ERROR_ALREADY_EXISTS || !single) {
            // A second copy only passes the command on. The first one may still be starting.
            const Command c = start.command != Command::None ? start.command : start.background ? Command::None : Command::Settings;
            int result = 3;
            for (int i = 0; i < 50 && (result = forward(c,title)) == 3; ++i) Sleep(100);
            if (single) CloseHandle(single);
            // Started by hand, nothing on the screen, no reason given: the person would click again and again.
            if (result && start.command == Command::None && !start.background && start.profile.empty()) {
                const bool ru = PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_RUSSIAN;
                MessageBoxW(nullptr,wide(text(Text::NoAnswer,ru)).c_str(),L"Glowrim",MB_OK|MB_ICONWARNING|MB_SETFOREGROUND);
            }
            return result;
        }
        if (start.profile.empty()) closeOldBeta();
    }
    int result = 1;
    if (SUCCEEDED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED))) {
        try { result = test ? selfTest() : App(instance,start).run(); }
        catch (...) { result = 1; }
        CoUninitialize();
    }
    if (single) CloseHandle(single);
    if (result && !test) {
        const bool ru = PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_RUSSIAN;
        MessageBoxW(nullptr,wide(text(Text::DrawError,ru)).c_str(),L"Glowrim",MB_OK|MB_ICONERROR);
    }
    return result;
}

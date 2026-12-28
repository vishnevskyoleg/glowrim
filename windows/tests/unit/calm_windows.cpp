// The end of the calm hour when the PC sleeps through it.
#include "tests/support/test.hpp"
#if !defined(_WIN32) && !defined(GLOWRIM_FAKE_WINDOWS)
int main() { return DONE("nothing to check here, the messages need Windows"); }
#else
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include "win/calm.cpp"
#ifdef _MSC_VER
#pragma comment(lib,"user32")
#pragma comment(lib,"advapi32")
#endif

using namespace glow;

struct Fake : Host {
    HWND owner = CreateWindowExW(0,L"STATIC",L"",0,0,0,0,0,HWND_MESSAGE,nullptr,nullptr,nullptr);
    Settings s;
    Decision d;
    HINSTANCE instance() const override { return nullptr; }
    HWND window() const override { return owner; }
    const Settings& settings() const override { return s; }
    void change(const Settings& next) override { s = next; }
    void command(Command, LPARAM) override {}
    const Decision& decision() const override { return d; }
    Language language() const override { return Language::English; }
    void preview(std::optional<Model>, std::optional<Mode>) override {}
};
static int asked(HWND owner) { // how many times App was told to look at the light again
    MSG m{};
    int n = 0;
    while (PeekMessageW(&m,owner,msg::Calm,msg::Calm,PM_REMOVE)) ++n;
    return n;
}

int main() {
    Fake host;
    CHECK(host.owner != nullptr);
    host.d.visible = {true};
    CalmWatch watch(host);
    watch.updated();
    CHECK(asked(host.owner) == 0); // no hour, nothing to end
    host.s.calmUntil = std::time(nullptr)+3600;
    watch.updated();
    watch.updated();
    CHECK(asked(host.owner) == 0 && watch.shown() == Mode::Breathe);
    // Two hours of sleep. Waking up shows the garland, so the decision changes before any timer fires.
    host.s.calmUntil = std::time(nullptr)-3600;
    watch.updated();
    CHECK(watch.shown() == host.s.mode && asked(host.owner) == 1);
    watch.updated();
    CHECK(asked(host.owner) == 0);
    return DONE("the calm hour ends after sleep");
}
#endif

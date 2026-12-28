// Quiet moments.
#include "core/calm.hpp"
#include "tests/support/test.hpp"

using namespace glow;

static void calls() {
    for (const wchar_t* yes : {L"C:\\Users\\Иван\\AppData\\Roaming\\Zoom\\bin\\Zoom.exe",L"C:\\Program Files\\Zoom\\bin\\ZOOM.EXE",
            L"C:\\Program Files\\WindowsApps\\MSTeams_24_x64__8wekyb3d8bbwe\\ms-teams.exe",
            L"C:\\Users\\a\\AppData\\Local\\Microsoft\\Teams\\current\\Teams.exe",L"msteams.exe",L"C:\\Program Files\\Cisco Spark\\CiscoCollabHost.exe",L"D:/x/atmgr.exe"}) CHECK(callProgram(yes));
    for (const wchar_t* no : {L"",L"C:\\Zoom.exe\\notepad.exe",L"C:\\Zoom\\bin\\ZoomIt.exe",L"C:\\ZoomIt64.exe",L"chrome.exe",
            L"C:\\Teams\\",L"myteams.exe",L"zoom.exe.bak"}) CHECK(!callProgram(no));
}

static void modes() {
    Settings s;
    s.mode = Mode::Chase;
    CHECK(shownMode(s,1000,false) == Mode::Chase && shownMode(s,1000,true) == Mode::Breathe);
    s.calmWhileTyping = false;
    CHECK(shownMode(s,1000,true) == Mode::Chase);
    s.calmUntil = 1000+calmHour;
    CHECK(shownMode(s,1000,false) == Mode::Breathe && shownMode(s,1000+calmHour,false) == Mode::Chase);
    CHECK(s.mode == Mode::Chase); // the choice stays
    CHECK(!lightBackdrop(Backdrop::Dark,1u) && lightBackdrop(Backdrop::Light,0u));
    CHECK(lightBackdrop(Backdrop::Auto,1u) && !lightBackdrop(Backdrop::Auto,0u) && lightBackdrop(Backdrop::Auto,{}));
}

// A person at the PC, one letter a second: k typing, m moving the mouse, c a click or typing in a shaking room,
// . nothing. Returns when the light was calm.
static std::string play(std::string_view script, std::uint32_t start = 100000) {
    Typing t;
    std::string out;
    std::uint32_t input = start-50000;
    int x = 0;
    for (std::size_t i = 0; i < script.size(); ++i) {
        const std::uint32_t now = start+std::uint32_t(i)*1000;
        if (script[i] != '.') input = now-120;
        if (script[i] == 'm') x += 40;
        if (script[i] == 'c') x += i%2 ? 1 : -1;
        const bool before = t.typing(), changed = t.sample(input,now,x,-x);
        CHECK(changed == (before != t.typing()));
        out += t.typing() ? '#' : '-';
    }
    return out;
}
static void typing() {
    struct Case { const char *script, *calm; };
    for (const Case& c : {
        Case{"kkkkkk...............","----###########------"}, // 3 s of typing, back after 10 s of silence
        {".kkk.................","---------------------"},      // two words are not enough
        {".k..k..k..k..k..k....","---------------------"},      // single keys, for example in a viewer
        {"mmmmmmmmmmmmmmmmmmmmm","---------------------"},
        {".cccccc..............","----############-----"},
        {".kkkkkkmmmmkkmmmmmmmmmmmm","----##################---"}, // a hand goes to the mouse and comes back
    }) {
        const std::string got = play(c.script);
        if (got != c.calm) { std::fprintf(stderr,"typing %s\n    got %s\n   want %s\n",c.script,got.c_str(),c.calm); ++failures; }
        CHECK(play(c.script,0xFFFFFFFFu-4000) == got && play(c.script,60000) == got); // the clock of Windows wraps after 49 days
    }
    Typing t; // sleep in the middle
    std::uint32_t now = 1000000;
    for (int i = 0; i < 8; ++i, now += 1000) t.sample(now,now,0,0);
    CHECK(t.typing());
    now += 3600000;
    CHECK(t.sample(now,now,0,0) && !t.typing());
}

int main() {
    calls(); modes(); typing();
    return DONE("calls, calm light, typing, backdrop");
}

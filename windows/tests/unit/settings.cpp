// Settings file: reading, writing, old and later formats, wrong values, cut files.
#include "core/settings.hpp"
#include "tests/support/test.hpp"
#include <clocale>
#include <cmath>
#include <limits>

using namespace glow;
static std::string with(const char* field) {
    return std::string("{\"app\":\"Glowrim\",\"format\":1,")+field+"}";
}

static void defaults() {
    const Settings s; // as in Settings.swift
    CHECK(s.model == Model::Spruce && s.mode == Mode::Twinkle && s.brightness == .85);
    CHECK(s.thickness == Thickness::Medium && s.speed == Speed::Normal && s.edges == EdgeAll);
    CHECK(s.backdrop == Backdrop::Dark && s.hideInFullScreen && s.enabled && !s.autostart);
    CHECK(s.hideOnCalls && s.calmWhileTyping && !s.calmUntil && !s.batteryHintShown);
    CHECK(validate(s) == s);
    Settings mine;
    mine.model = Model::Fir; mine.enabled = false; mine.hiddenUntil = 5; mine.autostart = true;
    Settings expected;
    expected.autostart = expected.welcomed = true;
    CHECK(resetSettings(mine) == expected);
}

static void roundTrip() {
    Settings s;
    CHECK(parse(serialize(s)).ok && parse(serialize(s)).settings == s);
    s.model = Model::SnowSilver; s.mode = Mode::Festive; s.thickness = Thickness::Lush; s.speed = Speed::Slow;
    s.edges = EdgeTop|EdgeLeft; s.sign = Sign::Wire; s.backdrop = Backdrop::Light; s.dimAtCursor = false;
    s.hideInFullScreen = false; s.language = Language::English; s.autostart = true; s.hotkey = {8|4,'L'};
    s.enabled = false; s.hiddenUntil = 1798750800; s.welcomed = true;
    s.hideOnCalls = false; s.calmWhileTyping = false;
    s.calmUntil = 1798750801; s.batteryHintShown = true; s.settingsHotkey = {2|4,0xBE};
    for (int p = 30; p <= 100; ++p) {
        s.brightness = p/100.;
        const auto back = parse(serialize(s));
        CHECK(back.ok && !back.newer && back.settings == s);
    }
    for (int m = 0; m <= int(Model::SpruceCluster); ++m) for (Mode mode : orderedModes) {
        s.model = Model(m); s.mode = mode;
        CHECK(parse(serialize(s)).settings == s);
    }
    s.hotkey.key = 0;
    CHECK(parse(serialize(s)).settings == s);
}

// 0.2.0 test builds could light only some displays. Such a file keeps the rest and lights all of them.
static void oldChoice() {
    for (const char* old : {"\"displays\":0","\"displays\":1","\"displays\":2,\"displaysOff\":\"GSM5B08#5&1ca4a7f3&0&UID4352|DISPLAY2\"",
            "\"allDisplays\":false","\"displays\":99,\"displaysOff\":7"}) {
        const auto r = parse(with((std::string(old)+",\"sign\":3,\"model\":5").c_str()));
        Settings expected;
        expected.sign = Sign::Wire;
        expected.model = Model::SpruceCluster;
        CHECK(r.ok && !r.newer && r.settings == expected);
        CHECK(serialize(r.settings).find("isplays") == std::string::npos);
    }
}

static void broken() {
    const std::string good = serialize({});
    const auto end = good.find_last_of('}');
    for (std::size_t n = 0; n <= end; ++n) CHECK(!parse(std::string_view(good).substr(0,n)).ok);
    CHECK(!parse(std::string(good.size(),'\0')).ok); // what a power cut can leave behind
    CHECK(!parse(good+"x").ok && !parse(good+good).ok);
    CHECK(!parse("[]").ok && !parse("hello").ok && !parse("{}").ok);
    CHECK(!parse("{\"app\":\"Other\",\"format\":1}").ok);
    CHECK(!parse(with("\"mode\":}")).ok && !parse(with("\"mode\":-")).ok && !parse(with("\"mode\":1.")).ok);
    CHECK(!parse(with("\"x\":\"open")).ok && !parse(with("\"x\":tru")).ok);
    CHECK(!parse(std::string(100000,'[')).ok);
    CHECK(!parse(with(("\"x\":"+std::string(1000,'[')).c_str())).ok);
    CHECK(!parse(with(("\"x\":\""+std::string(maxSettingsSize,'a')+"\"").c_str())).ok);
    // Any single damaged byte: no crash, and the result is always in range.
    for (std::size_t i = 0; i < good.size(); ++i) for (int c = 0; c < 256; ++c) {
        std::string bad = good;
        bad[i] = char(c);
        const auto r = parse(bad);
        CHECK(validate(r.settings) == r.settings);
        if (!r.ok) CHECK(r.settings == Settings{});
    }
}

static void wrongValues() {
    const Settings d;
    for (const char* field : {"\"model\":99","\"model\":-1","\"model\":\"spruce\"","\"mode\":7","\"mode\":9",
            "\"mode\":3.5","\"mode\":null","\"brightness\":0","\"brightness\":7","\"brightness\":1e999",
            "\"brightness\":\"max\"","\"thickness\":3","\"speed\":-2","\"edges\":0","\"edges\":16",
            "\"backdrop\":1e30","\"language\":99","\"enabled\":0","\"autostart\":\"yes\"","\"hiddenUntil\":-5",
            "\"hiddenUntil\":1e300","\"calmUntil\":-1","\"calmWhileTyping\":1","\"settingsHotkeyKey\":27","\"hotkeyKey\":27","\"hotkeyModifiers\":4","\"hotkeyModifiers\":0"}) {
        const auto r = parse(with(field));
        CHECK(r.ok);
        if (r.settings != d) { std::fprintf(stderr,"wrong value kept: %s\n",field); ++failures; }
    }
    // One wrong value does not spoil the others.
    const auto r = parse(with("\"mode\":99,\"model\":1,\"speed\":2"));
    CHECK(r.settings.mode == d.mode && r.settings.model == Model::Cedar && r.settings.speed == Speed::Fast);
    Settings s;
    s.brightness = std::numeric_limits<double>::quiet_NaN();
    s.model = Model(-7); s.mode = Mode(7); s.edges = 32; s.hotkey = {4,'A'};
    CHECK(validate(s) == d);
    s = d;
    s.settingsHotkey = s.hotkey; // the same keys twice: hiding wins
    CHECK(validate(s).hotkey == d.hotkey && validate(s).settingsHotkey.key == 0);
}

static void otherVersions() {
    // No format number: an older file. Known values are used.
    auto r = parse("{\"app\":\"Glowrim\",\"mode\":0}");
    CHECK(r.ok && !r.newer && r.settings.mode == Mode::Steady);
    // A later version: unknown fields are skipped, the caller is told.
    r = parse("{\"app\":\"Glowrim\",\"format\":2,\"sign\":{\"kind\":[1,{\"a\":\"}\\\"\"}],\"b\":{}},\"mode\":2,\"list\":[]}");
    CHECK(r.ok && r.newer && r.settings.mode == Mode::Chase);
    // Notepad: byte order mark and CRLF.
    r = parse("\xEF\xBB\xBF{\r\n\t\"app\" : \"Glowrim\" ,\r\n \"brightness\" : 5e-1 }\r\n");
    CHECK(r.ok && r.settings.brightness == .5);
}

static void hotkeys() {
    CHECK(usable({}) && usable({1|2,'G'}) && usable({0,0}) && usable({2,0x70}) && usable({8,'5'}) && usable({1|2,0xBC}));
    CHECK(!usable({0,'G'}) && !usable({4,'G'}) && !usable({0,0x70}) && !usable({2,0x7B}));
    CHECK(!usable({2,0x1B}) && !usable({16|2,'G'}) && !usable({2,9999}));
}

int main() {
    for (const char* name : {"C","ru_RU.UTF-8","Russian_Russia.1251"}) { // the decimal comma must not matter
        if (!std::setlocale(LC_ALL,name)) continue;
        roundTrip();
    }
    defaults(); oldChoice();
    broken(); wrongValues(); otherVersions(); hotkeys();
    return DONE("settings text, wrong values, cut files, other versions, shortcuts");
}

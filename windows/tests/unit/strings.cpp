// Texts, the layout of the settings window and what its controls do.
#include "tests/support/test.hpp"
#include "core/form.hpp"
#include <cmath>
#include <cstring>
#include <set>
using namespace glow;

namespace {
// Rough widths, a bit wider than Segoe UI on average. Three bytes in UTF-8 from U+2E80 on: a Chinese
// character or kana, a full square.
Extent rough(const std::string& s, Style style, int maxWidth, double scale) {
    double letters = 0;
    for (unsigned char c : s) letters += (c & 0xC0) == 0x80 ? 0 : c >= 0xE3 ? 1/.56 : 1;
    const double size = (style == Style::Title ? 20 : style == Style::Small ? 12 : 14)*scale;
    const int w = int(std::ceil(letters*size*.56)), line = int(std::ceil(size*1.34));
    if (!maxWidth || w <= maxWidth) return {w,line};
    return {maxWidth,line*int(std::ceil(double(w)/(maxWidth*.9)))};
}
bool overlap(Rect a, Rect b) { return !intersect(a,b).empty(); }
// What stays inside one line in win/ui_window.cpp must fit there: nothing wraps it.
void checkWidth(const Item& i, double scale) {
    auto fits = [&](const std::string& s, Style style, double room) {
        if (rough(s,style,0,scale).w <= room) return;
        std::fprintf(stderr,"too long, %d of %d px: %s\n",rough(s,style,0,scale).w,int(room),s.c_str());
        ++failures;
    };
    const double w = i.rect.w;
    switch (i.kind) {
    case Kind::Tab: fits(i.text,Style::Strong,w); break;
    case Kind::Tile: fits(i.text,Style::Body,w-8*scale); fits(i.note,Style::Small,w); break; // the estimate is generous for small text
    case Kind::Check: fits(i.text,Style::Body,w-28*scale); break;
    case Kind::Button: fits(i.text,Style::Body,w-16*scale); break;
    case Kind::Combo: for (const auto& s : i.lines) fits(s,Style::Body,w-28*scale); break;
    case Kind::Label: if (i.id == id::Status) fits(i.text,i.style,w); break;
    default: break;
    }
}

void checkForm(const FormState& state, double scale) {
    const Form f = form(state,scale,[=](const std::string& s, Style st, int w) { return rough(s,st,w,scale); });
    std::set<int> ids;
    for (const Item& i : f.items) {
        CHECK(ids.insert(i.id).second);
        CHECK(i.rect.x >= 0 && i.rect.y >= 0 && i.rect.right() <= f.width && i.rect.bottom() <= f.height);
        CHECK(!i.rect.empty());
        checkWidth(i,scale);
        if (i.kind != Kind::Label) CHECK(i.rect.h >= int(31*scale) && i.rect.w >= int(40*scale));
        for (const Item& j : f.items) if (&i != &j && overlap(i.rect,j.rect)) {
            std::fprintf(stderr,"overlap: %s / %s\n",i.text.c_str(),j.text.c_str());
            ++failures;
        }
        if (i.kind == Kind::Combo) CHECK(i.value >= 0 && i.value < int(i.lines.size()));
    }
    // Full HD at 150% leaves 1280 x 672 for a window with a 32 px title: no scrolling there.
    if (scale == 1 && (f.width > 960 || f.height > 636)) {
        std::fprintf(stderr,"page %d is %d x %d, %s\n",int(state.page),f.width,f.height,languageInfo(state.language).tag);
        ++failures;
    }
}

// Writes the form for a sketch of the window.
int dump(int argc, char** argv) {
    FormState s;
    s.page = Page(std::atoi(argv[2]));
    s.language = languageOf(argc > 3 ? argv[3] : "en");
    s.status = text(Text::LightsOn,s.language);
    s.version = "0.2.0";
    s.hotkeyTaken = s.settingsHotkeyTaken = s.launchFailed = argc > 4;
    if (argc > 4) {
        s.calmUntil = "16:30";
    }
    const Form f = form(s,1,[](const std::string& t, Style st, int w) { return rough(t,st,w,1); });
    std::printf("%d\t%d\n",f.width,f.height);
    for (const Item& i : f.items)
        std::printf("%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%s\t%s\n",i.id,int(i.kind),i.rect.x,i.rect.y,i.rect.w,i.rect.h,int(i.style),
                    i.on,i.right,i.value,(i.kind == Kind::Combo && i.value >= 0 ? i.lines[std::size_t(i.value)] : i.text).c_str(),i.note.c_str());
    return 0;
}
}

int main(int argc, char** argv) {
    if (argc > 2 && !std::strcmp(argv[1],"--dump")) return dump(argc,argv);
    for (int i = 0; i < int(Text::Count); ++i) {
        const std::string en = text(Text(i),Language::English), ru = text(Text(i),Language::Russian);
        CHECK(ru.find("ё") == ru.npos && ru.find("Ё") == ru.npos);
        for (unsigned char c : en) CHECK(c != 0xD0 && c != 0xD1); // no Cyrillic in English
        for (const LanguageInfo& l : languages()) {
            const std::string s = text(Text(i),l.id);
            const auto value = [](const std::string& t) { return t.find("%@") != t.npos; };
            CHECK(!s.empty() && s.front() != ' ' && s.back() != ' ');
            // A value has its place everywhere, or it comes after the text; there a language may still want it inside.
            const bool timed = Text(i) == Text::HiddenUntil || Text(i) == Text::CalmUntil || Text(i) == Text::UntilTime || Text(i) == Text::UpdateAvailable
                || Text(i) == Text::WelcomeKeys;
            CHECK(value(s) == value(en) || (timed && !value(en)));
            if (l.id != Language::English && s.size() > 40) CHECK(s != en); // a sentence was not translated
        }
    }
    for (const Hotkey& k : offeredKeys) CHECK(usable(k));
    for (const Hotkey& k : offeredSettingsKeys) CHECK(usable(k) && std::ranges::find(offeredKeys,k) == std::end(offeredKeys));
    for (Mode m : orderedModes) for (const LanguageInfo& l : languages()) CHECK(*title(m,l.id) && *caption(m,l.id));
    CHECK(!std::strcmp(title(Mode::Festive,Language::Russian),"Новогодняя") && !std::strcmp(title(Model::Spruce,Language::English),"Spruce in Copper Dew"));
    CHECK(!std::strcmp(caption(Mode::Candle,Language::English),"living flame") && !std::strcmp(title(Mode::Candle,Language::Russian),"Свеча"));
    CHECK(resolved(Language::Auto,Language::Russian) == Language::Russian && resolved(Language::English,Language::Russian) == Language::English);
    CHECK(int(languages().size()) == int(lastLanguage));
    for (int i = 0; i < int(languages().size()); ++i) { // the combo box counts on this order
        const LanguageInfo& l = languages()[std::size_t(i)];
        CHECK(int(l.id) == i+1 && &languageInfo(l.id) == &l && languageOf(l.tag) == l.id && *l.name && *l.font);
    }
    CHECK(languageOf("ru-RU") == Language::Russian && languageOf("en-GB") == Language::English && languageOf("ru") == Language::Russian);
    CHECK(languageOf("kk-KZ") == Language::Kazakh && text(Text::UntilTime,Language::Kazakh,"16:30") == "16:30 уақытына дейін");
    CHECK(languageOf("pt-BR") == Language::Portuguese && languageOf("pt-PT") == Language::Portuguese && languageOf("es-419") == Language::Spanish);
    for (const char* tag : {"zh","zh-CN","zh-SG","zh-Hans-CN","zh-Hans-HK"}) CHECK(languageOf(tag) == Language::ChineseSimplified);
    for (const char* tag : {"zh-TW","zh-HK","zh-MO","zh-Hant","zh-Hant-TW"}) CHECK(languageOf(tag) == Language::ChineseTraditional);
    CHECK(languageOf("") == Language::English && languageOf("fi-FI") == Language::English && languageOf("rus") == Language::English);
    CHECK(text(Text::HiddenUntil,Language::English,"16:30") == "Hidden until 16:30");
    CHECK(text(Text::UpdateOwn,Language::English,"0.2.0").starts_with("You have 0.2.0. "));

    CHECK(keyName({}) == "Ctrl+Alt+G" && keyName({7,'5'}) == "Ctrl+Alt+Shift+5" && keyName({3,0x79}) == "Ctrl+Alt+F10");
    CHECK(keyName({3,0}).empty() && keyName({3,0xBC}) == "Ctrl+Alt+," && keyName({8,0xBB}) == "Win+#187");
    CHECK(hotkeyChoices(offeredKeys,{}).size() == 5 && !hotkeyChoices(offeredKeys,{}).back().key);
    CHECK(hotkeyChoices(offeredKeys,{2,'Q'}).size() == 6 && hotkeyChoices(offeredKeys,{2,'Q'}).front() == (Hotkey{2,'Q'}));

    for (double scale : {1.,1.25,1.5,1.75,2.}) for (int page = 0; page < 5; ++page) for (int bits = 0; bits < 8; ++bits) for (const LanguageInfo& l : languages()) {
        FormState s;
        s.page = Page(page);
        s.language = l.id;
        s.hidden = bits & 1;
        s.status = s.hidden ? text(Text::HiddenUntil,l.id,"10:30 PM") : text(Text::LightsOn,l.id);
        s.version = "0.2.0";
        s.hotkeyTaken = s.settingsHotkeyTaken = s.launchFailed = bits & 2;
        s.launchTemporary = bits & 4;
        if (bits & 1) {
            s.calmUntil = "10:30 PM";
        }
        checkForm(s,scale);
    }
    for (const LanguageInfo& l : languages()) for (Text reason : {Text::LightsOff,Text::HiddenLocked,Text::HiddenFullScreen,Text::HiddenCall}) {
        FormState s; // the line between the tabs and the button
        s.language = l.id;
        s.status = text(reason,l.id);
        checkForm(s,1);
    }
    for (const LanguageInfo& l : languages()) { // a sign without the top edge explains itself
        FormState low;
        low.language = l.id;
        low.settings.sign = Sign::Neon;
        const auto notes = [&] {
            int n = 0;
            for (const Item& i : form(low,1,[](const std::string& t, Style st, int w) { return rough(t,st,w,1); }).items) n += i.text == text(Text::SignNote,l.id);
            return n;
        };
        CHECK(notes() == 0);
        low.settings.edges = EdgeBottom|EdgeLeft|EdgeRight;
        CHECK(notes() == 1);
        for (double scale : {1.,1.5,2.}) checkForm(low,scale);
    }
    // The same words as in Strings.swift. A change on Mac has to come here too.
    const struct { Text id; const char *en, *ru; } mac[] = {
        {Text::About,"Add some Christmas spirit to your desktop","Добавь себе новогоднего настроения"},
        {Text::WhenToHide,"Stay out of the way","Не мешать работе"},
        {Text::HotkeyNone,"No shortcut","Без клавиш"},
        {Text::WelcomeLine,"Pick your garland. Pattern and size are in Settings.","Выберите вид. Мигание и размер меняются в настройках."},
    };
    for (const auto& m : mac) CHECK(!std::strcmp(text(m.id,Language::English),m.en) && !std::strcmp(text(m.id,Language::Russian),m.ru));
    // The reset also takes back the shortcuts and the language, so both texts say so.
    for (Text id : {Text::ResetLine,Text::ResetDetails}) {
        const std::string en = text(id,Language::English), ru = text(id,Language::Russian);
        CHECK(en.find("shortcuts, language") != en.npos && ru.find("клавиши, язык") != ru.npos);
    }
    const auto items = [](const FormState& s) {
        return form(s,1,[](const std::string& t, Style st, int w) { return rough(t,st,w,1); }).items;
    };
    const auto shows = [&](const FormState& s, Text id) {
        return std::ranges::any_of(items(s),[&](const Item& i) { return i.text == text(id,s.language); });
    };
    for (const LanguageInfo& l : languages()) {
        FormState s;
        s.language = l.id;
        s.page = Page::Behavior;
        CHECK(shows(s,Text::CalmTypingNote) && shows(s,Text::WhenToHide));
        s.page = Page::About;
        CHECK(shows(s,Text::About) && shows(s,Text::ResetLine));
        // Welcome: the box is ticked before anything is written, and follows the person, not the settings.
        s.page = Page::Welcome;
        const auto box = [&] { const auto all = items(s); return *std::ranges::find(all,int(id::Autostart),&Item::id); };
        CHECK(!s.settings.autostart && box().on && !box().disabled && !shows(s,Text::LaunchTemporary));
        s.launchOffer = false;
        CHECK(!box().on && !box().disabled);
        s.launchOffer = s.launchTemporary = true; // it cannot work from a temporary folder and says why
        CHECK(!box().on && box().disabled && shows(s,Text::LaunchTemporary) && !shows(s,Text::LaunchFailed));
        s.launchTemporary = false;
        s.launchFailed = true;
        CHECK(!box().disabled && shows(s,Text::LaunchFailed));
    }
    // A settings file that cannot be written is said on every page, in the place of the status, and fits there.
    for (const LanguageInfo& l : languages()) for (Page page : {Page::Garland,Page::Behavior,Page::About}) for (double scale : {1.,1.5,2.}) {
        FormState s;
        s.language = l.id;
        s.page = page;
        s.status = text(Text::LightsOn,l.id);
        CHECK(!shows(s,Text::SaveFailed));
        s.saveFailed = true;
        checkForm(s,scale);
        const auto all = items(s);
        const Item& line = *std::ranges::find(all,int(id::Status),&Item::id);
        CHECK(line.text == text(Text::SaveFailed,l.id) && line.style == Style::Error);
    }
    FormState own;
    own.page = Page::Behavior;
    own.settings.hotkey = {2,'Q'};
    checkForm(own,1);
    own.settings.hotkey = {3,0}; // off in the file, whatever the modifiers are
    checkForm(own,1);

    // Every line of every combo box is a different setting and comes back selected.
    for (int item : {id::Size,id::Speed,id::Edges,id::Backdrop,id::Sign,id::Hotkey,id::SettingsHotkey,id::Language}) {
        const int lines = item == id::Sign ? 4 : item == id::Hotkey || item == id::SettingsHotkey ? 5 : item == id::Language ? 1+int(languages().size()) : 3;
        for (int v = 0; v < lines; ++v) {
            FormState s;
            CHECK(applyItem(s.settings,item,v) && validate(s.settings) == s.settings);
            bool found = false;
            for (Page page : {Page::Garland,Page::Behavior}) {
                s.page = page;
                for (const Item& i : form(s,1,[](const std::string& t, Style st, int w) { return rough(t,st,w,1); }).items)
                    if (i.id == item) { found = true; CHECK(i.value == v && int(i.lines.size()) == lines); }
            }
            CHECK(found);
        }
        Settings s;
        CHECK(!applyItem(s,item,-1) && !applyItem(s,item,99) && s == Settings{});
    }
    Settings s;
    CHECK(applyItem(s,id::Model+5,0) && s.model == Model::SpruceCluster);
    CHECK(applyItem(s,id::Mode+8,0) && s.mode == Mode::Festive);
    CHECK(!applyItem(s,id::Mode+7,0) && !applyItem(s,id::Model+6,0) && !applyItem(s,id::Reset,1));
    CHECK(applyItem(s,id::Brightness,5) && s.brightness == .3 && applyItem(s,id::Brightness,64) && s.brightness == .64);
    CHECK(applyItem(s,id::Autostart,1) && s.autostart && applyItem(s,id::FullScreen,0) && !s.hideInFullScreen);
    CHECK(applyItem(s,id::Calls,0) && !s.hideOnCalls && applyItem(s,id::CalmTyping,0) && !s.calmWhileTyping);
    CHECK(!applyItem(s,id::CalmHour,1));
    s.enabled = false; // another look from the menu does not light a garland that is off or hidden, as on Mac
    s.hiddenUntil = 1798750800;
    CHECK(applyItem(s,id::Model+1,1) && applyItem(s,id::Mode+2,1) && !s.enabled && s.hiddenUntil == 1798750800);

    Image canvas(40,30);
    for (Pixel& p : canvas.px) p = {10,20,30,255};
    fillRound(canvas,{4,4,32,22},6,0xCC272B);
    CHECK(canvas.at(20,15).r == 0xCC && canvas.at(20,15).g == 0x27 && canvas.at(20,15).b == 0x2B);
    CHECK(canvas.at(4,4).r == 30 && canvas.at(3,15).r == 30 && canvas.at(4,15).r == 0xCC && canvas.at(35,15).r == 0xCC && canvas.at(36,15).r == 30);
    Image flat(90,50);
    for (Pixel& p : flat.px) p = {77,88,99,255};
    drawPicture(canvas,flat,{0,0,40,30},0);
    for (const Pixel& p : canvas.px) CHECK(p.b == 77 && p.g == 88 && p.r == 99);
    drawPicture(canvas,Image{},{0,0,40,30},0);
    fillRound(canvas,{-5,-5,100,100},3,0); // outside of the image is safe
    return DONE("strings");
}

#include "core/form.hpp"
#include <cmath>

namespace glow {
namespace {
constexpr unsigned edgeChoices[] = {EdgeAll, EdgeTop|EdgeLeft|EdgeRight, EdgeBottom|EdgeLeft|EdgeRight};
constexpr int modelCount = 6;

int indexOf(std::span<const unsigned> list, unsigned value) {
    for (std::size_t i = 0; i < list.size(); ++i) if (list[i] == value) return int(i);
    return -1;
}

class Builder {
public:
    Builder(const FormState& state, double scale, const Measure& measure) : s(state), scale_(scale), measure_(measure) {}
    int px(double dip) const { return int(std::lround(dip*scale_)); }
    std::string t(Text id) const { return text(id,s.language); }
    Extent size(const std::string& text, Style style, int width = 0) const { return measure_(text,style,width); }

    Item& add(Kind kind, int id, Rect r, std::string text) {
        Item item;
        item.kind = kind;
        item.id = id;
        item.rect = r;
        item.text = std::move(text);
        out.items.push_back(std::move(item));
        return out.items.back();
    }
    // Returns the y below the text.
    int label(int x, int y, int width, const std::string& text, Style style = Style::Body, bool right = false) {
        const int h = size(text,style,width).h;
        Item& i = add(Kind::Label,id::Label+labels++,{x,y,width,h},text);
        i.style = style;
        i.right = right;
        return y+h;
    }
    int combo(int id, int x, int y, int width, Text name, std::vector<std::string> lines, int value) {
        y = label(x,y,width,t(name),Style::Strong)+px(6);
        return bareCombo(id,x,y,width,std::move(lines),value);
    }
    int bareCombo(int id, int x, int y, int width, std::vector<std::string> lines, int value) {
        Item& i = add(Kind::Combo,id,{x,y,width,px(32)},{});
        i.lines = std::move(lines);
        i.value = value;
        return y+px(32);
    }
    int check(int id, int x, int y, int width, Text name, bool on) {
        const std::string text = t(name);
        const int w = std::min(width,size(text,Style::Body).w+px(40));
        Item& i = add(Kind::Check,id,{x,y,w,px(32)},text);
        i.on = on;
        return y+px(32);
    }
    int buttonWidth(const std::string& text) const { return std::max(px(96),size(text,Style::Body).w+px(32)); }
    int button(int id, int x, int y, Text name) {
        const std::string text = t(name);
        const int w = buttonWidth(text);
        add(Kind::Button,id,{x,y,w,px(32)},text);
        return x+w;
    }
    int cards(int x, int y, int width) {
        const int gap = px(12), pad = px(4), w = (width-2*gap)/3;
        int name = 0;
        for (int m = 0; m < modelCount; ++m) name = std::max(name,size(title(Model(m),s.language),Style::Small,w-2*pad).h);
        const int picture = (w-2*pad)*202/360, h = picture+2*pad+px(4)+name+px(4);
        for (int m = 0; m < modelCount; ++m) {
            Item& i = add(Kind::Card,id::Model+m,{x+(m%3)*(w+gap),y+(m/3)*(h+px(8)),w,h},title(Model(m),s.language));
            i.style = Style::Small;
            i.on = int(s.settings.model) == m;
            i.first = !m;
        }
        return y+2*h+px(8);
    }
    int tiles(int x, int y, int width) {
        const int gap = px(8), w = (width-3*gap)/4, h = px(56);
        int n = 0;
        for (Mode m : orderedModes) {
            Item& i = add(Kind::Tile,id::Mode+int(m),{x+(n%4)*(w+gap),y+(n/4)*(h+gap),w,h},title(m,s.language));
            i.note = caption(m,s.language);
            i.on = s.settings.mode == m;
            i.first = !n++;
        }
        return y+2*h+gap;
    }
    void finish(int width, int height) { out.width = width; out.height = height; }

    const FormState& s;
    Form out;
    int labels = 0;
private:
    double scale_;
    const Measure& measure_;
};

void header(Builder& b, int width) {
    const int margin = b.px(24), y = b.px(16), h = b.px(36);
    const Text names[] = {Text::PageGarland,Text::PageBehavior,Text::PageAbout};
    int x = margin;
    for (int i = 0; i < 3; ++i) {
        const std::string name = b.t(names[i]);
        const int w = b.size(name,Style::Strong).w+b.px(28);
        Item& tab = b.add(Kind::Tab,id::Tab+i,{x,y,w,h},name);
        tab.on = int(b.s.page) == i;
        tab.first = !i;
        x += w+b.px(4);
    }
    // The button keeps its width when Hide becomes Show.
    const int button = std::max(b.buttonWidth(b.t(Text::Show)),b.buttonWidth(b.t(Text::Hide)));
    const int left = width-margin-button;
    const std::string line = b.s.saveFailed ? b.t(Text::SaveFailed) : b.s.status;
    const int text = b.size(line,Style::Body).h, start = x+b.px(12);
    Item& status = b.add(Kind::Label,id::Status,{start,y+(h-text)/2,left-b.px(16)-start,text},line);
    status.style = b.s.saveFailed ? Style::Error : Style::Secondary;
    status.right = true;
    b.add(Kind::Button,id::Toggle,{left,y+b.px(2),button,b.px(32)},b.t(b.s.hidden ? Text::Show : Text::Hide));
}

int garlandPage(Builder& b, int top, int width) {
    const Settings& s = b.s.settings;
    const int margin = b.px(24), main = b.px(540);
    int y = b.label(margin,top,main,b.t(Text::Look),Style::Strong)+b.px(6);
    y = b.cards(margin,y,main)+b.px(16);
    // "Calmer for an hour" sits at the right end of the heading, as on Mac.
    const std::string calm = b.s.calmUntil.empty() ? b.t(Text::CalmHour) : text(Text::CalmUntil,b.s.language,b.s.calmUntil);
    const int calmWidth = b.size(calm,Style::Body).w+b.px(36);
    y = b.label(margin,y,main-calmWidth-b.px(16),b.t(Text::Pattern),Style::Strong)+b.px(6);
    b.add(Kind::Check,id::CalmHour,{margin+main-calmWidth,y-b.px(32),calmWidth,b.px(32)},calm).on = !b.s.calmUntil.empty();
    y += b.px(2);
    const int left = b.tiles(margin,y,main);

    const int x = margin+main+b.px(36), w = width-margin-x, gap = b.px(16);
    y = b.combo(id::Size,x,top,w,Text::Size,{b.t(Text::SizeSlim),b.t(Text::SizeMedium),b.t(Text::SizeLush)},int(s.thickness))+gap;
    const int percent = int(std::lround(s.brightness*100)), number = b.px(56);
    const int below = b.label(x,y,w-number,b.t(Text::Brightness),Style::Strong);
    Item& slider = b.add(Kind::Slider,id::Brightness,{x,below+b.px(6),w,b.px(32)},b.t(Text::Brightness));
    slider.value = percent;
    b.label(x+w-number,y,number,std::to_string(percent)+"%",Style::Secondary,true);
    y = below+b.px(38)+gap;
    y = b.combo(id::Speed,x,y,w,Text::Speed,{b.t(Text::SpeedSlow),b.t(Text::SpeedNormal),b.t(Text::SpeedFast)},int(s.speed))+gap;
    y = b.combo(id::Edges,x,y,w,Text::Edges,{b.t(Text::EdgesAll),b.t(Text::EdgesTop),b.t(Text::EdgesBottom)},indexOf(edgeChoices,s.edges))+gap;
    y = b.combo(id::Backdrop,x,y,w,Text::Backdrop,{b.t(Text::BackdropAuto),b.t(Text::BackdropDark),b.t(Text::BackdropLight)},int(s.backdrop))+gap;
    y = b.combo(id::Sign,x,y,w,Text::Sign,{b.t(Text::SignNone),b.t(Text::SignMarquee),b.t(Text::SignNeon),b.t(Text::SignWire)},int(s.sign));
    if (s.sign != Sign::None && !(s.edges & EdgeTop)) y = b.label(x,y+b.px(6),w,b.t(Text::SignNote),Style::Secondary);
    y += gap;
    const int checkWidth = b.px(98);
    b.check(id::Snow,x,y,checkWidth,Text::Snow,s.snow);
    y = b.bareCombo(id::Snowfall,x+checkWidth,y,w-checkWidth,
                    {b.t(Text::SnowLight),b.t(Text::SnowModerate),b.t(Text::SnowHeavy)},s.snowfall);
    b.out.items.back().text = b.t(Text::Snow); // it has no label of its own, a screen reader says this
    return std::max(left,y);
}

int shortcut(Builder& b, int id, int x, int y, int width, Text name, std::span<const Hotkey> offered, const Hotkey& now, bool taken) {
    std::vector<std::string> keys;
    int chosen = 0;
    for (const Hotkey& k : hotkeyChoices(offered,now)) {
        if (k == now || (!k.key && !now.key)) chosen = int(keys.size());
        keys.push_back(k.key ? keyName(k) : b.t(Text::HotkeyNone));
    }
    y = b.combo(id,x,y,width,name,std::move(keys),chosen);
    return taken ? b.label(x,y+b.px(6),width,b.t(Text::HotkeyTaken),Style::Error) : y;
}

int behaviorPage(Builder& b, int top, int width) {
    const Settings& s = b.s.settings;
    const int x = b.px(24), between = b.px(36), w = (width-2*x-between)/2, gap = b.px(16);
    int y = b.label(x,top,w,b.t(Text::WhenToHide),Style::Strong)+b.px(4);
    y = b.check(id::FullScreen,x,y,w,Text::HideInFullScreen,s.hideInFullScreen);
    y = b.check(id::Calls,x,y,w,Text::HideOnCalls,s.hideOnCalls);
    y = b.label(x+b.px(28),y,w-b.px(28),b.t(Text::CallsNote),Style::Secondary)+b.px(4);
    y = b.check(id::CalmTyping,x,y,w,Text::CalmWhileTyping,s.calmWhileTyping);
    y = b.label(x+b.px(28),y,w-b.px(28),b.t(Text::CalmTypingNote),Style::Secondary)+b.px(4);
    y = b.check(id::DimAtCursor,x,y,w,Text::DimAtCursor,s.dimAtCursor)+gap;
    y = b.label(x,y,w,b.t(Text::Launch),Style::Strong)+b.px(4);
    y = b.check(id::Autostart,x,y,w,Text::LaunchAtLogin,s.autostart);
    if (b.s.launchFailed) y = b.label(x,y,w,b.t(b.s.launchTemporary ? Text::LaunchTemporary : Text::LaunchFailed),Style::Error);
    const int left = y;

    const int right = x+w+between;
    y = shortcut(b,id::Hotkey,right,top,w,Text::HotkeyWhat,offeredKeys,s.hotkey,b.s.hotkeyTaken)+gap;
    y = shortcut(b,id::SettingsHotkey,right,y,w,Text::HotkeySettings,offeredSettingsKeys,s.settingsHotkey,b.s.settingsHotkeyTaken)+gap;
    std::vector<std::string> names{b.t(Text::LanguageAuto)};
    for (const LanguageInfo& i : languages()) names.push_back(i.name);
    y = b.combo(id::Language,right,y,w,Text::Language,std::move(names),int(s.language));
    return std::max(left,y);
}

int aboutPage(Builder& b, int top, int width) {
    const int x = b.px(24), w = std::min(width-2*x,b.px(740)), gap = b.px(24);
    int y = b.label(x,top,w,"Glowrim "+b.s.version,Style::Title)+b.px(4);
    y = b.label(x,y,w,b.t(Text::About))+b.px(4);
    y = b.label(x,y,w,b.t(Text::Author))+b.px(16);
    y = b.label(x,y,w,b.t(Text::Network),Style::Secondary)+b.px(8);
    y = b.label(x,y,w,b.t(Text::LicenseLine),Style::Secondary)+b.px(16);
    int next = b.button(id::Updates,x,y,Text::CheckUpdates)+b.px(8);
    next = b.button(id::Releases,next,y,Text::Releases)+b.px(8);
    next = b.button(id::Source,next,y,Text::Source)+b.px(8);
    next = b.button(id::License,next,y,Text::LicenseOpen)+b.px(8);
    b.button(id::AuthorSite,next,y,Text::AuthorSite);
    y = b.label(x,y+b.px(32)+gap,w,b.t(Text::Reset),Style::Strong)+b.px(4);
    y = b.label(x,y,w,b.t(Text::ResetLine),Style::Secondary)+b.px(12);
    b.button(id::Reset,x,y,Text::ResetButton);
    return y+b.px(32);
}

void welcomePage(Builder& b) {
    const int width = b.px(640), x = b.px(24), w = width-2*x;
    int y = b.label(x,b.px(20),w,b.t(Text::WelcomeHead),Style::Title)+b.px(4);
    y = b.label(x,y,w,b.t(Text::WelcomeLine),Style::Secondary)+b.px(16);
    y = b.cards(x,y,w)+b.px(16);
    y = b.label(x,y,w,b.t(Text::WelcomeWhere))+b.px(8);
    const std::string key = keyName(b.s.settings.hotkey);
    if (b.s.hotkeyTaken) y = b.label(x,y,w,b.t(Text::WelcomeNoKeys))+b.px(8);
    else if (!key.empty()) y = b.label(x,y,w,text(Text::WelcomeKeys,b.s.language,key))+b.px(8);
    const int done = b.buttonWidth(b.t(Text::Done));
    int bottom = b.check(id::Autostart,x,y+b.px(8),w-done-b.px(16),Text::LaunchAtLogin,b.s.launchOffer && !b.s.launchTemporary);
    b.out.items.back().disabled = b.s.launchTemporary;
    if (b.s.launchFailed || b.s.launchTemporary) bottom = b.label(x,bottom,w-done-b.px(16),b.t(b.s.launchTemporary ? Text::LaunchTemporary : Text::LaunchFailed),
                                                                  b.s.launchTemporary ? Style::Secondary : Style::Error);
    b.button(id::Done,x+w-done,y+b.px(8),Text::Done);
    b.out.items.back().main = true;
    b.finish(width,std::max(bottom,b.out.items.back().rect.bottom())+b.px(20));
}

// Comes by itself in the corner and never takes the focus.
void batteryPage(Builder& b) {
    const int width = b.px(380), x = b.px(20), w = width-2*x;
    int y = b.label(x,b.px(16),w,b.t(Text::LowBattery),Style::Strong)+b.px(4);
    y = b.label(x,y,w,b.t(Text::LowBatteryAsk))+b.px(16);
    const int no = b.buttonWidth(b.t(Text::CalmNo)), yes = b.buttonWidth(b.t(Text::CalmYes));
    b.button(id::CalmYes,x+w-no-b.px(8)-yes,y,Text::CalmYes);
    b.button(id::CalmNo,x+w-no,y,Text::CalmNo);
    b.finish(width,y+b.px(48));
}
}

Form form(const FormState& state, double scale, const Measure& measure) {
    Builder b(state,scale,measure);
    if (state.page == Page::Welcome) {
        welcomePage(b);
        return std::move(b.out);
    }
    if (state.page == Page::Battery) {
        batteryPage(b);
        return std::move(b.out);
    }
    const int width = b.px(880), top = b.px(72);
    // One height for all pages: the window does not jump from page to page.
    const int tall = [&] { Builder probe(state,scale,measure); return garlandPage(probe,top,width); }();
    header(b,width);
    const int bottom = state.page == Page::Garland ? garlandPage(b,top,width)
                     : state.page == Page::Behavior ? behaviorPage(b,top,width) : aboutPage(b,top,width);
    b.finish(width,std::max(tall,bottom)+b.px(24));
    return std::move(b.out);
}

std::vector<Hotkey> hotkeyChoices(std::span<const Hotkey> offered, const Hotkey& current) {
    std::vector<Hotkey> list(offered.begin(),offered.end());
    if (current.key && std::ranges::find(list,current) == list.end()) list.insert(list.begin(),current);
    list.push_back({0,0});
    return list;
}

bool applyItem(Settings& s, int item, int value) {
    if (item >= id::Model && item < id::Model+modelCount) { s.model = Model(item-id::Model); return true; }
    for (Mode m : orderedModes) if (item == id::Mode+int(m)) { s.mode = m; return true; }
    if (value < 0) return false;
    switch (item) {
    case id::Snow: s.snow = value != 0; return true;
    case id::Snowfall: if (value > 2) return false; s.snowfall = value; return true;
    case id::Brightness: s.brightness = std::clamp(value,30,100)/100.; return true;
    case id::FullScreen: s.hideInFullScreen = value; return true;
    case id::DimAtCursor: s.dimAtCursor = value; return true;
    case id::Autostart: s.autostart = value; return true;
    case id::Calls: s.hideOnCalls = value; return true;
    case id::CalmTyping: s.calmWhileTyping = value; return true;
    case id::Sign: if (value > 3) return false; s.sign = Sign(value); return true;
    case id::Language: if (value > int(languages().size())) return false; s.language = Language(value); return true;
    case id::Hotkey: case id::SettingsHotkey: {
        Hotkey& key = item == id::Hotkey ? s.hotkey : s.settingsHotkey;
        const auto list = hotkeyChoices(item == id::Hotkey ? std::span<const Hotkey>(offeredKeys) : offeredSettingsKeys,key);
        if (value >= int(list.size())) return false;
        key = list[std::size_t(value)];
        return true;
    }
    }
    if (value > 2) return false;
    switch (item) {
    case id::Size: s.thickness = Thickness(value); return true;
    case id::Speed: s.speed = Speed(value); return true;
    case id::Edges: s.edges = edgeChoices[value]; return true;
    case id::Backdrop: s.backdrop = Backdrop(value); return true;
    }
    return false;
}

namespace {
// 1 inside, 0 outside, the border pixels in between.
double coverage(double x, double y, const RectF& r, double radius) {
    const double cx = r.x+r.w/2, cy = r.y+r.h/2;
    const double dx = std::abs(x-cx)-(r.w/2-radius), dy = std::abs(y-cy)-(r.h/2-radius);
    const double outside = std::hypot(std::max(dx,0.),std::max(dy,0.))+std::min(std::max(dx,dy),0.)-radius;
    return std::clamp(.5-outside,0.,1.);
}
void mix(Pixel& p, double b, double g, double r, double a) {
    auto channel = [a](std::uint8_t under, double over) { return std::uint8_t(std::lround(under+(over-under)*a)); };
    p = {channel(p.b,b),channel(p.g,g),channel(p.r,r),255};
}
template<class Draw> void eachPixel(Image& image, const RectF& r, Draw draw) {
    const int x0 = std::max(0,int(std::floor(r.x))), x1 = std::min(image.w,int(std::ceil(r.x+r.w)));
    const int y0 = std::max(0,int(std::floor(r.y))), y1 = std::min(image.h,int(std::ceil(r.y+r.h)));
    for (int y = y0; y < y1; ++y) for (int x = x0; x < x1; ++x) draw(x,y);
}
}

void fillRound(Image& image, RectF rect, double radius, unsigned rgb) {
    eachPixel(image,rect,[&](int x, int y) {
        const double a = coverage(x+.5,y+.5,rect,radius);
        if (a > 0) mix(image.at(x,y),rgb&255,(rgb>>8)&255,(rgb>>16)&255,a);
    });
}

void drawPicture(Image& image, const Image& picture, Rect rect, double radius) {
    if (picture.w <= 0 || picture.h <= 0 || rect.empty()) return;
    const RectF area{double(rect.x),double(rect.y),double(rect.w),double(rect.h)};
    const double kx = double(picture.w)/rect.w, ky = double(picture.h)/rect.h;
    // Shrinking averages the covered pixels, growing blends the neighbours: one tent filter for both.
    const double rx = std::max(1.,kx), ry = std::max(1.,ky);
    eachPixel(image,area,[&](int x, int y) {
        const double a = coverage(x+.5,y+.5,area,radius);
        if (a <= 0) return;
        const double sx = (x-rect.x+.5)*kx-.5, sy = (y-rect.y+.5)*ky-.5;
        double b = 0, g = 0, r = 0, sum = 0;
        for (int v = int(std::ceil(sy-ry)); v <= int(std::floor(sy+ry)); ++v)
            for (int u = int(std::ceil(sx-rx)); u <= int(std::floor(sx+rx)); ++u) {
                const double k = (1-std::abs(u-sx)/rx)*(1-std::abs(v-sy)/ry);
                const Pixel& p = picture.at(std::clamp(u,0,picture.w-1),std::clamp(v,0,picture.h-1));
                b += p.b*k; g += p.g*k; r += p.r*k; sum += k;
            }
        if (sum > 0) mix(image.at(x,y),b/sum,g/sum,r/sum,a);
    });
}
}

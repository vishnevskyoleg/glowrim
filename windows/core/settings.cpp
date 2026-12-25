#include "core/settings.hpp"
#include <algorithm>
#include <cmath>
#include <optional>

namespace glow {
namespace {
constexpr int formatNow = 1;
constexpr std::int64_t farFuture = 253402300799; // the year 9999

template<class E> E inRange(E value,E last,E fallback) {
    return int(value) >= 0 && int(value) <= int(last) ? value : fallback;
}
bool knownMode(Mode m) {
    for (Mode known : orderedModes) if (known == m) return true;
    return false;
}

bool plainId(std::string_view id) {
    return !id.empty() && id.size() <= 160 && std::ranges::all_of(id,[](char c) {
        return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || (c && std::string_view("#&._-").find(c) != std::string_view::npos);
    });
}

// A small strict JSON reader for one flat object. Nested values of a later version are skipped.
struct Value {
    enum Kind { Other, Bool, Number, Text } kind = Other;
    bool flag = false;
    double number = 0;
    std::string_view text; // without escapes, enough for our own names
};
class Reader {
public:
    explicit Reader(std::string_view text) : s(text) {
        if (s.starts_with("\xEF\xBB\xBF")) s.remove_prefix(3); // Notepad may add it
    }
    template<class F> bool object(F&& field) {
        if (!take('{')) return false;
        if (take('}')) return finished();
        do {
            std::string_view key;
            Value value;
            if (!string(key) || !take(':') || !read(value,0)) return false;
            field(key,value);
        } while (take(','));
        return take('}') && finished();
    }
private:
    void space() {
        while (!s.empty() && (s[0] == ' ' || s[0] == '\t' || s[0] == '\r' || s[0] == '\n')) s.remove_prefix(1);
    }
    bool finished() { space(); return s.empty(); }
    bool take(char c) {
        space();
        if (s.empty() || s[0] != c) return false;
        s.remove_prefix(1);
        return true;
    }
    bool word(std::string_view w) {
        if (!s.starts_with(w)) return false;
        s.remove_prefix(w.size());
        return true;
    }
    bool string(std::string_view& out) {
        if (!take('"')) return false;
        for (std::size_t i = 0; i < s.size(); ++i) {
            if (static_cast<unsigned char>(s[i]) < 0x20) return false;
            if (s[i] == '\\') { ++i; continue; }
            if (s[i] == '"') { out = s.substr(0,i); s.remove_prefix(i+1); return true; }
        }
        return false;
    }
    bool digits(double& value,double* scale) {
        std::size_t n = 0;
        for (; n < s.size() && s[n] >= '0' && s[n] <= '9'; ++n) {
            value = value*10+(s[n]-'0');
            if (scale) *scale *= 10;
        }
        s.remove_prefix(n);
        return n != 0;
    }
    // Own code instead of strtod: the decimal comma of a Russian Windows must not matter.
    bool number(double& out) {
        const bool minus = word("-");
        double value = 0, scale = 1;
        if (!digits(value,nullptr)) return false;
        if (word(".") && !digits(value,&scale)) return false;
        value /= scale;
        if (word("e") || word("E")) {
            const bool down = word("-");
            if (!down) word("+");
            double power = 0;
            if (!digits(power,nullptr)) return false;
            value *= std::pow(10.,down ? -power : power);
        }
        out = minus ? -value : value;
        return true;
    }
    bool read(Value& v,int depth) {
        space();
        if (s.empty() || depth > 8) return false;
        switch (s[0]) {
        case '"': v.kind = Value::Text; return string(v.text);
        case 't': v.kind = Value::Bool; v.flag = true; return word("true");
        case 'f': v.kind = Value::Bool; return word("false");
        case 'n': return word("null");
        case '[': case '{': {
            const bool map = s[0] == '{';
            const char close = map ? '}' : ']';
            s.remove_prefix(1);
            if (take(close)) return true;
            do {
                std::string_view key;
                Value inner;
                if (map && (!string(key) || !take(':'))) return false;
                if (!read(inner,depth+1)) return false;
            } while (take(','));
            return take(close);
        }
        default: v.kind = Value::Number; return number(v.number);
        }
    }
    std::string_view s;
};

std::optional<std::int64_t> whole(const Value& v,double low,double high) {
    if (v.kind != Value::Number || !(v.number >= low && v.number <= high) || v.number != std::floor(v.number))
        return {};
    return std::int64_t(v.number);
}
template<class T> void put(T& field,const Value& v,double low,double high) {
    if (auto n = whole(v,low,high)) field = static_cast<T>(*n);
}
void put(bool& field,const Value& v) { if (v.kind == Value::Bool) field = v.flag; }
}

bool usable(const Hotkey& h) {
    if (h.key == 0) return true;
    if (h.modifiers > 15 || h.key > 254) return false;
    const bool function = h.key >= 0x70 && h.key <= 0x87; // F1 to F24
    const bool plain = (h.key >= 'A' && h.key <= 'Z') || (h.key >= '0' && h.key <= '9')
        || (h.key >= 0xBA && h.key <= 0xC0) || (h.key >= 0xDB && h.key <= 0xDF) || h.key == 0xE2; // , . ; and so on
    if (h.key == 0x7B) return false; // F12 belongs to the debugger
    // Shift alone would take capital letters away from every program.
    return (function && h.modifiers) || (plain && (h.modifiers & (1|2|8)));
}

Settings validate(Settings s) {
    const Settings d;
    s.model = inRange(s.model,Model::SpruceCluster,d.model);
    if (!knownMode(s.mode)) s.mode = d.mode;
    // Whole percents, so a saved value reads back exactly.
    s.brightness = s.brightness >= .295 && s.brightness <= 1.005 ? std::round(s.brightness*100)/100 : d.brightness;
    s.thickness = inRange(s.thickness,Thickness::Lush,d.thickness);
    s.speed = inRange(s.speed,Speed::Fast,d.speed);
    s.edges &= EdgeAll;
    if (!s.edges) s.edges = d.edges;
    s.displays = inRange(s.displays,DisplayMode::Chosen,d.displays);
    s.sign = inRange(s.sign,Sign::Wire,d.sign);
    // Ids come from screenId and need no escapes. The oldest go first when the list gets long.
    std::vector<std::string> off;
    for (auto& id : s.displaysOff)
        if (plainId(id) && std::ranges::find(off,id) == off.end()) off.push_back(std::move(id));
    if (off.size() > 32) off.erase(off.begin(),off.end()-32);
    s.displaysOff = std::move(off);
    s.backdrop = inRange(s.backdrop,Backdrop::Light,d.backdrop);
    s.language = inRange(s.language,Language::English,d.language);
    if (!usable(s.hotkey)) s.hotkey = d.hotkey;
    if (!usable(s.settingsHotkey)) s.settingsHotkey = d.settingsHotkey;
    if (s.hotkey.key && s.hotkey == s.settingsHotkey) s.settingsHotkey.key = 0; // Windows gives a shortcut once
    for (std::int64_t* until : {&s.hiddenUntil,&s.calmUntil}) if (*until < 0 || *until > farFuture) *until = 0;
    return s;
}

Settings resetSettings(const Settings& current) {
    Settings s;
    s.autostart = current.autostart;
    s.welcomed = true;
    return s;
}

std::string serialize(const Settings& raw) {
    const Settings s = validate(raw);
    std::string out = "{\n  \"app\": \"Glowrim\"";
    auto add = [&](const char* key,const std::string& value) { ((out += ",\n  \"") += key) += "\": "+value; };
    auto number = [&](const char* key,auto value) { add(key,std::to_string(static_cast<std::int64_t>(value))); };
    auto flag = [&](const char* key,bool value) { add(key,value ? "true" : "false"); };
    const int percent = int(std::lround(s.brightness*100));
    number("format",formatNow);
    number("model",s.model);
    number("mode",s.mode);
    add("brightness",percent == 100 ? "1" : "0."+std::to_string(percent)); // 30 to 99, always two digits
    number("thickness",s.thickness);
    number("speed",s.speed);
    number("edges",s.edges);
    number("displays",s.displays);
    std::string off;
    for (const auto& id : s.displaysOff) (off += off.empty() ? "" : "|") += id;
    add("displaysOff","\""+off+"\"");
    number("sign",s.sign);
    number("backdrop",s.backdrop);
    flag("dimAtCursor",s.dimAtCursor);
    flag("hideInFullScreen",s.hideInFullScreen);
    flag("hideOnCalls",s.hideOnCalls);
    flag("calmWhileTyping",s.calmWhileTyping);
    number("calmUntil",s.calmUntil);
    number("language",s.language);
    flag("autostart",s.autostart);
    number("hotkeyModifiers",s.hotkey.modifiers);
    number("hotkeyKey",s.hotkey.key);
    number("settingsHotkeyModifiers",s.settingsHotkey.modifiers);
    number("settingsHotkeyKey",s.settingsHotkey.key);
    flag("enabled",s.enabled);
    number("hiddenUntil",s.hiddenUntil);
    flag("welcomed",s.welcomed);
    flag("batteryHintShown",s.batteryHintShown);
    return out+"\n}\n";
}

ParseResult parse(std::string_view text) {
    if (text.size() > maxSettingsSize) return {};
    Settings s;
    bool ours = false;
    std::int64_t format = 0;
    const bool complete = Reader(text).object([&](std::string_view key,const Value& v) {
        if (key == "app") ours = v.kind == Value::Text && v.text == "Glowrim";
        else if (key == "format") put(format,v,0,1e9);
        else if (key == "model") put(s.model,v,0,1e6);
        else if (key == "mode") put(s.mode,v,0,1e6);
        else if (key == "brightness") { if (v.kind == Value::Number) s.brightness = v.number; }
        else if (key == "thickness") put(s.thickness,v,0,1e6);
        else if (key == "speed") put(s.speed,v,0,1e6);
        else if (key == "edges") put(s.edges,v,1,EdgeAll);
        else if (key == "displays") put(s.displays,v,0,1e6);
        else if (key == "sign") put(s.sign,v,0,1e6);
        else if (key == "displaysOff") {
            if (v.kind == Value::Text) for (std::string_view rest = v.text; !rest.empty();) {
                const std::size_t end = std::min(rest.find('|'),rest.size());
                s.displaysOff.emplace_back(rest.substr(0,end));
                rest.remove_prefix(std::min(end+1,rest.size()));
            }
        }
        else if (key == "backdrop") put(s.backdrop,v,0,1e6);
        else if (key == "dimAtCursor") put(s.dimAtCursor,v);
        else if (key == "hideInFullScreen") put(s.hideInFullScreen,v);
        else if (key == "hideOnCalls") put(s.hideOnCalls,v);
        else if (key == "calmWhileTyping") put(s.calmWhileTyping,v);
        else if (key == "calmUntil") put(s.calmUntil,v,0,double(farFuture));
        else if (key == "language") put(s.language,v,0,1e6);
        else if (key == "autostart") put(s.autostart,v);
        else if (key == "hotkeyModifiers") put(s.hotkey.modifiers,v,0,1e6);
        else if (key == "hotkeyKey") put(s.hotkey.key,v,0,1e6);
        else if (key == "settingsHotkeyModifiers") put(s.settingsHotkey.modifiers,v,0,1e6);
        else if (key == "settingsHotkeyKey") put(s.settingsHotkey.key,v,0,1e6);
        else if (key == "batteryHintShown") put(s.batteryHintShown,v);
        else if (key == "enabled") put(s.enabled,v);
        else if (key == "hiddenUntil") put(s.hiddenUntil,v,0,double(farFuture));
        else if (key == "welcomed") put(s.welcomed,v);
    });
    if (!complete || !ours) return {};
    return {validate(s),true,format > formatNow};
}
}

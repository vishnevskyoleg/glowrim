#include "core/displays.hpp"
#include <tuple>

namespace glow {
namespace {
// 1 for \\.\DISPLAY1, 0 when the name has another form.
int displayNumber(std::wstring_view name) {
    const std::size_t digits = name.find_last_not_of(L"0123456789")+1;
    if (digits == name.size() || name.size()-digits > 6) return 0;
    int out = 0;
    for (wchar_t c : name.substr(digits)) out = out*10+int(c-L'0');
    return out;
}
}
void number(std::vector<ScreenSpec>& all) {
    std::vector<int> used;
    auto take = [&](ScreenSpec& s, int index) {
        if (index < 0 || std::ranges::find(used,index) != used.end()) return false;
        s.index = index;
        used.push_back(index);
        return true;
    };
    std::vector<ScreenSpec*> rest;
    for (auto& s : all) if (!take(s,displayNumber(s.device)-1)) rest.push_back(&s);
    int next = 0;
    for (auto* s : rest) while (!take(*s,next)) ++next;
}
std::string screenId(std::wstring_view path) {
    if (const auto n = path.find(L'#'); n != path.npos) {
        path.remove_prefix(n+1);
        if (const auto guid = path.rfind(L"#{"); guid != path.npos) path = path.substr(0,guid);
    } else if (path.starts_with(L"\\\\.\\")) path.remove_prefix(4); // \\.\DISPLAY1, when there is no path
    std::string out;
    for (wchar_t c : path.substr(0,120)) {
        const bool plain = (c >= L'a' && c <= L'z') || (c >= L'A' && c <= L'Z') || (c >= L'0' && c <= L'9');
        out += plain || c == L'#' || c == L'&' || c == L'.' || c == L'-' ? char(c) : '_';
    }
    return out;
}
std::vector<ScreenSpec> tidyScreens(std::vector<ScreenSpec> all) {
    // While displays change, the work area may still belong to the old mode.
    for (auto& s : all) {
        const Rect part = intersect(s.bounds,s.work);
        s.work = part.empty() ? s.bounds : part;
    }
    std::erase_if(all,[](const ScreenSpec& s) { return s.work.w < 320 || s.work.h < 240; });
    std::ranges::sort(all,{},&ScreenSpec::index);
    // A mirroring driver adds an invisible display over a real one. Two garlands there would blend twice.
    std::vector<ScreenSpec> out;
    for (auto& s : all) {
        const auto twin = std::ranges::find(out,s.bounds,&ScreenSpec::bounds);
        if (twin == out.end()) out.push_back(std::move(s));
        else if (s.primary && !twin->primary) *twin = std::move(s);
    }
    for (std::size_t i = 0; i < out.size(); ++i) {
        if (out[i].id.empty()) out[i].id = screenId(out[i].device);
        const std::string id = out[i].id;
        auto taken = [&] { return std::ranges::any_of(out.begin(),out.begin()+std::ptrdiff_t(i),[&](const ScreenSpec& s) { return s.id == out[i].id; }); };
        for (int n = 2; taken(); ++n) out[i].id = id+"."+std::to_string(n);
    }
    const auto main = std::ranges::find(out,true,&ScreenSpec::primary);
    const std::size_t first = main == out.end() ? 0 : std::size_t(main-out.begin());
    for (std::size_t i = 0; i < out.size(); ++i) out[i].primary = i == first;
    return out;
}
namespace {
bool lit(const Settings& s, const ScreenSpec& screen) {
    return s.displays == DisplayMode::All || (s.displays == DisplayMode::Main ? screen.primary
        : std::ranges::find(s.displaysOff,screen.id) == s.displaysOff.end());
}
}
std::vector<ScreenSpec> chooseScreens(std::vector<ScreenSpec> all, const Settings& settings) {
    auto out = tidyScreens(std::move(all));
    std::erase_if(out,[&](const ScreenSpec& s) { return !lit(settings,s); });
    if (settings.sign != Sign::None && (settings.edges & EdgeTop) && !out.empty()) {
        const auto main = std::ranges::find(out,true,&ScreenSpec::primary);
        (main == out.end() ? out.front() : *main).sign = true;
    }
    return out;
}
bool screenLit(const Settings& settings, std::span<const ScreenSpec> all, std::string_view id) {
    return std::ranges::any_of(all,[&](const ScreenSpec& s) { return s.id == id && lit(settings,s); });
}
Settings switchScreen(Settings s, std::span<const ScreenSpec> all, std::string_view id, bool on) {
    const Settings before = s;
    for (const ScreenSpec& screen : all) {
        std::erase(s.displaysOff,screen.id);
        if (screen.id == id ? !on : !lit(before,screen)) s.displaysOff.push_back(screen.id);
    }
    s.displays = DisplayMode::Chosen;
    return s;
}
std::vector<std::wstring> screenTitles(std::span<const ScreenSpec> all, bool russian) {
    std::vector<std::wstring> base;
    for (const ScreenSpec& s : all)
        base.push_back(!s.name.empty() ? s.name : s.builtin ? (russian ? L"Встроенный экран" : L"Built-in display")
                                                            : (russian ? L"Экран" : L"Display"));
    std::vector<std::wstring> out = base;
    for (std::size_t i = 0; i < all.size(); ++i) {
        int number = 1, count = 0;
        for (std::size_t j = 0; j < all.size(); ++j) if (base[j] == base[i]) {
            ++count;
            const Rect &a = all[j].bounds, &b = all[i].bounds;
            number += j != i && std::tie(a.x,a.y,all[j].index) < std::tie(b.x,b.y,all[i].index);
        }
        if (count > 1) out[i] += L" ("+std::to_wstring(number)+L")";
    }
    return out;
}
namespace {
// The name and the main flag do not change the picture.
bool samePicture(const ScreenSpec& a, const ScreenSpec& b) {
    return a.id == b.id && a.bounds == b.bounds && a.work == b.work && a.scale == b.scale && a.index == b.index && a.sign == b.sign;
}
}
ScreenChange compare(std::span<const ScreenSpec> before, std::span<const ScreenSpec> after) {
    ScreenChange out;
    std::vector<bool> used(after.size());
    for (std::size_t i = 0; i < before.size(); ++i) {
        bool found = false;
        for (std::size_t j = 0; j < after.size() && !found; ++j) if (!used[j] && samePicture(before[i],after[j])) {
            used[j] = found = true;
            out.keep.push_back({int(i),int(j)});
        }
        if (!found) out.remove.push_back(int(i));
    }
    for (std::size_t j = 0; j < after.size(); ++j) if (!used[j]) out.add.push_back(int(j));
    return out;
}
double SettleWait::event(double t) {
    if (first_ < 0) first_ = t;
    return std::clamp(first_+2-t,.01,.3);
}
}

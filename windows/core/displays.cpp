#include "core/displays.hpp"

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
    return out;
}
std::vector<ScreenSpec> standIns(const ScreenSpec& real, int count) {
    const Rect r = real.bounds;
    if (count == 4) { // one 4K display for load tests: a server has no such mode
        const Rect big{r.x,r.y,3840,2160};
        return {{big,big,2,0,true,L"\\\\.\\DISPLAY1"}};
    }
    const int w = r.w*5/8, h = r.h*5/9;
    const Rect parts[] = {{r.x,r.y,w,r.h},{r.x+w,r.y,r.w-w,h},{r.x+w,r.y+h,r.w-w,r.h-h}};
    std::vector<ScreenSpec> out;
    for (int i = 0; i < std::clamp(count,0,3); ++i)
        out.push_back({parts[i],parts[i],real.scale,i,i == 0,L"\\\\.\\DISPLAY"+std::to_wstring(i+1)});
    return out;
}
namespace {
// The main flag does not change the picture.
bool samePicture(const ScreenSpec& a, const ScreenSpec& b) {
    return a.bounds == b.bounds && a.work == b.work && a.scale == b.scale && a.index == b.index;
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

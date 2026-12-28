#include "core/parts.hpp"
#include <algorithm>
#include <array>
#include <functional>

namespace glow {
namespace {
std::int64_t area(Rect r) { return r.empty() ? 0 : std::int64_t(r.w)*r.h; }
int start(Rect r, bool down) { return down ? r.y : r.x; }
int end(Rect r, bool down) { return down ? r.bottom() : r.right(); }
void order(std::span<Rect> list, bool down) {
    std::ranges::sort(list,[&](Rect a, Rect b) {
        return std::array{start(a,down),start(a,!down),a.w,a.h} < std::array{start(b,down),start(b,!down),b.w,b.h};
    });
}
}
// The best straight cut that goes through no rectangle.
void Parts::look(std::span<Rect> all, Group& group) {
    const auto list = all.subspan(group.from,group.to-group.from);
    group.gain = 0;
    for (const bool down : {false,true}) {
        order(list,down);
        after_.assign(list.size()+1,{});
        for (std::size_t i = list.size(); i-- > 0;) after_[i] = unite(after_[i+1],list[i]);
        Rect before;
        for (std::size_t i = 1; i < list.size(); ++i) {
            before = unite(before,list[i-1]);
            if (end(before,down) > start(list[i],down)) continue;
            const auto gain = area(after_[0])-area(before)-area(after_[i]);
            if (gain > group.gain) { group.gain = gain; group.at = i; group.down = down; }
        }
    }
}
std::span<const Rect> Parts::split(std::span<Rect> changed, std::size_t most, std::int64_t saving) {
    groups_.clear();
    parts_.clear();
    std::size_t n = 0;
    for (std::size_t i = 0; i < changed.size(); ++i) if (!changed[i].empty()) changed[n++] = changed[i];
    if (!n) return {};
    const auto all = changed.first(n);
    groups_.push_back({0,n});
    look(all,groups_.front());
    while (groups_.size() < most) {
        auto best = std::ranges::max_element(groups_,{},&Group::gain);
        if (best->gain < std::max<std::int64_t>(1,saving)) break;
        order(all.subspan(best->from,best->to-best->from),best->down);
        Group second{best->from+best->at,best->to};
        best->to = second.from;
        look(all,*best);
        look(all,second);
        groups_.push_back(second);
    }
    for (const Group& g : groups_) {
        Rect box;
        for (const Rect& r : all.subspan(g.from,g.to-g.from)) box = unite(box,r);
        parts_.push_back(box);
    }
    return parts_;
}
}

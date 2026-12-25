#include "core/settings.hpp"

namespace glow {
Settings validate(Settings s) {
    s.brightness = s.brightness >= .3 && s.brightness <= 1 ? s.brightness : .85;
    if (!(s.edges & EdgeAll)) s.edges = EdgeAll;
    s.edges &= EdgeAll;
    return s;
}
// STUB (settings): nothing is stored yet.
std::string serialize(const Settings&) { return "{}\n"; }
ParseResult parse(std::string_view) { return {}; }
}

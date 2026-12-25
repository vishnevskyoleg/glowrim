#include "core/settings.hpp"

namespace glow {
Settings validate(Settings s) {
    const Settings d;
    if (int(s.model) < 0 || int(s.model) > int(Model::SpruceCluster)) s.model = d.model;
    if (std::ranges::find(orderedModes,s.mode) == std::end(orderedModes)) s.mode = d.mode;
    if (int(s.thickness) < 0 || int(s.thickness) > 2) s.thickness = d.thickness;
    if (int(s.speed) < 0 || int(s.speed) > 2) s.speed = d.speed;
    if (int(s.backdrop) < 0 || int(s.backdrop) > 2) s.backdrop = d.backdrop;
    if (int(s.language) < 0 || int(s.language) > 2) s.language = d.language;
    s.brightness = s.brightness >= .3 && s.brightness <= 1 ? s.brightness : .85;
    if (!(s.edges & EdgeAll)) s.edges = EdgeAll;
    s.edges &= EdgeAll;
    return s;
}
// STUB (settings): nothing is stored yet.
std::string serialize(const Settings&) { return "{}\n"; }
ParseResult parse(std::string_view) { return {}; }
}

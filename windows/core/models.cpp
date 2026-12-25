#include "core/models.hpp"
#include "models.inc"
#include "cover.inc"

namespace glow {
std::span<const ModelInfo> models() { return generated::models; }
const ModelInfo& info(Model m) {
    for (const auto& i : generated::models) if (i.model == m) return i;
    return info(Model::Spruce);
}
bool covers(const PieceInfo& piece, double u, double v) {
    if (!(u >= 0 && u < 1 && v >= 0 && v < 1)) return false;
    for (const auto& c : generated::covers) if (std::string_view(c.name) == piece.name) {
        const int cell = int(v*c.h)*c.w + int(u*c.w);
        const char hex = c.bits[cell/4];
        return (hex <= '9' ? hex-'0' : hex-'a'+10) >> (3-cell%4) & 1;
    }
    return false;
}
}

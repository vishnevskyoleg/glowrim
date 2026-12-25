#include "core/models.hpp"
#include "models.inc"

namespace glow {
std::span<const ModelInfo> models() { return generated::models; }
const ModelInfo& info(Model m) {
    for (const auto& i : generated::models) if (i.model == m) return i;
    return info(Model::Spruce);
}
}

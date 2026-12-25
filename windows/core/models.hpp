#pragma once
// Garland models from assets.json. assets.py writes models.inc in the build folder.
#include "types.hpp"

namespace glow {
struct Sprite {
    double x, y;           // lamp center, piece pixels, y down
    int originX, originY;  // top left corner of the ember sprite in the piece
    Rect core, ember;      // rectangles in the Lights atlas
    int coreX, coreY;      // offset of the core from the ember corner
    Rect lightCore;        // rectangle in the LightsL atlas (light backdrop)
    int lightCoreX, lightCoreY;
    int family;
};
struct PieceInfo {
    int id;                // resource id of the first layer, see resourceId
    const char* name;
    int width, height, shadowPad, glowPad, overlap, arm;
    std::span<const Sprite> sprites;
};
struct ModelInfo {
    Model model;
    const char* id;        // "spruce"
    PieceInfo corner, end;
    std::span<const PieceInfo> strips;
};
inline constexpr int pieceHeight = 270; // hOut in assets.json, tip to tip

std::span<const ModelInfo> models();
const ModelInfo& info(Model m);
// True where the needles of a strip or an end are dense. u and v are shares of its width and height.
bool covers(const PieceInfo& piece, double u, double v);

enum class Layer { Base = 0, Lights, LightsL, Glow, Shadow };
constexpr int resourceId(int piece, Layer layer) { return piece + int(layer); }

// Reads one PNG as straight BGRA, exactly as stored. WIC on Windows, a raw pack in Mac tests.
// Throws std::runtime_error when the picture is missing.
struct ArtSource {
    virtual ~ArtSource() = default;
    virtual Image load(int resource) = 0;
};

constexpr std::uint8_t multiply(unsigned c, unsigned a) { return std::uint8_t((c*a + 127)/255); }
// Only the branch needs multiplication: light and glow already store premultiplied colors.
constexpr Pixel premultiply(Pixel p) { return {multiply(p.b,p.a),multiply(p.g,p.a),multiply(p.r,p.a),p.a}; }
constexpr Pixel contactShadow(Pixel p) { return {0,0,0,p.r}; }
constexpr Pixel wideShadow(Pixel p) { return {0,0,0,p.g}; }
}

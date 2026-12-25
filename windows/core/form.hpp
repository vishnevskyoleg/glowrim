#pragma once
// What the settings and welcome windows show and where. No Win32: win/ui_window.cpp turns every
// item into a native control, tests check the same items on any system.
#include "core/strings.hpp"
#include <functional>

namespace glow {
enum class Page { Garland = 0, Behavior, About, Welcome, Battery };
enum class Kind { Label, Tab, Card, Tile, Check, Combo, Slider, Button };
enum class Style { Body, Strong, Title, Secondary, Error, Small };

// Control ids. Model, mode and tab items add their number.
namespace id {
enum : int { Tab = 100, Toggle = 110, Status, Model = 200, Mode = 300, Size = 400, Brightness, Speed, Edges,
             Displays, Backdrop, Sign, FullScreen, Calls, CalmTyping, DimAtCursor, Autostart, Hotkey, SettingsHotkey,
             Language, CalmHour, Updates, Releases, Source, License, Reset, Done, CalmYes, CalmNo, AuthorSite,
             Display = 500, Label = 1000 };
}

struct Item {
    int id = 0;
    Kind kind = Kind::Label;
    Rect rect;                        // window client pixels, before scrolling
    std::string text, note;           // note: the second line of a tile
    Style style = Style::Body;
    bool on = false;                  // checked, selected
    bool first = false;               // starts a group for the arrow keys
    bool right = false;               // text goes to the right edge
    bool main = false;                // the default button
    int value = 0;                    // slider position or selected line, -1 is none
    std::vector<std::string> lines;   // of a combo box
};
struct Form {
    std::vector<Item> items;          // in the Tab key order
    int width = 0, height = 0;
};

struct DisplayChoice { std::string title; bool lit = false; };
struct FormState {
    Page page = Page::Garland;
    Settings settings;
    bool russian = false;
    bool hidden = false;              // nothing is lit now: the button offers to show
    std::string status;               // "Hidden until 16:30"
    std::string version;
    std::string calmUntil;            // "16:30" while it is calmer for an hour
    std::vector<DisplayChoice> displays; // connected ones
    bool hotkeyTaken = false, settingsHotkeyTaken = false, launchFailed = false;
};
struct Extent { int w = 0, h = 0; };
// Pixels at the wanted scale. maxWidth 0 is one line.
using Measure = std::function<Extent(const std::string& text, Style style, int maxWidth)>;

// scale is DPI/96.
Form form(const FormState& state, double scale, const Measure& measure);

// The shortcuts of the combo box: the offered ones, the current one if it came from the file, and "None".
std::vector<Hotkey> hotkeyChoices(std::span<const Hotkey> offered, const Hotkey& current);
// Applies a click, a slider or a combo line to the settings. False if the item does not change them:
// single displays and "Calmer for an hour" belong to win/ui.
bool applyItem(Settings& s, int item, int value);

// Anti-aliased rounded rectangle for cards and tiles, colors are opaque 0xRRGGBB.
void fillRound(Image& image, RectF rect, double radius, unsigned rgb);
// Copies the picture into rect with smooth scaling and rounded corners.
void drawPicture(Image& image, const Image& picture, Rect rect, double radius);
}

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
             Backdrop = 405, Sign, FullScreen, Calls, CalmTyping, DimAtCursor, Autostart, Hotkey, SettingsHotkey,
             Language, CalmHour, Updates, Releases, Source, License, Reset, Done, CalmYes, CalmNo, AuthorSite, Snow, Snowfall,
             Label = 1000 };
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
    bool disabled = false;            // a check box that cannot work here
    int value = 0;                    // slider position or selected line, -1 is none
    std::vector<std::string> lines;   // of a combo box
};
struct Form {
    std::vector<Item> items;          // in the Tab key order
    int width = 0, height = 0;
};

struct FormState {
    Page page = Page::Garland;
    Settings settings;
    Language language = Language::English; // never Auto
    bool saveFailed = false;          // said instead of the status until the file can be written
    bool hidden = false;              // nothing is lit now: the button offers to show
    std::string status;               // "Hidden until 16:30"
    std::string version;
    std::string calmUntil;            // "16:30" while it is calmer for an hour
    bool hotkeyTaken = false, settingsHotkeyTaken = false, launchFailed = false;
    bool launchTemporary = false; // the EXE runs from a temporary folder: why it failed, or why it is not offered
    bool launchOffer = true;      // the box in the welcome window, ticked as on Mac. Done makes it real
};
struct Extent { int w = 0, h = 0; };
// Pixels at the wanted scale. maxWidth 0 is one line.
using Measure = std::function<Extent(const std::string& text, Style style, int maxWidth)>;

// scale is DPI/96.
Form form(const FormState& state, double scale, const Measure& measure);

// The shortcuts of the combo box: the offered ones, the current one if it came from the file, and "None".
std::vector<Hotkey> hotkeyChoices(std::span<const Hotkey> offered, const Hotkey& current);
// Applies a click, a slider or a combo line to the settings. False if the item does not change them:
// "Calmer for an hour" belongs to win/ui.
bool applyItem(Settings& s, int item, int value);

// Anti-aliased rounded rectangle for cards and tiles, colors are opaque 0xRRGGBB.
void fillRound(Image& image, RectF rect, double radius, unsigned rgb);
// Copies the picture into rect with smooth scaling and rounded corners.
void drawPicture(Image& image, const Image& picture, Rect rect, double radius);
}

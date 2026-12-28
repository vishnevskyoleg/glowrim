#pragma once
// The settings window and the welcome window: native controls placed by core/form.
#include "win/art.hpp"
#include "win/host.hpp"
#include "win/ui_theme.hpp"
#include <map>

namespace glow {
// What the windows need from Ui.
struct UiActions {
    virtual ~UiActions() = default;
    virtual FormState formState(Page page) = 0;
    virtual void changeSettings(const Settings& s) = 0;
    virtual void follow(HWND from, int link) = 0; // id::Releases, id::Source, id::License
    virtual const Image& picture(Model m) = 0;  // empty if the picture is broken
    virtual void calmHour() = 0;                // on, or off if it is on
    virtual void calmOnBattery() = 0;
    virtual void checkUpdates(HWND from) = 0;
    virtual void offerLaunch(bool on) = 0;      // the box in the welcome window, nothing is written yet
    virtual bool finishWelcome() = 0;           // Done. False: Windows refused, the window says why
    // Shows a model or a mode without choosing it. 0 goes back to the settings.
    virtual void tryOut(int item) = 0;
};

class UiWindow {
public:
    UiWindow(Host& host, UiActions& actions, Page page);
    ~UiWindow();
    UiWindow(const UiWindow&) = delete;
    UiWindow& operator=(const UiWindow&) = delete;
    bool open() const { return window_ != nullptr; }
    void show();            // in front of other windows
    void close();           // later in this turn of the message loop, safe from its own buttons
    void refresh();         // later in this turn of the message loop
    void page(Page p);
    bool message(MSG& m);   // keyboard and wheel, before TranslateMessage
private:
    struct Control { HWND window; Item item; };
    static LRESULT CALLBACK proc(HWND, UINT, WPARAM, LPARAM) noexcept;
    LRESULT handle(UINT, WPARAM, LPARAM);
    LRESULT draw(const NMCUSTOMDRAW& d);
    void click(int item, HWND control);
    void askReset();
    void arrange();
    void fonts(double scale, const char* face);
    void deleteFonts();
    void sync(const Form& next);
    void create(const Item& item, HWND after);
    void update(Control& c, const Item& item, bool fresh);
    void place();           // moves controls to the current scroll position
    void scrollTo(int y);
    void reveal(HWND control);
    void hover(int item, bool inside);
    bool hint() const { return page_ == Page::Battery; }
    DWORD style() const;
    DWORD extended() const;
    void retheme();
    int px(double dip) const;
    HFONT font(Style style) const;
    HWND control(int item) const;
    const Item* item(HWND control) const;

    Host& host_;
    UiActions& actions_;
    Page page_;
    HWND window_{};
    HWND focus_{};          // comes back when the window is active again
    Theme theme_;
    HBRUSH back_{};
    HFONT body_{}, strong_{}, title_{}, small_{};
    double scale_ = 0;
    std::string face_;
    Form form_;
    std::map<int,Control> controls_;
    int scroll_ = 0, view_ = 0, hover_ = 0;
    bool trying_ = false;
    bool pending_ = false, turned_ = false, placed_ = false, theming_ = false;
};
}

#pragma once
// Tray icon, menu, settings window, first start, shortcut.
#include "win/host.hpp"

namespace glow {
class Ui : public Module {
public:
    explicit Ui(Host& host);          // adds the tray icon, keeps trying if Explorer is not ready
    ~Ui() override;
    bool message(UINT, WPARAM, LPARAM, LRESULT&) override;
    void updated() override;          // refreshes the open window, the tooltip and the shortcut
    void openSettings();              // or brings the open window to the front
    void welcome();                   // first start
    // The main loop asks before TranslateMessage: keyboard in the settings window.
    bool dialogMessage(MSG& message);
private:
    struct State;
    Host& host_;
    std::unique_ptr<State> state_;
};
}

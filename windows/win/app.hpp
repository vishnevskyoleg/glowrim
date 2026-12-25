#pragma once
// The main loop: owns the modules, applies settings and decisions, draws frames.
#include "win/art.hpp"
#include "win/garland.hpp"
#include "win/store.hpp"
#include "win/ui.hpp"
#include "win/watch.hpp"
#include <optional>

namespace glow {
struct Start {
    Command command = Command::None;
    bool background = false;        // from autostart: no welcome window
    std::filesystem::path profile;  // --profile, only for tests
};
std::wstring windowTitle(const std::filesystem::path& profile); // tells test copies from the real one

class App : public Host {
public:
    App(HINSTANCE instance, Start start);
    ~App() override;
    int run();
private:
    HINSTANCE instance() const override { return instance_; }
    HWND window() const override { return window_; }
    const Settings& settings() const override { return settings_; }
    void change(const Settings& next) override;
    void command(Command c, LPARAM number = 0) override;
    const Decision& decision() const override { return decision_; }
    bool russian() const override;

    static LRESULT CALLBACK proc(HWND, UINT, WPARAM, LPARAM) noexcept;
    LRESULT message(UINT, WPARAM, LPARAM);
    LRESULT status(Status s) const;
    Look look() const;
    LightStyle style() const;
    void rebuild(bool force) noexcept;  // displays or look changed
    void build(bool force);
    void decideAgain();        // visibility
    void wake();               // draw now and start the frame timer
    void tick();
    void schedule(double after);
    void updated();

    HINSTANCE instance_;
    Start start_;
    HWND window_{};
    HANDLE timer_{};
    Store store_;
    Settings settings_;
    Decision decision_;
    ResourceArt art_;
    std::unique_ptr<DisplayWatch> displays_;
    std::unique_ptr<VisibilityWatch> watch_;
    std::unique_ptr<Ui> ui_;
    std::vector<std::unique_ptr<Garland>> garlands_;
    std::optional<Look> built_;
    bool ticking_ = false, first_ = true, instant_ = false;
    int failures_ = 0;
    double next_ = 0;
    std::optional<double> frozen_; // light time stopped by a test
    DWORD frames_ = 0, skipped_ = 0;
};
}

#pragma once
// The main loop: owns the modules, applies settings and decisions, draws frames.
#include "core/pace.hpp"
#include "win/art.hpp"
#include "win/calm.hpp"
#include "win/garland.hpp"
#include "win/store.hpp"
#include "win/ui.hpp"
#include "win/watch.hpp"

namespace glow {
struct Start {
    Command command = Command::None;
    bool background = false;        // from autostart: no welcome window
    std::filesystem::path profile;  // --profile, only for tests
};
std::wstring windowTitle(const std::filesystem::path& profile); // tells test copies from the real one

// The language of Windows, or English if Glowrim does not have it.
Language systemLanguage();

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
    Language language() const override;
    bool saved() const override { return saveFailures_ < 2; }
    Rect litDisplay() const override;
    void preview(std::optional<Model> model, std::optional<Mode> mode) override;

    static LRESULT CALLBACK proc(HWND, UINT, WPARAM, LPARAM) noexcept;
    LRESULT message(UINT, WPARAM, LPARAM);
    LRESULT status(Status s) const;
    Look look() const;
    LightStyle style() const;
    double lightTime() const;
    void restyle();
    void rebuild(bool force) noexcept;  // displays or look changed
    void build(bool force);
    void decideAgain();        // visibility
    void wake();               // draw now and start the frame timer
    void tick() noexcept;      // a frame that failed is drawn again a bit later
    void draw();
    void repair() noexcept;    // after a failure in the middle of a change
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
    std::unique_ptr<CalmWatch> calm_;
    std::unique_ptr<Ui> ui_;
    std::vector<std::unique_ptr<Garland>> garlands_;
    std::optional<Look> built_;
    std::optional<Model> previewModel_;
    std::optional<Mode> previewMode_;
    bool wave_ = false;        // the next decision comes from the switch in the window
    bool ticking_ = false, first_ = true, instant_ = false;
    int failures_ = 0, saveFailures_ = 0;
    double next_ = 0, lightsAt_ = 0; // the next frame, the next frame of the lamps
    SnowPace pace_;
    double testCost_ = 0;           // msg::TestSnow
    bool slow_ = false;             // the next frame is steadyStep away
    std::optional<double> frozen_; // light time stopped by a test
    DWORD frames_ = 0, skipped_ = 0, snowFrames_ = 0;
};
}

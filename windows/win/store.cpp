#include "win/store.hpp"

namespace glow {
// STUB (settings): defaults every time.
Store::Store(std::filesystem::path profile) : folder_(std::move(profile)), test_(!folder_.empty()) {}
Settings Store::load() { return {}; }
bool Store::save(const Settings&) { return true; }
bool Store::setAutostart(bool) { return test_; }
bool Store::autostart() const { return false; }
}

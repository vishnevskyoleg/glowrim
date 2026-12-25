#include "core/strings.hpp"

namespace glow {
bool russian(Language l, bool system) { return l == Language::Auto ? system : l == Language::Russian; }
// STUB (ui)
const char* text(Text id, bool ru) {
    static constexpr const char* table[][2] = {
        {"Steady","Ровный свет"}, {"Twinkle","Мерцание"}, {"Candle","Свеча"}, {"Breathe","Дыхание"},
        {"Wave","Волна"}, {"Sparks","Искры"}, {"Chase","Бегущий огонь"}, {"Festive","Новогодняя"},
        {"Hide lights","Спрятать гирлянду"}, {"Show lights","Показать гирлянду"}, {"Exit","Выйти"},
        {"Settings\u2026","Настройки\u2026"},
        {"Windows could not draw the garland. Glowrim has stopped.","Windows не смогла нарисовать гирлянду. Glowrim остановлен."}};
    static_assert(std::size(table) == std::size_t(Text::Count));
    return table[std::size_t(id)][ru];
}
}

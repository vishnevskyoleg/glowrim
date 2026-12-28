#pragma once
// The result of the check: findings, a plain text, a JSON and a ZIP. Pure, tested on Mac too.
#include <array>
#include <cstdint>
#include <cstdio>
#include <string>
#include <string_view>
#include <vector>

namespace check {
enum class Mark { Good, Bad, Unknown };
struct Finding { std::string group, name, detail; Mark mark = Mark::Good; };
struct Report {
    std::string version, started, end; // end is empty while the check runs
    std::vector<Finding> system, findings;
    std::string journal;
    int count(Mark m) const {
        int n = 0;
        for (const auto& f : findings) n += f.mark == m;
        return n;
    }
};
// Processor time of a program between two looks. Windows usually charges it in whole clock ticks, about 15.6 ms, to
// whoever runs at that moment, so short drawing between two ticks costs nothing. Cycles are counted at every switch.
// Below zero: the counter did not answer or went back.
struct Spent { double ticks = -1, cycles = -1; }; // seconds and cycles
struct Reading { double percent = -1; bool cycles = false; };
struct Meter {
    double perSecond = 0; // cycles in a second of a busy thread, 0 when there is no such counter, as in Wine
    // The counter moved in the last measurement with drawing, so its zero may be trusted. Each counter answers for itself.
    bool aliveTicks = false, aliveCycles = false;
    Reading read(const Spent& s, double wall) const {
        if (!(wall > 0)) return {};
        // Cycles that stand while the ticks go are not a measurement.
        if (perSecond > 0 && s.cycles >= 0 && (s.cycles > 0 || s.ticks <= 0)) return {s.cycles/perSecond/wall*100,true};
        return {s.ticks >= 0 ? s.ticks/wall*100 : -1,false};
    }
    // "frames" is the slowest thing that has to move: a load without drawing says nothing about the price of drawing.
    Mark drawing(const Reading& r, double frames, double most) {
        aliveTicks = !r.cycles && r.percent > 0;
        aliveCycles = r.cycles && r.percent > 0;
        return r.percent > most ? Mark::Bad : r.percent > 0 && frames >= 1 ? Mark::Good : Mark::Unknown;
    }
    bool trusted(const Reading& r) const { return r.percent >= 0 && (r.cycles ? aliveCycles : aliveTicks); }
    Mark hidden(const Reading& r, double frames) const {
        return r.percent > 1.5 || frames >= .1 ? Mark::Bad : trusted(r) ? Mark::Good : Mark::Unknown;
    }
};
// A load for people. A small one is not a zero, and a counter that stood still is not a load of zero.
inline std::string share(const Reading& r, bool trusted) {
    if (r.percent < 0) return "нагрузку узнать не удалось";
    if (r.percent == 0 && !trusted) return "счетчик процессора не сдвинулся";
    if (r.percent > 0 && r.percent < .05) return "меньше 0,1% одного ядра";
    char out[40];
    std::snprintf(out,sizeof(out),"%.1f",r.percent);
    std::string text = out;
    for (char& c : text) if (c == '.') c = ',';
    return text+"% одного ядра";
}
inline const char* word(Mark m) { return m == Mark::Good ? "прошло" : m == Mark::Bad ? "не прошло" : "не проверено"; }

inline std::string plain(const Report& r) {
    std::string out = "Проверка Glowrim для Windows\r\n" + r.version + "\r\nНачало: " + r.started + "\r\nИтог: "
        + (r.end.empty() ? "проверка оборвалась, ниже то, что успело записаться" : r.end) + "\r\n"
        + "Прошло " + std::to_string(r.count(Mark::Good)) + ", не прошло " + std::to_string(r.count(Mark::Bad))
        + ", не проверено " + std::to_string(r.count(Mark::Unknown)) + "\r\n\r\nКомпьютер\r\n";
    for (const auto& f : r.system) out += "  " + f.name + ": " + f.detail + "\r\n";
    std::string group;
    for (const auto& f : r.findings) {
        if (f.group != group) out += "\r\n" + (group = f.group) + "\r\n";
        out += std::string("  [") + word(f.mark) + "] " + f.name + (f.detail.empty() ? "" : ": " + f.detail) + "\r\n";
    }
    return out;
}

inline std::string quoted(std::string_view s) {
    std::string out = "\"";
    for (const char c : s) {
        if (c == '"' || c == '\\') { out += '\\'; out += c; }
        else if (static_cast<unsigned char>(c) < 0x20) {
            char code[8];
            std::snprintf(code,sizeof(code),"\\u%04x",unsigned(c));
            out += code;
        } else out += c;
    }
    return out + '"';
}
inline std::string json(const Report& r) {
    auto list = [](const std::vector<Finding>& all, bool marks) {
        std::string out = "[";
        for (const auto& f : all) {
            if (out.size() > 1) out += ',';
            out += "\n    {";
            if (marks) out += "\"group\": " + quoted(f.group) + ", ";
            out += "\"name\": " + quoted(f.name) + ", \"detail\": " + quoted(f.detail);
            if (marks) out += std::string(", \"status\": ") + quoted(word(f.mark));
            out += "}";
        }
        return out + "\n  ]";
    };
    return "{\n  \"format\": 3,\n  \"version\": " + quoted(r.version) + ",\n  \"started\": " + quoted(r.started)
        + ",\n  \"end\": " + quoted(r.end) + ",\n  \"system\": " + list(r.system,false)
        + ",\n  \"checks\": " + list(r.findings,true) + "\n}\n";
}

// Lower case for Latin, Greek and Cyrillic: names are compared without regard to case on Mac and Windows alike.
inline wchar_t lower(wchar_t c) {
    if ((c >= L'A' && c <= L'Z') || (c >= 0xC0 && c <= 0xDE && c != 0xD7) || (c >= 0x391 && c <= 0x3A9) || (c >= 0x410 && c <= 0x42F)) return wchar_t(c+32);
    if (c >= 0x400 && c <= 0x40F) return wchar_t(c+80);
    if (((c >= 0x100 && c <= 0x137) || (c >= 0x14A && c <= 0x177) || (c >= 0x460 && c <= 0x4BF) || (c >= 0x4D0 && c <= 0x52F)) && !(c & 1)) return wchar_t(c+1);
    return c;
}
inline bool inWord(wchar_t c) { return (c >= L'0' && c <= L'9') || (c >= L'a' && c <= L'z') || (c >= L'A' && c <= L'Z') || c >= 0xC0; }
// Nothing personal is put into the report on purpose. This is the second lock: full paths and the given names go,
// whatever the case. A name of up to three letters counts only as a whole word.
inline std::wstring scrub(std::wstring_view s, const std::vector<std::wstring>& names) {
    std::wstring out;
    auto stop = [](wchar_t c) { return c < 32 || c == L'"' || c == L'<' || c == L'>' || c == L'|' || c == L'*' || c == L'?'; };
    for (std::size_t i = 0; i < s.size();) {
        const bool fresh = !i || !inWord(s[i-1]);
        const bool drive = fresh && i+2 < s.size() && lower(s[i]) >= L'a' && lower(s[i]) <= L'z' && s[i+1] == L':' && (s[i+2] == L'\\' || s[i+2] == L'/');
        const bool share = i+2 < s.size() && s[i] == L'\\' && s[i+1] == L'\\' && !stop(s[i+2]);
        if (drive || share) { // a path may have spaces in it, so everything up to the end of the line or a quote goes
            while (i < s.size() && !stop(s[i])) ++i;
            out += L"[путь]";
            continue;
        }
        std::size_t best = 0;
        for (const auto& name : names) {
            const std::size_t n = name.size();
            if (!n || n <= best || i+n > s.size()) continue;
            std::size_t k = 0;
            while (k < n && lower(s[i+k]) == lower(name[k])) ++k;
            const bool whole = fresh && (i+n == s.size() || !inWord(s[i+n]));
            if (k == n && (whole || n > 3)) best = n;
        }
        if (best) { out += L"[имя]"; i += best; }
        else out += s[i++];
    }
    return out;
}

inline std::uint32_t crc32(std::string_view data) {
    static const auto table = [] {
        std::array<std::uint32_t,256> t{};
        for (std::uint32_t i = 0; i < 256; ++i) {
            std::uint32_t c = i;
            for (int k = 0; k < 8; ++k) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            t[i] = c;
        }
        return t;
    }();
    std::uint32_t c = ~0u;
    for (const char b : data) c = table[(c ^ static_cast<unsigned char>(b)) & 255] ^ (c >> 8);
    return ~c;
}
struct Stamp { int year = 2026, month = 1, day = 1, hour = 0, minute = 0, second = 0; };
struct Entry { std::string name, data; };
// Stored without compression: a few kilobytes of text. Names are ASCII.
inline std::string zip(const std::vector<Entry>& files, Stamp at) {
    std::string out, directory;
    auto put = [](std::string& to, std::uint32_t v, int bytes) { for (int i = 0; i < bytes; ++i) to += char(v >> 8*i & 255); };
    const auto time = std::uint32_t(at.hour << 11 | at.minute << 5 | at.second/2);
    const auto date = std::uint32_t((at.year-1980) << 9 | at.month << 5 | at.day);
    for (const auto& f : files) {
        const auto offset = std::uint32_t(out.size());
        std::string common;
        put(common,20,2); put(common,0,2); put(common,0,2); put(common,time,2); put(common,date,2);
        put(common,crc32(f.data),4); put(common,std::uint32_t(f.data.size()),4); put(common,std::uint32_t(f.data.size()),4);
        put(common,std::uint32_t(f.name.size()),2); put(common,0,2);
        put(out,0x04034B50,4);
        out += common + f.name + f.data;
        put(directory,0x02014B50,4); put(directory,20,2);
        directory += common;
        put(directory,0,2); put(directory,0,2); put(directory,0,2); put(directory,0,4); put(directory,offset,4);
        directory += f.name;
    }
    const auto start = std::uint32_t(out.size());
    out += directory;
    put(out,0x06054B50,4); put(out,0,4);
    put(out,std::uint32_t(files.size()),2); put(out,std::uint32_t(files.size()),2);
    put(out,std::uint32_t(directory.size()),4); put(out,start,4); put(out,0,2);
    return out;
}
}

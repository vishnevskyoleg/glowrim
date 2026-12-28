#include "core/update.hpp"
#include <vector>

namespace glow {
namespace {
std::optional<std::vector<std::int64_t>> parts(std::string_view s) {
    std::vector<std::int64_t> out;
    for (std::size_t digits = 0, i = 0;; ++i) {
        if (i == s.size() || s[i] == '.') {
            if (!digits) return {};
            if (i == s.size()) return out;
            digits = 0;
            continue;
        }
        if (s[i] < '0' || s[i] > '9' || ++digits > 9) return {};
        if (digits == 1) {
            if (out.size() == 4) return {};
            out.push_back(0);
        }
        out.back() = out.back()*10+(s[i]-'0');
    }
}

// Reads JSON and tells about the fields of the objects in the outer list. Everything deeper is skipped.
class Releases {
public:
    explicit Releases(std::string_view text) : s(text) {}
    template<class F> bool read(F&& release) {
        if (!take('[')) return false;
        if (!take(']')) {
            do {
                tag = {};
                draft = false;
                if (!object()) return false;
                if (!draft) release(tag);
            } while (take(','));
            if (!take(']')) return false;
        }
        space();
        return s.empty();
    }
private:
    void space() {
        while (!s.empty() && (s[0] == ' ' || s[0] == '\t' || s[0] == '\r' || s[0] == '\n')) s.remove_prefix(1);
    }
    bool take(char c) {
        space();
        if (s.empty() || s[0] != c) return false;
        s.remove_prefix(1);
        return true;
    }
    bool string(std::string_view& out) {
        if (!take('"')) return false;
        for (std::size_t i = 0; i < s.size(); ++i) {
            if (static_cast<unsigned char>(s[i]) < 0x20) return false;
            if (s[i] == '\\') { ++i; continue; }
            if (s[i] == '"') { out = s.substr(0,i); s.remove_prefix(i+1); return true; }
        }
        return false;
    }
    bool object() {
        if (!take('{')) return false;
        if (take('}')) return true;
        do {
            std::string_view key;
            if (!string(key) || !take(':')) return false;
            space();
            const auto before = s;
            if (!value(1)) return false;
            const auto raw = before.substr(0,before.size()-s.size());
            if (key == "tag_name" && raw.size() >= 2 && raw[0] == '"') tag = raw.substr(1,raw.size()-2);
            if (key == "draft") draft = raw != "false";
        } while (take(','));
        return take('}');
    }
    bool value(int depth) {
        space();
        if (s.empty() || depth > 16) return false;
        std::string_view text;
        if (s[0] == '"') return string(text);
        if (s[0] == '{' || s[0] == '[') {
            const bool map = s[0] == '{';
            const char close = map ? '}' : ']';
            s.remove_prefix(1);
            if (take(close)) return true;
            do {
                if (map && (!string(text) || !take(':'))) return false;
                if (!value(depth+1)) return false;
            } while (take(','));
            return take(close);
        }
        // A number or a word. Their exact spelling does not matter here.
        std::size_t n = 0;
        while (n < s.size() && ((s[n] >= '0' && s[n] <= '9') || (s[n] >= 'a' && s[n] <= 'z')
               || s[n] == '-' || s[n] == '+' || s[n] == '.' || s[n] == 'E')) ++n;
        s.remove_prefix(n);
        return n != 0;
    }
    std::string_view s, tag;
    bool draft = false;
};
}

bool newer(std::string_view a, std::string_view b) {
    auto x = parts(a), y = parts(b);
    if (!x || !y) return false;
    x->resize(4);
    y->resize(4);
    return *x > *y;
}

Update findUpdate(const Answer& answer, std::string_view current, std::int64_t now) {
    Update failed;
    if (answer.offline) {
        failed.kind = Update::Offline;
        return failed;
    }
    // 403 also means "forbidden", so there it takes a header to call it a limit.
    if (answer.status == 429 || (answer.status == 403 && (answer.remaining == 0 || answer.retryAfter))) {
        constexpr std::int64_t day = 86400;
        failed.kind = Update::Limited;
        std::int64_t until = answer.reset.value_or(0);
        if (answer.retryAfter) until = *answer.retryAfter > 0 && *answer.retryAfter < day ? now+*answer.retryAfter : 0;
        if (until > now && until < now+day) failed.until = until;
        return failed;
    }
    if (answer.status != 200) return failed;
    std::string best;
    const bool good = Releases(answer.text).read([&](std::string_view tag) {
        constexpr std::string_view prefix = "windows-v";
        if (!tag.starts_with(prefix)) return;
        tag.remove_prefix(prefix.size());
        if (newer(tag,best.empty() ? "0" : std::string_view(best))) best = tag;
    });
    if (!good) return failed;
    if (!newer(best,current)) return {Update::Latest,std::string(current),{},0};
    // The address is made here, not taken from the answer: only digits and dots come from outside.
    return {Update::Available,best,std::string(releasesPage)+"/tag/windows-v"+best,0};
}

UpdateText updateText(const Update& u, std::string_view current, Language l, const std::string& time) {
    const std::string own(current);
    const auto failed = [l](std::string why) { return UpdateText{text(Text::UpdateFailed,l),std::move(why),text(Text::OpenGitHub,l)}; };
    switch (u.kind) {
    case Update::Available:
        return {text(Text::UpdateAvailable,l,u.version),text(Text::UpdateOwn,l,own),text(Text::Download,l)};
    case Update::Latest:
        return {text(Text::UpdateLatest,l),"Glowrim "+own,{}};
    case Update::Offline: return failed(text(Text::UpdateOffline,l));
    case Update::Limited: return failed(time.empty() ? text(Text::UpdateLimited,l) : text(Text::UpdateLimitedUntil,l,time));
    default: return failed(text(Text::UpdateBroken,l));
    }
}
}

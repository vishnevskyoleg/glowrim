// Loading and saving on a disk in memory that can fail or lose power at any step.
#include "core/settings_vault.hpp"
#include "tests/support/test.hpp"
#include <map>

using namespace glow;

struct Memory : Disk {
    std::map<std::string,std::string,std::less<>> files;
    bool unreadable = false; // the main file only
    int stepsLeft = -1;      // power goes off after this many steps, -1 is never
    int writes = 0;
    bool step() { if (stepsLeft == 0) return false; if (stepsLeft > 0) --stepsLeft; return true; }
    Read read(std::string_view name, std::string& text) override {
        if (unreadable && name == Vault::file) return Read::Failed;
        const auto f = files.find(name);
        if (f == files.end()) return Read::Missing;
        text = f->second;
        return Read::Ok;
    }
    bool replace(std::string_view name, std::string_view text) override {
        const std::string draft = std::string(name)+".tmp";
        if (!step()) return false;
        files[draft] = text.substr(0,text.size()/2); // cut in the middle of writing
        if (!step()) return false;
        files[draft] = text;
        if (!step()) return false;
        files[std::string(name)] = text;
        files.erase(draft);
        ++writes;
        return true;
    }
    bool rename(std::string_view from, std::string_view to) override {
        if (!step() || files.contains(to)) return false;
        files[std::string(to)] = files.find(from)->second;
        files.erase(files.find(from));
        if (from == Vault::file) unreadable = false;
        return true;
    }
    std::string& main() { return files[std::string(Vault::file)]; }
};

constexpr std::int64_t now = 1800000000;
static Settings pick(Model m, Mode mode) { Settings s; s.model = m; s.mode = mode; return s; }
static const Settings first = pick(Model::Fir,Mode::Candle), second = pick(Model::Cedar,Mode::Wave);

int main() {
    { // First start, a change, the next start.
        Memory d;
        Vault v(d);
        CHECK(v.load(now) == Settings{} && v.result() == Vault::Load::FirstRun && d.files.empty());
        CHECK(v.save(first) && v.save(first) && d.writes == 1); // the same values are not written twice
        Vault next(d);
        CHECK(next.load(now) == first && next.result() == Vault::Load::Good && next.save(first) && d.writes == 1);
        CHECK(next.save(second) && next.save(first) && next.save(second));
        CHECK(parse(d.files[std::string(Vault::previous)]).settings == first);
        CHECK(d.files.size() == 2);
    }
    // The power goes off at every possible step of a save: the next start sees the old or the new choice.
    bool sawOld = false, sawNew = false;
    for (int steps = 0; steps < 10; ++steps) {
        Memory d;
        d.main() = serialize(first);
        Vault v(d);
        v.load(now);
        d.stepsLeft = steps;
        const bool saved = v.save(second);
        d.stepsLeft = -1;
        Vault next(d);
        const Settings s = next.load(now);
        CHECK(next.result() == Vault::Load::Good && s == (saved ? second : first));
        (saved ? sawNew : sawOld) = true;
        CHECK(v.save(second) && Vault(d).load(now) == second); // the same copy tries again
    }
    CHECK(sawOld && sawNew);
    // The first attempt could not write either file. Retry must still keep the old choice.
    {
        Memory d;
        d.main() = serialize(first);
        Vault v(d);
        v.load(now);
        d.stepsLeft = 0;
        CHECK(!v.save(second));
        d.stepsLeft = -1;
        CHECK(v.save(second));
        d.main() = "broken";
        CHECK(Vault(d).load(now) == first);
    }
    // A cut after moving an unreadable file aside leaves only the previous good file.
    for (int steps = 1; steps <= 3; ++steps) {
        Memory d;
        Settings old = first;
        old.welcomed = true;
        old.enabled = false;
        d.files[std::string(Vault::previous)] = serialize(old);
        d.main() = "locked";
        d.unreadable = true;
        Vault v(d);
        CHECK(v.load(now) == old);
        d.stepsLeft = steps;
        CHECK(!v.save(second) && !d.files.contains(Vault::file));
        d.stepsLeft = -1;
        Vault next(d);
        CHECK(next.load(now) == old && next.result() == Vault::Load::Restored);
        CHECK(next.save(old) && Vault(d).load(now) == old);
        CHECK(d.files["settings.broken-1.json"] == "locked");
    }
    // Broken and foreign files are kept, byte for byte.
    for (const std::string& bad : {std::string("{\"app\":\"Glowrim\",\"mo"),std::string("[Other]\nx=1\n"),std::string(300,'\0')}) {
        Memory d;
        d.main() = bad;
        Vault v(d);
        CHECK(v.load(now) == Settings{} && v.result() == Vault::Load::Defaults && d.main() == bad);
        CHECK(v.save({}) && d.files["settings.broken-1.json"] == bad && parse(d.main()).ok);
        d.main() = bad; // the same trouble again needs no second copy, another one does
        CHECK((v.load(now),v.save(first)) && !d.files.contains("settings.broken-2.json"));
        d.main() = bad+"!";
        CHECK((v.load(now),v.save(first)) && d.files["settings.broken-2.json"] == bad+"!");
        CHECK(d.files["settings.broken-1.json"] == bad);
    }
    { // No room for the copy: the broken file stays where it is.
        Memory d;
        d.main() = "broken";
        Vault v(d);
        v.load(now);
        d.stepsLeft = 1;
        CHECK(!v.save(first) && d.main() == "broken");
        d.stepsLeft = -1;
        CHECK(v.save(first) && d.files["settings.broken-1.json"] == "broken" && Vault(d).load(now) == first);
    }
    { // Never more than nine copies.
        Memory d;
        for (int i = 0; i < 20; ++i) {
            d.main() = "broken "+std::to_string(i);
            Vault v(d);
            v.load(now);
            CHECK(v.save(first));
        }
        CHECK(d.files.size() == 10 && d.files["settings.broken-9.json"] == "broken 19");
    }
    { // A broken file and a good earlier one.
        Memory d;
        d.main() = "";
        d.files[std::string(Vault::previous)] = serialize(second);
        Vault v(d);
        CHECK(v.load(now) == second && v.result() == Vault::Load::Restored && v.save(second));
        CHECK(Vault(d).load(now) == second && d.files.size() == 2); // an empty file is not worth a copy
    }
    { // The file is there but Windows does not let us read it: moved aside, not overwritten.
        Memory d;
        d.main() = "locked";
        d.unreadable = true;
        Vault v(d);
        CHECK(v.load(now) == Settings{} && v.result() == Vault::Load::Defaults);
        d.stepsLeft = 0;
        CHECK(!v.save(first) && d.main() == "locked");
        d.stepsLeft = -1;
        CHECK(v.save(first) && d.files["settings.broken-1.json"] == "locked");
    }
    { // After a rollback: a later format is used, but not rewritten without a change, and a copy stays.
        const std::string later = "{\"app\":\"Glowrim\",\"format\":9,\"mode\":4,\"sign\":2}";
        Memory d;
        d.main() = later;
        Vault v(d);
        const Settings s = v.load(now);
        CHECK(s.mode == Mode::Wave && v.result() == Vault::Load::Newer && v.save(s) && d.main() == later);
        CHECK(v.save(first) && d.files["settings.newer-1.json"] == later && Vault(d).load(now) == first);
    }
    // The pause: past ones end, a wrong clock cannot hide the lights for years.
    for (auto [until,expected] : {std::pair{now-1,std::int64_t{0}},{now+3600,now+3600},{now+86400,now+86400},{now+400*86400,std::int64_t{0}}}) {
        Memory d;
        Settings s = first;
        s.hiddenUntil = s.calmUntil = until;
        d.main() = serialize(s);
        const Settings loaded = Vault(d).load(now);
        CHECK(loaded.hiddenUntil == expected && loaded.calmUntil == expected);
    }
    return DONE("saving, power cuts, broken files, rollback, pause");
}

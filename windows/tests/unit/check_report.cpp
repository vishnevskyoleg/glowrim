// The result file of the check: names, paths and the ZIP itself.
#include "check/report.hpp"
#include "../support/test.hpp"
using namespace check;
int main() {
    const std::vector<std::wstring> names{L"Anton",L"Li",L"ANTON-PC",L"Антон"};
    CHECK(scrub(L"anton-pc\\anton",names) == L"[имя]\\[имя]");
    CHECK(scrub(L"ANTON и aNtOn",names) == L"[имя] и [имя]");
    CHECK(scrub(L"LI-PC, li. Limit",names) == L"[имя]-PC, [имя]. Limit"); // a short name only as a word
    CHECK(scrub(L"АНТОН, антон",names) == L"[имя], [имя]");
    CHECK(scrub(L"нет C:\\Users\\Someone Else\\Рабочий стол\\a.txt\nдальше",{}) == L"нет [путь]\nдальше");
    CHECK(scrub(L"\"d:/x y/z\" и \\\\server\\share",{}) == L"\"[путь]\" и [путь]");
    CHECK(scrub(L"15,0 кадра: 100%, 1920×1080",names) == L"15,0 кадра: 100%, 1920×1080");
    CHECK(crc32("123456789") == 0xCBF43926u);
    Report r;
    r.started = "28.12.2026 10:00";
    r.findings = {{"А","а","1 \"x\"\n",Mark::Good},{"А","б","",Mark::Bad},{"Б","в","",Mark::Unknown}};
    CHECK(plain(r).find("оборвалась") != std::string::npos); // a killed check says so
    r.end = "дошла до конца";
    CHECK(plain(r).find("Прошло 1, не прошло 1, не проверено 1") != std::string::npos);
    CHECK(json(r).find("1 \\\"x\\\"\\u000a") != std::string::npos);
    const std::string z = zip({{"a.txt","hello"},{"b.txt",""}},{2026,12,28,10,20,30});
    CHECK(z.starts_with("PK\3\4") && z.substr(z.size()-22,4) == "PK\5\6");
    CHECK(z.size() == 2*(30+5)+5+2*(46+5)+22);
    // The result of a real computer, 28.12: light at 15 frames, 0 ticks of 15.6 ms in 3 seconds. The cycles know better.
    constexpr double hz = 2.7e9;
    auto cycles = [](double percent, double seconds) { return percent/100*seconds*hz; };
    {
        Meter m;
        CHECK(m.drawing(m.read({5*.015625,-1},4.01),15,25) == Mark::Good && m.aliveTicks);
        const Reading blind = m.read({0,-1},3);
        CHECK(m.drawing(blind,15,15) == Mark::Unknown && !m.trusted(blind));
        CHECK(share(blind,false).find('%') == std::string::npos); // no zero that nobody measured
        CHECK(m.hidden(m.read({0,-1},2.5),0) == Mark::Unknown); // a blind counter proves nothing
    }
    {
        Meter m{hz};
        const Reading light = m.read({0,cycles(.6,3)},3);
        CHECK(light.cycles && light.percent > .59 && light.percent < .61 && share(light,true) == "0,6% одного ядра");
        CHECK(m.drawing(light,15,15) == Mark::Good && m.aliveCycles);
        CHECK(m.hidden(m.read({0,0},2.5),0) == Mark::Good && share(m.read({0,0},2.5),true) == "0,0% одного ядра");
        CHECK(m.hidden(m.read({0,cycles(2,2.5)},2.5),0) == Mark::Bad);
        CHECK(m.hidden(m.read({0,0},2.5),.4) == Mark::Bad);
        // The cycles moved before, now only the ticks answer, and nobody has seen these ticks move.
        CHECK(m.hidden(m.read({0,-1},2.5),0) == Mark::Unknown);
        CHECK(m.drawing(m.read({0,cycles(14.9,3)},3),15,15) == Mark::Good && m.drawing(m.read({0,cycles(15.1,3)},3),15,15) == Mark::Bad);
    }
    {
        Meter m{hz};
        CHECK(m.drawing(m.read({0,0},3),0,15) == Mark::Unknown); // the lights stand still: never a success
        CHECK(m.drawing(m.read({.15,cycles(5,3)},3),0,15) == Mark::Unknown);
        CHECK(m.drawing(m.read({1.2,cycles(40,3)},3),0,15) == Mark::Bad);
        CHECK(m.drawing(m.read({.15,-1},3),15,15) == Mark::Good && m.aliveTicks && !m.aliveCycles); // one counter is enough
        CHECK(m.drawing(m.read({.15,0},3),15,15) == Mark::Good && m.aliveTicks); // cycles that stand while the ticks go
        const Reading none = m.read({-1,-1},3);
        CHECK(none.percent < 0 && m.drawing(none,15,15) == Mark::Unknown && m.hidden(none,0) == Mark::Unknown);
        CHECK(share(none,false).find('%') == std::string::npos);
        CHECK(m.read({1,1},0).percent < 0);
        CHECK(share(m.read({0,cycles(.04,3)},3),true) == "меньше 0,1% одного ядра");
    }
    return DONE("check_report");
}

#include "core/update.hpp"
#include "tests/support/test.hpp"
#include <limits>

using namespace glow;

constexpr std::int64_t now = 1798272000;
static Update find(int status, std::string_view text, std::string_view current) {
    Answer a;
    a.status = status;
    a.text = text;
    return findUpdate(a,current,now);
}
static Update limited(int status, std::optional<std::int64_t> remaining, std::optional<std::int64_t> retryAfter,
                      std::optional<std::int64_t> reset) {
    Answer a;
    a.status = status;
    a.remaining = remaining;
    a.retryAfter = retryAfter;
    a.reset = reset;
    return findUpdate(a,"0.2.0",now);
}

int main() {
    CHECK(newer("0.2.1","0.2.0") && newer("0.10","0.9.9") && newer("1","0.9") && newer("0.2.0.1","0.2.0"));
    CHECK(!newer("0.2.0","0.2.0") && !newer("0.2","0.2.0") && !newer("0.1.9","0.2.0"));
    for (const char* bad : {"","1.","1..2",".1","1.0.2-rc1","v1.0","1,2"," 1.0","1.2.3.4.5","9999999999"})
        CHECK(!newer(bad,"0.0.1") && !newer("9",bad));

    // The answer of GitHub, shortened. The Mac version has a bigger number and must not be offered.
    const std::string mac = R"({"id":1,"tag_name":"v1.0.1","draft":false,"prerelease":false,"body":"a \"quote\" ] } \\","assets":[{"name":"Glowrim.dmg","size":9661183}],"author":{"login":"x","id":-1.5e3}})";
    const std::string old = R"({"tag_name":"windows-v0.2.0","draft":false,"prerelease":true})";
    const std::string next = R"({"html_url":"https://evil.example/","draft":false,"tag_name":"windows-v0.10.1","assets":[]})";
    const std::string rc = R"({"tag_name":"windows-v3.0-rc1","draft":false})";
    const std::string draft = R"({"tag_name":"windows-v4.0","draft":true})";
    const auto list = [](std::initializer_list<std::string> all) {
        std::string s = "[ ";
        for (const auto& r : all) { if (s.size() > 2) s += " ,\n"; s += r; }
        return s+"]\n";
    };
    CHECK(find(200,list({mac}),"0.2.0").kind == Update::Latest);
    CHECK(find(200,"[]","0.2.0").kind == Update::Latest);
    CHECK(find(200,list({mac,old}),"0.2.0").kind == Update::Latest);
    { // 0.2.1 next to the first beta and to the release with file names without a version, as GitHub lists them
        const std::string fresh = R"({"tag_name":"windows-v0.2.1","draft":false,"prerelease":true})",
                          links = R"({"tag_name":"windows-latest","draft":false,"prerelease":true})";
        const Update offered = find(200,list({fresh,mac,links,old}),"0.2.0");
        CHECK(offered.kind == Update::Available && offered.version == "0.2.1" && offered.page.ends_with("/tag/windows-v0.2.1"));
        CHECK(find(200,list({fresh,mac,links,old}),"0.2.1").kind == Update::Latest);
        CHECK(find(200,list({mac,links,old}),"0.2.1").kind == Update::Latest); // installed before the release
    }
    CHECK(find(200,list({old,mac}),"0.3.0").kind == Update::Latest);
    const Update found = find(200,list({draft,rc,old,next,mac}),"0.2.0");
    CHECK(found.kind == Update::Available && found.version == "0.10.1");
    CHECK(found.page == "https://github.com/vishnevskyoleg/glowrim/releases/tag/windows-v0.10.1");
    CHECK(find(200,list({R"({"tag_name":"windows-v0.3/../../x","draft":false})"}),"0.2.0").kind == Update::Latest);

    // Anything but a whole good answer is a failure, never "you have the latest version".
    const std::string whole = list({old,next,mac});
    for (int status : {0,301,403,404,500}) CHECK(find(status,whole,"0.2.0").kind == Update::Broken);
    const std::size_t end = whole.find_last_of(']');
    for (std::size_t n = 0; n <= end; ++n) CHECK(find(200,whole.substr(0,n),"0.2.0").kind == Update::Broken);
    for (const char* bad : {"<html>","{\"message\":\"rate limit\"}","[1]","[{}] x","[{\"a\":}]","[{\"a\" 1}]","[{},]"})
        CHECK(find(200,bad,"0.2.0").kind == Update::Broken);
    CHECK(find(200,"[{\"a\":"+std::string(100000,'[')+"]","0.2.0").kind == Update::Broken);
    // Broken bytes may change the answer but not crash the program.
    for (std::size_t i = 0; i < whole.size(); ++i) for (int c = 0; c < 256; c += 5) {
        std::string s = whole;
        s[i] = char(c);
        const Update u = find(200,s,"0.2.0");
        CHECK(u.kind != Update::Available || u.page.starts_with("https://github.com/vishnevskyoleg/glowrim/releases/tag/windows-v"));
    }

    // The same three ways to fail as in Updates.swift, each with its own words.
    Answer cable;
    cable.offline = true;
    CHECK(findUpdate(cable,"0.2.0",now).kind == Update::Offline);
    for (const Update& u : {limited(429,{},{},{}),limited(403,0,{},{}),limited(403,{},60,{}),limited(403,5,60,{})})
        CHECK(u.kind == Update::Limited);
    CHECK(limited(403,{},{},{}).kind == Update::Broken && limited(403,5,{},now+60).kind == Update::Broken);
    CHECK(limited(200,0,{},{}).kind == Update::Broken); // the last allowed request, but the list is empty text
    CHECK(limited(403,0,{},now+600).until == now+600 && limited(429,{},90,now+600).until == now+90);
    for (const Update& u : {limited(429,{},{},{}),limited(429,{},{},now),limited(429,{},{},now-5),limited(429,{},{},now+86400),
                            limited(429,{},0,{}),limited(429,{},std::numeric_limits<std::int64_t>::max(),now+600),
                            limited(429,{},{},std::numeric_limits<std::int64_t>::max())}) CHECK(u.kind == Update::Limited && !u.until);
    const Update offline{Update::Offline,{},{},0}, limit{Update::Limited,{},{},0};
    for (const Language l : {Language::English,Language::Russian}) {
        const bool ru = l == Language::Russian;
        const std::string net = ru ? "подключение к интернету" : "internet connection";
        CHECK(updateText(offline,"0.2.0",l).details.find(net) != std::string::npos);
        for (const Update& u : {Update{},limit}) CHECK(updateText(u,"0.2.0",l).details.find(net) == std::string::npos);
        CHECK(updateText(limit,"0.2.0",l,"16:30").details.find(ru ? "после 16:30 или" : "after 16:30 or") != std::string::npos);
        CHECK(updateText(limit,"0.2.0",l).details.find(ru ? "Повторите позже или" : "again later or") != std::string::npos);
    }
    for (const LanguageInfo& i : languages()) {
        const std::string net = updateText(offline,"0.2.0",i.id).details, later = updateText(limit,"0.2.0",i.id).details, broken = updateText(Update{},"0.2.0",i.id).details;
        CHECK(net != later && later != broken && net != broken);
        CHECK(updateText(limit,"0.2.0",i.id,"16:30").details.find("16:30") != std::string::npos);
    }

    for (const LanguageInfo& i : languages()) for (const Update& u : {Update{},offline,limit,found,Update{Update::Latest,"0.2.0",{},0}}) {
        const UpdateText t = updateText(u,"0.2.0",i.id);
        CHECK(t.title.find("%@") == t.title.npos && t.details.find("%@") == t.details.npos);
        CHECK(!t.title.empty() && !t.details.empty() && t.open.empty() == (u.kind == Update::Latest));
        for (const std::string& s : {t.title,t.details,t.open})
            CHECK(s.find("\xD1\x91") == s.npos && s.find("\xD0\x81") == s.npos);
    }
    return DONE("update");
}

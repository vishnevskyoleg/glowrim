#include "core/update.hpp"
#include "tests/support/test.hpp"

using namespace glow;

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
    CHECK(findUpdate(200,list({mac}),"0.2.0").kind == Update::Latest);
    CHECK(findUpdate(200,"[]","0.2.0").kind == Update::Latest);
    CHECK(findUpdate(200,list({mac,old}),"0.2.0").kind == Update::Latest);
    CHECK(findUpdate(200,list({old,mac}),"0.3.0").kind == Update::Latest);
    const Update found = findUpdate(200,list({draft,rc,old,next,mac}),"0.2.0");
    CHECK(found.kind == Update::Available && found.version == "0.10.1");
    CHECK(found.page == "https://github.com/vishnevskyoleg/glowrim/releases/tag/windows-v0.10.1");
    CHECK(findUpdate(200,list({R"({"tag_name":"windows-v0.3/../../x","draft":false})"}),"0.2.0").kind == Update::Latest);

    // Anything but a whole good answer is a failure, never "you have the latest version".
    const std::string whole = list({old,next,mac});
    for (int status : {0,301,403,404,429,500}) CHECK(findUpdate(status,whole,"0.2.0").kind == Update::Failed);
    const std::size_t end = whole.find_last_of(']');
    for (std::size_t n = 0; n <= end; ++n) CHECK(findUpdate(200,whole.substr(0,n),"0.2.0").kind == Update::Failed);
    for (const char* bad : {"<html>","{\"message\":\"rate limit\"}","[1]","[{}] x","[{\"a\":}]","[{\"a\" 1}]","[{},]"})
        CHECK(findUpdate(200,bad,"0.2.0").kind == Update::Failed);
    CHECK(findUpdate(200,"[{\"a\":"+std::string(100000,'[')+"]","0.2.0").kind == Update::Failed);
    // Broken bytes may change the answer but not crash the program.
    for (std::size_t i = 0; i < whole.size(); ++i) for (int c = 0; c < 256; c += 5) {
        std::string s = whole;
        s[i] = char(c);
        const Update u = findUpdate(200,s,"0.2.0");
        CHECK(u.kind != Update::Available || u.page.starts_with("https://github.com/vishnevskyoleg/glowrim/releases/tag/windows-v"));
    }

    for (const LanguageInfo& i : languages()) for (const Update& u : {Update{},found,Update{Update::Latest,"0.2.0",{}}}) {
        const UpdateText t = updateText(u,"0.2.0",i.id);
        CHECK(t.title.find("%@") == t.title.npos && t.details.find("%@") == t.details.npos);
        CHECK(!t.title.empty() && !t.details.empty() && t.open.empty() == (u.kind == Update::Latest));
        for (const std::string& s : {t.title,t.details,t.open})
            CHECK(s.find("\xD1\x91") == s.npos && s.find("\xD0\x81") == s.npos);
    }
    return DONE("update");
}

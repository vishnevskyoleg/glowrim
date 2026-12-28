// Real files and a real registry, but in a temporary folder and a temporary key.
#include "tests/support/test.hpp"
#ifndef _WIN32
int main() { return DONE("nothing to check here, the files and the registry need Windows"); }
#else
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include "win/store.cpp"
#include <iterator>

using namespace glow;
namespace fs = std::filesystem;
static std::string text(const fs::path& p) {
    std::ifstream in(p,std::ios::binary);
    return {std::istreambuf_iterator<char>(in),{}};
}
static void put(const fs::path& p, std::string_view s) { std::ofstream(p,std::ios::binary) << s; }
static HANDLE hold(const fs::path& p, DWORD share) {
    return CreateFileW(p.c_str(),GENERIC_READ,share,nullptr,OPEN_EXISTING,0,nullptr);
}

static void files(const fs::path& folder) {
    Settings s;
    s.model = Model::Fir;
    const fs::path file = folder/L"settings.json";
    {
        Store store(folder);
        CHECK(store.folder() == folder && store.load() == Settings{} && !fs::exists(folder));
        CHECK(store.save(s) && fs::exists(file) && !fs::exists(folder/L"settings.json.tmp"));
        CHECK(store.setAutostart(true) && !store.autostart()); // a test profile leaves the Run key alone
    }
    CHECK(Store(folder).load() == s);
    put(file,"broken");
    Store store(folder);
    CHECK(store.load() == Settings{} && store.save(s));
    CHECK(text(folder/L"settings.broken-1.json") == "broken" && Store(folder).load() == s);

    // Another program holds the file and does not let anybody replace it.
    Settings other = s;
    other.mode = Mode::Candle;
    HANDLE h = hold(file,FILE_SHARE_READ);
    CHECK(h != INVALID_HANDLE_VALUE && !store.save(other));
    CloseHandle(h);
    CHECK(Store(folder).load() == s && !fs::exists(folder/L"settings.json.tmp"));
    CHECK(store.save(other) && Store(folder).load() == other);
    // Nobody may read it: defaults for now, the file is not lost.
    const std::string before = text(file);
    h = hold(file,0);
    Store blind(folder);
    CHECK(blind.load().mode != Mode::Wave && !blind.save(s));
    CloseHandle(h);
    CHECK(text(file) == before);
    CHECK(blind.save(s) && Store(folder).load() == s && text(folder/L"settings.broken-2.json") == before);
    // A "read-only" tick on the file must not cost the person every choice.
    CHECK(SetFileAttributesW(file.c_str(),FILE_ATTRIBUTE_READONLY));
    Store next(folder);
    CHECK(next.load() == s && next.save(other) && Store(folder).load() == other);
    CHECK(!(GetFileAttributesW(file.c_str()) & FILE_ATTRIBUTE_READONLY));
}

static void autostart() {
    constexpr wchar_t temporary[] = L"Software\\GlowrimTest";
    RegDeleteTreeW(HKEY_CURRENT_USER,temporary);
    HKEY key{};
    CHECK(RegCreateKeyExW(HKEY_CURRENT_USER,temporary,0,nullptr,REG_OPTION_NON_VOLATILE,KEY_ALL_ACCESS,nullptr,&key,nullptr) == ERROR_SUCCESS);
    if (!key) return;
    // From here on HKEY_CURRENT_USER of this process is the temporary key.
    if (RegOverridePredefKey(HKEY_CURRENT_USER,key) != ERROR_SUCCESS) { ++failures; std::fputs("no temporary registry\n",stderr); RegCloseKey(key); return; }
    {
        Store store{fs::path()};
        CHECK(!store.autostart() && store.setAutostart(false)); // off at first, off twice is fine
        CHECK(store.setAutostart(true) && store.autostart());
        CHECK(runCommand() == ownCommand() && runCommand().ends_with(L"settings_windows_test.exe\" --background"));
        // Off in Task Manager, then on again in our window.
        BYTE off[12] = {3};
        CHECK(RegSetKeyValueW(HKEY_CURRENT_USER,approvedKey,runName,REG_BINARY,off,sizeof(off)) == ERROR_SUCCESS);
        CHECK(!store.autostart() && store.setAutostart(true) && store.autostart());
        off[0] = 2;
        RegSetKeyValueW(HKEY_CURRENT_USER,approvedKey,runName,REG_BINARY,off,sizeof(off));
        CHECK(store.autostart());
        // The program was moved. An entry of another copy that still exists stays.
        CHECK(writeRun(L"\"C:\\No such folder\\Гирлянда\\Glowrim.exe\" --background"));
        repairRun();
        CHECK(runCommand() == ownCommand());
        wchar_t folder[MAX_PATH]{};
        GetSystemDirectoryW(folder,MAX_PATH);
        const std::wstring installed = L"\""+std::wstring(folder)+L"\\notepad.exe\" --background";
        CHECK(writeRun(installed));
        repairRun();
        CHECK(runCommand() == installed);
        CHECK(!writeRun(std::wstring(longestCommand+1,L'a')) && runCommand() == installed);
        CHECK(store.setAutostart(false) && !store.autostart() && runCommand().empty());
    }
    RegOverridePredefKey(HKEY_CURRENT_USER,nullptr);
    RegCloseKey(key);
    RegDeleteTreeW(HKEY_CURRENT_USER,temporary);
}

int main() {
    const fs::path root = fs::temp_directory_path()/(L"Glowrim settings "+std::to_wstring(GetCurrentProcessId()));
    { std::error_code old; fs::remove_all(root,old); } // left by a run that was cut off
    files(root/L"Папка с пробелом");
    autostart();
    std::error_code error;
    fs::remove_all(root,error);
    return DONE("settings on a real disk, autostart");
}
#endif

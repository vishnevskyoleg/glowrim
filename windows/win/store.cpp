#include "win/store.hpp"
#include "core/settings_vault.hpp"
#include <ctime>
#include <shlobj.h>

namespace glow {
namespace {
constexpr wchar_t runKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
// Task Manager and the Settings app keep their own switch here. An odd first byte means off.
constexpr wchar_t approvedKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\Run";
constexpr wchar_t runName[] = L"Glowrim";
constexpr std::size_t longestCommand = 260; // the limit Windows sets for the Run key

struct File {
    HANDLE handle;
    explicit File(HANDLE h) : handle(h) {}
    ~File() { close(); }
    File(const File&) = delete;
    File& operator=(const File&) = delete;
    explicit operator bool() const { return handle != INVALID_HANDLE_VALUE; }
    void close() { if (*this) CloseHandle(handle); handle = INVALID_HANDLE_VALUE; }
};

// An antivirus or a backup may hold the file for a moment.
template<class F> DWORD patient(F&& action) {
    for (int i = 0;; ++i) {
        const DWORD error = action();
        if ((error != ERROR_SHARING_VIOLATION && error != ERROR_LOCK_VIOLATION && error != ERROR_ACCESS_DENIED) || i == 5)
            return error;
        Sleep(20);
    }
}

class Folder : public Disk {
public:
    explicit Folder(const std::filesystem::path& path) : path_(path) {}
    Read read(std::string_view name, std::string& text) override {
        text.clear();
        if (path_.empty()) return Read::Failed;
        const DWORD error = patient([&]() -> DWORD {
            File f(CreateFileW((path_/name).c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,
                               nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr));
            if (!f) return GetLastError();
            LARGE_INTEGER size{};
            if (!GetFileSizeEx(f.handle,&size)) return GetLastError();
            if (size.QuadPart > 1024*1024) return ERROR_FILE_TOO_LARGE;
            text.resize(std::size_t(size.QuadPart));
            DWORD done = 0;
            if (!text.empty() && !ReadFile(f.handle,text.data(),DWORD(text.size()),&done,nullptr)) return GetLastError();
            text.resize(done);
            return ERROR_SUCCESS;
        });
        if (error == ERROR_SUCCESS) return Read::Ok;
        text.clear();
        return error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND ? Read::Missing : Read::Failed;
    }
    bool replace(std::string_view name, std::string_view text) override {
        if (path_.empty()) return false;
        std::error_code error;
        std::filesystem::create_directories(path_,error);
        const auto target = path_/name;
        auto draft = target;
        draft += L".tmp";
        {
            File f(CreateFileW(draft.c_str(),GENERIC_WRITE,0,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr));
            if (!f) return false;
            DWORD done = 0;
            const bool written = WriteFile(f.handle,text.data(),DWORD(text.size()),&done,nullptr) && done == text.size()
                && FlushFileBuffers(f.handle); // the text must reach the disk before the new name does
            f.close();
            if (!written) { DeleteFileW(draft.c_str()); return false; }
        }
        // A "read-only" tick, often left by a copy from a disc or a backup, would lose every choice without a word.
        const DWORD kind = GetFileAttributesW(target.c_str());
        if (kind != INVALID_FILE_ATTRIBUTES && (kind & FILE_ATTRIBUTE_READONLY))
            SetFileAttributesW(target.c_str(),kind & ~DWORD(FILE_ATTRIBUTE_READONLY));
        const DWORD moved = patient([&]() -> DWORD {
            return MoveFileExW(draft.c_str(),target.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)
                ? ERROR_SUCCESS : GetLastError();
        });
        if (moved != ERROR_SUCCESS) DeleteFileW(draft.c_str());
        return moved == ERROR_SUCCESS;
    }
    bool rename(std::string_view from, std::string_view to) override {
        return !path_.empty() && MoveFileExW((path_/from).c_str(),(path_/to).c_str(),MOVEFILE_WRITE_THROUGH);
    }
private:
    std::filesystem::path path_;
};

std::filesystem::path localFolder() {
    PWSTR known = nullptr;
    std::filesystem::path result;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData,KF_FLAG_DEFAULT,nullptr,&known)))
        result = std::filesystem::path(known)/L"Glowrim";
    CoTaskMemFree(known);
    return result; // empty: the settings live until exit, nothing is written to a random place
}

std::wstring ownPath() {
    std::wstring path(MAX_PATH,L'\0');
    for (;;) {
        const DWORD n = GetModuleFileNameW(nullptr,path.data(),DWORD(path.size()));
        if (!n) return {};
        if (n < path.size()) { path.resize(n); return path; }
        path.resize(path.size()*2);
    }
}
std::wstring ownCommand() { return L"\""+ownPath()+L"\" --background"; }
std::wstring longPath(const std::wstring& path) { // RUNNER~1 and the full name are the same folder
    std::wstring out(32768,L'\0');
    const DWORD n = GetLongPathNameW(path.c_str(),out.data(),DWORD(out.size()));
    out.resize(n < out.size() ? n : 0);
    return out.empty() ? path : out;
}
std::wstring runCommand() {
    wchar_t text[1024]{};
    DWORD size = sizeof(text);
    return RegGetValueW(HKEY_CURRENT_USER,runKey,runName,RRF_RT_REG_SZ,nullptr,text,&size) == ERROR_SUCCESS ? text : L"";
}
bool writeRun(const std::wstring& command) {
    return !command.empty() && command.size() <= longestCommand
        && RegSetKeyValueW(HKEY_CURRENT_USER,runKey,runName,REG_SZ,command.c_str(),
                           DWORD((command.size()+1)*sizeof(wchar_t))) == ERROR_SUCCESS;
}
bool gone(LSTATUS s) { return s == ERROR_SUCCESS || s == ERROR_FILE_NOT_FOUND || s == ERROR_PATH_NOT_FOUND; }

// The portable copy was moved: the entry points to a program that is not there any more.
void repairRun() {
    const std::wstring now = runCommand();
    if (now.size() < 2 || now[0] != L'"') return;
    const auto quote = now.find(L'"',1);
    if (quote == now.npos) return;
    if (GetFileAttributesW(now.substr(1,quote-1).c_str()) != INVALID_FILE_ATTRIBUTES) return;
    const DWORD error = GetLastError();
    if (error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND) writeRun(ownCommand());
}
}

bool fromTemporaryFolder() {
    wchar_t folder[MAX_PATH+2]{};
    if (!GetTempPathW(ARRAYSIZE(folder),folder)) return false;
    const std::wstring temp = longPath(folder), own = longPath(ownPath());
    return own.size() > temp.size()
        && CompareStringOrdinal(own.c_str(),int(temp.size()),temp.c_str(),int(temp.size()),TRUE) == CSTR_EQUAL;
}

struct Store::State {
    Folder folder;
    Vault vault{folder};
    explicit State(const std::filesystem::path& path) : folder(path) {}
};

Store::Store(std::filesystem::path profile)
    : folder_(std::move(profile)), test_(!folder_.empty()) {
    if (!test_) folder_ = localFolder();
    state_ = std::make_unique<State>(folder_);
}
Store::~Store() = default;

Settings Store::load() {
    Settings s = state_->vault.load(std::time(nullptr));
    if (!test_) {
        if (!fromTemporaryFolder()) repairRun();
        // The person may have changed it in Task Manager, so Windows knows better than the file.
        s.autostart = autostart();
    }
    return s;
}
bool Store::save(const Settings& s) { return state_->vault.save(s); }

bool Store::setAutostart(bool on) {
    if (test_) return true;
    if (on && (fromTemporaryFolder() || !writeRun(ownCommand()))) return false;
    if (!on && !gone(RegDeleteKeyValueW(HKEY_CURRENT_USER,runKey,runName))) return false;
    // Only after a click in our own window: an old "off" from Task Manager must not outlive it.
    return gone(RegDeleteKeyValueW(HKEY_CURRENT_USER,approvedKey,runName));
}
bool Store::autostart() const {
    if (test_ || runCommand().empty()) return false;
    BYTE state[64]{};
    DWORD size = sizeof(state);
    const bool found = RegGetValueW(HKEY_CURRENT_USER,approvedKey,runName,RRF_RT_REG_BINARY,nullptr,state,&size) == ERROR_SUCCESS;
    return !(found && size && (state[0] & 1));
}
}

// "Check Glowrim": one double click, about a minute, one ZIP with the result. No installation, no administrator
// rights, no network, no pictures of the screen, no names. Talks to its own copy of Glowrim in its own profile.
//
// Three threads. The window never waits. The worker does the checks and may hang with Glowrim. The guard owns Esc and
// the time limit and waits for nobody: it ends the copy of Glowrim, writes the result and lets go.
#include "check/report.hpp"
#include "core/settings.hpp"
#include "core/visibility.hpp"
#include "win/host.hpp"
#include "win/watch.hpp"
#include <atomic>
#include <bcrypt.h>
#include <commctrl.h>
#include <filesystem>
#include <fstream>
#include <functional>
#include <mutex>
#include <powrprof.h>
#include <psapi.h>
#include <shellscalingapi.h>
#include <shlobj.h>
#include <stdexcept>
#include <thread>
#include <wtsapi32.h>

namespace fs = std::filesystem;
using namespace check;
using glow::Command;
using glow::Status;

namespace {
double timeLimit = 150;
constexpr UINT Changed = WM_APP+1, Finished = WM_APP+2, Curtain = WM_APP+3, Stopping = WM_APP+4;
enum : int { Stop = IDCANCEL, Reveal = 101, Bar = 102 };

struct Stopped {};
struct Silent : std::runtime_error { using runtime_error::runtime_error; }; // Glowrim does not answer

struct Shared {
    std::timed_mutex lock; // guards everything down to "atomic"
    Report report;
    std::wstring step = L"Готовлюсь";
    double weightDone = 0, weightNow = 0, stepSince = 0;
    fs::path result;
    std::wstring outcome;
    // atomic or set once before the threads start
    std::atomic<bool> stop{false}, ending{false}, done{false};
    std::atomic<int> exitCode{2};
    HANDLE stopEvent = nullptr, workerDone = nullptr, job = nullptr, ended = nullptr;
    HWND window = nullptr;
    std::atomic<HWND> curtain{nullptr};
    DWORD guard = 0;
    fs::path home, profile, resultPath;
    SYSTEMTIME began{};
    double start = 0;
    bool quiet = false;
    std::wstring rehearse;
    std::vector<std::wstring> names; // what must never get into the result
} g;

double now() {
    static const double period = [] { LARGE_INTEGER f; QueryPerformanceFrequency(&f); return 1./double(f.QuadPart); }();
    LARGE_INTEGER t;
    QueryPerformanceCounter(&t);
    return double(t.QuadPart)*period;
}
std::string utf8(std::wstring_view s) {
    std::string out(std::size_t(WideCharToMultiByte(CP_UTF8,0,s.data(),int(s.size()),nullptr,0,nullptr,nullptr)),'\0');
    WideCharToMultiByte(CP_UTF8,0,s.data(),int(s.size()),out.data(),int(out.size()),nullptr,nullptr);
    return out;
}
std::wstring wide(std::string_view s) {
    std::wstring out(std::size_t(MultiByteToWideChar(CP_UTF8,0,s.data(),int(s.size()),nullptr,0)),L'\0');
    MultiByteToWideChar(CP_UTF8,0,s.data(),int(s.size()),out.data(),int(out.size()));
    return out;
}
std::string number(double v, int digits = 1) {
    char out[40];
    std::snprintf(out,sizeof(out),"%.*f",digits,v);
    for (char& c : out) if (c == '.') c = ',';
    return out;
}

std::string clean(const std::string& s) { return utf8(scrub(wide(s),g.names)); }
void learnNames() {
    auto add = [](std::wstring s) { if (!s.empty()) g.names.push_back(std::move(s)); };
    wchar_t text[512];
    DWORD size = ARRAYSIZE(text);
    if (GetUserNameW(text,&size)) add(text);
    for (const auto kind : {ComputerNameNetBIOS,ComputerNameDnsHostname,ComputerNamePhysicalDnsHostname,ComputerNameDnsDomain}) {
        size = ARRAYSIZE(text);
        if (GetComputerNameExW(kind,text,&size)) add(text);
    }
    for (const wchar_t* variable : {L"USERNAME",L"COMPUTERNAME",L"USERDOMAIN"})
        if (const DWORD n = GetEnvironmentVariableW(variable,text,ARRAYSIZE(text)); n && n < ARRAYSIZE(text)) add(text);
    if (const DWORD n = GetEnvironmentVariableW(L"USERPROFILE",text,ARRAYSIZE(text)); n && n < ARRAYSIZE(text)) add(fs::path(text).filename().wstring());
}

// ---------- the result file ----------
bool writeResult() { // the caller holds the lock
    Stamp at{g.began.wYear,g.began.wMonth,g.began.wDay,g.began.wHour,g.began.wMinute,g.began.wSecond};
    const std::string data = zip({{"report.txt","\xEF\xBB\xBF"+plain(g.report)},{"report.json",json(g.report)},
                                  {"journal.txt","\xEF\xBB\xBF"+g.report.journal}},at);
    fs::path part = g.resultPath;
    part += L".part";
    const HANDLE file = CreateFileW(part.c_str(),GENERIC_WRITE,0,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
    if (file == INVALID_HANDLE_VALUE) return false;
    DWORD wrote = 0;
    const bool good = WriteFile(file,data.data(),DWORD(data.size()),&wrote,nullptr) && wrote == data.size();
    CloseHandle(file);
    for (int i = 0; good && i < 10; ++i) { // an antivirus may hold the previous one for a moment
        if (MoveFileExW(part.c_str(),g.resultPath.c_str(),MOVEFILE_REPLACE_EXISTING)) { g.result = g.resultPath; return true; }
        Sleep(50);
    }
    DeleteFileW(part.c_str());
    return false;
}
fs::path known(REFKNOWNFOLDERID id) {
    PWSTR text = nullptr;
    fs::path out;
    if (SUCCEEDED(SHGetKnownFolderPath(id,KF_FLAG_DONT_VERIFY,nullptr,&text)) && text) out = text;
    CoTaskMemFree(text);
    return out;
}
fs::path temporary() {
    wchar_t out[MAX_PATH+2]{};
    GetTempPathW(ARRAYSIZE(out),out);
    return out;
}
// Next to the program. A ZIP opened in Explorer runs from a temporary folder that disappears, so then in Downloads.
void placeResult() {
    wchar_t name[80];
    swprintf(name,ARRAYSIZE(name),L"Glowrim-result-%04d%02d%02d-%02d%02d%02d.zip",g.began.wYear,g.began.wMonth,g.began.wDay,
             g.began.wHour,g.began.wMinute,g.began.wSecond);
    std::error_code error;
    const std::wstring temp = fs::weakly_canonical(temporary(),error).wstring(), here = fs::weakly_canonical(g.home,error).wstring();
    const bool vanishing = !temp.empty() && here.size() >= temp.size() && !_wcsnicmp(here.c_str(),temp.c_str(),temp.size()-1);
    std::vector<fs::path> places;
    if (!vanishing || g.quiet) places.push_back(g.home);
    places.insert(places.end(),{known(FOLDERID_Downloads),known(FOLDERID_Desktop),known(FOLDERID_Documents),temporary()});
    for (const auto& place : places) {
        if (place.empty()) continue;
        g.resultPath = place/name;
        if (writeResult()) return;
    }
}
void note(const std::string& line) { // the caller holds the lock
    g.report.journal += "+" + number(now()-g.start,2) + " с  " + clean(line) + "\r\n";
}
void found(std::string group, std::string name, Mark mark, std::string detail) {
    if (g.ending) throw Stopped{};
    std::lock_guard hold(g.lock);
    note(std::string(word(mark)) + ": " + name + (detail.empty() ? "" : ": " + detail));
    g.report.findings.push_back({std::move(group),std::move(name),clean(detail),mark});
    writeResult();
}
void need(const char* group, std::string name, bool good, std::string detail) {
    found(group,std::move(name),good ? Mark::Good : Mark::Bad,std::move(detail));
}
void step(const wchar_t* text, double weight) {
    if (g.stop) throw Stopped{};
    {
        std::lock_guard hold(g.lock);
        g.step = text;
        g.weightDone += g.weightNow;
        g.weightNow = weight;
        g.stepSince = now();
        note("— " + utf8(text));
    }
    PostMessageW(g.window,Changed,0,0);
}
void rest(double seconds) {
    if (WaitForSingleObject(g.stopEvent,DWORD(seconds*1000)) == WAIT_OBJECT_0) throw Stopped{};
}
template<class F> bool until(double seconds, F&& test) {
    for (const double end = now()+seconds;;) {
        if (test()) return true;
        if (now() >= end) return false;
        rest(.05);
    }
}

// ---------- the copy of Glowrim ----------
struct Process {
    HANDLE handle = nullptr;
    DWORD id = 0;
    Process() = default;
    Process(Process&& o) noexcept : handle(std::exchange(o.handle,nullptr)), id(o.id) {}
    Process& operator=(Process&& o) noexcept { std::swap(handle,o.handle); id = o.id; return *this; }
    ~Process() { if (handle) CloseHandle(handle); }
    // 259 while it runs.
    DWORD code() const { DWORD c = STILL_ACTIVE; GetExitCodeProcess(handle,&c); return c; }
    bool wait(double seconds) const {
        const HANDLE both[] = {g.stopEvent,handle};
        const DWORD got = WaitForMultipleObjects(2,both,FALSE,DWORD(seconds*1000));
        if (got == WAIT_OBJECT_0) throw Stopped{};
        return got == WAIT_OBJECT_0+1;
    }
};
// Everything started here ends with this program, also when it is killed.
Process launch(const std::wstring& arguments, DWORD& error) {
    const std::wstring exe = (g.home/L"Glowrim"/L"Glowrim.exe").wstring();
    std::wstring line = L"\""+exe+L"\" "+arguments;
    STARTUPINFOW si{};
    si.cb = sizeof(si);
    PROCESS_INFORMATION pi{};
    Process out;
    error = 0;
    if (!CreateProcessW(exe.c_str(),line.data(),nullptr,nullptr,FALSE,CREATE_SUSPENDED,nullptr,nullptr,&si,&pi)) {
        error = GetLastError();
        return out;
    }
    out.handle = pi.hProcess;
    out.id = pi.dwProcessId;
    if (!AssignProcessToJobObject(g.job,pi.hProcess)) {
        error = GetLastError();
        TerminateProcess(pi.hProcess,9);
    } else ResumeThread(pi.hThread);
    CloseHandle(pi.hThread);
    return out;
}
std::string refusal(DWORD error) {
    if (error == 4551 || error == 1260) return "Windows не разрешила запуск неизвестной программы (код "+std::to_string(error)+")";
    if (error == 225 || error == 226) return "антивирус заблокировал файл (код "+std::to_string(error)+")";
    if (error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND) return "файла Glowrim.exe нет на месте";
    return "Windows не запустила файл, код "+std::to_string(error);
}

HWND target = nullptr;
LRESULT send(UINT message, WPARAM w = 0, LPARAM l = 0) {
    DWORD_PTR answer = 0;
    // Short turns, so that a stopped check does not sit in here.
    for (int i = 0; i < 20; ++i) {
        if (g.stop) throw Stopped{};
        SetLastError(0);
        if (SendMessageTimeoutW(target,message,w,l,SMTO_NORMAL,250,&answer)) return LRESULT(answer);
        if (!IsWindow(target)) throw Silent("окно Glowrim исчезло, программа закрылась сама");
        if (message != glow::msg::Query) { // it was delivered, sending again would do it twice
            for (int k = 0; k < 20; ++k) if (SendMessageTimeoutW(target,WM_NULL,0,0,SMTO_NORMAL,250,&answer)) return 1;
                else if (g.stop) throw Stopped{};
            break;
        }
    }
    throw Silent("Glowrim не отвечает больше 5 секунд");
}
LRESULT ask(Status s) { return send(glow::msg::Query,WPARAM(s)); }
void tell(Command c, LPARAM n = 0) { send(glow::msg::Control,WPARAM(c),n); }
void power(int percentOrMains) { send(glow::msg::TestPower,WPARAM(percentOrMains)); rest(.15); }
double rate(Status s, double seconds) {
    const LRESULT before = ask(s);
    const double t = now(); // both times right after an answer, so a slow answer does not stretch the interval
    rest(seconds);
    const LRESULT after = ask(s);
    return double(after-before)/(now()-t);
}
bool save(const glow::Settings& s) {
    std::ofstream out(g.profile/L"settings.json",std::ios::binary|std::ios::trunc);
    out << glow::serialize(s);
    return bool(out.flush());
}
struct Overlay { HWND window; bool snow, visible; RECT rect; LONG_PTR style; };
std::vector<Overlay> overlays(DWORD process) {
    struct Look { DWORD process; std::vector<Overlay> all; } look{process,{}};
    EnumWindows([](HWND w, LPARAM data) -> BOOL {
        auto& to = *reinterpret_cast<Look*>(data);
        DWORD owner = 0;
        GetWindowThreadProcessId(w,&owner);
        wchar_t name[40]{};
        if (owner != to.process || !GetClassNameW(w,name,ARRAYSIZE(name))) return TRUE;
        const bool snow = !lstrcmpW(name,L"Glowrim.Snow");
        if (!snow && lstrcmpW(name,glow::overlayClass)) return TRUE;
        Overlay o{w,snow,IsWindowVisible(w) != 0,{},GetWindowLongPtrW(w,GWL_EXSTYLE)};
        GetWindowRect(w,&o.rect);
        to.all.push_back(o);
        return TRUE;
    },reinterpret_cast<LPARAM>(&look));
    return look.all;
}
int snowWindows(DWORD process) {
    int n = 0;
    for (const auto& o : overlays(process)) n += o.snow && o.visible;
    return n;
}
double ticks(FILETIME f) { return double(ULONGLONG(f.dwHighDateTime) << 32 | f.dwLowDateTime)*1e-7; }
// Processor seconds of the window manager of Windows. It draws our layered windows, so a part of the price is there.
double windowManager() {
    using Query = LONG (WINAPI*)(ULONG,void*,ULONG,ULONG*);
    static const auto query = reinterpret_cast<Query>(reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"),"NtQuerySystemInformation")));
    if (!query) return -1;
    std::vector<std::byte> data(1 << 20);
    ULONG size = 0;
    LONG answer = query(5,data.data(),ULONG(data.size()),&size);
    for (int i = 0; i < 5 && answer == LONG(0xC0000004); ++i) { data.resize(size+(1 << 18)); answer = query(5,data.data(),ULONG(data.size()),&size); }
    if (answer < 0) return -1;
    // The documented head of SYSTEM_PROCESS_INFORMATION: next, threads, 48 bytes with the times inside, then the name.
    double sum = -1;
    for (std::size_t at = 0;;) {
        const std::byte* p = data.data()+at;
        ULONG next;
        LONGLONG user, kernel;
        USHORT length;
        const wchar_t* name;
        std::memcpy(&next,p,4);
        std::memcpy(&user,p+40,8);
        std::memcpy(&kernel,p+48,8);
        std::memcpy(&length,p+56,2);
        std::memcpy(&name,p+64,8);
        if (name && length == 14 && !_wcsnicmp(name,L"dwm.exe",7)) sum = std::max(sum,0.)+double(user+kernel)*1e-7;
        if (!next || at+next+72 > data.size()) return sum;
        at += next;
    }
}
// How fast the cycle counter runs: a busy thread of our own against the clock. The best of a few short turns, because
// another program may take the processor away in the middle of one.
double cyclesPerSecond() {
    double best = 0;
    for (int i = 0; i < 8; ++i) {
        ULONG64 from = 0, to = 0;
        if (!QueryThreadCycleTime(GetCurrentThread(),&from)) return 0;
        const double t = now();
        double end = t;
        while (end < t+.005) end = now();
        if (!QueryThreadCycleTime(GetCurrentThread(),&to)) return 0;
        if (to > from) best = std::max(best,double(to-from)/(end-t));
    }
    return best;
}
// Every number has an interval of its own: from one reading of it to the next. Waiting for the answers of Glowrim is in none.
struct Load { Spent spent; double wall, frames, snow, manager, managerWall; };
Load load(const Process& p, double seconds) {
    FILETIME a, b, k0{}, u0{}, k1{}, u1{};
    ULONG64 c0 = 0, c1 = 0;
    const LRESULT f0 = ask(Status::Frames);
    const double tf = now();
    const LRESULT s0 = ask(Status::SnowFrames);
    const double ts = now(), m0 = windowManager(), tm = now();
    const bool times = GetProcessTimes(p.handle,&a,&b,&k0,&u0);
    const bool cycles = QueryProcessCycleTime(p.handle,&c0);
    rest(seconds);
    const double t1 = now();
    const bool timed = GetProcessTimes(p.handle,&a,&b,&k1,&u1) && times && ticks(k1) >= ticks(k0) && ticks(u1) >= ticks(u0);
    const bool counted = QueryProcessCycleTime(p.handle,&c1) && cycles && c1 >= c0;
    const double m1 = windowManager(), tm1 = now();
    const LRESULT f1 = ask(Status::Frames);
    const double tf1 = now();
    const LRESULT s1 = ask(Status::SnowFrames);
    const double ts1 = now();
    return {{timed ? ticks(k1)-ticks(k0)+ticks(u1)-ticks(u0) : -1,counted ? double(c1-c0) : -1},t1-tm,double(f1-f0)/(tf1-tf),double(s1-s0)/(ts1-ts),
            m0 >= 0 && m1 >= m0 ? m1-m0 : -1,tm1-tm};
}
double megabytes(const Process& p) {
    PROCESS_MEMORY_COUNTERS_EX m{};
    m.cb = sizeof(m);
    return GetProcessMemoryInfo(p.handle,reinterpret_cast<PROCESS_MEMORY_COUNTERS*>(&m),sizeof(m)) ? double(m.PrivateUsage)/1048576 : -1;
}

// ---------- what computer it is, without names ----------
std::string registry(HKEY root, const wchar_t* key, const wchar_t* value) {
    wchar_t text[256]{};
    DWORD size = sizeof(text)-2;
    return RegGetValueW(root,key,value,RRF_RT_REG_SZ,nullptr,text,&size) ? "" : utf8(text);
}
bool startsAtSignIn() {
    return !RegGetValueW(HKEY_CURRENT_USER,L"Software\\Microsoft\\Windows\\CurrentVersion\\Run",L"Glowrim",RRF_RT_REG_SZ,nullptr,nullptr,nullptr);
}
std::string powerNow(bool& battery, bool& saver) {
    SYSTEM_POWER_STATUS s{};
    if (!GetSystemPowerStatus(&s)) return "Windows не сказала";
    battery = s.ACLineStatus == 0;
    saver = s.SystemStatusFlag == 1;
    std::string out = s.ACLineStatus == 0 ? "от батареи" : s.ACLineStatus == 1 ? "от сети" : "неизвестно";
    if (!(s.BatteryFlag & 128) && s.BatteryLifePercent <= 100) out += ", заряд "+std::to_string(s.BatteryLifePercent)+"%";
    return out+(saver ? ", экономия заряда включена" : "");
}
bool wine() {
    const HMODULE nt = GetModuleHandleW(L"ntdll.dll");
    return nt && GetProcAddress(nt,"wine_get_version");
}
void computer() {
    std::vector<Finding> list;
    auto add = [&](std::string name, std::string value) { list.push_back({"",std::move(name),std::move(value)}); };
    constexpr wchar_t version[] = L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion";
    DWORD revision = 0, size = sizeof(revision);
    RegGetValueW(HKEY_LOCAL_MACHINE,version,L"UBR",RRF_RT_REG_DWORD,nullptr,&revision,&size);
    const std::string build = registry(HKEY_LOCAL_MACHINE,version,L"CurrentBuild");
    add("Windows",(std::atoi(build.c_str()) >= 22000 ? "11" : "10")+[](std::string v) { return v.empty() ? v : " "+v; }(registry(HKEY_LOCAL_MACHINE,version,L"DisplayVersion"))
        +", сборка "+build+"."+std::to_string(revision));
    if (wine()) add("Среда","Wine, это не настоящая Windows");
    add("Процессор",registry(HKEY_LOCAL_MACHINE,L"HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0",L"ProcessorNameString")
        +", потоков "+std::to_string(GetActiveProcessorCount(ALL_PROCESSOR_GROUPS)));
    MEMORYSTATUSEX memory{};
    memory.dwLength = sizeof(memory);
    GlobalMemoryStatusEx(&memory);
    add("Память",number(double(memory.ullTotalPhys)/1073741824,0)+" ГБ");
    std::string cards;
    DISPLAY_DEVICEW device{};
    for (DWORD i = 0; device.cb = sizeof(device), EnumDisplayDevicesW(nullptr,i,&device,0); ++i) {
        const std::string card = utf8(device.DeviceString);
        if ((device.StateFlags & DISPLAY_DEVICE_ACTIVE) && cards.find(card) == std::string::npos) cards += (cards.empty() ? "" : "; ")+card;
    }
    add("Видеокарта",cards.empty() ? "Windows не сказала" : cards);
    std::string displays;
    EnumDisplayMonitors(nullptr,nullptr,[](HMONITOR m, HDC, LPRECT, LPARAM data) -> BOOL {
        auto& out = *reinterpret_cast<std::string*>(data);
        MONITORINFOEXW info{};
        info.cbSize = sizeof(info);
        if (!GetMonitorInfoW(m,&info)) return TRUE;
        UINT dx = 96, dy = 96;
        GetDpiForMonitor(m,MDT_EFFECTIVE_DPI,&dx,&dy);
        DEVMODEW mode{};
        mode.dmSize = sizeof(mode);
        EnumDisplaySettingsW(info.szDevice,ENUM_CURRENT_SETTINGS,&mode);
        out += (out.empty() ? "" : "; ")+std::to_string(info.rcMonitor.right-info.rcMonitor.left)+"×"
            +std::to_string(info.rcMonitor.bottom-info.rcMonitor.top)+", масштаб "+std::to_string(dx*100/96)+"%, "
            +std::to_string(mode.dmDisplayFrequency)+" Гц";
        return TRUE;
    },reinterpret_cast<LPARAM>(&displays));
    add("Экраны",displays);
    bool battery = false, saver = false;
    add("Питание",powerNow(battery,saver));
    BOOL animations = TRUE;
    SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&animations,0);
    add("Анимация в Windows",animations ? "включена" : "выключена");
    if (GetSystemMetrics(SM_REMOTESESSION)) add("Удаленный рабочий стол","да");
    add("Обычная копия Glowrim",FindWindowW(glow::windowClass,L"Glowrim") ? "запущена, проверка ее не трогает" : "не запущена");
    const std::wstring path = g.home.wstring();
    add("Путь к папке","пробелы "+std::string(path.find(L' ') != path.npos ? "есть" : "нет")+", кириллица "
        +(std::ranges::any_of(path,[](wchar_t c) { return c >= 0x400 && c < 0x500; }) ? "есть" : "нет")+", знаков "+std::to_string(path.size()));
    for (auto& f : list) f.detail = clean(f.detail);
    std::lock_guard hold(g.lock);
    g.report.system = std::move(list);
}

std::string sha256(const fs::path& file) {
    std::ifstream in(file,std::ios::binary);
    if (!in) return {};
    BCRYPT_ALG_HANDLE algorithm = nullptr;
    BCRYPT_HASH_HANDLE hash = nullptr;
    UCHAR sum[32]{};
    std::string out;
    if (BCryptOpenAlgorithmProvider(&algorithm,BCRYPT_SHA256_ALGORITHM,nullptr,0) < 0) return {};
    if (BCryptCreateHash(algorithm,&hash,nullptr,0,nullptr,0,0) >= 0) {
        std::vector<char> part(1 << 20);
        while (in.read(part.data(),std::streamsize(part.size())) || in.gcount())
            BCryptHashData(hash,reinterpret_cast<PUCHAR>(part.data()),ULONG(in.gcount()),0);
        if (BCryptFinishHash(hash,sum,sizeof(sum),0) >= 0)
            for (const UCHAR b : sum) { char two[3]; std::snprintf(two,sizeof(two),"%02x",b); out += two; }
        BCryptDestroyHash(hash);
    }
    BCryptCloseAlgorithmProvider(algorithm,0);
    return out;
}

// ---------- the checks ----------
struct ModeName { glow::Mode mode; const char* name; };
constexpr ModeName modeNames[] = {{glow::Mode::Twinkle,"Мерцание"},{glow::Mode::Steady,"Ровный свет"},{glow::Mode::Candle,"Свечи"},
    {glow::Mode::Breathe,"Дыхание"},{glow::Mode::Wave,"Волна"},{glow::Mode::Sparks,"Искры"},{glow::Mode::Chase,"Бегущие огни"},
    {glow::Mode::Festive,"Праздник"}};
constexpr const char* reasons[] = {"нет","выключена","пауза","чужое окно на весь экран","экран заблокирован","экран погас","сон","звонок"};

void checks() {
    step(L"Смотрю, все ли файлы на месте",1);
    computer();
    if (g.rehearse == L"worker") Sleep(INFINITE);
    if (g.rehearse == L"names") { // the worst error text there may be
        std::string all;
        for (auto name : g.names) { all += utf8(name)+" "; CharUpperW(name.data()); all += utf8(name)+", "; }
        throw std::runtime_error(all+utf8(g.home.wstring()));
    }
    if (g.rehearse == L"crash") { volatile int* nowhere = nullptr; *nowhere = 1; }
    const fs::path exe = g.home/L"Glowrim"/L"Glowrim.exe";
    std::ifstream list(g.home/L"Glowrim"/L"SHA256.txt");
    std::string expected;
    list >> expected;
    const std::string actual = sha256(exe);
    if (actual.empty()) {
        found("Подготовка","Файлы на месте",Mark::Bad,"рядом нет папки Glowrim, архив надо сначала распаковать целиком");
        throw std::runtime_error("Сначала распакуйте архив целиком, потом запустите проверку");
    }
    {
        std::lock_guard hold(g.lock);
        g.report.version = "Glowrim.exe SHA-256 "+actual;
    }
    need("Подготовка","Файл Glowrim.exe целый",actual == expected,actual == expected ? "контрольная сумма совпала" : "контрольная сумма другая, скачайте архив заново");
    const bool signIn = startsAtSignIn();

    step(L"Glowrim проверяет рисунок без окна",3);
    DWORD error = 0;
    {
        const double t = now();
        Process p = launch(L"--self-test",error);
        if (!p.handle || error) {
            found("Запуск","Самопроверка рисунка",Mark::Bad,refusal(error));
            throw std::runtime_error(refusal(error));
        }
        const bool ended = p.wait(30);
        need("Запуск","Самопроверка рисунка",ended && p.code() == 0,ended ? "код "+std::to_string(p.code())+", "+number(now()-t)+" с" : "не закончилась за 30 с");
        if (!ended) TerminateProcess(p.handle,9);
    }

    step(L"Запускаю гирлянду",3);
    glow::Settings s;
    s.welcomed = s.batteryHintShown = true; // no windows of its own
    s.hotkey.key = s.settingsHotkey.key = 0; // the shortcuts stay with the usual copy
    s.calmWhileTyping = s.hideOnCalls = false; // the person may go on working
    s.snow = false;
    std::error_code ignored;
    fs::create_directories(g.profile,ignored);
    if (!save(s)) throw std::runtime_error("Не удалось записать временные настройки");
    const HWND front = GetForegroundWindow();
    const double began = now();
    Process p = launch(L"--background --profile \""+g.profile.wstring()+L"\"",error);
    if (!p.handle || error) {
        found("Запуск","Запуск",Mark::Bad,refusal(error));
        throw std::runtime_error(refusal(error));
    }
    const std::wstring title = L"Glowrim test "+g.profile.wstring();
    const bool up = until(15,[&] { return p.code() != STILL_ACTIVE || (target = FindWindowW(glow::windowClass,title.c_str())) != nullptr; }) && target;
    if (!up) {
        const DWORD code = p.code();
        const std::string why = code == STILL_ACTIVE ? "окно не появилось за 15 с" : "программа закрылась, код "+std::to_string(code);
        found("Запуск","Запуск",Mark::Bad,why);
        throw std::runtime_error("Glowrim не запустилась: "+why);
    }
    const bool lit = until(10,[&] { return ask(Status::Overlays) > 0 && ask(Status::Lamps) > 0; });
    const double took = now()-began;
    need("Запуск","Запуск",lit,"полос "+std::to_string(ask(Status::Overlays))+", ламп "+std::to_string(ask(Status::Lamps))+", экранов "
         +std::to_string(ask(Status::Screens))+", за "+number(took)+" с");
    need("Запуск","Не забирает фокус",GetForegroundWindow() == front || !overlays(p.id).size() || [&] {
        DWORD owner = 0;
        GetWindowThreadProcessId(GetForegroundWindow(),&owner);
        return owner != p.id;
    }(),"активное окно осталось прежним");
    power(101);
    rest(.5);
    const bool shown = until(3,[&] { return ask(Status::State) != 3; });
    if (!shown) {
        const LRESULT why = ask(Status::Reason);
        found("Запуск","Гирлянда видна",Mark::Unknown,std::string("спрятана, причина: ")+(why >= 0 && why < 8 ? reasons[why] : "неизвестно")
              +". Проверка не увидит кадров");
    }
    BOOL animations = TRUE;
    SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&animations,0);
    const bool still = !animations || GetSystemMetrics(SM_REMOTESESSION); // then the light is even and there is no snow
    const Mark poor = shown && !still ? Mark::Bad : Mark::Unknown;
    const std::string quietly = still ? ". Анимация в Windows выключена или это удаленный стол, поэтому свет ровный" : "";

    // Glowrim may fall or hang in the middle. That is a finding, not the end: start it once more and go on.
    bool second = false;
    auto part = [&](auto&& body) {
        try { body(); }
        catch (const Silent& e) {
            const DWORD code = p.code();
            found("Устойчивость","Glowrim работает без сбоев",Mark::Bad,std::string(e.what())+(code == STILL_ACTIVE ? "" : ", код "+std::to_string(code)));
            if (second) throw std::runtime_error("Glowrim сломалась второй раз");
            second = true;
            TerminateProcess(p.handle,9);
            WaitForSingleObject(p.handle,2000);
            save(s);
            p = launch(L"--background --profile \""+g.profile.wstring()+L"\"",error);
            if (!p.handle || error) throw std::runtime_error(refusal(error));
            target = nullptr;
            if (!until(15,[&] { return (target = FindWindowW(glow::windowClass,title.c_str())) != nullptr; }) || !until(10,[&] { return ask(Status::Overlays) > 0; }))
                throw std::runtime_error("Glowrim не запустилась второй раз");
            power(101);
            found("Устойчивость","Второй запуск после сбоя",Mark::Good,"остальные проверки идут на нем");
        }
    };

    step(L"Проверяю, что гирлянда пропускает клики",1);
    auto clicks = [&](const char* group, const char* name) {
        int windows = 0, wrong = 0, points = 0, caught = 0;
        constexpr LONG_PTR want = WS_EX_LAYERED|WS_EX_TRANSPARENT|WS_EX_NOACTIVATE|WS_EX_TOOLWINDOW|WS_EX_TOPMOST;
        for (const auto& o : overlays(p.id)) if (o.visible) {
            ++windows;
            wrong += (o.style & want) != want;
            for (int i = 1; i < 10; ++i) for (int k = 1; k < 4; ++k) {
                DWORD owner = 0;
                const HWND under = WindowFromPoint({o.rect.left+(o.rect.right-o.rect.left)*i/10,o.rect.top+(o.rect.bottom-o.rect.top)*k/4});
                if (under) GetWindowThreadProcessId(under,&owner);
                ++points;
                caught += owner == p.id;
            }
        }
        found(group,name,!windows ? poor : wrong || caught ? Mark::Bad : Mark::Good,"окон "+std::to_string(windows)+", с неверным стилем "
              +std::to_string(wrong)+", точек "+std::to_string(points)+", перехвачено "+std::to_string(caught));
    };
    part([&] {
    clicks("Клики","Клики проходят сквозь гирлянду");
    });

    step(L"Режимы света от сети",17);
    part([&] {
    for (const auto& m : modeNames) {
        tell(Command::SetMode,LPARAM(m.mode));
        rest(.45);
        const double fps = rate(Status::Frames,1.6);
        const bool right = ask(Status::Mode) == LRESULT(m.mode) && (still || ask(Status::ShownMode) == LRESULT(m.mode));
        found("Режимы от сети",m.name,right && fps >= 13 && fps <= 17.5 ? Mark::Good : right ? poor : Mark::Bad,number(fps)+" кадра в секунду, нужно 15"+quietly);
    }

    });

    step(L"Режимы света от батареи",9);
    part([&] {
    power(80);
    need("Батарея","Экономия включается от батареи",ask(Status::Eco) == 1,"имитация батареи, заряд 80%");
    for (const auto mode : {glow::Mode::Twinkle,glow::Mode::Wave,glow::Mode::Festive}) {
        tell(Command::SetMode,LPARAM(mode));
        rest(.45);
        const double fps = rate(Status::Frames,1.8);
        const char* name = "";
        for (const auto& m : modeNames) if (m.mode == mode) name = m.name;
        found("Батарея",std::string(name)+" от батареи",fps >= 8.5 && fps <= 11.5 ? Mark::Good : poor,number(fps)+" кадра в секунду, нужно 10"+quietly);
    }
    power(255);
    {
        bool battery = false, saver = false;
        const std::string real = powerNow(battery,saver);
        need("Батарея","Настоящее питание понято верно",(ask(Status::Eco) == 1) == (battery || saver),"сейчас "+real+", экономия "+(ask(Status::Eco) == 1 ? "включена" : "выключена"));
    }

    });

    step(L"Снег",12);
    part([&] {
    power(101);
    tell(Command::SetMode,LPARAM(glow::Mode::Twinkle));
    rest(.6); // Glowrim writes its own settings a moment after a change
    s.mode = glow::Mode::Twinkle;
    s.snow = true;
    save(s);
    tell(Command::ReloadSettings);
    const bool snows = until(3,[&] { return snowWindows(p.id) > 0; });
    found("Снег","Снег появился",snows ? Mark::Good : poor,"окон снега "+std::to_string(snowWindows(p.id))+quietly);
    if (snows) {
        clicks("Снег","Клики проходят сквозь снег");
        rest(1);
        const double fps = rate(Status::SnowFrames,2.5);
        const LRESULT aim = ask(Status::SnowRate);
        need("Снег","Снег от сети",fps >= 1 && fps >= double(aim)*.85,number(fps)+" кадра в секунду, программа выбрала "+std::to_string(aim)+" из 30");
        power(80);
        rest(.3);
        const double saved = rate(Status::SnowFrames,2);
        need("Снег","Снег от батареи",saved >= 8.5 && saved <= 11.5,number(saved)+" кадра в секунду, нужно 10");
        power(101);
        tell(Command::Hide);
        const bool gone = until(3,[&] { return snowWindows(p.id) == 0; });
        need("Снег","Снег уходит вместе с гирляндой",gone,gone ? "окно снега убрано" : "окно снега осталось");
        tell(Command::Show);
        need("Снег","Снег возвращается",until(3,[&] { return snowWindows(p.id) > 0; }),"окон снега "+std::to_string(snowWindows(p.id)));
    }

    });

    step(L"Нагрузка на процессор",18);
    part([&] {
    power(101);
    rest(1);
    Meter meter;
    meter.perSecond = cyclesPerSecond();
    auto measured = [&](const Load& l) {
        const Reading r = meter.read(l.spent,l.wall);
        auto told = [&](double v, const char* silent) { return v < 0 ? std::string(silent) : number(v/l.wall*100,3)+"%"; };
        std::lock_guard hold(g.lock);
        note("Процессор за "+number(l.wall,3)+" с: такты "+(meter.perSecond > 0 ? told(l.spent.cycles < 0 ? -1 : l.spent.cycles/meter.perSecond,"не ответили") : std::string("недоступны"))
             +", тики "+told(l.spent.ticks,"не ответили")+", взяты "+(r.percent < 0 ? "никакие" : r.cycles ? "такты" : "тики"));
        return r;
    };
    auto aside = [](const Load& l) { // ticks only, so nothing means less than one of them
        const double value = l.manager/l.managerWall*100;
        return l.manager < 0 ? std::string("неизвестно") : value < .05 ? "меньше "+number(1.6/l.managerWall+.05)+"%" : number(value)+"%";
    };
    auto cpu = [&](const char* name, double most, double seconds, bool snowing = false) {
        const Load l = load(p,seconds);
        const Reading r = measured(l);
        const Mark mark = meter.drawing(r,snowing ? std::min(l.frames,l.snow) : l.frames,most);
        found("Нагрузка",name,mark,share(r,meter.trusted(r))+", нужно не больше "+number(most,0)+"%. Диспетчер окон Windows "+aside(l)
             +". Свет "+number(l.frames)+", снег "+number(l.snow)+" кадра в секунду");
    };
    cpu("Свет и снег от сети",25,4,true);
    power(80);
    cpu("Свет и снег от батареи",15,3,true);
    power(101);
    s.snow = false;
    save(s);
    tell(Command::ReloadSettings);
    rest(.9);
    cpu("Только свет от сети",15,3);
    tell(Command::Hide);
    rest(.8);
    {
        const Load l = load(p,2.5);
        const Reading r = measured(l);
        found("Нагрузка","Спрятанная гирлянда ничего не рисует",meter.hidden(r,l.frames+l.snow),share(r,meter.trusted(r))+", кадров "+number(l.frames+l.snow)
             +". Диспетчер окон Windows "+aside(l));
    }
    rest(.5);
    s.snow = true;
    save(s);
    tell(Command::ReloadSettings);
    tell(Command::Show);

    });

    step(L"Меняю модели и смотрю на память",9);
    part([&] {
    rest(.4);
    double memory = 0;
    DWORD gdi = 0, user = 0;
    for (int round = 0; round < 3; ++round) {
        for (int model = 0; model < 6; ++model) { tell(Command::SetModel,model); rest(.3); }
        if (round == 0) { memory = megabytes(p); gdi = GetGuiResources(p.handle,GR_GDIOBJECTS); user = GetGuiResources(p.handle,GR_USEROBJECTS); }
    }
    {
        const double after = megabytes(p);
        const int moreGdi = int(GetGuiResources(p.handle,GR_GDIOBJECTS))-int(gdi), moreUser = int(GetGuiResources(p.handle,GR_USEROBJECTS))-int(user);
        const bool grown = after-memory > 8 || moreGdi > 4 || moreUser > 4 || ask(Status::Model) != 5;
        found("Память","18 смен модели без утечки",grown ? Mark::Bad : gdi && after > 0 ? Mark::Good : Mark::Unknown, // Wine tells zeros
             number(after)+" МБ, за 12 смен "+(after >= memory ? "+" : "")+number(after-memory)+" МБ, GDI "+std::to_string(moreGdi)+", окон "+std::to_string(moreUser));
    }

    });

    step(L"Сон, блокировка и смена экранов, все понарошку",8);
    part([&] {
        // The same messages that Windows sends. The computer does not sleep and the displays stay as they are.
        auto away = [&](const char* name, UINT message, WPARAM gone, WPARAM back) {
            send(message,gone);
            const bool hidden = until(2,[&] { return ask(Status::State) == 3; });
            rest(.6);
            const double frames = hidden ? rate(Status::Frames,.8) : -1;
            send(message,back);
            const bool returned = until(3,[&] { return ask(Status::State) != 3 && ask(Status::Ticking) == 1; });
            found("Сон и экраны",name,hidden && returned && frames < .1 ? Mark::Good : shown ? Mark::Bad : Mark::Unknown,
                  std::string(hidden ? "погасла, кадров "+number(frames) : "не погасла")+(returned ? ", вернулась" : ", не вернулась"));
        };
        away("Сон и пробуждение",WM_POWERBROADCAST,PBT_APMSUSPEND,PBT_APMRESUMEAUTOMATIC);
        away("Блокировка и вход",WM_WTSSESSION_CHANGE,WTS_SESSION_LOCK,WTS_SESSION_UNLOCK);
        const LRESULT real = ask(Status::Screens);
        std::string seen;
        bool good = true;
        for (const int parts : {2,3,1}) {
            send(glow::msg::TestDisplays,WPARAM(parts));
            const bool right = until(4,[&] { return ask(Status::Screens) == parts && ask(Status::Overlays) > 0; });
            good = good && right;
            seen += (seen.empty() ? "" : ", ")+std::to_string(ask(Status::Screens));
        }
        send(glow::msg::TestDisplays);
        good = until(4,[&] { return ask(Status::Screens) == real && ask(Status::State) != 3; }) && good;
        found("Сон и экраны","Экраны подключаются и отключаются",good ? Mark::Good : poor,"экранов было "+std::to_string(real)+", потом "+seen+", снова "+std::to_string(ask(Status::Screens)));
    });

    step(L"Окно на весь экран, 2 секунды",5);
    part([&] {
        SendMessageTimeoutW(g.window,Curtain,1,0,SMTO_NORMAL,2000,nullptr);
        const HWND curtain = g.curtain;
        RECT area{};
        if (curtain) GetWindowRect(curtain,&area);
        rest(.3);
        const bool front2 = curtain && GetForegroundWindow() == curtain;
        auto over = [&] {
            int n = 0;
            RECT both;
            for (const auto& o : overlays(p.id)) n += o.visible && IntersectRect(&both,&o.rect,&area);
            return n;
        };
        const bool away = curtain && until(2.5,[&] { return over() == 0; });
        SendMessageTimeoutW(g.window,Curtain,0,0,SMTO_NORMAL,2000,nullptr);
        found("Полный экран","Гирлянда уступает окну на весь экран",away ? Mark::Good : front2 ? Mark::Bad : Mark::Unknown,
              away ? "спряталась" : front2 ? "осталась поверх" : "Windows не дала окну теста выйти вперед");
        const bool back = until(5,[&] { return ask(Status::State) != 3; });
        found("Полный экран","Гирлянда возвращается",back ? Mark::Good : poor,back ? "вернулась" : "не вернулась за 5 с");
    });

    step(L"Закрываю гирлянду",2);
    {
        const double t = now();
        Process bye = launch(L"--exit --profile \""+g.profile.wstring()+L"\"",error);
        const bool sent = bye.handle && !error && bye.wait(6) && bye.code() == 0, ended = p.wait(6);
        need("Выход","Выход по команде",sent && ended && p.code() == 0,ended ? "код "+std::to_string(p.code())+", "+number(now()-t)+" с" : "не закрылась за 6 с");
        need("Выход","Окон не осталось",overlays(p.id).empty(),"окон "+std::to_string(overlays(p.id).size()));
    }
    need("Выход","Автозапуск не тронут",signIn == startsAtSignIn(),signIn ? "был включен, остался" : "был выключен, остался");
}

// ---------- the end, from any thread ----------
void reveal() {
    std::thread([path = g.resultPath.wstring()] {
        if (FAILED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED))) return;
        PIDLIST_ABSOLUTE item = nullptr;
        if (SUCCEEDED(SHParseDisplayName(path.c_str(),nullptr,&item,0,nullptr))) {
            SHOpenFolderAndSelectItems(item,0,nullptr,0);
            CoTaskMemFree(item);
        }
        CoUninitialize();
    }).detach();
}
void finish(const std::string& end, const std::wstring& outcome, int code, bool wait) {
    if (g.ending.exchange(true)) return;
    g.stop = true;
    SetEvent(g.stopEvent);
    TerminateJobObject(g.job,9); // first of all the screen is free
    PostMessageW(g.window,Stopping,0,0);
    const double asked = now();
    if (wait) WaitForSingleObject(g.workerDone,500);
    {
        std::unique_lock hold(g.lock,std::defer_lock);
        const bool mine = hold.try_lock_for(std::chrono::milliseconds(700)); // a crash may have kept it
        g.report.end = end;
        g.outcome = outcome;
        if (mine) note("Конец: "+end+", отчет через "+number(now()-asked,2)+" с после команды");
        writeResult();
    }
    std::error_code ignored;
    if (g.profile.filename().wstring().starts_with(L"Glowrim проверка ")) fs::remove_all(g.profile,ignored);
    g.exitCode = code;
    g.done = true;
    SetEvent(g.ended);
    PostMessageW(g.window,Finished,0,0);
    if (!g.quiet && !g.result.empty()) reveal();
}
void worker() {
    try {
        checks();
        int bad;
        { std::lock_guard hold(g.lock); bad = g.report.count(Mark::Bad); }
        finish(bad ? "дошла до конца, есть сбои" : "дошла до конца",bad ? L"Готово, нашлись сбои" : L"Готово, сбоев нет",bad ? 1 : 0,false);
    } catch (const Stopped&) { // the guard finishes
    } catch (const std::exception& e) {
        if (!g.ending) {
            // The text of a file error has the path in it, so only its number is told.
            const auto file = dynamic_cast<const fs::filesystem_error*>(&e);
            const std::string why = file ? "ошибка файла, код "+std::to_string(file->code().value()) : clean(e.what());
            try { found("Проверка","Проверка дошла до конца",Mark::Bad,why); } catch (...) {}
            finish("прервалась: "+why,L"Проверка прервалась: "+wide(why),1,false);
        }
    }
    SetEvent(g.workerDone);
}
void guard() {
    g.guard = GetCurrentThreadId();
    MSG m;
    PeekMessageW(&m,nullptr,0,0,PM_NOREMOVE);
    // Esc works from any window while the check runs, and is given back right after it.
    const bool key = RegisterHotKey(nullptr,1,MOD_NOREPEAT,VK_ESCAPE);
    {
        std::lock_guard hold(g.lock);
        note(key ? "Esc слушаю везде" : "Esc занят другой программой, работает в окне проверки");
        writeResult();
    }
    bool pressed = false, late = false;
    while (!g.ending && !pressed && !late) {
        const double left = g.start+timeLimit-now();
        late = left <= 0;
        const HANDLE handles[] = {g.ended};
        MsgWaitForMultipleObjectsEx(1,handles,DWORD(std::max(0.,left)*1000),QS_ALLINPUT,MWMO_INPUTAVAILABLE);
        while (PeekMessageW(&m,nullptr,0,0,PM_REMOVE)) pressed = pressed || m.message == WM_HOTKEY;
        if (WaitForSingleObject(g.ended,0) == WAIT_OBJECT_0) break;
    }
    if (key) UnregisterHotKey(nullptr,1);
    if (pressed) finish("остановлена клавишей Esc",L"Проверка остановлена",2,true);
    else if (late) finish("остановлена по времени, прошло "+std::to_string(int(timeLimit))+" с",L"Время вышло, проверка остановлена",2,true);
    WaitForSingleObject(g.ended,5000);
    // A window that hangs cannot show anything. The file is ready, so do not leave a dead window behind.
    for (int bad = 0; bad < 3;) {
        DWORD_PTR answer = 0;
        if (SendMessageTimeoutW(g.window,WM_NULL,0,0,SMTO_NORMAL,1000,&answer)) { if (!g.quiet) bad = 0; Sleep(300); }
        else ++bad;
        if (!IsWindow(g.window)) return;
    }
    TerminateProcess(GetCurrentProcess(),UINT(g.exitCode.load()));
}
LONG WINAPI crashed(EXCEPTION_POINTERS* info) {
    char code[60];
    std::snprintf(code,sizeof(code),"сбой самой проверки, код %08lx",info->ExceptionRecord->ExceptionCode);
    finish(code,L"Проверка сломалась, отчет сохранен",1,false);
    Sleep(g.quiet ? 0 : 1500); // Explorer opens the folder
    TerminateProcess(GetCurrentProcess(),1);
    return EXCEPTION_EXECUTE_HANDLER;
}

// ---------- the window ----------
struct View {
    HWND head = nullptr, text = nullptr, hint = nullptr, bar = nullptr, stop = nullptr, show = nullptr;
    HFONT big = nullptr, normal = nullptr;
} view;
int px(int v) { return MulDiv(v,int(GetDpiForWindow(g.window)),96); }
void place() {
    if (view.big) DeleteObject(view.big);
    if (view.normal) DeleteObject(view.normal);
    auto font = [&](int size, int weight) {
        return CreateFontW(-px(size),0,0,0,weight,FALSE,FALSE,FALSE,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
    };
    view.big = font(20,FW_SEMIBOLD);
    view.normal = font(14,FW_NORMAL);
    RECT r;
    GetClientRect(g.window,&r);
    const int side = px(24), width = r.right-2*side;
    auto put = [&](HWND w, HFONT f, int x, int y, int wide, int high) {
        SendMessageW(w,WM_SETFONT,WPARAM(f),TRUE);
        SetWindowPos(w,nullptr,x,y,wide,high,SWP_NOZORDER|SWP_NOACTIVATE);
    };
    put(view.head,view.big,side,px(20),width,px(30));
    put(view.text,view.normal,side,px(56),width,px(44));
    put(view.bar,view.normal,side,px(108),width,px(8));
    put(view.hint,view.normal,side,px(128),width,px(60));
    put(view.stop,view.normal,r.right-side-px(150),px(200),px(150),px(34));
    put(view.show,view.normal,side,px(200),px(170),px(34));
}
constexpr double planned = 1+3+3+1+17+9+12+18+9+8+5+2;
void refresh() {
    std::unique_lock hold(g.lock,std::defer_lock);
    if (!hold.try_lock_for(std::chrono::milliseconds(20))) return;
    if (g.done) return;
    const double part = g.weightDone+std::min(now()-g.stepSince,g.weightNow*.95);
    const int left = int(std::max(1.,planned-part));
    SetWindowTextW(view.text,(g.step+L"\nОсталось около "+std::to_wstring(left)+L" с").c_str());
    SendMessageW(view.bar,PBM_SETPOS,WPARAM(part/planned*1000),0);
}
void showEnd() {
    KillTimer(g.window,1);
    std::unique_lock hold(g.lock,std::defer_lock);
    (void)hold.try_lock_for(std::chrono::milliseconds(200));
    SetWindowTextW(view.head,g.outcome.c_str());
    if (g.result.empty()) {
        SetWindowTextW(view.text,L"Не удалось сохранить файл с отчетом");
        SetWindowTextW(view.hint,L"Windows не дала записать файл ни в одну папку. Освободите место на диске и запустите проверку еще раз.");
    } else {
        SetWindowTextW(view.text,(L"Перешлите один файл, он выделен в Проводнике:\n"+g.result.filename().wstring()).c_str());
        SetWindowTextW(view.hint,L"В нем только текст: сведения о Windows, экране и питании, результаты замеров. Имен, путей и снимков экрана там нет.");
        ShowWindow(view.show,SW_SHOW);
    }
    SendMessageW(view.bar,PBM_SETPOS,1000,0);
    SetWindowTextW(view.stop,L"Закрыть");
    if (g.quiet) DestroyWindow(g.window); else FlashWindow(g.window,TRUE);
}
LRESULT CALLBACK curtainProc(HWND w, UINT m, WPARAM a, LPARAM b) {
    if (m == WM_PAINT) {
        PAINTSTRUCT p;
        const HDC dc = BeginPaint(w,&p);
        RECT r;
        GetClientRect(w,&r);
        SetTextColor(dc,RGB(190,190,190));
        SetBkMode(dc,TRANSPARENT);
        SelectObject(dc,view.big);
        DrawTextW(dc,L"Проверяю окно на весь экран. Esc остановит проверку",-1,&r,DT_CENTER|DT_VCENTER|DT_SINGLELINE);
        EndPaint(w,&p);
        return 0;
    }
    return DefWindowProcW(w,m,a,b);
}
void curtain(bool on) {
    if (const HWND old = g.curtain.exchange(nullptr)) DestroyWindow(old);
    if (!on) { SetForegroundWindow(g.window); return; }
    MONITORINFO info{};
    info.cbSize = sizeof(info);
    GetMonitorInfoW(MonitorFromWindow(g.window,MONITOR_DEFAULTTOPRIMARY),&info);
    const RECT r = info.rcMonitor;
    const HWND w = CreateWindowExW(0,L"Glowrim.Check.Curtain",L"Glowrim",WS_POPUP|WS_VISIBLE,r.left,r.top,r.right-r.left,r.bottom-r.top,
                                   nullptr,nullptr,GetModuleHandleW(nullptr),nullptr);
    if (w) SetForegroundWindow(w);
    g.curtain = w;
}
LRESULT CALLBACK proc(HWND w, UINT m, WPARAM a, LPARAM b) {
    switch (m) {
    case WM_TIMER: case Changed:
        if (g.rehearse == L"ui" && now()-g.start > 4) Sleep(INFINITE);
        refresh();
        return 0;
    case Stopping: SetWindowTextW(view.head,L"Останавливаю"); return 0;
    case Finished: curtain(false); showEnd(); return 0;
    case Curtain: curtain(a != 0); return 1;
    case WM_CTLCOLORSTATIC: SetBkColor(HDC(a),GetSysColor(COLOR_WINDOW)); SetTextColor(HDC(a),GetSysColor(COLOR_WINDOWTEXT)); return LRESULT(GetSysColorBrush(COLOR_WINDOW));
    case WM_DPICHANGED: {
        const RECT& r = *reinterpret_cast<const RECT*>(b);
        SetWindowPos(w,nullptr,r.left,r.top,r.right-r.left,r.bottom-r.top,SWP_NOZORDER|SWP_NOACTIVATE);
        place();
        return 0;
    }
    case WM_COMMAND:
        if (LOWORD(a) == Reveal) reveal();
        if (LOWORD(a) != Stop) return 0;
        [[fallthrough]];
    case WM_CLOSE:
        if (g.done) DestroyWindow(w);
        else {
            SetWindowTextW(view.head,L"Останавливаю");
            PostThreadMessageW(g.guard,WM_HOTKEY,1,0);
        }
        return 0;
    case WM_DESTROY: PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(w,m,a,b);
}
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int) {
    SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_SYSTEM32);
    int count = 0;
    if (auto argv = CommandLineToArgvW(GetCommandLineW(),&count)) { // only for the tests of this program
        for (int i = 1; i < count; ++i) {
            if (!lstrcmpW(argv[i],L"--quiet")) g.quiet = true;
            else if (!lstrcmpW(argv[i],L"--rehearse") && i+1 < count) g.rehearse = argv[++i];
            else if (!lstrcmpW(argv[i],L"--limit") && i+1 < count) timeLimit = std::clamp(_wtof(argv[++i]),1.,600.);
        }
        LocalFree(argv);
    }
    const HANDLE single = CreateMutexW(nullptr,FALSE,L"Local\\Glowrim check");
    if (GetLastError() == ERROR_ALREADY_EXISTS) {
        if (const HWND first = FindWindowW(L"Glowrim.Check",nullptr)) SetForegroundWindow(first);
        return 0;
    }
    std::wstring self(32768,L'\0');
    self.resize(GetModuleFileNameW(nullptr,self.data(),DWORD(self.size())));
    g.home = fs::path(self).parent_path();
    g.start = g.stepSince = now();
    GetLocalTime(&g.began);
    char when[40];
    std::snprintf(when,sizeof(when),"%02d.%02d.%04d %02d:%02d",g.began.wDay,g.began.wMonth,g.began.wYear,g.began.wHour,g.began.wMinute);
    g.report.started = when;
    g.report.version = "Glowrim.exe еще не прочитан";
    // Spaces and Cyrillic on purpose: the profile goes through the command line of Glowrim.
    g.profile = temporary()/(L"Glowrim проверка "+std::to_wstring(GetCurrentProcessId()));
    learnNames();
    g.stopEvent = CreateEventW(nullptr,TRUE,FALSE,nullptr);
    g.workerDone = CreateEventW(nullptr,TRUE,FALSE,nullptr);
    g.ended = CreateEventW(nullptr,TRUE,FALSE,nullptr);
    g.job = CreateJobObjectW(nullptr,nullptr);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    SetInformationJobObject(g.job,JobObjectExtendedLimitInformation,&limits,sizeof(limits));
    { std::lock_guard hold(g.lock); note("Проверка запущена"); placeResult(); }
    SetUnhandledExceptionFilter(crashed);
    SetThreadExecutionState(ES_CONTINUOUS|ES_DISPLAY_REQUIRED|ES_SYSTEM_REQUIRED); // until this program ends

    INITCOMMONCONTROLSEX controls{sizeof(controls),ICC_PROGRESS_CLASS|ICC_STANDARD_CLASSES};
    InitCommonControlsEx(&controls);
    WNDCLASSW wc{};
    wc.hInstance = instance;
    wc.lpfnWndProc = proc;
    wc.lpszClassName = L"Glowrim.Check";
    wc.hCursor = LoadCursorW(nullptr,IDC_ARROW);
    wc.hIcon = LoadIconW(instance,MAKEINTRESOURCEW(1));
    wc.hbrBackground = GetSysColorBrush(COLOR_WINDOW);
    RegisterClassW(&wc);
    WNDCLASSW black{};
    black.hInstance = instance;
    black.lpfnWndProc = curtainProc;
    black.lpszClassName = L"Glowrim.Check.Curtain";
    black.hbrBackground = HBRUSH(GetStockObject(BLACK_BRUSH));
    RegisterClassW(&black);
    constexpr DWORD style = WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_MINIMIZEBOX;
    g.window = CreateWindowExW(WS_EX_CONTROLPARENT,L"Glowrim.Check",L"Проверка Glowrim",style,CW_USEDEFAULT,CW_USEDEFAULT,500,300,nullptr,nullptr,instance,nullptr);
    if (!g.window) return 3;
    auto child = [&](const wchar_t* type, const wchar_t* text, DWORD more, int id) {
        return CreateWindowExW(0,type,text,WS_CHILD|more,0,0,0,0,g.window,HMENU(INT_PTR(id)),instance,nullptr);
    };
    view.head = child(L"STATIC",L"Проверяю Glowrim",WS_VISIBLE,0);
    view.text = child(L"STATIC",L"Готовлюсь",WS_VISIBLE|SS_NOPREFIX,0);
    view.bar = child(PROGRESS_CLASSW,L"",WS_VISIBLE,Bar);
    view.hint = child(L"STATIC",L"Гирлянда и снег будут меняться сами, это нормально. Один раз на 2 секунды откроется черное окно. Можно ничего не нажимать.",WS_VISIBLE,0);
    view.show = child(L"BUTTON",L"Показать файл",WS_TABSTOP|BS_PUSHBUTTON,Reveal);
    view.stop = child(L"BUTTON",L"Остановить (Esc)",WS_VISIBLE|WS_TABSTOP|BS_PUSHBUTTON,Stop);
    SendMessageW(view.bar,PBM_SETRANGE,0,MAKELPARAM(0,1000));
    RECT size{0,0,px(500),px(254)};
    AdjustWindowRectExForDpi(&size,style,FALSE,WS_EX_CONTROLPARENT,GetDpiForWindow(g.window));
    MONITORINFO info{};
    info.cbSize = sizeof(info);
    GetMonitorInfoW(MonitorFromWindow(g.window,MONITOR_DEFAULTTOPRIMARY),&info);
    const int wide = size.right-size.left, high = size.bottom-size.top;
    SetWindowPos(g.window,nullptr,(info.rcWork.left+info.rcWork.right-wide)/2,(info.rcWork.top+info.rcWork.bottom-high)/2,wide,high,SWP_NOZORDER);
    place();
    ShowWindow(g.window,SW_SHOW);
    SetForegroundWindow(g.window);
    SetFocus(view.stop);
    SetTimer(g.window,1,250,nullptr);

    std::thread(guard).detach();
    std::thread(worker).detach();
    MSG m;
    while (GetMessageW(&m,nullptr,0,0) > 0) {
        if (IsDialogMessageW(g.window,&m)) continue; // Tab, Enter, Esc
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
    if (single) CloseHandle(single);
    TerminateProcess(GetCurrentProcess(),UINT(g.exitCode.load())); // a hanging worker must not keep it
    return 0;
}

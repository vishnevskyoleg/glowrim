// The network half of "Check for updates". Apart from the window, so a test can run it.
#include "win/update.hpp"
#include <winhttp.h>

namespace glow {
namespace {
constexpr std::size_t longest = 8*1024*1024;
struct Internet {
    HINTERNET h;
    explicit Internet(HINTERNET handle) : h(handle) {}
    Internet(const Internet&) = delete;
    Internet& operator=(const Internet&) = delete;
    ~Internet() { if (h) WinHttpCloseHandle(h); }
};
}

Answer download(const Address& from, const std::wstring& version) {
    Answer out;
    const Internet session(WinHttpOpen((L"Glowrim/"+version).c_str(),WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                                       WINHTTP_NO_PROXY_NAME,WINHTTP_NO_PROXY_BYPASS,0));
    if (!session.h || !WinHttpSetTimeouts(session.h,10000,10000,10000,10000)) return out;
    const Internet connection(WinHttpConnect(session.h,from.host,from.port,0));
    if (!connection.h) return out;
    const Internet request(WinHttpOpenRequest(connection.h,L"GET",from.path,nullptr,WINHTTP_NO_REFERER,
                                              WINHTTP_DEFAULT_ACCEPT_TYPES,from.secure ? WINHTTP_FLAG_SECURE : 0));
    if (!request.h) return out;
    // No cookies, and the Windows account name never goes to a server or a proxy that asks for it.
    DWORD off = WINHTTP_DISABLE_COOKIES|WINHTTP_DISABLE_AUTHENTICATION, quiet = WINHTTP_AUTOLOGON_SECURITY_LEVEL_HIGH;
    if (!WinHttpSetOption(request.h,WINHTTP_OPTION_DISABLE_FEATURE,&off,sizeof(off))
        || !WinHttpSetOption(request.h,WINHTTP_OPTION_AUTOLOGON_POLICY,&quiet,sizeof(quiet))) return out;
    // The same language for everybody, as on Mac.
    if (!WinHttpSendRequest(request.h,L"Accept-Language: en\r\n",DWORD(-1),WINHTTP_NO_REQUEST_DATA,0,0,0)
        || !WinHttpReceiveResponse(request.h,nullptr)) return out;
    DWORD status = 0, size = sizeof(status);
    if (!WinHttpQueryHeaders(request.h,WINHTTP_QUERY_STATUS_CODE|WINHTTP_QUERY_FLAG_NUMBER,WINHTTP_HEADER_NAME_BY_INDEX,
                             &status,&size,WINHTTP_NO_HEADER_INDEX)) return out;
    const ULONGLONG deadline = GetTickCount64()+20000;
    for (char part[16384];;) {
        DWORD n = 0;
        if (!WinHttpReadData(request.h,part,sizeof(part),&n)) return {};
        if (!n) break;
        if (out.text.size()+n > longest || GetTickCount64() > deadline) return {};
        out.text.append(part,n);
    }
    DWORD promised = 0;
    size = sizeof(promised);
    // WinHTTP does not report an answer cut in the middle.
    if (WinHttpQueryHeaders(request.h,WINHTTP_QUERY_CONTENT_LENGTH|WINHTTP_QUERY_FLAG_NUMBER,WINHTTP_HEADER_NAME_BY_INDEX,
                            &promised,&size,WINHTTP_NO_HEADER_INDEX) && promised != out.text.size()) return {};
    out.status = int(status);
    return out;
}
}

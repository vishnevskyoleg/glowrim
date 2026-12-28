// The real request: first to a small server in this program, then to GitHub.
#include "tests/support/test.hpp"
// GLOWRIM_NET: build by hand with another compiler, adding -lws2_32 -lwinhttp.
#if !defined(_MSC_VER) && !defined(GLOWRIM_NET)
int main() { return DONE("nothing to check here, the request needs Windows and MSVC"); }
#else
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <winsock2.h>
#include "core/update.hpp"
#include "win/update_net.cpp"
#include <algorithm>
#include <functional>
#include <thread>
#ifdef _MSC_VER
#pragma comment(lib,"ws2_32")
#pragma comment(lib,"winhttp")
#endif

using namespace glow;

// Answers one request on 127.0.0.1 and keeps what the client sent.
struct Server {
    SOCKET door = socket(AF_INET,SOCK_STREAM,IPPROTO_TCP);
    WORD port = 0;
    std::string asked;
    std::thread thread;
    explicit Server(std::function<void(SOCKET)> answer) {
        sockaddr_in a{};
        a.sin_family = AF_INET;
        a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        int size = sizeof(a);
        if (bind(door,reinterpret_cast<sockaddr*>(&a),size) || listen(door,1)
            || getsockname(door,reinterpret_cast<sockaddr*>(&a),&size)) throw std::runtime_error("no server");
        port = ntohs(a.sin_port);
        thread = std::thread([this,answer] {
            const SOCKET s = accept(door,nullptr,nullptr);
            char part[4096];
            while (asked.find("\r\n\r\n") == asked.npos) {
                const int n = recv(s,part,sizeof(part),0);
                if (n <= 0) break;
                asked.append(part,std::size_t(n));
            }
            answer(s);
            closesocket(s);
        });
    }
    ~Server() { if (thread.joinable()) thread.join(); closesocket(door); }
    Answer ask() {
        const Answer a = download({L"127.0.0.1",L"/repos/x/releases?per_page=100",port,false},L"0.2.0");
        thread.join();
        return a;
    }
};
static void say(SOCKET s, const std::string& text) {
    for (std::size_t at = 0; at < text.size();) {
        const int n = send(s,text.data()+at,int(std::min<std::size_t>(text.size()-at,65536)),0);
        if (n <= 0) return; // the client had enough
        at += std::size_t(n);
    }
}

int main() {
    WSADATA wsa;
    CHECK(WSAStartup(MAKEWORD(2,2),&wsa) == 0);
    {
        Server s([](SOCKET c) { say(c,"HTTP/1.1 200 OK\r\nSet-Cookie: a=b\r\nContent-Length: 2\r\nConnection: close\r\n\r\n[]"); });
        const Answer a = s.ask();
        CHECK(a.status == 200 && a.text == "[]");
        std::printf("%s",s.asked.c_str());
        // The whole request: the version of Glowrim and nothing about the person or the PC.
        std::vector<std::string> names;
        for (std::size_t at = s.asked.find("\r\n")+2, end; (end = s.asked.find("\r\n",at)) != s.asked.npos && end != at; at = end+2) {
            const std::string line = s.asked.substr(at,end-at);
            names.push_back(line.substr(0,line.find(':')));
            if (names.back() == "User-Agent") CHECK(line == "User-Agent: Glowrim/0.2.0");
            if (names.back() == "Accept-Language") CHECK(line == "Accept-Language: en");
        }
        std::ranges::sort(names);
        for (const auto& n : names) CHECK(n == "Accept-Language" || n == "Connection" || n == "Host" || n == "User-Agent");
        CHECK(std::ranges::count(names,"User-Agent") == 1 && std::ranges::count(names,"Accept-Language") == 1);
        CHECK(s.asked.starts_with("GET /repos/x/releases?per_page=100 HTTP/1.1\r\n"));
    }
    {
        Server s([](SOCKET c) { say(c,"HTTP/1.1 403 Forbidden\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"); });
        const Answer a = s.ask();
        CHECK(a.status == 403 && !a.offline && !a.remaining && !a.retryAfter && !a.reset);
        CHECK(findUpdate(a,"0.2.0",1000).kind == Update::Broken);
    }
    {
        Server s([](SOCKET c) { say(c,"HTTP/1.1 403 Forbidden\r\nX-RateLimit-Remaining: 0\r\nX-RateLimit-Reset: 1600\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"); });
        const Answer a = s.ask();
        CHECK(a.remaining == 0 && a.reset == 1600 && !a.retryAfter);
        const Update u = findUpdate(a,"0.2.0",1000);
        CHECK(u.kind == Update::Limited && u.until == 1600);
    }
    {
        Server s([](SOCKET c) { say(c,"HTTP/1.1 429 Slow down\r\nRetry-After: 60\r\nX-RateLimit-Reset: soon\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); });
        const Answer a = s.ask();
        CHECK(a.retryAfter == 60 && !a.reset && findUpdate(a,"0.2.0",1000).until == 1060);
    }
    {
        Server s([](SOCKET c) { say(c,"HTTP/1.1 401 No\r\nWWW-Authenticate: NTLM\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); });
        const Answer a = s.ask();
        std::printf("401: status %d, error %lu\n",a.status,GetLastError());
        CHECK(a.status == 401); // one request, the Windows account is not offered
    }
    {
        Server s([](SOCKET c) { say(c,"HTTP/1.1 200 OK\r\nContent-Length: 500\r\nConnection: close\r\n\r\n[]"); });
        CHECK(findUpdate(s.ask(),"0.2.0",0).kind != Update::Latest); // cut in the middle
    }
    {
        Server s([](SOCKET c) { say(c,"HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n"+std::string(9*1024*1024,' ')); });
        CHECK(s.ask().status == 0);
    }
    {
        Server s([](SOCKET) {});
        CHECK(s.ask().status == 0);
    }
    for (const Address& nowhere : {Address{L"no-such-host.invalid",L"/",443,true},Address{L"127.0.0.1",L"/",1,false}}) {
        const Answer a = download(nowhere,L"0.2.0"); // no such address, nobody behind the port
        CHECK(a.status == 0 && a.offline && findUpdate(a,"0.2.0",0).kind == Update::Offline);
    }

    // GitHub itself. It limits requests from shared addresses, and that is not our mistake.
    const Answer a = download({L"api.github.com",L"/repos/vishnevskyoleg/glowrim/releases?per_page=100",443,true},L"0.2.0");
    std::printf("GitHub: status %d, %zu bytes\n",a.status,a.text.size());
    CHECK(a.status == 200 || a.status == 403 || a.status == 429);
    if (a.status == 200) {
        CHECK(findUpdate(a,"0.0.1",0).kind != Update::Broken);
        CHECK(findUpdate(a,"9999",0).kind == Update::Latest);
    }
    WSACleanup();
    return DONE("update_windows");
}
#endif

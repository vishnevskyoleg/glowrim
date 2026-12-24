// Renders the branch with real Direct2D and no window. Frame 0 is steady, then 40 twinkle
// frames at 15 fps, premultiplied BGRA. The same layout as tests/frames.py writes.
// Also counts GDI objects: 2000 frames and 20 renderers must not leave any behind.
#include "render.hpp"
#include <shellapi.h>
#include <cstdio>
#include <fstream>

namespace {
int run(const wchar_t* path) {
    std::ofstream out(path,std::ios::binary);
    if (!out) { std::puts("Cannot write the frame file"); return 1; }
    glow::Renderer renderer;
    auto save = [&](bool animate, double seconds) {
        if (!renderer.draw(animate,seconds)) return false;
        const auto pixels = renderer.pixels();
        out.write(reinterpret_cast<const char*>(pixels.data()),std::streamsize(pixels.size_bytes()));
        return bool(out);
    };
    if (!save(false,0)) { std::puts("Steady frame failed"); return 1; }
    for (int i = 0; i < 40; ++i)
        if (!save(true,double(i)/scene::fps)) { std::puts("Twinkle frame failed"); return 1; }

    const DWORD before = GetGuiResources(GetCurrentProcess(),GR_GDIOBJECTS);
    const ULONGLONG start = GetTickCount64();
    for (int i = 0; i < 2000; ++i) if (!renderer.draw(true,double(i)/scene::fps)) return 1;
    const double ms = double(GetTickCount64()-start)/2000;
    for (int i = 0; i < 20; ++i) { glow::Renderer other; if (!other.draw(false,0)) return 1; }
    const DWORD after = GetGuiResources(GetCurrentProcess(),GR_GDIOBJECTS);
    std::printf("Direct2D: %.2f ms per frame, GDI objects %lu -> %lu\n",ms,before,after);
    if (after > before + 2) { std::puts("GDI objects leak"); return 1; }
    return 0;
}
}

int main() {
    int count = 0, result = 1;
    auto argv = CommandLineToArgvW(GetCommandLineW(),&count);
    if (!argv || count != 2) { std::puts("snapshot <frames.bin>"); return 1; }
    if (SUCCEEDED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED))) {
        try { result = run(argv[1]); }
        catch (HRESULT hr) { std::printf("Direct2D or WIC failed, 0x%08lX\n",static_cast<unsigned long>(hr)); }
        CoUninitialize();
    }
    LocalFree(argv);
    return result;
}

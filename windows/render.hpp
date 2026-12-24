#pragma once
#include "pieces.hpp"
#include <windows.h>
#include <objbase.h>
#include <d2d1.h>
#include <wincodec.h>
#include <wrl/client.h>
#include <vector>
#include <cstring>

namespace glow {
using Microsoft::WRL::ComPtr;
using namespace scene;

inline void check(HRESULT hr) {
    if (FAILED(hr)) throw hr;
}

// A top-down DIB is shared by Direct2D and UpdateLayeredWindow.
struct Buffer {
    HDC dc = CreateCompatibleDC(nullptr);
    HBITMAP bitmap{};
    HGDIOBJ old{};
    Pixel* pixels{};
    Buffer() = default;
    Buffer(const Buffer&) = delete;
    void init() {
        BITMAPINFO info{};
        info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        info.bmiHeader.biWidth = width;
        info.bmiHeader.biHeight = -height;
        info.bmiHeader.biPlanes = 1;
        info.bmiHeader.biBitCount = 32;
        void* data = nullptr;
        bitmap = CreateDIBSection(dc, &info, DIB_RGB_COLORS, &data, nullptr, 0);
        if (!dc || !bitmap || !data || !(old = SelectObject(dc, bitmap))) throw E_FAIL;
        pixels = static_cast<Pixel*>(data);
    }
    ~Buffer() {
        if (old) SelectObject(dc,old);
        if (bitmap) DeleteObject(bitmap);
        if (dc) DeleteDC(dc);
    }
};

struct Art {
    ComPtr<ID2D1Bitmap> base, atlas, glow, contact, wide;
};

class Renderer {
    Buffer buffer;
    ComPtr<IWICImagingFactory> wic;
    ComPtr<ID2D1Factory> factory;
    ComPtr<ID2D1DCRenderTarget> target;
    Art bend, branch;
    const D2D1_PIXEL_FORMAT format = D2D1::PixelFormat(
        DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED);

    ComPtr<ID2D1Bitmap> load(int id, Layer layer) {
        auto resource = FindResourceW(nullptr, MAKEINTRESOURCEW(id), RT_RCDATA);
        if (!resource) throw E_FAIL;
        auto bytes = static_cast<BYTE*>(LockResource(LoadResource(nullptr,resource)));
        if (!bytes) throw E_FAIL;
        ComPtr<IWICStream> stream;
        ComPtr<IWICBitmapDecoder> decoder;
        ComPtr<IWICBitmapFrameDecode> frame;
        ComPtr<IWICFormatConverter> converter;
        check(wic->CreateStream(&stream));
        check(stream->InitializeFromMemory(bytes, SizeofResource(nullptr,resource)));
        check(wic->CreateDecoderFromStream(stream.Get(),nullptr,WICDecodeMetadataCacheOnLoad,&decoder));
        check(decoder->GetFrame(0,&frame));
        check(wic->CreateFormatConverter(&converter));
        check(converter->Initialize(frame.Get(),GUID_WICPixelFormat32bppBGRA,
                                    WICBitmapDitherTypeNone,nullptr,0,WICBitmapPaletteTypeCustom));
        UINT w,h;
        check(converter->GetSize(&w,&h));
        if (!w || !h || w > 4096 || h > 4096) throw E_INVALIDARG;
        std::vector<Pixel> pixels(w*h);
        check(converter->CopyPixels(nullptr,w*4,w*h*4,reinterpret_cast<BYTE*>(pixels.data())));
        for (auto& p : pixels) p = decode(p,layer);
        ComPtr<ID2D1Bitmap> image;
        check(target->CreateBitmap(D2D1::SizeU(w,h),pixels.data(),w*4,
                                   D2D1::BitmapProperties(format,96,96),&image));
        return image;
    }

    // The target and its bitmaps live and die together: Direct2D may ask to recreate them.
    void create() {
        auto props = D2D1::RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_SOFTWARE,format,96,96);
        check(factory->CreateDCRenderTarget(&props,&target));
        RECT area{0,0,width,height};
        check(target->BindDC(buffer.dc,&area));
        bend = read(corner);
        branch = read(strip);
    }

    void release() {
        bend = {};
        branch = {};
        target.Reset();
    }

    Art read(const Piece& p) {
        const int id = p.resource;
        return {load(id,Layer::Base), load(id+1,Layer::Atlas), load(id+2,Layer::Glow),
                load(id+3,Layer::Contact), load(id+3,Layer::Wide)};
    }

    static D2D1_RECT_F bounds(Rect r) {
        return D2D1::RectF(float(r.x), float(r.y), float(r.x+r.w), float(r.y+r.h));
    }

    void background(const Piece& p, const Art& a, float strength) {
        auto padded = [&](int pad, int x, int y) {
            return bounds({p.left-pad+x,y-pad,p.width+2*pad,p.height+2*pad});
        };
        target->DrawBitmap(a.glow.Get(), padded(p.glowPad,0,0), strength);
        target->DrawBitmap(a.wide.Get(), padded(p.shadowPad,6,18), .2f);
        target->DrawBitmap(a.contact.Get(), padded(p.shadowPad,2,6), .4f);
    }

    void bulbs(const Piece& p, const Art& a, bool animate, double seconds, bool core) {
        for (const auto& b : p.bulbs) {
            float l = light(animate,seconds,b.family + (p.left ? 2 : 0));
            auto dst = bounds(spriteRect(p,b,core));
            auto src = bounds(core ? b.core : b.ember);
            target->DrawBitmap(a.atlas.Get(), &dst, core ? l*l : std::pow(l,.85f),
                               D2D1_BITMAP_INTERPOLATION_MODE_LINEAR, &src);
        }
    }

public:
    Renderer() {
        buffer.init();
        check(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,
                               IID_PPV_ARGS(wic.GetAddressOf())));
        check(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED,factory.GetAddressOf()));
        create();
    }

    // False means the frame is lost and the caller should draw again later.
    bool draw(bool animate, double seconds) {
        if (!target) create();
        target->BeginDraw();
        target->Clear(D2D1::ColorF(0.f,0.f,0.f,0.f));
        target->SetTransform(D2D1::Matrix3x2F::Scale(scale,scale));
        background(strip,branch,light(animate,seconds,2));
        background(corner,bend,light(animate,seconds,0));
        target->DrawBitmap(branch.base.Get(), bounds({strip.left,0,strip.width,strip.height}));
        target->DrawBitmap(bend.base.Get(), bounds({0,0,corner.width,corner.height}));
        for (bool core : {false,true}) {
            bulbs(strip,branch,animate,seconds,core);
            bulbs(corner,bend,animate,seconds,core);
        }
        const HRESULT hr = target->EndDraw();
        if (hr == D2DERR_RECREATE_TARGET) {
            release();
            return false;
        }
        check(hr);
        GdiFlush();
        return true;
    }

    std::span<const Pixel> pixels() const { return {buffer.pixels,std::size_t(width*height)}; }

    bool show(HWND window, POINT origin) {
        SIZE size{width,height};
        POINT zero{};
        BLENDFUNCTION blend{AC_SRC_OVER,0,255,AC_SRC_ALPHA};
        return UpdateLayeredWindow(window,nullptr,&origin,&size,buffer.dc,&zero,0,&blend,ULW_ALPHA) != 0;
    }

    // Offline Windows smoke test. Never creates a top-level window.
    bool test() {
        if (!draw(false,0)) return false;
        unsigned opaque = 0, translucent = 0, clear = 0;
        for (auto p : std::span(buffer.pixels,width*height)) {
            if (p.b > p.a || p.g > p.a || p.r > p.a) return false;
            if (!p.a) ++clear;
            else if (p.a == 255) ++opaque;
            else ++translucent;
        }
        if (clear < 1000 || opaque < 1000 || translucent < 1000) return false;
        std::vector<Pixel> saved(buffer.pixels,buffer.pixels+width*height);
        if (!draw(false,1)) return false;
        if (std::memcmp(saved.data(),buffer.pixels,saved.size()*sizeof(Pixel))) return false;
        if (!draw(true,2)) return false;
        return std::memcmp(saved.data(),buffer.pixels,saved.size()*sizeof(Pixel)) != 0;
    }
};
}

#include "win/art.hpp"
#include <stdexcept>
#include <string>

namespace glow {
namespace {
void check(HRESULT hr) { if (FAILED(hr)) throw std::runtime_error("WIC error "+std::to_string(hr)); }
}
ResourceArt::ResourceArt() {
    check(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(factory_.GetAddressOf())));
}
Image ResourceArt::load(int id) {
    using Microsoft::WRL::ComPtr;
    const HRSRC resource = FindResourceW(nullptr,MAKEINTRESOURCEW(id),RT_RCDATA);
    const HGLOBAL handle = resource ? LoadResource(nullptr,resource) : nullptr;
    auto bytes = handle ? static_cast<BYTE*>(LockResource(handle)) : nullptr;
    if (!bytes) throw std::runtime_error("no resource "+std::to_string(id));
    ComPtr<IWICStream> stream;
    ComPtr<IWICBitmapDecoder> decoder;
    ComPtr<IWICBitmapFrameDecode> frame;
    ComPtr<IWICFormatConverter> converter;
    check(factory_->CreateStream(&stream));
    check(stream->InitializeFromMemory(bytes,SizeofResource(nullptr,resource)));
    check(factory_->CreateDecoderFromStream(stream.Get(),nullptr,WICDecodeMetadataCacheOnLoad,&decoder));
    check(decoder->GetFrame(0,&frame));
    check(factory_->CreateFormatConverter(&converter));
    check(converter->Initialize(frame.Get(),GUID_WICPixelFormat32bppBGRA,WICBitmapDitherTypeNone,nullptr,0,WICBitmapPaletteTypeCustom));
    UINT w = 0, h = 0;
    check(converter->GetSize(&w,&h));
    if (!w || !h || w > 4096 || h > 4096) throw std::runtime_error("bad picture size");
    Image out{int(w),int(h)};
    check(converter->CopyPixels(nullptr,w*4,w*h*4,reinterpret_cast<BYTE*>(out.px.data())));
    return out;
}
}

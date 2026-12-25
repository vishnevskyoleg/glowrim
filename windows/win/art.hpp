#pragma once
#include "core/models.hpp"
#include <windows.h>
#include <wincodec.h>
#include <wrl/client.h>

namespace glow {
// PNG and JPEG from the resources of this EXE. Needs COM.
class ResourceArt : public ArtSource {
public:
    ResourceArt();
    Image load(int resource) override;
private:
    Microsoft::WRL::ComPtr<IWICImagingFactory> factory_;
};
}

#include "texture_upscale.h"

#include <cstring>

extern "C" __declspec(dllexport) int sacred_pack_upscale(const uint8_t* source, uint32_t width, uint32_t height,
                                                         unsigned scale, uint8_t* target) noexcept {
    if (!source || !target || width == 0 || height == 0 || width > 512 || height > 512 ||
        (scale != 2 && scale != 4)) {
        return 0;
    }
    try {
        const std::vector<uint8_t> pixels(source, source + size_t(width) * height * 4);
        const auto improved = sacred::texture_upscale(pixels, width, height, scale);
        std::memcpy(target, improved.data(), improved.size());
        return 1;
    } catch (...) {
        return 0;
    }
}

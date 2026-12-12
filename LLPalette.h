#ifndef LL_PALETTE_H
#define LL_PALETTE_H
#include <stdint.h>
#include <stddef.h>

// Process one small, gamma-encoded sRGB thumbnail per cover. A broad blur
// keeps the shape of the artwork, while the palette limits local contrast.
enum { LLPaletteSide = 48, LLPaletteBytes = 4 * LLPaletteSide * LLPaletteSide };

static inline void LLPaletteBlur(const uint8_t *src, uint8_t *dst, int step) {
    const int n = LLPaletteSide, radius = n / 6;
    const int stride = step == 4 ? n * 4 : 4;
    for (int row = 0; row < n; ++row) {
        for (int c = 0; c < 3; ++c) {
            const uint8_t *line = src + row * stride + c;
            int sum = 0, count = 0;
            for (int j = 0; j < radius; ++j) {
                sum += line[step * j];
                ++count;
            }
            for (int x = 0; x < n; ++x) {
                if (x + radius < n) {
                    sum += line[step * (x + radius)];
                    ++count;
                }
                if (x > radius) {
                    sum -= line[step * (x - radius - 1)];
                    --count;
                }
                dst[row * stride + step * x + c] = (uint8_t)((sum + count / 2) / count);
            }
        }
    }
}

static inline void LLPaletteRender(uint8_t rgba[LLPaletteBytes]) {
    double rgb[3] = {0}, neutral = 0, coverage = 0, total = 0;
    for (size_t i = 0; i < LLPaletteBytes; i += 4) {
        const uint8_t *p = rgba + i;
        if (p[3] < 200) continue;
        neutral += (p[0] + p[1] + p[2]) / 3.0;
        coverage++;
        int hi = p[0], lo = p[0];
        for (int c = 1; c < 3; ++c) {
            if (p[c] > hi) hi = p[c];
            if (p[c] < lo) lo = p[c];
        }
        if (hi < 40 || hi > 235 || hi - lo < 20) continue;
        double weight = (hi - lo) / (double)hi;
        total += weight;
        for (int c = 0; c < 3; ++c) rgb[c] += weight * p[c];
    }
    // A tiny colored logo on a grayscale sleeve should not tint the screen.
    double gray = 36 + (coverage ? 0.22 * neutral / coverage : 0);
    double blend = total / (0.045 * LLPaletteSide * LLPaletteSide);
    if (blend > 1) blend = 1;
    for (int c = 0; c < 3; ++c)
        rgb[c] = gray * (1 - blend) + (total ? blend * rgb[c] / total : 0);
    double light = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2];
    double scale = light > 100 ? 100 / light : 1;
    uint8_t scratch[LLPaletteBytes];
    for (int pass = 0; pass < 3; ++pass) {
        LLPaletteBlur(rgba, scratch, 4);
        LLPaletteBlur(scratch, rgba, 4 * LLPaletteSide);
    }
    for (size_t i = 0; i < LLPaletteBytes; i += 4) {
        for (int c = 0; c < 3; ++c) {
            double tone = scale * rgb[c] * 0.84 + rgba[i+c] * 0.16;
            rgba[i+c] = (uint8_t)(tone + 0.5);
        }
        rgba[i+3] = 255;
    }
}
#endif

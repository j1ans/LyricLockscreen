#ifndef LL_BACKDROP_CHECK_H
#define LL_BACKDROP_CHECK_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// RGBA8 pixels sampled from the finished background before compositing it.
static inline bool LLBackdropIsUsable(const uint8_t *rgba, size_t count) {
    if (!rgba || count == 0) return false;
    size_t visible = 0, invalid = 0;
    for (size_t i=0; i<count; i++) {
        const uint8_t *p = rgba+i*4;
        if (p[3]<200) continue;
        ++visible;
        if ((p[0]>235 && p[1]<20 && p[2]>235) ||
            (p[0]<6 && p[1]<6 && p[2]<6) ||
            (p[0]>248 && p[1]>248 && p[2]>248)) ++invalid;
    }
    return visible*10 >= count*9 && invalid*10 < visible*9;
}
#endif

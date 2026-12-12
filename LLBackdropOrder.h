#ifndef LL_BACKDROP_ORDER_H
#define LL_BACKDROP_ORDER_H
#include <stddef.h>

// Positions in the cover sheet, excluding our own view. A missing anchor
// is represented by count. Avoid placing an opaque view over controls even
// if the wallpaper, date and media area temporarily share a single parent.
static inline size_t LLBackdropSlot(size_t count, size_t wallpaper, size_t clock, size_t controls) {
    size_t firstControl = clock < controls ? clock : controls;
    if (firstControl >= count) return wallpaper < count ? wallpaper + 1 : 0;
    if (clock >= count && wallpaper < firstControl) return wallpaper + 1;
    if (clock >= count && wallpaper >= count) return 0;
    return firstControl;
}
#endif

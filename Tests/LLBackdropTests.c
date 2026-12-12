#include "../LLBackdropCheck.h"
#include "../LLBackdropOrder.h"
#include "../LLPalette.h"
#include <assert.h>
#include <stdio.h>
static void testPalette(void) {
    uint8_t image[LLPaletteBytes];
    for (int v = 0; v <= 255; v += 255) {
        for (int i=0; i < LLPaletteBytes; i+=4) {
            image[i] = image[i+1] = image[i+2] = v;
            image[i+3] = 255;
        }
        LLPaletteRender(image);
        for (int i=0; i < LLPaletteBytes; i+=4) {
            assert(image[i] == image[i+1] && image[i+1] == image[i+2]);
            assert(image[i] >= 28 && image[i] <= 120 && image[i+3] == 255);
        }
    }
    // A purple cover with black and white borders should stay purple across
    // the full width, without reproducing either extreme behind the text.
    for (int i = 0; i < LLPaletteBytes; i += 4) {
        int x = (i / 4) % LLPaletteSide;
        int shade = x < 12 ? 0 : 255;
        int border = x < 12 || x >= 36;
        image[i] = border ? shade : 69;
        image[i+1] = border ? shade : 58;
        image[i+2] = border ? shade : 112;
        image[i+3] = 255;
    }
    LLPaletteRender(image);
    assert(LLBackdropIsUsable(image,LLPaletteBytes/4));
    assert(image[0] < image[(LLPaletteSide-1)*4]);
    for (int i=0; i < LLPaletteBytes; i+=4) {
        assert(image[i+2] > image[i] && image[i] > image[i+1]);
        assert(image[i+1] >= 48 && image[i+1] <= 90 && image[i+2] <= 135);
    }
}

static void testOrder(void) {
    assert(LLBackdropSlot(6,0,3,5) == 3);
    assert(LLBackdropSlot(6,0,5,2) == 2);
    assert(LLBackdropSlot(6,1,1,1) == 1);
    assert(LLBackdropSlot(6,0,SIZE_MAX,4) == 1);
    assert(LLBackdropSlot(6,SIZE_MAX,SIZE_MAX,4) == 0);
    assert(LLBackdropSlot(6,0,3,SIZE_MAX) == 3);
    // Include detached, reordered and shared anchors during widget changes.
    for (size_t count=0;count<=12;++count)
        for (size_t bg=0;bg<=count;++bg)
            for (size_t date=0;date<=count;++date)
                for (size_t media=0;media<=count;++media) {
                    size_t slot = LLBackdropSlot(count,bg,date,media);
                    assert(slot <= date && slot <= media && slot <= count);
                    if (bg < date && bg < media) assert(slot > bg);
                }
}

int main(void) {
    testOrder();
    testPalette();
    const uint8_t pink[]={255,0,255,255}, black[]={0,0,0,255}, white[]={255,255,255,255};
    const uint8_t sky[]={114,128,184,255,173,105,156,255,201,148,139,255};
    const uint8_t red[]={215,41,12,255}, clear[]={0,0,0,0};
    assert(!LLBackdropIsUsable(NULL,1));
    assert(!LLBackdropIsUsable(sky,0));
    assert(!LLBackdropIsUsable(pink,1));
    assert(!LLBackdropIsUsable(black,1));
    assert(!LLBackdropIsUsable(white,1));
    assert(!LLBackdropIsUsable(clear,1));
    assert(LLBackdropIsUsable(sky,3));
    assert(LLBackdropIsUsable(red,1));
    puts("LLBackdrop tests passed");
}

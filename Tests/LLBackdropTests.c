#include "../LLBackdropCheck.h"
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

int main(void) {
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

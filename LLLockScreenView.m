#import "LLLockScreenView.h"
#import "LLPalette.h"
#import "LLBackdropCheck.h"
#import <QuartzCore/QuartzCore.h>
#import <os/log.h>

@interface LLMusicBackdrop : NSObject
+ (void)renderImage:(UIImage *)image completion:(void (^)(UIImage *))completion;
@end

static BOOL LLValidateBackdrop(UIImage *image) {
    CGImageRef cg = image.CGImage;
    if (!cg || CGImageGetWidth(cg)<32 || CGImageGetHeight(cg)<32) return NO;
    uint8_t pixels[8*8*4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(pixels,8,8,8,32,space,
                                                kCGBitmapByteOrder32Big|kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return NO;
    CGContextSetInterpolationQuality(context,kCGInterpolationLow);
    CGContextDrawImage(context,CGRectMake(0,0,8,8),cg);
    CGContextRelease(context);
    return LLBackdropIsUsable(pixels,64);
}

void LLPrepareMusicBackground(UIImage *artwork, void (^complete)(NSData *)) {
    [LLMusicBackdrop renderImage:artwork completion:^(UIImage *image) {
        NSData *data = LLValidateBackdrop(image) ? UIImageJPEGRepresentation(image,0.92) : nil;
        if (!data.length || data.length > 256 * 1024) {
            os_log(OS_LOG_DEFAULT,"LyricLockscreen using cover colors");
            complete(nil);
            return;
        }
        os_log(OS_LOG_DEFAULT,"LyricLockscreen validated MediaCoreUI album backdrop");
        complete(data);
    }];
}

static UIImage *LLPaletteImage(CGImageRef cg) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = CGBitmapContextCreate(NULL, LLPaletteSide, LLPaletteSide, 8, 4*LLPaletteSide,
                                                space, kCGBitmapByteOrder32Big|kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!bitmap) return nil;
    CGContextSetInterpolationQuality(bitmap,kCGInterpolationHigh);
    CGContextDrawImage(bitmap,CGRectMake(0,0,LLPaletteSide,LLPaletteSide),cg);
    LLPaletteRender(CGBitmapContextGetData(bitmap));
    CGImageRef result = CGBitmapContextCreateImage(bitmap);
    CGContextRelease(bitmap);
    if (!result) return nil;
    UIImage *image = [UIImage imageWithCGImage:result];
    CGImageRelease(result);
    return image;
}

@implementation LLArtworkBackdrop {
    UIImageView *_imageView;
    UIImage *_artwork;
    UIImage *_musicBackground;
    CAGradientLayer *_shade;
    dispatch_queue_t _queue;
    NSUInteger _generation;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = YES;
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor colorWithWhite:0.1 alpha:1];
        _queue = dispatch_queue_create("com.rick.lyriclockscreen.artwork", DISPATCH_QUEUE_SERIAL);
        _imageView = [[UIImageView alloc] initWithFrame:self.bounds];
        _imageView.contentMode = UIViewContentModeScaleAspectFill;
        _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _imageView.clipsToBounds = YES;
        [self addSubview:_imageView];

        // Same vertical shading as MusicLyricsBackgroundView. It covers the
        // full surface, including behind the clock and the media platter.
        _shade = [CAGradientLayer layer];
        _shade.startPoint = CGPointMake(0.5,0.5);
        _shade.endPoint = CGPointMake(0.5,1);
        _shade.colors = @[(__bridge id)UIColor.clearColor.CGColor,
                          (__bridge id)[UIColor colorWithWhite:0 alpha:0.4].CGColor];
        _shade.frame = self.bounds;
        [self.layer addSublayer:_shade];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shade.frame = self.bounds;
    [CATransaction commit];
}

- (void)setArtwork:(UIImage *)artwork musicBackground:(UIImage *)background {
    if (_artwork == artwork && _musicBackground == background) return;
    _artwork = artwork;
    _musicBackground = background;
    NSUInteger generation = ++_generation;
    if (background.CGImage) {
        [self displayImage:background];
        return;
    }
    if (!artwork.CGImage) {
        _imageView.image = nil;
        return;
    }
    dispatch_async(_queue, ^{
        UIImage *result = LLPaletteImage(artwork.CGImage);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self->_generation || !result) return;
            [self displayImage:result];
        });
    });
}

- (void)displayImage:(UIImage *)result {
    if (!_imageView.image || UIAccessibilityIsReduceMotionEnabled()) {
        _imageView.image = result;
        return;
    }
    [UIView transitionWithView:_imageView duration:0.26
                       options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionBeginFromCurrentState
                    animations:^{ self->_imageView.image = result; } completion:nil];
}
@end

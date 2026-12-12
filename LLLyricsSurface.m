#import "LLLyricsSurface.h"
#import "LLSyncedLyricsView.h"
#import <QuartzCore/QuartzCore.h>
#import <os/log.h>

// Only the outside clip follows every change in the media platter. Keep the
// compact layout stable through in-between heights, with hysteresis on growth.
static CGFloat LLFitCompactHeight(CGFloat height, CGFloat old) {
    const CGFloat tiers[] = {32,48,72,96,128,160};
    CGFloat best = tiers[0];
    for (NSUInteger i=1; i<sizeof(tiers)/sizeof(tiers[0]); ++i) {
        CGFloat step = tiers[i];
        CGFloat margin = old > 0 && old < step ? 5 : 0;
        if (height < step + margin) break;
        best = step;
    }
    return MIN(height,best);
}

@implementation LLLyricsSurface {
    LLSyncedLyricsView *_full;
    LLSyncedLyricsView *_single;
    LLSyncedLyricsView *_visible;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.clipsToBounds = YES;
    for (NSString *name in @[NSProcessInfoThermalStateDidChangeNotification,NSProcessInfoPowerStateDidChangeNotification,
                             UIAccessibilityReduceTransparencyStatusDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(energyChanged:) name:name object:nil];
    }
    return self;
}

- (void)energyChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(),^{
        [self->_visible energyChanged];
    });
}

- (void)reset {
    [self suspend];
    [_full reset];
    [_single reset];
}

- (void)suspend {
    [_visible suspend];
    _visible = nil;
    [self.layer removeAnimationForKey:@"ll.fold"];
}

- (void)presentLyrics:(LLAppleLyrics *)lyrics track:(LLTrack *)track
                frame:(CGRect)frame dimmed:(BOOL)dimmed compact:(BOOL)compact {
    if (_visible == _single && _single && frame.size.height < 194) compact = YES;
    if (compact && !_single) {
        _single = [LLSyncedLyricsView new];
        _single.alpha = 0;
        [self addSubview:_single];
    }
    if (!compact && !_full) {
        _full = [LLSyncedLyricsView new];
        _full.alpha = 0;
        [self addSubview:_full];
    }
    LLSyncedLyricsView *incoming = compact ? _single : _full;
    LLSyncedLyricsView *other = compact ? _full : _single;
    BOOL changed = _visible != incoming;
    BOOL animate = changed && _visible && !dimmed && self.window && !UIAccessibilityIsReduceMotionEnabled();
    if (changed) {
        [_visible suspend];
        _visible = incoming;
    }

    BOOL resized = !CGRectEqualToRect(frame,self.frame);
    CGFloat y = (self.layer.presentationLayer ?: self.layer).position.y;
    if (resized) self.frame = frame;
    if (changed || resized) {
        CGFloat h = compact ? LLFitCompactHeight(frame.size.height,changed ? 0 : incoming.bounds.size.height) : frame.size.height;
        CGRect bounds = CGRectMake(0,0,frame.size.width,h);
        if (!CGRectEqualToRect(incoming.bounds,bounds)) incoming.bounds = bounds;
        CGPoint middle = CGPointMake(frame.size.width * 0.5,frame.size.height * 0.5);
        incoming.center = middle;
        other.center = middle;
    }
    [incoming presentLyrics:lyrics track:track dimmed:dimmed compact:compact];

    if (changed) {
        [self bringSubviewToFront:incoming];
        void (^transition)(void) = ^{
            other.alpha = 0;
            incoming.alpha = 1;
        };
        if (animate) {
            [UIView animateWithDuration:0.24 delay:0 options:UIViewAnimationOptionBeginFromCurrentState |
                   UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction
                   animations:transition completion:nil];
        } else [UIView performWithoutAnimation:transition];
    }
    if (animate && resized && fabs(y-self.center.y)>12) {
        // The system may continue moving the platter while the fold is in flight.
        CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"position.y"];
        move.additive = YES;
        move.fromValue = @(y-self.center.y);
        move.toValue = @0;
        move.duration = 0.32;
        move.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.layer addAnimation:move forKey:@"ll.fold"];
    }
#if LL_ANIMATION_DIAGNOSTICS
    if (changed) os_log(OS_LOG_DEFAULT,"LyricLockscreen compact=%{public}d height=%{public}.1f",compact,frame.size.height);
#endif
}
@end

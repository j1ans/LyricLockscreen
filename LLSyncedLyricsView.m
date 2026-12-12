#import "LLSyncedLyricsView.h"
#import "LLAppleLyrics.h"
#import "LLNowPlaying.h"
#import "LLMotion.h"
#import "LLLineLayout.h"
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>
#import <os/log.h>
#import <math.h>

static UILabel *LLLabel(NSString *text, UIFont *font, CGFloat opacity) {
    UILabel *label = [UILabel new];
    label.font = font;
    label.textColor = [UIColor colorWithWhite:1 alpha:opacity];
    label.text = text;
    label.numberOfLines = 0;
    label.userInteractionEnabled = NO;
    label.backgroundColor = UIColor.clearColor;
    return label;
}

// Music's line-change spring is driven by the gap after the previous
// vocalist finishes. This is independent of the distance between row centers.
static CASpringAnimation *LLSpring(NSString *property, BOOL timed, double gap) {
    CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:property];
    spring.mass = 1;
    spring.stiffness = 100;
    spring.damping = 18;
    if (timed) {
        double t = MIN(1,MAX(0,(gap-0.2)/0.55));
        double w = 2*M_PI/(0.48+0.27*t);
        spring.stiffness = w*w;
        spring.damping = 2*(0.90-0.12*t)*w;
    }
    return spring;
}

// Read the system settling time once per 10 ms gap bucket, on the main thread.
static double LLSettlingDuration(BOOL timed, double gap) {
    static double cache[57];
    int slot = timed ? 1+(int)llround(MIN(0.55,MAX(0,gap-0.2))*100) : 0;
    if (cache[slot] == 0) cache[slot] = LLSpring(@"position.y",timed,0.2+0.01*(slot-1)).settlingDuration;
    return cache[slot];
}

static BOOL LLConserveEnergy(void) {
    NSProcessInfo *info = NSProcessInfo.processInfo;
    return info.lowPowerModeEnabled || info.thermalState>=NSProcessInfoThermalStateFair;
}

// The opaque part of the mask ends at the sung text, with a soft leading
// edge. Only the brighter copy is masked. Both sets of glyphs are UILabels.
@interface LLWordHighlight : UIView
- (instancetype)initWithText:(NSString *)text font:(UIFont *)font frame:(CGRect)frame
                       range:(NSRange)range words:(NSArray<LLTimedWord *> *)words;
- (void)alignTo:(NSTimeInterval)time rate:(double)rate;
- (void)stop;
@end

@implementation LLWordHighlight {
    NSArray<NSNumber *> *_times;
    NSArray<NSNumber *> *_widths;
    CAGradientLayer *_front;
    UIView *_bright, *_base;
    NSMutableArray<NSNumber *> *_lifts;
}

- (instancetype)initWithText:(NSString *)text font:(UIFont *)font frame:(CGRect)frame
                       range:(NSRange)range words:(NSArray<LLTimedWord *> *)words {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    NSAttributedString *attributed = [[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName:font}];
    CTLineRef layout = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)attributed);
    if (!layout) return nil;
    NSMutableArray *times = [NSMutableArray array], *widths = [NSMutableArray array];
    NSMutableArray<NSNumber *> *breaks = [NSMutableArray array];
    _lifts = [NSMutableArray array];
    for (LLTimedWord *word in words) {
        NSRange part = NSIntersectionRange(range, word.range);
        if (!part.length || !word.range.length) continue;
        CGFloat x = CTLineGetOffsetForStringIndex(layout, part.location-range.location, NULL);
        CGFloat right = CTLineGetOffsetForStringIndex(layout, NSMaxRange(part)-range.location, NULL);
        if (!isfinite(x) || !isfinite(right) || right <= x) continue;
        double perUnit = (word.end-word.start)/word.range.length;
        double start = word.start + (part.location-word.range.location)*perUnit;
        double end = start + part.length*perUnit;
        if (!times.count || start > [times.lastObject doubleValue]) {
            [times addObject:@(start)];
            [widths addObject:@(MAX(x,[widths.lastObject doubleValue]))];
        }
        if (end <= [times.lastObject doubleValue]) continue;
        [times addObject:@(end)];
        [widths addObject:@(MAX(right,[widths.lastObject doubleValue]))];
        [breaks addObject:@(breaks.count ? part.location-range.location : 0)];
        [_lifts addObject:@(start)];
    }
    if (times.count < 2 || !breaks.count) { CFRelease(layout); return nil; }
    CGFloat fullWidth = MIN(frame.size.width,ceil(CTLineGetTypographicBounds(layout,NULL,NULL,NULL))+1);
    CGFloat feather = MIN(30,fullWidth);
    widths[0] = @(-feather/2);
    widths[widths.count-1] = @(MAX(fullWidth,[widths.lastObject doubleValue])+feather/2);
    _times = [times copy];
    _widths = [widths copy];

    _base = [[UIView alloc] initWithFrame:self.bounds];
    _bright = [[UIView alloc] initWithFrame:self.bounds];
    [self addSubview:_base];
    [self addSubview:_bright];
    // A line with very dense timing or connected letterforms stays a single
    // shaped run. Its sweep still follows every timestamp.
    if (LLConserveEnergy() || breaks.count>16 || [text rangeOfCharacterFromSet:
        [NSCharacterSet characterSetWithRange:NSMakeRange(0x0590,0x0A00-0x0590)]].location != NSNotFound) {
        breaks = [NSMutableArray arrayWithObject:@0];
        _lifts = [NSMutableArray arrayWithObject:_lifts.firstObject];
    }
    for (NSUInteger i=0; i<breaks.count; ++i) {
        NSUInteger offset = breaks[i].unsignedIntegerValue;
        NSUInteger until = i+1<breaks.count ? breaks[i+1].unsignedIntegerValue : text.length;
        NSString *fragment = [text substringWithRange:NSMakeRange(offset,until-offset)];
        CGFloat x = CTLineGetOffsetForStringIndex(layout,offset,NULL);
        CGFloat trailing = CTLineGetOffsetForStringIndex(layout,until,NULL);
        for (UIView *group in @[_base,_bright]) {
            UILabel *glyph = LLLabel(fragment,font,group == _base ? 0.56 : 1);
            glyph.frame = CGRectMake(x,0,MAX(font.pointSize,trailing-x)+font.pointSize*0.5,frame.size.height);
            glyph.textAlignment = NSTextAlignmentLeft;
            glyph.numberOfLines = 1;
            [group addSubview:glyph];
        }
    }
    CFRelease(layout);

    _front = [CAGradientLayer layer];
    _front.anchorPoint = CGPointMake(1-feather*0.5/(frame.size.width+2*feather),0.5);
    _front.bounds = CGRectMake(0,0,frame.size.width+2*feather,frame.size.height+8);
    _front.position = CGPointMake(0,frame.size.height*0.5);
    _front.startPoint = CGPointMake(0,0.5);
    _front.endPoint = CGPointMake(1,0.5);
    id solid = (__bridge id)UIColor.whiteColor.CGColor;
    _front.colors = @[solid,solid,(__bridge id)UIColor.clearColor.CGColor];
    _front.locations = @[@0,@(1-feather/CGRectGetWidth(_front.bounds)),@1];
    _bright.layer.mask = _front;
    return self;
}

- (void)stop {
    [_front removeAnimationForKey:@"ll.word"];
    for (UIView *group in @[_base,_bright])
        for (UIView *glyph in group.subviews) [glyph.layer removeAnimationForKey:@"ll.lift"];
    self.hidden = YES;
}

- (void)alignTo:(NSTimeInterval)time rate:(double)rate {
    self.hidden = NO;
    CFTimeInterval now = CACurrentMediaTime();
    [_front removeAnimationForKey:@"ll.word"];
    double start = _times.firstObject.doubleValue, end = _times.lastObject.doubleValue;
    double offset = _widths.lastObject.doubleValue;
    if (rate <= 0 || time >= end) {
        for (NSUInteger i=1; i<_times.count; ++i) {
            double b = _times[i].doubleValue;
            if (time >= b) continue;
            double a = _times[i-1].doubleValue;
            double f = MAX(0,(time-a)/(b-a));
            offset = _widths[i-1].doubleValue*(1-f) + _widths[i].doubleValue*f;
            break;
        }
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _front.position = CGPointMake(offset,_front.position.y);
    if (rate>0 && time<end) {
        CAKeyframeAnimation *sweep = [CAKeyframeAnimation animationWithKeyPath:@"position.x"];
        NSMutableArray *keys = [NSMutableArray arrayWithCapacity:_times.count];
        for (NSNumber *stamp in _times) [keys addObject:@((stamp.doubleValue-start)/(end-start))];
        sweep.keyTimes = keys;
        sweep.values = _widths;
        sweep.calculationMode = kCAAnimationLinear;
        sweep.duration = (end-start)/rate;
        sweep.beginTime = [_front convertTime:now fromLayer:nil] + (start-time)/rate;
        sweep.fillMode = kCAFillModeBackwards;
        [_front addAnimation:sweep forKey:@"ll.word"];
    }
    // One spring per syllable, shared by both copies. A late wake starts at
    // the correct phase, with no replay of lifts from the beginning of the line.
    CASpringAnimation *lift = [CASpringAnimation animationWithKeyPath:@"transform.translation.y"];
    lift.mass = 1;
    lift.stiffness = 14;
    lift.damping = 7;
    lift.fromValue = @0;
    lift.toValue = @(-2);
    lift.duration = lift.settlingDuration;
    lift.fillMode = kCAFillModeBackwards;
    for (UIView *group in @[_base,_bright]) {
        NSUInteger i = 0;
        for (UIView *glyph in group.subviews) {
            NSTimeInterval delta = _lifts[i++].doubleValue-time;
            [glyph.layer removeAnimationForKey:@"ll.lift"];
            glyph.transform = CGAffineTransformMakeTranslation(0,rate<=0 && delta>0 ? 0 : -2);
            if (rate>0 && delta/rate > -lift.duration) {
                lift.beginTime = [glyph.layer convertTime:now fromLayer:nil]+delta/rate;
                [glyph.layer addAnimation:lift forKey:@"ll.lift"];
            }
        }
    }
    [CATransaction commit];
}
@end

@interface LLTextRow : UIView
- (instancetype)initWithLine:(LLLyricLine *)line width:(CGFloat)width compactHeight:(CGFloat)limit;
- (void)focus:(BOOL)focused time:(NSTimeInterval)time rate:(double)rate
       motion:(BOOL)motion duration:(NSTimeInterval)duration;
@end

@implementation LLTextRow {
    LLLyricLine *_line;
    NSMutableArray<UILabel *> *_labels;
    NSMutableArray<NSValue *> *_ranges;
    NSMutableArray<LLWordHighlight *> *_highlights;
    BOOL _focused, _prepared, _compact;
    UIFont *_leadFont;
    NSMutableDictionary<NSValue *, UIFont *> *_displayFonts;
}

- (instancetype)initWithLine:(LLLyricLine *)line width:(CGFloat)width compactHeight:(CGFloat)limit {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.userInteractionEnabled = NO;
    _line = line;
    _compact = limit>0;
    _labels = [NSMutableArray array];
    _ranges = [NSMutableArray array];
    _highlights = [NSMutableArray array];
    CGFloat size = MIN(32, MAX(23, width * 0.084));
    NSUInteger maxLines = 0;
    if (limit > 0) {
        size = MIN(26, MAX(16, MIN(size, limit * 0.46)));
        maxLines = MAX(1, MIN(4,(NSUInteger)floor((limit-4)/22)));
    }
    UIFont *font = LLFittedFont(line.text,width,size,limit ? 15 : size * 0.9,maxLines);
    NSArray<NSValue *> *ranges = LLLineRanges(line.text,width,font);
    CGFloat lineHeight = ceil(font.lineHeight)+1;
    if (limit && lineHeight*ranges.count > limit-3) {
        font = LLFittedFont(line.text,width,MIN(size,19),15,MAX(1,(NSUInteger)floor((limit-3)/23)));
        ranges = LLLineRanges(line.text,width,font);
        lineHeight = ceil(font.lineHeight)+1;
    }
    _leadFont = font;
    size = font.pointSize;
    CGFloat y = 0;
    for (NSValue *value in ranges) {
        NSRange range = value.rangeValue;
        if (limit && y+lineHeight>limit-2 && y>0) {
            // Exceptionally long cues still leave a readable line in a tiny space.
            UILabel *last = _labels.lastObject;
            last.text = [line.text substringFromIndex:_ranges.lastObject.rangeValue.location];
            last.lineBreakMode = NSLineBreakByTruncatingTail;
            _line = nil;
            break;
        }
        UILabel *label = LLLabel([line.text substringWithRange:range],font,1);
        label.numberOfLines = 1;
        label.frame = CGRectMake(0,y,width,ceil(font.lineHeight)+1);
        [self addSubview:label];
        [_labels addObject:label];
        [_ranges addObject:[NSValue valueWithRange:range]];
        y = CGRectGetMaxY(label.frame);
    }

    for (NSUInteger i=0;i<2;i++) {
        if (limit && !i) continue;
        NSString *text = i ? line.caption : line.vocals;
        if (!text.length || (!limit && i && [text isEqualToString:line.vocals])) continue;
        UIFont *small = [UIFont systemFontOfSize:MAX(13,size*(i ? 0.59 : 0.70))
                                           weight:i ? UIFontWeightSemibold : UIFontWeightMedium];
        UILabel *label = LLLabel(text,small,i ? 0.78 : 0.87);
        CGFloat height = ceil([label sizeThatFits:CGSizeMake(width,CGFLOAT_MAX)].height);
        if (limit && y+5+height>limit-2) continue;
        label.frame = CGRectMake(0,y+5,width,height);
        [self addSubview:label];
        y = CGRectGetMaxY(label.frame);
    }
    self.bounds = CGRectMake(0,0,width,MAX(1,y));
    self.alpha = 0.26;
    _displayFonts = [NSMutableDictionary new];
    for (UILabel *label in self.subviews) {
        _displayFonts[[NSValue valueWithNonretainedObject:label]] = label.font;
    }
    [self styleInactive:YES];
    if (!_compact) self.transform = CGAffineTransformMakeScale(0.98,0.98);
    return self;
}

// Soften only the glyphs. Never put a tinted material over empty space.
// NSShadow is part of the label's cached attributed text, not a live blur
// over the wallpaper or over the whole scrolling layer.
- (void)styleInactive:(BOOL)inactive {
    BOOL soft = inactive && !_compact && !LLConserveEnergy() && !UIAccessibilityIsReduceTransparencyEnabled();
    NSShadow *shadow = nil;
    if (soft) {
        shadow = [NSShadow new];
        shadow.shadowColor = [UIColor colorWithWhite:1 alpha:0.20];
        shadow.shadowBlurRadius = 2.6;
        shadow.shadowOffset = CGSizeZero;
    }
    for (UIView *child in self.subviews) {
        if (![child isKindOfClass:UILabel.class]) continue;
        UILabel *label = (UILabel *)child;
        // Line breaks and all timed offsets always use the original active font.
        // Change the visible weight only, including while preparing the next row.
        UIFont *active = _displayFonts[[NSValue valueWithNonretainedObject:label]];
        if (!active) continue;
        UIFontWeight weight = [_labels containsObject:label] ? UIFontWeightMedium : UIFontWeightRegular;
        UIFont *display = inactive ? [UIFont systemFontOfSize:active.pointSize weight:weight] : active;
        NSMutableDictionary *style = [@{NSFontAttributeName:display,
                                        NSForegroundColorAttributeName:label.textColor} mutableCopy];
        if (shadow) style[NSShadowAttributeName] = shadow;
        label.attributedText = [[NSAttributedString alloc] initWithString:label.text ?: @"" attributes:style];
    }
}

- (void)prepareHighlight {
    if (_prepared || _line.words.count<2) return;
    _prepared = YES;
    [_labels enumerateObjectsUsingBlock:^(UILabel *label, NSUInteger idx, BOOL *stop) {
        LLWordHighlight *overlay = [[LLWordHighlight alloc] initWithText:label.text font:self->_leadFont
            frame:label.frame range:self->_ranges[idx].rangeValue words:self->_line.words];
        if (!overlay) return;
        overlay.hidden = YES;
        overlay.tag = idx+1;
        [self addSubview:overlay];
        [self->_highlights addObject:overlay];
    }];
}

- (void)focus:(BOOL)focused time:(NSTimeInterval)time rate:(double)rate
       motion:(BOOL)motion duration:(NSTimeInterval)duration {
    BOOL changed = _focused != focused;
    if (changed) {
        _focused = focused;
        [self styleInactive:!focused];
        CALayer *layer = self.layer;
        CALayer *shown = layer.presentationLayer ?: layer;
        CGFloat before = shown.opacity;
        CGFloat scale = shown.transform.m11;
        [layer removeAnimationForKey:@"ll.focus"];
        [layer removeAnimationForKey:@"ll.emphasis"];
        self.alpha = focused ? 1 : 0.26;
        if (!_compact) self.transform = CGAffineTransformMakeScale(focused ? 1 : 0.98,focused ? 1 : 0.98);
        if (duration > 0) {
            if (!_compact) {
                CASpringAnimation *grow = LLSpring(@"transform.scale",NO,0);
                grow.fromValue = @(scale);
                grow.toValue = @(focused ? 1 : 0.98);
                grow.duration = grow.settlingDuration;
                [layer addAnimation:grow forKey:@"ll.emphasis"];
            }
            CABasicAnimation *fade;
            if (_line.words.count>1) {
                CASpringAnimation *spring = LLSpring(@"opacity",NO,0);
                spring.duration = spring.settlingDuration;
                fade = spring;
            } else {
                fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
                fade.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.33 :0 :0.2 :0.1];
                fade.duration = 0.12;
            }
            fade.fromValue = @(before);
            fade.toValue = @(self.alpha);
            [layer addAnimation:fade forKey:@"ll.focus"];
        }
    }
    BOOL highlight = focused && motion && _line.words.count > 1;
    if (!highlight) {
        for (LLWordHighlight *view in _highlights) [view stop];
        for (UILabel *label in _labels) label.alpha = 1;
        return;
    }
    [self prepareHighlight];
    for (LLWordHighlight *view in _highlights) {
        _labels[view.tag-1].alpha = 0;
        [view alignTo:time + 0.1 rate:rate];
    }
}
@end

@implementation LLSyncedLyricsView {
    LLTrack *_track;
    LLAppleLyrics *_lyrics;
    NSData *_cues, *_durations;
    NSMutableDictionary<NSNumber *,LLTextRow *> *_rows;
    UIView *_strip;
    CAGradientLayer *_edges;
    NSTimer *_next;
    NSUInteger _index, _center;
    BOOL _running, _active, _dimmed, _compact;
    CGSize _size;
#if LL_ANIMATION_DIAGNOSTICS
    unsigned _samples;
#endif
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.clipsToBounds = YES;
    _center = _index = NSNotFound;
    _rows = [NSMutableDictionary new];
    _strip = [UIView new];
    _strip.userInteractionEnabled = NO;
    [self addSubview:_strip];
    _edges = [CAGradientLayer layer];
    id clear = (__bridge id)UIColor.clearColor.CGColor, opaque = (__bridge id)UIColor.blackColor.CGColor;
    id soft = (__bridge id)[UIColor colorWithWhite:0 alpha:0.13].CGColor;
    id inner = (__bridge id)[UIColor colorWithWhite:0 alpha:0.83].CGColor;
    _edges.colors = @[clear,soft,inner,opaque,opaque,inner,soft,clear];
    _edges.locations = @[@0,@0.035,@0.105,@0.175,@0.825,@0.895,@0.965,@1];
    self.layer.mask = _edges;
    return self;
}

- (void)dealloc {
    [_next invalidate];
}

- (void)energyChanged {
    if (!_running) return;
    [self dropRows];
    [self synchronize:NO];
}

- (void)dropRows {
    for (LLTextRow *row in _rows.allValues) [row removeFromSuperview];
    [_rows removeAllObjects];
    _center = _index = NSNotFound;
}

- (void)reset {
    [self suspend];
    [self dropRows];
    _lyrics = nil;
    _track = nil;
    _cues = _durations = nil;
}

- (void)suspend {
    _running = NO;
    [_next invalidate];
    _next = nil;
    // Leave the current appearance intact for the short fold crossfade.
    // Animations have finite durations and no display link keeps ticking.
}

- (void)presentLyrics:(LLAppleLyrics *)lyrics track:(LLTrack *)track dimmed:(BOOL)dimmed compact:(BOOL)compact {
    if (!lyrics.lines.count || !track) { [self reset]; return; }
    BOOL documentChanged = _lyrics != lyrics;
    BOOL compactChanged = _compact != compact;
    if (compactChanged) {
        _compact = compact;
        self.layer.mask = compact ? nil : _edges;
        [self dropRows];
    }
    NSDate *now = [NSDate date];
    BOOL clockChanged = !_track || _track.rate != track.rate ||
        (_track != track && fabs([track timeAtDate:now] - [_track timeAtDate:now]) > 0.075);
    BOOL resume = !_running || _dimmed != dimmed;
#if LL_ANIMATION_DIAGNOSTICS
    if (resume) _samples = 0;
#endif
    _track = track;
    _dimmed = dimmed;
    _running = YES;
    if (documentChanged) {
        [self dropRows];
        _lyrics = lyrics;
        NSMutableData *storage = [NSMutableData dataWithLength:sizeof(LLTimelineCue) * lyrics.lines.count];
        LLTimelineCue *cues = storage.mutableBytes;
        [lyrics.lines enumerateObjectsUsingBlock:^(LLLyricLine *line, NSUInteger idx, BOOL *stop) {
            cues[idx] = (LLTimelineCue){line.start,line.end};
        }];
        _cues = storage;
        NSMutableData *durations = [NSMutableData dataWithLength:sizeof(double) * lyrics.lines.count];
        double *times = durations.mutableBytes;
        for (NSUInteger i=1; i<lyrics.lines.count; ++i)
            times[i] = LLSettlingDuration(lyrics.lines[i].words.count>1,cues[i].start-cues[i-1].end);
        _durations = durations;
    }
    if (!documentChanged && !compactChanged && !clockChanged && !resume && !_compact &&
        _size.width == self.bounds.size.width && _size.height != self.bounds.size.height && _center != NSNotFound) {
        [self updateHeight];
        return;
    }
    if (documentChanged || compactChanged || clockChanged || resume || !CGSizeEqualToSize(_size,self.bounds.size)) {
        [self synchronize:NO];
    }
}

- (void)updateHeight {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _size = self.bounds.size;
    _edges.frame = self.bounds;
    _strip.center = CGPointMake(_size.width*0.5,_size.height*0.5);
    [CATransaction commit];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (_running && !CGSizeEqualToSize(_size,self.bounds.size)) {
        if (!_compact && _size.width == self.bounds.size.width && _center != NSNotFound) [self updateHeight];
        else [self synchronize:NO];
    }
}

- (LLTextRow *)rowAtIndex:(NSUInteger)index {
    LLTextRow *row = _rows[@(index)];
    if (!row) {
        row = [[LLTextRow alloc] initWithLine:_lyrics.lines[index] width:_size.width-10 compactHeight:_compact ? _size.height : 0];
        _rows[@(index)] = row;
        [_strip addSubview:row];
    }
    return row;
}

- (void)scheduleNext:(NSTimeInterval)boundary position:(NSTimeInterval)position {
    [_next invalidate];
    _next = nil;
    double rate = _track.rate;
    if (!_running || rate <= 0 || !isfinite(boundary) || boundary <= position) return;
    if (_track.duration > 0 && boundary > _track.duration) return;
    NSTimeInterval delay = MAX(_dimmed ? 0.45 : 0.008,(boundary-position)/rate);
    __weak LLSyncedLyricsView *weakSelf = self;
    _next = [NSTimer timerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) {
        [weakSelf synchronize:YES];
    }];
    _next.tolerance = _dimmed ? 0.16 : MIN(0.012,delay * 0.05);
    [NSRunLoop.mainRunLoop addTimer:_next forMode:NSRunLoopCommonModes];
}

// Rebase around the next target while retaining each visible row's current
// presentation position. Singing changes never force a second centering pass.
- (void)synchronize:(BOOL)boundary {
    if (!_running || !self.window || !_lyrics || self.bounds.size.width < 80 || self.bounds.size.height < 32) return;
    NSTimeInterval position = [_track timeAtDate:NSDate.date];
    const LLTimelineCue *cues = _cues.bytes;
    NSUInteger count = _lyrics.lines.count;
    LLTimelineState state = LLTimelineAt(cues,count,position);
    if (state.index == SIZE_MAX) return;
    BOOL motion = !_dimmed && !UIAccessibilityIsReduceMotionEnabled() &&
                  NSProcessInfo.processInfo.thermalState<NSProcessInfoThermalStateSerious;
    BOOL resized = !CGSizeEqualToSize(_size,self.bounds.size);
    if (_size.width != self.bounds.size.width || (resized && _compact)) [self dropRows];
    _size = self.bounds.size;
    CGFloat middle = _size.height * 0.5;
    NSUInteger index = state.index;
    BOOL moved = index != _index;
    if (_compact) {
        LLTextRow *outgoing = _rows[@(_index)];
        LLTextRow *incoming = [self rowAtIndex:index];
        _strip.frame = self.bounds;
        incoming.center = CGPointMake(_size.width*0.5,middle);
        [incoming focus:state.active time:position rate:_track.rate motion:motion duration:0];
        if (moved && outgoing && outgoing != incoming) {
            [_rows removeObjectForKey:@(_index)];
            if (boundary && motion) {
                incoming.transform = CGAffineTransformMakeTranslation(0,9);
                CGFloat alpha = incoming.alpha;
                incoming.alpha = 0;
                [UIView animateWithDuration:0.24 delay:0 options:UIViewAnimationOptionCurveEaseInOut |
                    UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                    animations:^{
                        incoming.transform = CGAffineTransformIdentity;
                        incoming.alpha = alpha;
                        outgoing.transform = CGAffineTransformMakeTranslation(0,-9);
                        outgoing.alpha = 0;
                    } completion:^(BOOL done){ [outgoing removeFromSuperview]; }];
            } else [outgoing removeFromSuperview];
        }
        _index = index;
        _active = state.active;
        [self scheduleNext:state.nextTime position:position];
        return;
    }
    // The singer and the row being brought to center are different during
    // anticipation. Keep the actual vocal timing until the next cue starts.
    const double *times = _durations.bytes;
    LLTimelineState scroll = motion && _track.rate>0 ?
        LLScrollAt(cues,count,position,_track.rate,times) : state;
    NSUInteger target = scroll.index;
    BOOL shift = target != _center;
    BOOL adjacent = _center!=NSNotFound && target==_center+1 && _rows[@(target)]!=nil;
    BOOL step = motion && shift && adjacent && !resized && _track.rate>0 &&
                (boundary || fabs(position-cues[target].start)<0.18);
    double duration = 0;
    CASpringAnimation *slide = nil;
    if (step) {
        slide = LLSpring(@"position.y",_lyrics.lines[target].words.count>1,
                         cues[target].start-cues[target-1].end);
        double natural = slide.settlingDuration;
        duration = natural;
        if (isfinite(scroll.nextTime)) duration = MIN(duration,(scroll.nextTime-position)/_track.rate);
        double tail = (cues[target].end-0.5-position)/_track.rate;
        if (tail>0) duration = MIN(duration,MAX(0.22,tail));
        if (duration < 0.04) { slide = nil; duration = 0; }
        else {
            slide.duration = natural;
            slide.speed = natural/duration;
            slide.fillMode = kCAFillModeBackwards;
        }
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _edges.frame = self.bounds;
    if (shift || resized || !motion) {
        _strip.bounds = CGRectMake(0,-middle,_size.width,_size.height);
        _strip.center = CGPointMake(_size.width*0.5,middle);
        CGFloat spacing = 23;
        CGFloat extent = MAX(220,middle) + 155;
        CFTimeInterval now = CACurrentMediaTime();
        NSUInteger first = target, last = target;
        CGFloat nextTop = 0, nextBottom = 0;
        // Lay out from the target in both directions. Keep the departing and
        // incoming rows together. Only later rows trail by 50 ms per step.
        for (int direction = -1; direction <= 1; direction+=2) {
            NSUInteger i = target;
            for (;;) {
                BOOL existing = _rows[@(i)] != nil;
                LLTextRow *row = [self rowAtIndex:i];
                CGFloat half = row.bounds.size.height*0.5;
                CGFloat y = 0;
                if (i<target) y = nextTop-spacing-half;
                if (i>target) y = nextBottom+spacing+half;
                if (i==target && direction==1) {
                    nextBottom = half;
                } else {
                    CGFloat from = (row.layer.presentationLayer ?: row.layer).position.y;
                    [row.layer removeAnimationForKey:@"ll.scroll"];
                    row.center = CGPointMake(_size.width*0.5,y);
                    if (slide && existing && fabs(from-y)>0.1) {
                        NSTimeInterval lag = i>target ? MIN(MIN(0.10,(i-target)*0.05),duration*0.16) : 0;
                        slide.fromValue = @(from);
                        slide.toValue = @(y);
                        slide.beginTime = [row.layer convertTime:now fromLayer:nil]+lag;
                        [row.layer addAnimation:slide forKey:@"ll.scroll"];
                    }
                    if (direction<0) nextTop = y-half;
                    else nextBottom = y+half;
                }
                if (direction<0) {
                    first=i;
                    if (!i || nextTop < -extent) break;
                    --i;
                } else {
                    last=i;
                    if (i+1>=count || nextBottom > extent) break;
                    ++i;
                }
            }
        }
        for (NSNumber *number in _rows.allKeys) {
            NSUInteger i = number.unsignedIntegerValue;
            if (i<first || i>last) {
                [_rows[number] removeFromSuperview];
                [_rows removeObjectForKey:number];
            }
        }
        if (motion && target!=index && !LLConserveEnergy()) [_rows[@(target)] prepareHighlight];
    }
    // A scroll start alone must not restart the active word sweep.
    if (moved || state.active != _active || !boundary) {
        double fade = motion && boundary ? 0.25 : 0;
        if (moved && _index != NSNotFound)
            [_rows[@(_index)] focus:NO time:position rate:0 motion:NO duration:fade];
        [_rows[@(index)] focus:state.active time:position rate:_track.rate motion:motion duration:fade];
    }
    _index = index;
    _center = target;
    _active = state.active;
    [CATransaction commit];
    [self scheduleNext:MIN(state.nextTime,scroll.nextTime) position:position];
#if LL_ANIMATION_DIAGNOSTICS
    if (duration>0.12 && _samples<4) {
        ++_samples;
        LLTextRow *current = _rows[@(target)];
        double lead = cues[target].start-position;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(duration*0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            if (!self->_running || self->_center!=target || !current.layer.presentationLayer) return;
            os_log(OS_LOG_DEFAULT,"LyricLockscreen scroll lead=%{public}.2f remaining=%{public}.1f duration=%{public}.2f",
                   lead,current.layer.presentationLayer.position.y,duration);
        });
    }
#endif
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) { [_next invalidate]; _next = nil; }
    else if (_running) [self synchronize:NO];
}
@end

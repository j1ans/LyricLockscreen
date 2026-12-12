#import "LLLineLayout.h"
#import <CoreText/CoreText.h>
#import <math.h>

static UIFont *LLBoldFont(CGFloat size) {
#if TARGET_OS_OSX
    return [NSFont systemFontOfSize:size weight:NSFontWeightBold];
#else
    return [UIFont systemFontOfSize:size weight:UIFontWeightBold];
#endif
}

static NSRange LLTrimEnd(NSString *text, NSUInteger start, NSUInteger end) {
    NSCharacterSet *spaces = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    while (end > start && [spaces characterIsMember:[text characterAtIndex:end - 1]]) end--;
    return NSMakeRange(start, end - start);
}

static BOOL LLShortTail(NSString *text, NSRange range) {
    if (!range.length) return NO;
    NSUInteger end = NSMaxRange(range);
    NSUInteger next = NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:range.location]);
    if (next >= end) return YES;
    // A lone character with closing punctuation also looks stranded.
    return [NSCharacterSet.punctuationCharacterSet characterIsMember:[text characterAtIndex:next]] &&
           NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:next]) >= end;
}

static NSUInteger LLBreak(CTTypesetterRef typesetter, NSString *text, NSUInteger start,
                          NSUInteger end, CGFloat width) {
    CFIndex count = CTTypesetterSuggestLineBreak(typesetter, (CFIndex)start, width);
    if (count > 0) {
        NSUInteger stop = MIN(end, start + (NSUInteger)count);
        if (stop == end) return end;
        NSRange cluster = [text rangeOfComposedCharacterSequenceAtIndex:stop - 1];
        if (NSMaxRange(cluster) == stop) return stop;
        if (cluster.location > start) return cluster.location;
    }
    // Even a single overwide emoji must make progress as one cluster.
    return MIN(end, NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:start]));
}

// Only reconsider the final soft break of a paragraph. Ask Core Text for legal
// punctuation/word boundaries, then verify the entire remainder still fits.
static void LLRebalance(CTTypesetterRef typesetter, NSString *text, CGFloat width,
                        NSMutableArray<NSValue *> *ranges) {
    NSUInteger last = ranges.count - 1;
    NSRange first = ranges[last - 1].rangeValue, tail = ranges[last].rangeValue;
    NSUInteger end = NSMaxRange(tail);
    const CGFloat fractions[] = {0.58, 0.69, 0.8, 0.91};
    for (NSUInteger i = 0; i < sizeof(fractions) / sizeof(fractions[0]); i++) {
        NSUInteger split = LLBreak(typesetter, text, first.location, end, width * fractions[i]);
        if (split >= tail.location) continue;
        NSRange left = LLTrimEnd(text, first.location, split);
        if (NSMaxRange(left) >= NSMaxRange(first) || !left.length || LLShortTail(text, left)) continue;
        // The typesetter can force a break inside a long Latin word at the
        // trial width. Don't introduce one if it fit at the original width.
        unichar a = [text characterAtIndex:split - 1], b = [text characterAtIndex:split];
        NSCharacterSet *letters = NSCharacterSet.alphanumericCharacterSet;
        if (a < 0x2E80 && b < 0x2E80 && [letters characterIsMember:a] && [letters characterIsMember:b] &&
            ![NSCharacterSet.punctuationCharacterSet characterIsMember:[text characterAtIndex:tail.location]]) continue;
        if (LLBreak(typesetter, text, split, end, width) != end) continue;
        ranges[last - 1] = [NSValue valueWithRange:left];
        ranges[last] = [NSValue valueWithRange:NSMakeRange(split, end - split)];
        return;
    }
}

typedef struct {
    NSUInteger count;
    BOOL orphan;
} LLLineStats;

// One forward pass for all paragraphs. Measurement can stop as soon as the
// limit is exceeded, and allocates no NSValue objects during font fitting.
static LLLineStats LLLayout(NSString *text, CGFloat width, UIFont *font, NSUInteger limit,
                            NSMutableArray<NSValue *> *ranges) {
    LLLineStats stats = {0};
    if (!text.length) return stats;
    width = isfinite(width) ? MAX(1, width - 2) : 1;
    NSAttributedString *source = [[NSAttributedString alloc] initWithString:text
        attributes:@{NSFontAttributeName: font}];
    CTTypesetterRef typesetter = CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)source);
    if (!typesetter) return stats;
    for (NSUInteger position = 0; position < text.length;) {
        NSUInteger end, next;
        [text getLineStart:NULL end:&next contentsEnd:&end forRange:NSMakeRange(position, 0)];
        NSUInteger first = stats.count;
        NSRange line = NSMakeRange(0, 0);
        while (position < end) {
            NSUInteger split = LLBreak(typesetter, text, position, end, width);
            NSRange range = LLTrimEnd(text, position, split);
            position = split;
            if (!range.length) continue;
            line = range;
            stats.count++;
            if (ranges) [ranges addObject:[NSValue valueWithRange:line]];
            if (limit && stats.count > limit) {
                CFRelease(typesetter);
                return stats;
            }
        }
        if (stats.count > first + 1 && LLShortTail(text, line)) {
            stats.orphan = YES;
            if (ranges) LLRebalance(typesetter, text, width, ranges);
        }
        position = next;
    }
    CFRelease(typesetter);
    return stats;
}

UIFont *LLFittedFont(NSString *text, CGFloat width, CGFloat size, CGFloat minSize, NSUInteger maxLines) {
    minSize = isfinite(minSize) ? MAX(1, minSize) : 1;
    size = isfinite(size) ? MAX(minSize, size) : minSize;
    UIFont *base = LLBoldFont(size);
    if (size == minSize || !text.length) return base;
    LLLineStats natural = LLLayout(text, width, base, maxLines, nil);
    BOOL required = maxLines && natural.count > maxLines;
    if (!required && !natural.orphan) return base;

    // For ordinary lyrics, try a small reduction before reflowing the last
    // pair. Compact mode may use the entire permitted size range.
    CGFloat low = required ? minSize : MAX(minSize, size * 0.90);
    NSUInteger target = required ? maxLines : natural.count - 1;
    UIFont *best = LLBoldFont(low);
    LLLineStats smallest = LLLayout(text, width, best, target, nil);
    if (smallest.count > target) return required ? best : base;
    CGFloat high = size;
    for (NSUInteger step = 0; step < 7 && high - low > 0.1; step++) {
        CGFloat mid = (low + high) * 0.5;
        UIFont *candidate = LLBoldFont(mid);
        if (LLLayout(text, width, candidate, target, nil).count <= target) {
            best = candidate;
            low = mid;
        } else {
            high = mid;
        }
    }
    return best;
}

NSArray<NSValue *> *LLLineRanges(NSString *text, CGFloat width, UIFont *font) {
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    LLLayout(text, width, font, 0, ranges);
    return [ranges copy];
}

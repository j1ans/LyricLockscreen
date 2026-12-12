#import "LLAppleLyrics.h"
#import "LLNowPlaying.h"
#import "LLTranslation.h"
#import <dlfcn.h>
#import <math.h>

@interface NSObject (LLMediaServicesLyrics)
- (instancetype)initWithTTMLData:(NSData *)data;
- (id)parseWithError:(NSError **)error;
- (double)startTime;
- (double)endTime;
- (NSRange)characterRange;
- (BOOL)isInstrumentalBreak;
- (id)translatedTextForLyricsLine:(id)line language:(NSString *)language;
@end

@interface LLTimedWord ()
@property (nonatomic) NSRange range;
@property (nonatomic) NSTimeInterval start;
@property (nonatomic) NSTimeInterval end;
@end

@implementation LLTimedWord
@end

@interface LLLyricLine ()
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy, nullable) NSString *caption;
@property (nonatomic, copy, nullable) NSString *vocals;
@property (nonatomic, copy) NSArray<LLTimedWord *> *words;
@property (nonatomic) NSTimeInterval start;
@property (nonatomic) NSTimeInterval end;
@end

@implementation LLLyricLine
@end

static NSString *LLText(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    id text = LLObject(value, @selector(string));
    return [text isKindOfClass:NSString.class] ? text : nil;
}

static NSString *LLWordText(id word) {
    return LLText(word) ?: LLText(LLObject(word, @selector(attributedText))) ?:
           LLText(LLObject(word, @selector(lyricsText)));
}

static NSArray<LLTimedWord *> *LLWords(id nativeLine, NSString *text) {
    NSMutableArray<LLTimedWord *> *result = [NSMutableArray array];
    NSUInteger cursor = 0;
    id words = LLObject(nativeLine, @selector(words));
    if (![words conformsToProtocol:@protocol(NSFastEnumeration)]) return @[];
    for (id word in words) {
        if (result.count >= 256) break;
        if (![word respondsToSelector:@selector(startTime)] || ![word respondsToSelector:@selector(endTime)]) continue;
        NSTimeInterval begin = [word startTime], end = [word endTime];
        if (!isfinite(begin) || !isfinite(end) || begin < 0 || end <= begin) continue;
        NSRange range = [word respondsToSelector:@selector(characterRange)] ?
            [word characterRange] : NSMakeRange(NSNotFound, 0);
        if (range.location < cursor || range.location >= text.length || !range.length ||
            range.length > text.length - range.location) {
            NSString *wordText = [LLWordText(word) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (!wordText.length || cursor >= text.length) continue;
            range = [text rangeOfString:wordText options:0 range:NSMakeRange(cursor, text.length - cursor)];
            if (range.location == NSNotFound) continue;
        }
        range = [text rangeOfComposedCharacterSequencesForRange:range];
        if (range.location < cursor) continue;
        LLTimedWord *timing = [LLTimedWord new];
        timing.range = range;
        timing.start = begin;
        timing.end = end;
        [result addObject:timing];
        cursor = NSMaxRange(range);
    }
    return result;
}

static NSString *LLAvailableLanguage(id song) {
    id available = LLObject(song, @selector(availableTranslations));
    if (![available conformsToProtocol:@protocol(NSFastEnumeration)]) return nil;
    for (NSString *preferred in NSLocale.preferredLanguages) {
        NSString *base = [preferred componentsSeparatedByString:@"-"].firstObject.lowercaseString;
        NSString *languageMatch = nil;
        for (id item in available) {
            if (![item isKindOfClass:NSString.class]) continue;
            NSString *language = item;
            if ([language caseInsensitiveCompare:preferred] == NSOrderedSame) return language;
            if (!languageMatch && [base isEqualToString:[language componentsSeparatedByString:@"-"].firstObject.lowercaseString]) {
                languageMatch = language;
            }
        }
        if (languageMatch) return languageMatch;
    }
    return nil;
}

// Older TransLyric line-mode documents can carry explicit separators in a
// flattened string. Never split on ordinary spaces, punctuation or line breaks.
static NSString *LLSplitTaggedText(NSString *text, NSString **vocals, NSString **caption) {
    if (!text.length) return text;
    NSRange translation = [text rangeOfString:@"\u2063\u2029" options:NSBackwardsSearch];
    if (translation.location != NSNotFound) {
        *caption = [text substringFromIndex:NSMaxRange(translation)];
        text = [text substringToIndex:translation.location];
    }
    NSRange echo = [text rangeOfString:@"\u2062\u2029"];
    if (echo.location != NSNotFound) {
        *vocals = [text substringFromIndex:NSMaxRange(echo)];
        text = [text substringToIndex:echo.location];
    }
    return text;
}

static NSString *LLSupplement(NSString *text) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return trimmed.length && trimmed.length <= 480 ? trimmed : nil;
}

static id LLParseSong(Class parserClass, NSData *data) {
    id parser = [[parserClass alloc] initWithTTMLData:data];
    id song = [parser parseWithError:NULL];
    NSArray *lines = LLObject(song, @selector(lyricsLines));
    if (![lines isKindOfClass:NSArray.class] || !lines.count || lines.count > 1000) return nil;
    return song;
}

@implementation LLAppleLyrics

- (instancetype)initWithTTML:(NSData *)data {
    LLVocalDocument *document = [[LLVocalDocument alloc] initWithTTML:data track:nil];
    return document ? [self initWithVocalDocument:document] : nil;
}

- (instancetype)initWithVocalDocument:(LLVocalDocument *)document {
    if (!(self = [super init])) return nil;
    Class parserClass = NSClassFromString(@"MSVLyricsTTMLParser");
    if (!parserClass) {
        dlopen("/System/Library/PrivateFrameworks/MediaServices.framework/MediaServices", RTLD_LAZY | RTLD_LOCAL);
        parserClass = NSClassFromString(@"MSVLyricsTTMLParser");
    }
    if (![parserClass instancesRespondToSelector:@selector(initWithTTMLData:)] ||
        ![parserClass instancesRespondToSelector:@selector(parseWithError:)]) return nil;
    id song = LLParseSong(parserClass, document.primaryTTML);
    if (!song) return nil;
    NSArray *nativeLines = LLObject(song, @selector(lyricsLines));
    NSString *language = LLAvailableLanguage(song);
    NSMutableArray<LLLyricLine *> *lines = [NSMutableArray array];
    for (id nativeLine in nativeLines) {
        if (([nativeLine respondsToSelector:@selector(isInstrumentalBreak)] && [nativeLine isInstrumentalBreak]) ||
            ![nativeLine respondsToSelector:@selector(startTime)] || ![nativeLine respondsToSelector:@selector(endTime)]) continue;
        double start = [nativeLine startTime], end = [nativeLine endTime];
        if (!isfinite(start) || !isfinite(end) || start < 0 || end <= start) continue;
        NSString *primary = LLText(LLObject(nativeLine, @selector(primaryVocalText)));
        if (!primary.length) primary = LLText(LLObject(nativeLine, @selector(lyricsText)));
        NSString *taggedVocals = nil, *taggedCaption = nil;
        NSString *text = LLSplitTaggedText(primary, &taggedVocals, &taggedCaption);
        if (text.length > 1800 || ![text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) continue;

        NSString *vocals = nil, *caption = nil;
        [document lookupText:text start:start vocals:&vocals translation:&caption];
        if (!vocals.length) vocals = LLWordText(LLObject(nativeLine, @selector(backgroundVocals)));
        vocals = LLSplitTaggedText(vocals, &taggedVocals, &taggedCaption);
        if (!caption.length && language && [song respondsToSelector:@selector(translatedTextForLyricsLine:language:)]) {
            caption = LLText([song translatedTextForLyricsLine:nativeLine language:language]);
        }
        LLLyricLine *line = [LLLyricLine new];
        line.text = text;
        line.start = start;
        line.end = end;
        line.words = LLWords(nativeLine, text);
        line.vocals = LLSupplement(vocals) ?: LLSupplement(taggedVocals);
        line.caption = LLSupplement(caption) ?: LLSupplement(taggedCaption);
        [lines addObject:line];
    }
    if (!lines.count) return nil;
    [lines sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(LLLyricLine *left, LLLyricLine *right) {
        if (left.start < right.start) return NSOrderedAscending;
        if (left.start > right.start) return NSOrderedDescending;
        return NSOrderedSame;
    }];
#if LL_NATIVE_EXPERIMENT
    // A parser rejecting an augmented document must not disable the timeline.
    // Plain songs already have all the data in the first parse.
    _nativeSong = [document.nativeTTML isEqualToData:document.primaryTTML] ? song :
        (LLParseSong(parserClass, document.nativeTTML) ?: song);
#endif
    _lines = [lines copy];
    return self;
}

- (NSUInteger)indexAtTime:(NSTimeInterval)time {
    if (!isfinite(time) || time < 0) return NSNotFound;
    NSUInteger lower = 0, upper = _lines.count;
    while (lower < upper) {
        NSUInteger mid = lower + (upper - lower) / 2;
        if (_lines[mid].start <= time) lower = mid + 1;
        else upper = mid;
    }
    // For simultaneous singers preserve Apple's order, including when the
    // first line ends earlier. A short grace period avoids flashes in gaps.
    while (lower) {
        NSUInteger first = lower - 1;
        while (first && _lines[first - 1].start == _lines[first].start) first--;
        for (NSUInteger i = first; i < lower; i++) {
            if (time <= _lines[i].end + 0.85) return i;
        }
        lower = first;
    }
    return NSNotFound;
}

@end

#import "LLTranslation.h"
#import "LLNowPlaying.h"
#import "LLAppleLyrics.h"

// Use the same matching and TTML output as TransLyric without registering its
// Objective-C classes a second time when both tweaks are loaded in Music.
#define TLTranslationBreak LLProviderTranslationBreak
#define TLVocalBreak LLProviderVocalBreak
#define TLLine LLProviderLine
#define TLBackingCaption LLProviderBackingCaption
#define TLLyricRender LLProviderRender
#define TLLyricDocument LLProviderDocument
#define TLProviderMatch LLProviderMatch
#define TLNormalize LLProviderNormalize
#define TLString LLProviderString
#define TLLyricLineKey LLProviderLineKey
#define TLTranslateLyrics LLProviderTranslateLyrics
#import <TLLyrics.m>
#import <TLProviders.m>

#if LL_NATIVE_EXPERIMENT
// renderLegacy removes backing spans from its document. Rebuild from the
// untouched source so real singers keep their word timing. Reuse exactly the
// captions chosen for the compact rows without running the providers again.
static NSData *LLNativeRender(NSString *source, NSDictionary<NSArray *, TLBackingCaption *> *captions) {
    BOOL hasTranslation = NO;
    for (TLBackingCaption *caption in captions.objectEnumerator) {
        if (caption.translation.length) { hasTranslation = YES; break; }
    }
    if (!hasTranslation) return nil;

    TLLyricDocument *full = [[TLLyricDocument alloc] initWithTTML:source];
    // Also marks inline translation nodes for removal when a caption replaces them.
    [full nativeTranslations];
    NSMutableDictionary<NSNumber *, NSString *> *translations = [NSMutableDictionary dictionary];
    for (TLLine *line in full.lines) {
        NSArray *key = TLLyricLineKey(line.time, TLContent(line.node));
        NSString *translation = captions[key].translation;
        if (translation.length) translations[@(line.index)] = translation;
    }
    NSString *xml = [full render:translations background:YES translationFirst:NO];
    return [xml dataUsingEncoding:NSUTF8StringEncoding];
}

#endif

@implementation LLVocalDocument {
    NSDictionary<NSArray *, TLBackingCaption *> *_captions;
}

- (instancetype)initWithTTML:(NSData *)original track:(LLTrack *)track {
    if (!original.length || original.length > 1024 * 1024) return nil;
    if (!(self = [super init])) return nil;
    NSString *source = [[NSString alloc] initWithData:original encoding:NSUTF8StringEncoding];
    if (!source.length) return nil;

    TLLyricRender *render;
    if (track) {
        NSDictionary *preferences = [NSDictionary dictionaryWithContentsOfFile:
            @"/var/mobile/Library/Preferences/com.akeboshi.translyricpref.plist"] ?: @{};
        render = TLTranslateLyrics(source, track.catalogMetadata, preferences, YES);
        if (!render.backingCaptions.count) return nil;
    } else {
        // The first pass is offline. Strip backing spans before MediaServices
        // can flatten them into the lead, even when no translation is available.
        TLLyricDocument *local = [[TLLyricDocument alloc] initWithTTML:source];
        render = [local renderLegacy:local.nativeTranslations background:YES translationFirst:NO];
    }
    // The legacy renderer can return captions without rewriting the XML.
    _primaryTTML = [render.ttml dataUsingEncoding:NSUTF8StringEncoding] ?: [original copy];
    _captions = render.backingCaptions;
#if LL_NATIVE_EXPERIMENT
    _nativeTTML = LLNativeRender(source, _captions) ?: [original copy];
#endif
    return self;
}

- (void)lookupText:(NSString *)text start:(NSTimeInterval)start
            vocals:(NSString **)vocals translation:(NSString **)translation {
    *vocals = nil;
    *translation = nil;
    if (!_captions.count || !text.length) return;
    NSArray *key = TLLyricLineKey(start, text);
    TLBackingCaption *caption = _captions[key];
    if (!caption) {
        // Apple may round begin times by one millisecond. Never match on
        // time alone, and decline a tie between two different timestamps.
        long long millis = [key.firstObject longLongValue];
        TLBackingCaption *earlier = _captions[@[@(millis - 1), key.lastObject]];
        TLBackingCaption *later = _captions[@[@(millis + 1), key.lastObject]];
        if (!earlier || !later) caption = earlier ?: later;
    }
    *vocals = caption.vocals;
    *translation = caption.translation;
}
@end

LLAppleLyrics *LLTranslatedLyrics(NSData *original, LLTrack *track) {
    LLVocalDocument *document = [[LLVocalDocument alloc] initWithTTML:original track:track];
    return document ? [[LLAppleLyrics alloc] initWithVocalDocument:document] : nil;
}

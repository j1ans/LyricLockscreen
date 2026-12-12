// Standalone macOS test. Link LLAppleLyrics.m, LLTranslation.m, Foundation and libxml2.
// The fixture replaces only MediaServices. TransLyric still processes real TTML.
#import "../LLAppleLyrics.h"
#import "../LLTranslation.h"
#import <assert.h>

@interface FixtureLine : NSObject
@property (nonatomic) double startTime, endTime;
@property (nonatomic, copy) NSString *primaryVocalText;
@property (nonatomic, copy) NSArray *words;
@property (nonatomic) NSRange characterRange;
@end
@implementation FixtureLine
@end

static FixtureLine *Line(NSString *text, double start, double end) {
    FixtureLine *line = [FixtureLine new];
    line.primaryVocalText = text;
    line.startTime = start;
    line.endTime = end;
    return line;
}

static NSArray *fixtureLines;
static NSUInteger parseCount;
static BOOL rejectBacking;
@interface MSVLyricsTTMLParser : NSObject
@property (nonatomic, copy) NSString *xml;
@end
@implementation MSVLyricsTTMLParser
- (instancetype)initWithTTMLData:(NSData *)data {
    if (!(self = [super init])) return nil;
    _xml = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    assert(_xml.length && [[NSXMLDocument alloc] initWithData:data options:0 error:nil]);
    parseCount++;
    return self;
}
- (id)parseWithError:(NSError **)error {
    return rejectBacking && [_xml containsString:@"x-bg"] ? nil : self;
}
- (NSArray *)lyricsLines {
    // Deliberately flatten vocals in the full parse, as on older MediaServices.
    return [_xml containsString:@"x-bg"] ? @[Line(@"Flattened", 1, 4)] : fixtureLines;
}
@end

@interface OfflineTrack : NSObject
@property (nonatomic) NSUInteger metadataReads;
@end
@implementation OfflineTrack
- (NSDictionary *)catalogMetadata {
    _metadataReads++;
    return @{}; // No track ID or name, so no provider requests.
}
@end

#if LL_NATIVE_EXPERIMENT
static NSString *NativeXML(LLAppleLyrics *lyrics) {
    MSVLyricsTTMLParser *parser = lyrics.nativeSong;
    return parser.xml;
}

#endif
static NSData *TTML(NSString *language, NSString *paragraphs) {
    NSString *xml = [NSString stringWithFormat:
        @"<tt xmlns:ttm='http://www.w3.org/ns/ttml#metadata' xml:lang='%@'>"
         "<body><div>%@</div></body></tt>", language, paragraphs];
    return [xml dataUsingEncoding:NSUTF8StringEncoding];
}

int main(void) {
    @autoreleasepool {
        OfflineTrack *offlineTrack = [OfflineTrack new];
        LLTrack *track = (id)offlineTrack;
        NSData *doc = TTML(@"en",
            @"<p begin='1.25s' end='4s'><span begin='1.25s' end='2s'>Hello</span> world"
             "<span ttm:role='x-bg'>(echo)</span>"
             "<span ttm:role='x-translation' xml:lang='zh'>你好世界</span></p>");
        FixtureLine *lead = Line(@"HELLO, world!", 1.251, 4);
        FixtureLine *word = Line(nil, 1.25, 2);
        word.characterRange = NSMakeRange(0, 5);
        lead.words = @[word];
        fixtureLines = @[Line(@"Later", 6, 7), lead, Line(@"Other", 1.251, 5), Line(@"Hello world", 9, 10)];
        LLVocalDocument *separate = [[LLVocalDocument alloc] initWithTTML:doc track:nil];
        NSString *primary = [[NSString alloc] initWithData:separate.primaryTTML encoding:NSUTF8StringEncoding];
        assert([primary containsString:@"begin=\"1.25s\""] && ![primary containsString:@"x-bg"]);
        assert(![primary containsString:@"x-translation"] && ![primary containsString:@"你好世界"]);
        LLAppleLyrics *offline = [[LLAppleLyrics alloc] initWithTTML:doc];
        assert(!offlineTrack.metadataReads);
        LLAppleLyrics *translated = LLTranslatedLyrics(doc, track);
        assert(offline && translated && offlineTrack.metadataReads == 1);
#if !LL_NATIVE_EXPERIMENT
        assert(parseCount == 2); // one MediaServices parse in each path
#endif
        for (LLAppleLyrics *result in @[offline, translated]) {
#if LL_NATIVE_EXPERIMENT
            NSString *xml = NativeXML(result);
            assert([xml containsString:@"x-bg"] && ![xml containsString:@"x-translation"]);
            assert([xml containsString:@"\u2062\u2029(echo)"] && [xml containsString:@"\u2063\u2029你好世界"]);
            assert([xml componentsSeparatedByString:@"你好世界"].count == 2);
#endif
            assert(result.lines.count == 4 && [result.lines[0].text isEqualToString:lead.primaryVocalText]);
            assert([result.lines[0].caption isEqualToString:@"你好世界"]);
            assert([result.lines[0].vocals isEqualToString:@"(echo)"]);
            assert(result.lines[0].words.count == 1 && result.lines[0].words[0].start == 1.25);
            assert(NSEqualRanges(result.lines[0].words[0].range, word.characterRange));
            assert([result.lines[1].text isEqualToString:@"Other"] && !result.lines[1].caption);
            assert(!result.lines[3].caption && !result.lines[3].vocals);
            assert([result indexAtTime:1.251] == 0 && [result indexAtTime:6] == 2);
        }

        // Word-timed duet with simultaneous lines, plus a repeated lead later
        // with a different translation. Keep the real backing timestamps.
        NSData *duet = [@"<tt xml:lang='en' timing='Word' xmlns:ttm='http://www.w3.org/ns/ttml#metadata'>"
            "<body><div><p begin='2s' end='4s'><span begin='2s' end='3s'>One</span> voice"
            "<span ttm:role='x-bg'><span begin='2.5s' end='3.1s'>echo</span></span>"
            "<span ttm:role='x-translation' xml:lang='zh'>一个声音</span></p>"
            "<p begin='2s' end='5s'>Second singer<span ttm:role='x-translation' xml:lang='zh'>另一位</span></p>"
            "<p begin='7s' end='8s'>One voice<span ttm:role='x-translation' xml:lang='zh'>同一个声音</span></p>"
            "</div></body></tt>" dataUsingEncoding:NSUTF8StringEncoding];
        fixtureLines = @[Line(@"One voice", 2, 4), Line(@"Second singer", 2, 5), Line(@"One voice", 7, 8)];
        LLAppleLyrics *duetLyrics = LLTranslatedLyrics(duet, track);
#if LL_NATIVE_EXPERIMENT
        NSString *xml = NativeXML(duetLyrics);
        NSArray<NSString *> *parts = [xml componentsSeparatedByString:@"</p>"];
        assert(parts.count == 4 && ![xml containsString:@"x-translation"]);
        assert([parts[0] containsString:@"begin=\"2.5s\" end=\"3.1s\">echo"] &&
               [parts[0] containsString:@"\u2028一个声音"] && ![parts[0] containsString:@"同一个声音"]);
        assert([parts[1] containsString:@"另一位"] && [parts[2] containsString:@"同一个声音"]);
#endif
        assert([duetLyrics.lines[0].vocals isEqualToString:@"echo"]);
        assert([duetLyrics.lines[1].caption isEqualToString:@"另一位"]);
        assert([duetLyrics indexAtTime:2.1] == 0 && [duetLyrics indexAtTime:4.95] == 1);
        assert([duetLyrics indexAtTime:7] == 2);
        rejectBacking = YES;
        LLAppleLyrics *fallback = [[LLAppleLyrics alloc] initWithTTML:duet];
#if LL_NATIVE_EXPERIMENT
        assert(fallback.nativeSong && ![NativeXML(fallback) containsString:@"x-bg"]);
#endif
        assert(fallback.lines.count == 3 && [fallback.lines[0].caption isEqualToString:@"一个声音"]);
        rejectBacking = NO;

        // Metadata-only translations and provider captions can leave legacy
        // XML unchanged. MusicCoreUI still needs a new timed backing container.
        NSData *metadata = [@"<tt xml:lang='en' timing='Word'>"
            "<head><translation xml:lang='zh'><text for='L1'>甲 &amp; 乙</text></translation></head>"
            "<body><div><p key='L1' begin='2s' end='4s'>First and second</p></div></body></tt>"
            dataUsingEncoding:NSUTF8StringEncoding];
        fixtureLines = @[Line(@"First and second", 2, 4)];
        LLVocalDocument *metadataDocument = [[LLVocalDocument alloc] initWithTTML:metadata track:track];
        assert([metadataDocument.primaryTTML isEqualToData:metadata]);
        LLAppleLyrics *metadataLyrics = [[LLAppleLyrics alloc] initWithVocalDocument:metadataDocument];
        assert([metadataLyrics.lines[0].caption isEqualToString:@"甲 & 乙"] && !metadataLyrics.lines[0].vocals);
#if LL_NATIVE_EXPERIMENT
        NSString *body = [NativeXML(metadataLyrics) componentsSeparatedByString:@"<body>"].lastObject;
        assert([body containsString:@"x-bg\" begin=\"2s\" end=\"4s\""] &&
               [body containsString:@"<span>甲 &amp; 乙</span>"]);

#endif
        fixtureLines = @[Line(@"行走在路上", 1, 4)];
        NSData *zh = TTML(@"zh-Hans", @"<p begin='1s' end='4s'>行走在路上<span ttm:role='x-bg'>路上</span></p>");
#if LL_NATIVE_EXPERIMENT
        assert([NativeXML([[LLAppleLyrics alloc] initWithTTML:zh]) containsString:@"x-bg'>路上"]);
#endif
        LLLyricLine *chinese = LLTranslatedLyrics(zh, track).lines.firstObject;
        assert([chinese.vocals isEqualToString:@"路上"] && !chinese.caption);
        NSData *plain = TTML(@"zh", @"<p begin='1s' end='4s'>行走在路上</p>");
        parseCount = 0;
        assert([[LLAppleLyrics alloc] initWithTTML:plain].lines.count == 1);
        assert(parseCount == 1);
        assert(!LLTranslatedLyrics(plain, track));

        fixtureLines = @[Line(@"My own line\u2062\u2029echo\u2063\u2029译文", 1, 4)];
        LLLyricLine *tagged = [[LLAppleLyrics alloc] initWithTTML:plain].lines.firstObject;
        assert([tagged.text isEqualToString:@"My own line"] && [tagged.vocals isEqualToString:@"echo"]);
        assert([tagged.caption isEqualToString:@"译文"]);
    }
    puts("LLAppleLyricsTests passed");
}

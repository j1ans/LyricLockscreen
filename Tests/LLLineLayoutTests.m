// macOS: clang -fobjc-arc -framework AppKit -framework CoreText LLLineLayout.m Tests/LLLineLayoutTests.m
#import "../LLLineLayout.h"
#import <assert.h>

static void CheckRanges(NSString *text, NSArray<NSValue *> *lines) {
    NSUInteger cursor = 0;
    for (NSValue *item in lines) {
        NSRange range = item.rangeValue;
        assert(range.length && range.location >= cursor && NSMaxRange(range) <= text.length);
        NSRange gap = NSMakeRange(cursor, range.location - cursor);
        assert(![[[text substringWithRange:gap] stringByTrimmingCharactersInSet:
                   NSCharacterSet.whitespaceAndNewlineCharacterSet] length]);
        assert(NSEqualRanges([text rangeOfComposedCharacterSequencesForRange:range], range));
        assert([[text substringWithRange:range] rangeOfCharacterFromSet:
                NSCharacterSet.newlineCharacterSet].location == NSNotFound);
        cursor = NSMaxRange(range);
    }
    assert(![[[text substringFromIndex:cursor] stringByTrimmingCharactersInSet:
               NSCharacterSet.whitespaceAndNewlineCharacterSet] length]);
}

int main(void) {
    @autoreleasepool {
        NSString *text = @"あいうえおかきくけこさへ";
        CGFloat size = 28;
        UIFont *fixed = LLFittedFont(text, 343, size, size, 0);
        // Japanese fallback glyph widths vary with the installed OS and fonts.
        CGFloat width = [text sizeWithAttributes:@{NSFontAttributeName: fixed}].width * 0.97;
        UIFont *font = LLFittedFont(text, width, size, 20, 0);
        assert(font.pointSize < size && font.pointSize >= size * 0.90);
        NSArray<NSValue *> *ranges = LLLineRanges(text, width, font);
        assert(ranges.count == 1);
        CheckRanges(text, ranges);
        ranges = LLLineRanges(text, width, fixed);
        assert(ranges.count == 2 && ranges.lastObject.rangeValue.length > 1);
        CheckRanges(text, ranges);

        width = 343;
        NSString *explicit = @"abc  \r\n\n日本語\u2028へ\u2029e\u0301";
        ranges = LLLineRanges(explicit, width, font);
        CheckRanges(explicit, ranges);
        assert(ranges.count == 4);
        assert([[explicit substringWithRange:ranges[2].rangeValue] isEqualToString:@"へ"]);
        assert(LLLineRanges(@"  \r\n ", width, font).count == 0);
        assert(LLFittedFont(@"A\nB", width, 30, 18, 1).pointSize == 18);

        for (NSUInteger limit = 1; limit <= 3; limit++) {
            NSString *sample = [@"" stringByPaddingToLength:limit * 14 withString:text startingAtIndex:0];
            UIFont *compact = LLFittedFont(sample, width, 30, 20, limit);
            assert(compact.pointSize >= 20 && compact.pointSize <= 30);
            ranges = LLLineRanges(sample, width, compact);
            assert(ranges.count <= limit);
            CheckRanges(sample, ranges);
        }
        for (NSString *sample in @[@"A👨‍👩‍👧‍👦 🇯🇵e\u0301👍🏽Z", @"   『明日へ』、朝が来る。 ", @"안녕，世界",
                                   @"some extraordinarily long words", @"  \n㊗️\r\n    𠮷野家。\n"]) {
            for (NSUInteger i = 1; i < 350; i += 9) {
                CheckRanges(sample, LLLineRanges(sample, i, font));
            }
        }
        NSString *quoted = @"『明日は』、朝が来る。";
        for (NSUInteger width = 125; width <= 320; width += 8) {
            for (NSValue *v in LLLineRanges(quoted, width, font)) {
                NSString *part = [quoted substringWithRange:v.rangeValue];
                assert(![part hasSuffix:@"『"] && ![part hasPrefix:@"』"]);
                assert(![part hasPrefix:@"、"] && ![part hasPrefix:@"。"]);
            }
        }
        NSString *longText = [@"" stringByPaddingToLength:1800 withString:text startingAtIndex:0];
        CheckRanges(longText, LLLineRanges(longText, 120, font));
        puts("LLLineLayoutTests passed");
    }
}

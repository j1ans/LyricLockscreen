#import <TargetConditionals.h>
#if TARGET_OS_OSX
#import <AppKit/AppKit.h>
typedef NSFont UIFont;
#else
#import <UIKit/UIKit.h>
#endif

NS_ASSUME_NONNULL_BEGIN

// Pass the actual label width. Both functions use the same inset for glyph overhang.
// A limit of zero preserves the design size except for a short soft-wrapped tail.
// When even minSize cannot meet the limit the caller decides which rows to show.
FOUNDATION_EXPORT UIFont *LLFittedFont(NSString *text, CGFloat width, CGFloat size,
                                      CGFloat minSize, NSUInteger maxLines);

// UTF-16 ranges in the unmodified source, excluding trailing spaces and line breaks.
FOUNDATION_EXPORT NSArray<NSValue *> *LLLineRanges(NSString *text, CGFloat width, UIFont *font);

NS_ASSUME_NONNULL_END

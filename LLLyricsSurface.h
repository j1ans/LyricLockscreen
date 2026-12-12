#import <UIKit/UIKit.h>

@class LLTrack, LLAppleLyrics;

NS_ASSUME_NONNULL_BEGIN
@interface LLLyricsSurface : UIView
- (void)presentLyrics:(LLAppleLyrics *)lyrics track:(LLTrack *)track
                frame:(CGRect)frame dimmed:(BOOL)dimmed compact:(BOOL)compact;
- (void)suspend;
- (void)reset;
@end
NS_ASSUME_NONNULL_END

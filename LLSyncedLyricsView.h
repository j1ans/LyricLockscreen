#import <UIKit/UIKit.h>

@class LLTrack, LLAppleLyrics;

NS_ASSUME_NONNULL_BEGIN

// Owned by the Cover Sheet. No Music view controller or scroll gestures.
@interface LLSyncedLyricsView : UIView
- (void)presentLyrics:(LLAppleLyrics *)lyrics track:(LLTrack *)track dimmed:(BOOL)dimmed compact:(BOOL)compact;
- (void)energyChanged;
- (void)suspend;
- (void)reset;
@end

NS_ASSUME_NONNULL_END

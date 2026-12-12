#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT void LLPrepareMusicBackground(UIImage *artwork, void (^complete)(NSData * _Nullable));
@interface LLArtworkBackdrop : UIView
- (void)setArtwork:(UIImage *)artwork musicBackground:(nullable UIImage *)background;
@end

NS_ASSUME_NONNULL_END

#import <Foundation/Foundation.h>
#import <objc/message.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const LLMusicBundleIdentifier;
extern NSString *const LLSnapshotFilename;
extern const char *LLSnapshotNotification;

@interface LLTrack : NSObject
@property (nonatomic, copy, readonly) NSString *identifier;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *artist;
@property (nonatomic, readonly) NSTimeInterval elapsed;
@property (nonatomic, readonly) NSTimeInterval duration;
@property (nonatomic, readonly) double rate;
@property (nonatomic, strong, readonly) NSDate *timestamp;
@property (nonatomic, copy, readonly) NSDictionary *catalogMetadata;
@property (nonatomic, strong, readonly, nullable) NSData *artwork;
@property (nonatomic, strong, readonly, nullable) NSURL *artworkURL;
- (nullable instancetype)initWithMediaRemoteInfo:(NSDictionary *)info;
- (NSTimeInterval)timeAtDate:(NSDate *)date;
@end

@protocol LLNowPlayingDelegate <NSObject>
- (void)nowPlayingTrackDidChange:(nullable LLTrack *)track;
@end

@interface LLNowPlaying : NSObject
@property (nonatomic, weak) id<LLNowPlayingDelegate> delegate;
- (void)start;
- (void)refresh;
@end

static inline id _Nullable LLObject(id _Nullable object, SEL selector) {
    return [object respondsToSelector:selector] ? ((id (*)(id, SEL))objc_msgSend)(object, selector) : nil;
}

FOUNDATION_EXPORT NSURL * _Nullable LLMusicSnapshotURL(void);
#if LL_NATIVE_EXPERIMENT
FOUNDATION_EXPORT NSURL * _Nullable LLMusicApplicationBundleURL(void);
FOUNDATION_EXPORT NSURL * _Nullable LLMusicApplicationFrameworkURL(void);
#endif
FOUNDATION_EXPORT NSData * _Nullable LLThumbnail(NSData * _Nullable data);
FOUNDATION_EXPORT void LLReadNowPlayingArtwork(void (^completion)(NSData * _Nullable artwork));

NS_ASSUME_NONNULL_END

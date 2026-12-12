#import <Foundation/Foundation.h>

@class LLAppleLyrics, LLTrack;

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT LLAppleLyrics * _Nullable LLTranslatedLyrics(NSData *original, LLTrack *track);

// Keep provider classes and their TTML mutations private to LLTranslation.m.
@interface LLVocalDocument : NSObject
// Standalone leads for the compact timeline, complete vocals for MusicCoreUI.
@property (nonatomic, copy, readonly) NSData *primaryTTML;
#if LL_NATIVE_EXPERIMENT
@property (nonatomic, copy, readonly) NSData *nativeTTML;
#endif
- (nullable instancetype)initWithTTML:(NSData *)original track:(nullable LLTrack *)track;
- (void)lookupText:(NSString *)text start:(NSTimeInterval)start
            vocals:(NSString * _Nullable * _Nonnull)vocals
       translation:(NSString * _Nullable * _Nonnull)translation;
@end

NS_ASSUME_NONNULL_END

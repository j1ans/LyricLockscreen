#import <Foundation/Foundation.h>

@class LLVocalDocument;

NS_ASSUME_NONNULL_BEGIN

@interface LLTimedWord : NSObject
@property (nonatomic, readonly) NSRange range;
@property (nonatomic, readonly) NSTimeInterval start;
@property (nonatomic, readonly) NSTimeInterval end;
@end

@interface LLLyricLine : NSObject
@property (nonatomic, copy, readonly) NSString *text;
@property (nonatomic, copy, readonly, nullable) NSString *caption;
@property (nonatomic, copy, readonly, nullable) NSString *vocals;
@property (nonatomic, copy, readonly) NSArray<LLTimedWord *> *words;
@property (nonatomic, readonly) NSTimeInterval start;
@property (nonatomic, readonly) NSTimeInterval end;
@end

@interface LLAppleLyrics : NSObject
#if LL_NATIVE_EXPERIMENT
// Full MediaServices song for MusicCoreUI. The separate rows below retain
// lead-only word ranges, backing vocals and captions for compact rendering.
@property (nonatomic, strong, readonly) id nativeSong;
#endif
@property (nonatomic, copy, readonly) NSArray<LLLyricLine *> *lines;
- (nullable instancetype)initWithTTML:(NSData *)data;
- (nullable instancetype)initWithVocalDocument:(LLVocalDocument *)document;
- (NSUInteger)indexAtTime:(NSTimeInterval)time;
@end

NS_ASSUME_NONNULL_END

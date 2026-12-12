#import "LLNowPlaying.h"
#import <ImageIO/ImageIO.h>
#import <UIKit/UIKit.h>
#import <math.h>

NSString *const LLMusicBundleIdentifier = @"com.apple.Music";
NSString *const LLSnapshotFilename = @"com.rick.lyriclockscreen.now-playing.plist";
const char *LLSnapshotNotification = "com.rick.lyriclockscreen.lyrics.changed";

extern void MRMediaRemoteRegisterForNowPlayingNotifications(dispatch_queue_t queue);
extern void MRMediaRemoteGetNowPlayingInfo(dispatch_queue_t queue, void (^handler)(CFDictionaryRef));
extern void MRMediaRemoteGetNowPlayingArtwork(dispatch_queue_t queue, void (^handler)(CFDataRef));

static id LLMediaField(NSDictionary *info, NSString *suffix) {
    return info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:suffix]];
}

static NSString *LLString(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

static NSString *LLCatalogID(id value) {
    if ([value isKindOfClass:NSNumber.class]) value = [value stringValue];
    NSString *identifier = LLString(value);
    if (!identifier.length || identifier.length > 19 || identifier.longLongValue <= 0 ||
        [identifier rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound) return nil;
    return identifier;
}

static double LLNumber(id value) {
    if (![value isKindOfClass:NSNumber.class]) return 0;
    return isfinite([value doubleValue]) ? [value doubleValue] : 0;
}

static NSData *LLArtwork(id value) {
    if ([value isKindOfClass:NSData.class]) return [value length] <= 4 * 1024 * 1024 ? value : nil;
    Class dataClass = NSClassFromString(@"OS_dispatch_data");
    if (![value isKindOfClass:dataClass] || dispatch_data_get_size((dispatch_data_t)value) > 4 * 1024 * 1024) return nil;
    const void *bytes = NULL;
    size_t length = 0;
    dispatch_data_t mapped = dispatch_data_create_map((dispatch_data_t)value, &bytes, &length);
    __attribute__((objc_precise_lifetime)) dispatch_data_t owner = mapped;
    return owner && bytes && length ? [NSData dataWithBytes:bytes length:length] : nil;
}

void LLReadNowPlayingArtwork(void (^completion)(NSData *)) {
    MRMediaRemoteGetNowPlayingArtwork(dispatch_get_main_queue(), ^(CFDataRef data) {
        completion(LLArtwork((__bridge id)data));
    });
}

static NSURL *LLCatalogArtworkURL(NSDictionary *info) {
    NSString *identifier = LLString(LLMediaField(info, @"ArtworkIdentifier"));
    NSArray<NSString *> *parts = [identifier componentsSeparatedByString:@"/"];
    if (parts.count < 3 || identifier.length > 450 || ![parts containsObject:@"v4"]) return nil;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/-_."];
    if ([identifier rangeOfCharacterFromSet:allowed.invertedSet].location != NSNotFound ||
        [parts containsObject:@".."] || [parts containsObject:@"."] || [parts containsObject:@""]) return nil;
    NSURLComponents *url = [NSURLComponents new];
    url.scheme = @"https";
    url.host = @"is1-ssl.mzstatic.com";
    url.path = [NSString stringWithFormat:@"/image/thumb/%@/512x512bb.jpg", identifier];
    return url.URL;
}

@interface LLTrack ()
@property (nonatomic, strong) NSDate *timestamp;
@end

@implementation LLTrack

- (instancetype)initWithMediaRemoteInfo:(NSDictionary *)info {
    if (![LLMediaField(info, @"IsMusicApp") boolValue]) return nil;
    NSString *identifier = LLCatalogID(LLMediaField(info, @"iTunesStoreSubscriptionAdamIdentifier")) ?:
        LLCatalogID(LLMediaField(info, @"iTunesStoreIdentifier"));
    NSString *title = LLString(LLMediaField(info, @"Title"));
    if (!identifier.length || !title.length) return nil;
    if ((self = [super init])) {
        _identifier = [identifier copy];
        _title = [title copy];
        _artist = [LLString(LLMediaField(info, @"Artist")) copy] ?: @"";
        _elapsed = MAX(0, LLNumber(LLMediaField(info, @"ElapsedTime")));
        _duration = MAX(0, LLNumber(LLMediaField(info, @"Duration")));
        _rate = LLNumber(LLMediaField(info, @"PlaybackRate"));
        id timestamp = LLMediaField(info, @"Timestamp");
        _timestamp = [timestamp isKindOfClass:NSDate.class] ? timestamp : [NSDate date];
        _artwork = LLArtwork(LLMediaField(info, @"ArtworkData"));
        _artworkURL = LLCatalogArtworkURL(info);
        NSMutableDictionary *metadata = [@{@"trackId": identifier, @"trackName": title,
            @"artistName": _artist, @"trackTimeMillis": @(llround(_duration * 1000))} mutableCopy];
        [metadata setValue:LLString(LLMediaField(info, @"Album")) forKey:@"collectionName"];
        [metadata setValue:LLCatalogID(LLMediaField(info, @"AlbumiTunesStoreAdamIdentifier")) forKey:@"collectionId"];
        [metadata setValue:LLMediaField(info, @"TrackNumber") forKey:@"trackNumber"];
        _catalogMetadata = [metadata copy];
    }
    return self;
}

- (NSTimeInterval)timeAtDate:(NSDate *)date {
    NSTimeInterval position = self.elapsed + MAX(0, [date timeIntervalSinceDate:self.timestamp]) * self.rate;
    return self.duration > 0 ? MAX(0, MIN(self.duration, position)) : MAX(0, position);
}

@end

@implementation LLNowPlaying {
    BOOL _started;
    BOOL _queryInFlight;
    BOOL _needsRefresh;
    BOOL _hasMusic;
    NSUInteger _retryToken;
    CFTimeInterval _emptySince;
}

- (void)start {
    if (_started) return;
    _started = YES;
    MRMediaRemoteRegisterForNowPlayingNotifications(dispatch_get_main_queue());
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                              @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
                              @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                              UIApplicationDidBecomeActiveNotification]) {
        [center addObserver:self selector:@selector(update:) name:name object:nil];
    }
    [self refresh];
}

- (void)update:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
}

- (void)refresh {
    if (_queryInFlight) {
        _needsRefresh = YES;
        return;
    }
    _queryInFlight = YES;
    MRMediaRemoteGetNowPlayingInfo(dispatch_get_main_queue(), ^(CFDictionaryRef info) {
        self->_queryInFlight = NO;
        NSDictionary *fields = (__bridge NSDictionary *)info;
        LLTrack *track = [[LLTrack alloc] initWithMediaRemoteInfo:fields];
        id isMusic = LLMediaField(fields, @"IsMusicApp");
        // A cover-sheet transition can briefly yield an incomplete response.
        // Coalesce it with a single retry. An explicit app switch wins at once.
        double now = NSProcessInfo.processInfo.systemUptime;
        if (!track && self->_hasMusic && (!isMusic || [isMusic boolValue]) &&
            (!self->_emptySince || now - self->_emptySince < 0.15)) {
            if (!self->_emptySince) {
                self->_emptySince = now;
                NSUInteger token = ++self->_retryToken;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 160 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                    if (token == self->_retryToken) [self refresh];
                });
            }
        } else {
            ++self->_retryToken;
            self->_emptySince = 0;
            self->_hasMusic = track != nil;
            [self.delegate nowPlayingTrackDidChange:track];
        }
        if (self->_needsRefresh) {
            self->_needsRefresh = NO;
            [self refresh];
        }
    });
}

@end

static id LLMusicApplicationProxy(void) {
    Class proxy = NSClassFromString(@"LSApplicationProxy");
    SEL selector = NSSelectorFromString(@"applicationProxyForIdentifier:");
    if (![proxy respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL, id))objc_msgSend)(proxy, selector, LLMusicBundleIdentifier);
}

#if LL_NATIVE_EXPERIMENT
NSURL *LLMusicApplicationBundleURL(void) {
    return LLObject(LLMusicApplicationProxy(), NSSelectorFromString(@"bundleURL"));
}

NSURL *LLMusicApplicationFrameworkURL(void) {
    return [LLMusicApplicationBundleURL() URLByAppendingPathComponent:@"Frameworks/MusicApplication.framework/MusicApplication"];
}

#endif

NSURL *LLMusicSnapshotURL(void) {
    if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:LLMusicBundleIdentifier]) {
        NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory
                                                            inDomains:NSUserDomainMask].firstObject;
        return [caches URLByAppendingPathComponent:LLSnapshotFilename];
    }
    NSURL *container = LLObject(LLMusicApplicationProxy(), NSSelectorFromString(@"dataContainerURL"));
    NSURL *caches = [container URLByAppendingPathComponent:@"Library/Caches" isDirectory:YES];
    return [caches URLByAppendingPathComponent:LLSnapshotFilename];
}

NSData *LLThumbnail(NSData *data) {
    if (!data.length) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return nil;
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @512,
    };
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!image) return nil;
    NSData *result = UIImageJPEGRepresentation([UIImage imageWithCGImage:image], 0.81);
    CGImageRelease(image);
    return result;
}

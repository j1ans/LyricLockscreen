#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <UIKit/UIKit.h>
#import <notify.h>
#import <os/log.h>
#import "LLAppleLyrics.h"
#import "LLLockScreenView.h"
#import "LLBackdropOrder.h"
#import "LLLyricsSurface.h"
#import <QuartzCore/QuartzCore.h>
#import "LLNowPlaying.h"
#import "LLTranslation.h"

@interface NSObject (LLStoreLyrics)
+ (id)kindWithModelClass:(Class)modelClass;
- (instancetype)initWithSource:(NSString *)source modelKind:(id)kind block:(void (^)(id))block;
- (void)setUniversalStoreIdentifiersWithBlock:(void (^)(id))block;
- (void)setAdamID:(long long)identifier;
- (void)setSubscriptionAdamID:(long long)identifier;
- (instancetype)initWithIdentifiers:(id)identifiers;
- (void)setSong:(id)song;
- (NSOperation *)newOperationWithResponseHandler:(void (^)(id, NSError *))handler;
@end

static NSData *LLTTMLFromResponse(id response) {
    id string = LLObject(LLObject(response, @selector(lyrics)) ?: response, @selector(TTML));
    if (![string isKindOfClass:NSString.class] || ![string length] || [string length] > 1024 * 1024) return nil;
    NSData *bytes = [string dataUsingEncoding:NSUTF8StringEncoding];
    return bytes.length <= 1024 * 1024 ? bytes : nil;
}

static NSString *LLSongCatalogIdentifier(id song) {
    id ids = LLObject(song, @selector(identifiers));
    for (NSString *property in @[@"subscriptionAdamID", @"storeAdamID"]) {
        SEL selector = NSSelectorFromString(property);
        if (![ids respondsToSelector:selector]) continue;
        long long value = ((long long (*)(id, SEL))objc_msgSend)(ids, selector);
        if (value > 0) return [NSString stringWithFormat:@"%lld", value];
    }
    return nil;
}

static NSOperation *LLRequestLyrics(NSString *catalogIdentifier, void (^completion)(NSData *, NSError *)) {
    Class songs = NSClassFromString(@"MPModelSong");
    Class kinds = NSClassFromString(@"MPModelKind");
    Class identifiers = NSClassFromString(@"MPIdentifierSet");
    Class requests = NSClassFromString(@"MPStoreLyricsRequest");
    if (!songs || !kinds || !identifiers || !requests) return nil;

    long long identifier = catalogIdentifier.longLongValue;
    id kind = [kinds kindWithModelClass:songs];
    id ids = [[identifiers alloc] initWithSource:@"LyricLockscreen" modelKind:kind block:^(id builder) {
        [builder setUniversalStoreIdentifiersWithBlock:^(id store) {
            [store setAdamID:identifier];
            [store setSubscriptionAdamID:identifier];
        }];
    }];
    id song = [[songs alloc] initWithIdentifiers:ids];
    id request = [requests new];
    [request setSong:song];
    return [request newOperationWithResponseHandler:^(id response, NSError *error) {
        NSData *document = error ? nil : LLTTMLFromResponse(response);
        dispatch_async(dispatch_get_main_queue(), ^{ completion(document, error); });
    }];
}

@interface LLMusicLyrics : NSObject <LLNowPlayingDelegate>
- (void)start;
- (void)acceptDocument:(NSData *)document identifier:(NSString *)identifier;
@end

@implementation LLMusicLyrics {
    LLNowPlaying *_player;
    LLTrack *_track;
    NSOperationQueue *_requests;
    NSOperation *_request;
    NSUInteger _generation;
    NSData *_document;
    NSData *_artwork;
    NSData *_musicBackground;
}

- (void)start {
    _requests = [NSOperationQueue new];
    _requests.maxConcurrentOperationCount = 1;
    _player = [LLNowPlaying new];
    _player.delegate = self;
    [_player start];
}

- (void)nowPlayingTrackDidChange:(LLTrack *)track {
    BOOL changed = ![_track.identifier isEqualToString:track.identifier];
    if (!_track && !track) return;
    _track = track;
    if (changed) {
        ++_generation;
        [_request cancel];
        _request = nil;
        _document = nil;
        _artwork = nil;
        _musicBackground = nil;
    }
    if (!_artwork && track.artwork.length) [self acceptArtwork:track.artwork];
    if (changed && track && !_artwork) {
        NSUInteger generation = _generation;
        // Track transitions can precede the cover. Ask once for a complete
        // now-playing record so the image and catalog ID always travel together.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (generation == self->_generation && !self->_artwork) [self->_player refresh];
        });
    }
    if (!track || !changed) return;
    NSUInteger generation = _generation;
    _request = LLRequestLyrics(track.identifier, ^(NSData *document, NSError *error) {
        if (generation == self->_generation) [self acceptDocument:document identifier:track.identifier];
    });
    if (_request) [_requests addOperation:_request];
}

- (void)acceptArtwork:(NSData *)bytes {
    if (!bytes.length || _artwork || !_track) return;
    _artwork = LLThumbnail(bytes);
    if (!_artwork.length) return;
    [self publish];
    UIImage *image = [UIImage imageWithData:_artwork];
    if (!image) return;
    NSUInteger generation = _generation;
    LLPrepareMusicBackground(image,^(NSData *background) {
        if (generation != self->_generation || !background.length) return;
        self->_musicBackground = background;
        [self publish];
    });
}

- (void)acceptDocument:(NSData *)document identifier:(NSString *)identifier {
    if (!document.length || ![_track.identifier isEqualToString:identifier] || [_document isEqualToData:document]) return;
    _document = document;
    [self publish];
}

- (void)publish {
    NSURL *url = LLMusicSnapshotURL();
    if (!url || !_track || (!_document && !_artwork)) return;
    NSDictionary *snapshot = @{
        @"track":_track.identifier,
        @"ttml":_document ?: NSData.data,
        @"artwork":_artwork ?: NSData.data,
        @"musicBackground":_musicBackground ?: NSData.data,
    };
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:snapshot format:NSPropertyListBinaryFormat_v1_0
                                                            options:0 error:nil];
    if ([data writeToURL:url options:(NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication)
                    error:nil]) notify_post(LLSnapshotNotification);
}

@end

@interface CSCoverSheetView : UIView
@property (nonatomic, readonly) UIView *backgroundView;
@property (nonatomic, readonly) UIView *backgroundContentView;
@property (nonatomic, readonly) UIView *dateView;
@end

@interface CSCoverSheetViewController : UIViewController
@property (nonatomic, readonly) BOOL isMainPageVisible;
@property (nonatomic, readonly) BOOL isPasscodeLockVisible;
@property (nonatomic, readonly) NSUInteger visibleNotificationCount;
@end

@interface SBLockScreenManager : NSObject
+ (instancetype)sharedInstance;
@property (nonatomic, readonly) BOOL isLockScreenVisible;
@property (nonatomic, readonly) CSCoverSheetViewController *coverSheetViewController;
@end

@interface SBBacklightController : NSObject
+ (instancetype)sharedInstanceIfExists;
@property (nonatomic, readonly) BOOL screenIsOn;
@end

static BOOL LLVisible(UIView *view) {
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) {
        if (ancestor.hidden || ancestor.alpha <= 0.05) return NO;
    }
    return view.window != nil;
}

static UIView *LLDirectSubview(UIView *host, UIView *view) {
    while (view && view.superview != host) view = view.superview;
    return view;
}

// Editing Lock Screen widgets can rebuild or reorder the direct children
// without replacing the cover sheet itself. Only move our own view. Never
// hide system wallpaper groups, which can also contain the clock or widgets.
static void LLPlaceBelowControls(UIView *host, UIView *view, UIView *wallpaper,
                                 UIView *clock, UIView *controls) {
    NSArray<UIView *> *siblings = host.subviews;
    NSUInteger count = 0, current = NSNotFound, bg = NSNotFound, date = NSNotFound, player = NSNotFound;
    for (UIView *sibling in siblings) {
        if (sibling == view) {
            current = count;
            continue;
        }
        if (sibling == wallpaper) bg = count;
        if (sibling == clock) date = count;
        if (sibling == controls) player = count;
        ++count;
    }
    NSUInteger slot = LLBackdropSlot(count,bg,date,player);
    if (slot == current) return;
    if (slot == count) {
        [host addSubview:view];
    } else {
        NSUInteger index = slot + (current < slot ? 1 : 0);
        [host insertSubview:view belowSubview:siblings[index]];
    }
}

static UIView *LLMediaPlatter(UIView *view, UIView *host, Class type, NSUInteger depth) {
    if (depth > 15 || view.hidden || view.alpha <= 0.05) return nil;
    if ([view isKindOfClass:type]) {
        CGRect rect = [view convertRect:view.bounds toView:host];
        if (CGRectGetWidth(rect) > CGRectGetWidth(host.bounds) * 0.72 && CGRectGetHeight(rect) >= 108 &&
            CGRectGetMinY(rect) > 240 && CGRectGetMaxY(rect) <= CGRectGetHeight(host.bounds)) return view;
    }
    for (UIView *child in view.subviews) {
        UIView *platter = LLMediaPlatter(child, host, type, depth + 1);
        if (platter) return platter;
    }
    return nil;
}

// A date container may span the whole cover sheet. Measure only its
// visible content and the compact complication view, never its full host.
static CGFloat LLHeaderBottom(UIView *view, UIView *host, CGFloat maxY) {
    if (!view || !LLVisible(view) || view.window != host.window) return 0;
    CGRect r = [view convertRect:view.bounds toView:host];
    if (CGRectIsEmpty(r) || !CGRectIntersectsRect(host.bounds,r) ||
        CGRectGetHeight(r)>CGRectGetHeight(host.bounds)*0.42 || CGRectGetMaxY(r)>maxY) return 0;
    return CGRectGetMaxY(r);
}

static CGFloat LLWidgetBottom(UIViewController *controller, UIView *host, CGFloat maxY, NSInteger depth) {
    if (!controller || depth>6) return 0;
    UIView *view = controller.viewIfLoaded;
    if (!view || !LLVisible(view)) return 0;
    NSString *name = NSStringFromClass(controller.class);
    if ([name containsString:@"Complication"] && ![name containsString:@"Inline"]) {
        CGFloat bottom = LLHeaderBottom(view,host,maxY);
        if (bottom>0) return bottom;
    }
    CGFloat bottom = 0;
    for (UIViewController *child in controller.childViewControllers) {
        CGFloat edge = LLWidgetBottom(child,host,maxY,depth+1);
        bottom = MAX(bottom,edge);
    }
    return bottom;
}

static CGFloat LLLyricsTop(CSCoverSheetView *host, CSCoverSheetViewController *controller) {
    CGFloat h = CGRectGetHeight(host.bounds);
    CGFloat maxY = h*0.49;
    CGFloat date = LLHeaderBottom(LLObject(host,@selector(dateView)),host,maxY);
    id widget = LLObject(controller,NSSelectorFromString(@"complicationContainerViewController"));
    CGFloat edge = [widget isKindOfClass:UIViewController.class] ?
        LLHeaderBottom([widget viewIfLoaded],host,maxY) : 0;
    if (!edge) edge = LLWidgetBottom(controller,host,maxY,0);
    // During a wake the widget tree may not yet be attached. Reserve the
    // bottom of the standard two-widget row until we can measure it.
    CGFloat safe = MAX(host.safeAreaInsets.top+140,h*(edge>0 ? 0.258 : 0.326));
    return ceil(MAX(safe,MAX(date,edge)+10));
}

@interface LLSpringBoardLyrics : NSObject <LLNowPlayingDelegate>
- (void)start;
- (void)refresh;
- (void)layoutChanged:(CSCoverSheetView *)host;
- (void)screenOffChanged:(BOOL)dimmed;
@end

@implementation LLSpringBoardLyrics {
    LLNowPlaying *_player;
    LLTrack *_track;
    LLAppleLyrics *_lyrics;
    UIImage *_artwork;
    UIImage *_musicBackground;
    NSData *_originalTTML;
    NSCache<NSString *, LLAppleLyrics *> *_translations;
    NSOperationQueue *_requests;
    NSOperation *_request;
    NSOperationQueue *_translationWork;
    dispatch_queue_t _readQueue;
    BOOL _layoutScheduled;
    BOOL _dimmed;
    BOOL _waitingForPlatter;
    CGRect _lastControls;
    CFTimeInterval _lastPlatterTime;
    BOOL _showingLyrics;
    BOOL _backdropDismissScheduled;
    NSUInteger _generation;
    NSUInteger _requestAttempts;
    __weak CSCoverSheetView *_host;
    __weak CSCoverSheetView *_attachedHost;
    NSOperationQueue *_parseWork;
    LLArtworkBackdrop *_backdrop;
    LLLyricsSurface *_lyricsClip;
    NSURLSessionDataTask *_artworkTask;
    NSURL *_requestedArtwork;
    NSUInteger _layoutEpoch;
    NSUInteger _layoutRetry;
    BOOL _retryScheduled;
}

- (void)start {
    _readQueue = dispatch_queue_create("com.rick.lyriclockscreen.snapshots", DISPATCH_QUEUE_SERIAL);
    _requests = [NSOperationQueue new];
    _requests.maxConcurrentOperationCount = 2;
    _parseWork = [NSOperationQueue new];
    _parseWork.maxConcurrentOperationCount = 1;
    _translationWork = [NSOperationQueue new];
    _translationWork.maxConcurrentOperationCount = 2;
    _translations = [NSCache new];
    _translations.countLimit = 12;
    int token;
    notify_register_dispatch(LLSnapshotNotification, &token, dispatch_get_main_queue(), ^(int unused) {
        [self readMusicSnapshot];
    });
    _player = [LLNowPlaying new];
    _player.delegate = self;
    [_player start];
}

- (void)nowPlayingTrackDidChange:(LLTrack *)track {
    if (!_track && !track) return;
    BOOL changed = ![_track.identifier isEqualToString:track.identifier];
    _track = track;
    if (changed) {
        ++_generation;
        _requestAttempts = 0;
        [_request cancel];
        [_artworkTask cancel];
        [_parseWork cancelAllOperations];
        [_translationWork cancelAllOperations];
        _request = nil;
        _artworkTask = nil;
        _requestedArtwork = nil;
        _originalTTML = nil;
        _artwork = nil;
        _musicBackground = nil;
        [_lyricsClip reset];
        _lyrics = track ? [_translations objectForKey:track.identifier] : nil;
        [self readMusicSnapshot];
        NSUInteger generation = _generation;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [self requestLyricsForGeneration:generation];
            if (generation != self->_generation || self->_artwork || !self->_track) return;
            [self->_player refresh];
        });
    }
    if (!_artwork && track.artwork.length) {
        NSData *thumbnail = LLThumbnail(track.artwork);
        _artwork = thumbnail ? [UIImage imageWithData:thumbnail] : nil;
    }
    if (!_artwork && track.artworkURL && ![_requestedArtwork isEqual:track.artworkURL]) {
        [self requestArtwork:track.artworkURL];
    }
    [self layoutChanged:nil];
}

- (void)refresh {
    [_player refresh];
    [self readMusicSnapshot];
    [self requestLyricsForGeneration:_generation];
}

- (void)requestArtwork:(NSURL *)url {
    _requestedArtwork = url;
    NSUInteger generation = _generation;
    NSURLRequest *request = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReturnCacheDataElseLoad timeoutInterval:8];
    _artworkTask = [NSURLSession.sharedSession dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (error || !data.length || data.length > 1024 * 1024 ||
                ![response.MIMEType hasPrefix:@"image/"]) return;
            UIImage *image = [UIImage imageWithData:data];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation != self->_generation || self->_artwork || !image) return;
                self->_artwork = image;
                [self layoutChanged:nil];
            });
        }];
    [_artworkTask resume];
}

- (void)requestLyricsForGeneration:(NSUInteger)generation {
    if (generation != _generation || !_track || _lyrics || _originalTTML || _request || _requestAttempts >= 2) return;
    ++_requestAttempts;
    _request = LLRequestLyrics(_track.identifier, ^(NSData *document, NSError *error) {
        if (generation != self->_generation) return;
        self->_request = nil;
        if (document.length) {
            [self useDocument:document];
        } else if (self->_requestAttempts < 2) {
            os_log_info(OS_LOG_DEFAULT, "LyricLockscreen Lock Screen lyric request returned %{public}ld", (long)error.code);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                [self readMusicSnapshot];
                [self requestLyricsForGeneration:generation];
            });
        }
    });
    if (_request) [_requests addOperation:_request];
}

- (void)readMusicSnapshot {
    NSString *identifier = _track.identifier;
    if (!identifier.length) return;
    NSUInteger generation = _generation;
    dispatch_async(_readQueue, ^{
        NSURL *url = LLMusicSnapshotURL();
        NSNumber *size = nil;
        if (![url getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || size.unsignedIntegerValue > 1500 * 1024) return;
        NSData *data = [NSData dataWithContentsOfURL:url];
        if (!data.length || data.length > 1500 * 1024) return;
        id value = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:nil];
        if (![value isKindOfClass:NSDictionary.class] || ![value[@"track"] isEqual:identifier]) return;

        id document = value[@"ttml"];
        id bytes = value[@"artwork"];
        id color = value[@"musicBackground"];
        UIImage *background = [color isKindOfClass:NSData.class] && [color length]>0 && [color length]<256*1024 ?
            [UIImage imageWithData:color] : nil;
        UIImage *artwork = [bytes isKindOfClass:NSData.class] ? [UIImage imageWithData:bytes] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self->_generation) return;
            if (!self->_artwork && artwork) self->_artwork = artwork;
            if (!self->_musicBackground && background) self->_musicBackground = background;
            if ([document isKindOfClass:NSData.class]) [self useDocument:document];
            [self layoutChanged:nil];
        });
    });
}

- (void)useDocument:(NSData *)document {
    if (!document.length || _originalTTML || _lyrics) return;
    _originalTTML = document;
    NSUInteger generation = _generation;
    LLTrack *track = _track;
    // A slow request for an earlier song must never block the current TTML.
    [_parseWork addOperationWithBlock:^{
        LLAppleLyrics *original = [[LLAppleLyrics alloc] initWithTTML:document];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self->_generation) return;
            if (!original) {
                self->_originalTTML = nil;
                [self requestLyricsForGeneration:generation];
                return;
            }
            self->_lyrics = original;
            [self layoutChanged:nil];
            [self->_translationWork addOperationWithBlock:^{
                LLAppleLyrics *translated = LLTranslatedLyrics(document,track);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (generation != self->_generation) return;
                    self->_lyrics = translated ?: original;
                    [self->_translations setObject:self->_lyrics forKey:track.identifier];
                    if (translated) [self layoutChanged:nil];
                });
            }];
        });
    }];
}

- (void)screenOffChanged:(BOOL)dimmed {
    _dimmed = dimmed;
    if (!dimmed) [self refresh];
    [self layoutChanged:nil];
}

- (void)layoutChanged:(CSCoverSheetView *)host {
    if (host.window && host != _host && !_host.window) _host = host;
    if (_layoutScheduled) return;
    _layoutScheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_layoutScheduled = NO;
        [self updateLayout];
    });
}

- (void)retryUnsettledLayout {
    static const int delays[] = {100,250,500};
    if (_retryScheduled || _layoutRetry >= sizeof(delays)/sizeof(delays[0])) return;
    NSUInteger epoch = _layoutEpoch;
    _retryScheduled = YES;
    int delay = delays[_layoutRetry++];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (epoch != self->_layoutEpoch) return;
        self->_retryScheduled = NO;
        [self layoutChanged:nil];
    });
}

- (void)updateLayout {
    Class managerClass = NSClassFromString(@"SBLockScreenManager");
    SBLockScreenManager *manager = [managerClass respondsToSelector:@selector(sharedInstance)] ?
        [managerClass sharedInstance] : nil;
    CSCoverSheetViewController *controller = manager.coverSheetViewController;
    UIView *active = controller.viewIfLoaded;
    if ([active isKindOfClass:NSClassFromString(@"CSCoverSheetView")] && active.window && active != _host) {
        _host = (CSCoverSheetView *)active;
    }
    CSCoverSheetView *host = _host;
    if (_attachedHost != host) {
        _attachedHost = host;
        _lastPlatterTime = 0;
        _waitingForPlatter = NO;
        _lastControls = CGRectZero;
        ++_layoutEpoch;
        _layoutRetry = 0;
        _retryScheduled = NO;
    }
    BOOL hasSurface = _track && host.window && CGRectGetWidth(host.bounds) < CGRectGetHeight(host.bounds);
    BOOL coverSheetVisible = hasSurface && manager.isLockScreenVisible;
    BOOL expanded = LLVisible(LLObject(host, @selector(backgroundContentView)));
    if (!coverSheetVisible || !controller.isMainPageVisible || controller.isPasscodeLockVisible || expanded) {
        [self setLyricsVisible:NO];
        if (!hasSurface || expanded) {
            [self setBackdropVisible:NO];
        } else if (!coverSheetVisible && _backdrop.alpha > 0) {
            [self dismissBackdropAfterCoverSheet];
        }
        return;
    }

    Class platterType = NSClassFromString(@"NCNotificationListSupplementaryHostingView");
    UIView *platter = platterType ? LLMediaPlatter(host, host, platterType, 0) : nil;
    CGRect controls = [platter convertRect:platter.bounds toView:host];
    BOOL notifications = controller.visibleNotificationCount > 0;
    // The notification list temporarily detaches the platter on transitions.
    // Hold its last valid geometry only for this short window.
    CFTimeInterval now = CACurrentMediaTime();
    if (!platter) [self retryUnsettledLayout];
    if (platter) {
        _layoutRetry = 0;
        _lastControls = controls;
        _lastPlatterTime = now;
    }
    BOOL settling = !platter && _showingLyrics && _lastPlatterTime > 0 &&
                    (_waitingForPlatter || now - _lastPlatterTime < 0.45);
    if (settling) {
        controls = _lastControls;
        if (!_waitingForPlatter) {
            _waitingForPlatter = YES;
            NSUInteger epoch = _layoutEpoch;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,460*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                if (epoch != self->_layoutEpoch) return;
                self->_waitingForPlatter = NO;
                [self layoutChanged:nil];
            });
        }
    }
    Class backlightClass = NSClassFromString(@"SBBacklightController");
    SBBacklightController *backlight = [backlightClass respondsToSelector:@selector(sharedInstanceIfExists)] ?
        [backlightClass sharedInstanceIfExists] : nil;
    CGFloat width = CGRectGetWidth(host.bounds);
    CGFloat top = LLLyricsTop(host,controller);
    CGFloat bottom = floor(CGRectGetMinY(controls)) - 10;
    CGFloat height = bottom-top;
    BOOL hasSpace = (platter || settling) && height >= 32;
    BOOL compact = notifications || height < 182;
    BOOL wantsLyrics = hasSpace && _lyrics;
    UIView *dateGroup = LLDirectSubview(host, LLObject(host, @selector(dateView)));
    UIView *background = LLDirectSubview(host, LLObject(host, @selector(backgroundView)));
    UIView *controlsGroup = LLDirectSubview(host,platter);
    BOOL holdingBackground = _backdrop.superview == host && _backdrop.alpha > 0 && dateGroup;
    BOOL wantsBackdrop = (dateGroup || background) && _artwork && (platter || settling || holdingBackground);
    if (wantsBackdrop) {
        if (!_backdrop) {
            _backdrop = [[LLArtworkBackdrop alloc] initWithFrame:host.bounds];
            _backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            _backdrop.alpha = 0;
        }
        LLPlaceBelowControls(host,_backdrop,background,dateGroup,controlsGroup);
        if (!CGRectEqualToRect(_backdrop.frame,host.bounds)) _backdrop.frame = host.bounds;
        [_backdrop setArtwork:_artwork musicBackground:_musicBackground];
    }

    if (wantsLyrics) {
        // Use the same Cover Sheet hierarchy as the artwork and the system
        // labels. Do not add a second window or change any lock state.
        UIView *surface = wantsBackdrop ? _backdrop : host;
        if (!_lyricsClip) {
            _lyricsClip = [LLLyricsSurface new];
            _lyricsClip.accessibilityIdentifier = @"com.rick.lyriclockscreen.viewport";
            _lyricsClip.alpha = 0;
            _lyricsClip.hidden = YES;
        }
        if (surface == host) LLPlaceBelowControls(host,_lyricsClip,background,dateGroup,controlsGroup);
        else if (_lyricsClip.superview != surface) [surface addSubview:_lyricsClip];
        CGRect frame = [host convertRect:CGRectMake(20, top, width - 40, bottom - top) toView:surface];
        BOOL dimmed = _dimmed || ([backlight respondsToSelector:@selector(screenIsOn)] && !backlight.screenIsOn);
        [_lyricsClip presentLyrics:_lyrics track:_track frame:frame dimmed:dimmed compact:compact];
    }
    [self setLyricsVisible:wantsLyrics];
    [self setBackdropVisible:wantsBackdrop];
}

- (void)dismissBackdropAfterCoverSheet {
    if (_backdropDismissScheduled) return;
    _backdropDismissScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        self->_backdropDismissScheduled = NO;
        Class managerClass = NSClassFromString(@"SBLockScreenManager");
        SBLockScreenManager *manager = [managerClass sharedInstance];
        if (!manager.isLockScreenVisible) [self setBackdropVisible:NO];
    });
}

- (void)setBackdropVisible:(BOOL)visible {
    CGFloat alpha = visible ? 1 : 0;
    if (_backdrop.alpha == alpha) return;
    [UIView animateWithDuration:0.23 delay:0 options:UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ self->_backdrop.alpha = alpha; } completion:nil];
}

- (void)setLyricsVisible:(BOOL)visible {
    if (_showingLyrics == visible) return;
    _showingLyrics = visible;
    if (!visible) [_lyricsClip suspend];
    UIView *view = _lyricsClip;
    if (visible) view.hidden = NO;
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0.12 : 0.22 delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ view.alpha = visible ? 1 : 0; }
                     completion:^(BOOL finished) {
        if (!self->_showingLyrics) view.hidden = YES;
    }];
}

@end

static LLSpringBoardLyrics *LLSpringBoard;
static LLMusicLyrics *LLMusic;

%group LLMusicRequests

%hook MPStoreLyricsRequest

- (NSOperation *)newOperationWithResponseHandler:(void (^)(id, NSError *))handler {
    NSString *identifier = LLSongCatalogIdentifier(LLObject(self, @selector(song)));
    if (!handler || !identifier.length) return %orig;
    return %orig(^(id response, NSError *error) {
        NSData *document = error ? nil : LLTTMLFromResponse(response);
        if (document) dispatch_async(dispatch_get_main_queue(), ^{ [LLMusic acceptDocument:document identifier:identifier]; });
        handler(response, error);
    });
}

%end

%end

%group LLSystemLayout

%hook CSCoverSheetView

- (void)layoutSubviews {
    %orig;
    [LLSpringBoard layoutChanged:self];
}

- (void)didAddSubview:(UIView *)view {
    %orig;
    if (![view isKindOfClass:LLArtworkBackdrop.class] && ![view isKindOfClass:LLLyricsSurface.class])
        [LLSpringBoard layoutChanged:self];
}

- (void)setBackgroundContentView:(UIView *)content {
    %orig;
    [LLSpringBoard layoutChanged:self];
}

- (void)setBackgroundContentViewAlpha:(double)alpha {
    %orig;
    [LLSpringBoard layoutChanged:self];
}

- (void)didMoveToWindow {
    %orig;
    [LLSpringBoard layoutChanged:self];
}

%end

%hook CSCoverSheetViewController

- (void)combinedListViewController:(id)list didUpdateVisibleNotificationCount:(NSUInteger)count {
    %orig;
    [LLSpringBoard layoutChanged:nil];
}

- (void)setCoverSheetIsVisible:(BOOL)visible {
    %orig;
    if (visible) [LLSpringBoard refresh];
    [LLSpringBoard layoutChanged:nil];
}

- (void)setInScreenOffMode:(BOOL)screenOff {
    %orig;
    [LLSpringBoard screenOffChanged:screenOff];
}

%end

%hook SBLockScreenManager

- (void)backlightController:(SBBacklightController *)backlight
 didTransitionToBacklightState:(NSInteger)state source:(NSInteger)source {
    %orig;
    if (self.isLockScreenVisible && [backlight respondsToSelector:@selector(screenIsOn)] && backlight.screenIsOn) {
        [LLSpringBoard refresh];
    }
    [LLSpringBoard layoutChanged:nil];
}

%end

%end

%ctor {
    NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
    if ([bundle isEqualToString:@"com.apple.springboard"]) {
        if (!NSClassFromString(@"CSCoverSheetView") || !NSClassFromString(@"CSCoverSheetViewController")) return;
        LLSpringBoard = [LLSpringBoardLyrics new];
        %init(LLSystemLayout);
        dispatch_async(dispatch_get_main_queue(), ^{ [LLSpringBoard start]; });
    } else if ([bundle isEqualToString:LLMusicBundleIdentifier]) {
        if (NSClassFromString(@"MPStoreLyricsRequest")) %init(LLMusicRequests);
        dispatch_async(dispatch_get_main_queue(), ^{
            LLMusic = [LLMusicLyrics new];
            [LLMusic start];
        });
    }
}

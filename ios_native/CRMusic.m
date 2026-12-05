// Crust Rush on the iPhone: Apple Music controls for Settings > Music, and the buttons that open Spotify and
// YouTube Music. Compiled into the Xcode project by .github/workflows/ios.yml (no Godot plugin needed).
//
// It talks to the game through the process's environment, on the main thread (the game's loop runs there too):
//   CR_MUSIC_NATIVE  "1" once this code is in the app (scripts/apple_music.gd checks it)
//   CR_MUSIC_CMD     commands from the game, one per line: "watch 1", "toggle", "next", "playlist <id>", "open spotify"...
//                    read and cleared here four times a second
//   CR_MUSIC_SEARCH  the answer to "search <words>", as JSON (CRMusicSearch.swift)
//   CR_MUSIC_STATE   what's playing, as JSON, written here while the game's Music settings are open ("watch 1")
// The Music app plays the songs in its own process, so they keep playing over the game's sounds (the game's audio
// session is Ambient, which mixes with other apps).

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#include <stdlib.h>
#import <objc/message.h>

@interface CRMusic : NSObject
@end

static CRMusic *crm;
static NSTimer *crmTimer;
static BOOL crmWatch = NO;
static NSString *crmArtId = @"";
static NSString *crmArtPath = @"";
static NSArray *crmLists = nil;   // the library's playlists, [[name, id], ...], read once allowed
static int crmTicks = 0;
static NSDictionary *crmIcons = nil;  // Apple's own control symbols (SF Symbols), drawn white once: name -> PNG path

// the Music app's control symbols for the game's Apple Music card, as white pictures the game can load
static NSDictionary *crmMakeIcons(void) {
    NSArray *names = @[@"backward.fill", @"forward.fill", @"play.fill", @"pause.fill", @"shuffle", @"repeat", @"repeat.1",
                       @"gobackward.15", @"goforward.15", @"chevron.left", @"chevron.right", @"music.note.list",
                       @"magnifyingglass", @"text.line.first.and.arrowtriangle.forward"];
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:56 weight:UIImageSymbolWeightSemibold];
    for (NSString *n in names) {
        UIImage *sym = [[UIImage systemImageNamed:n withConfiguration:cfg] imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        if (sym == nil) continue;
        UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
        fmt.scale = 2.0;
        fmt.opaque = NO;
        UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithSize:sym.size format:fmt] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [sym drawInRect:CGRectMake(0, 0, sym.size.width, sym.size.height)];
        }];
        NSData *png = UIImagePNGRepresentation(img);
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"cr_sym_%@.png", n]];
        if (png != nil && [png writeToFile:path atomically:YES]) out[n] = path;
    }
    return out;
}

static NSString *crmAuth(void) {
    switch ([MPMediaLibrary authorizationStatus]) {
        case MPMediaLibraryAuthorizationStatusAuthorized: return @"ok";
        case MPMediaLibraryAuthorizationStatusDenied: return @"denied";
        case MPMediaLibraryAuthorizationStatusRestricted: return @"restricted";
        default: return @"ask";
    }
}

@implementation CRMusic

+ (void)load {
    setenv("CR_MUSIC_NATIVE", "1", 1);
    dispatch_async(dispatch_get_main_queue(), ^{
        crm = [CRMusic new];
        crmTimer = [NSTimer timerWithTimeInterval:0.25 target:crm selector:@selector(tick) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:crmTimer forMode:NSRunLoopCommonModes];
    });
}

- (void)tick {
    const char *c = getenv("CR_MUSIC_CMD");
    BOOL ran = NO;
    if (c != NULL && c[0] != 0) {
        NSString *all = [NSString stringWithUTF8String:c] ?: @"";
        unsetenv("CR_MUSIC_CMD");
        for (NSString *line in [all componentsSeparatedByString:@"\n"]) {
            if (line.length == 0) continue;
            NSRange r = [line rangeOfString:@" "];
            NSString *cmd = r.location == NSNotFound ? line : [line substringToIndex:r.location];
            NSString *arg = r.location == NSNotFound ? @"" : [line substringFromIndex:r.location + 1];
            @try { [self run:cmd arg:arg]; } @catch (NSException *e) { NSLog(@"CRMusic %@: %@", cmd, e); }
        }
        ran = YES;
    }
    crmTicks++;
    // twice a second while the Music settings are open, and straight after a command
    if (crmWatch && (ran || crmTicks % 2 == 0)) {
        @try { [self publish]; } @catch (NSException *e) { NSLog(@"CRMusic state: %@", e); }
    }
}

- (void)askThen:(void (^)(void))then {
    if ([MPMediaLibrary authorizationStatus] == MPMediaLibraryAuthorizationStatusNotDetermined) {
        [MPMediaLibrary requestAuthorization:^(MPMediaLibraryAuthorizationStatus st) {
            dispatch_async(dispatch_get_main_queue(), ^{ crmLists = nil; if (then) then(); [self publish]; });
        }];
    } else if (then) {
        then();
    }
}

- (void)run:(NSString *)cmd arg:(NSString *)arg {
    MPMusicPlayerController *p = MPMusicPlayerController.systemMusicPlayer;
    if ([cmd isEqualToString:@"watch"]) {
        crmWatch = [arg isEqualToString:@"1"];
        if (crmWatch) { crmLists = nil; if (crmIcons == nil) crmIcons = crmMakeIcons(); }   // (playlists read afresh each time the settings open)
    } else if ([cmd isEqualToString:@"allow"]) {
        [self askThen:nil];   // iOS asks once; after a "no" only the Settings app can change it
    } else if ([cmd isEqualToString:@"play"]) {
        [self askThen:^{ [p play]; }];
    } else if ([cmd isEqualToString:@"pause"]) {
        [p pause];
    } else if ([cmd isEqualToString:@"toggle"]) {
        if (p.playbackState == MPMusicPlaybackStatePlaying) [p pause];
        else [self askThen:^{ [p play]; }];
    } else if ([cmd isEqualToString:@"next"]) {
        [p skipToNextItem];
    } else if ([cmd isEqualToString:@"prev"]) {
        // as the Music app does: back to the start of the song first, the song before when already near its start
        if (p.currentPlaybackTime > 3.0) [p skipToBeginning]; else [p skipToPreviousItem];
    } else if ([cmd isEqualToString:@"seek"]) {
        p.currentPlaybackTime = MAX(0.0, arg.doubleValue);
    } else if ([cmd isEqualToString:@"shuffle"]) {
        p.shuffleMode = p.shuffleMode == MPMusicShuffleModeSongs ? MPMusicShuffleModeOff : MPMusicShuffleModeSongs;
    } else if ([cmd isEqualToString:@"repeat"]) {
        MPMusicRepeatMode m = p.repeatMode;
        p.repeatMode = m == MPMusicRepeatModeAll ? MPMusicRepeatModeOne : (m == MPMusicRepeatModeOne ? MPMusicRepeatModeNone : MPMusicRepeatModeAll);
    } else if ([cmd isEqualToString:@"playlist"]) {
        [self askThen:^{
            unsigned long long pid = strtoull(arg.UTF8String, NULL, 10);
            MPMediaQuery *q = [MPMediaQuery playlistsQuery];
            [q addFilterPredicate:[MPMediaPropertyPredicate predicateWithValue:@(pid) forProperty:MPMediaPlaylistPropertyPersistentID]];
            MPMediaItemCollection *col = q.collections.firstObject;
            if (col != nil && col.count > 0) {
                [p setQueueWithItemCollection:col];
                [p play];
            }
        }];
    } else if ([cmd isEqualToString:@"store"]) {
        // a song found in the game's Apple Music search (its catalogue id): play it now
        [self askThen:^{
            [p setQueueWithStoreIDs:@[arg]];
            [p play];
        }];
    } else if ([cmd isEqualToString:@"upnext"]) {
        // ...or after the song that's playing (straight away when nothing is)
        [self askThen:^{
            if (p.nowPlayingItem == nil) {
                [p setQueueWithStoreIDs:@[arg]];
                [p play];
            } else {
                [p prependQueueDescriptor:[[MPMusicPlayerStoreQueueDescriptor alloc] initWithStoreIDs:@[arg]]];
            }
        }];
    } else if ([cmd isEqualToString:@"search"]) {
        // the Music app's own search (CRMusicSearch.swift, MusicKit); the answer comes back in CR_MUSIC_SEARCH
        Class c = NSClassFromString(@"CRMusicSearch");
        SEL sel = NSSelectorFromString(@"search:done:");
        void (^done)(NSString *) = ^(NSString *json) { setenv("CR_MUSIC_SEARCH", json.UTF8String, 1); };
        if (c != nil && [c respondsToSelector:sel]) {
            void (*call)(id, SEL, NSString *, id) = (void (*)(id, SEL, NSString *, id))objc_msgSend;
            call(c, sel, arg, done);
        } else {
            NSData *d = [NSJSONSerialization dataWithJSONObject:@{@"q": arg, @"ok": @NO, @"err": @"no MusicKit code"} options:0 error:nil];
            done([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]);
        }
    } else if ([cmd isEqualToString:@"open"]) {
        [self openApp:arg];
    } else if ([cmd isEqualToString:@"settings"]) {
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:UIApplicationOpenSettingsURLString] options:@{} completionHandler:nil];
    }
}

// the app itself when it's installed, its website when not
- (void)openApp:(NSString *)which {
    NSString *app = nil, *web = nil;
    if ([which isEqualToString:@"spotify"]) { app = @"spotify:"; web = @"https://open.spotify.com"; }
    else if ([which isEqualToString:@"ytmusic"]) { app = @"youtubemusic://"; web = @"https://music.youtube.com"; }
    else if ([which isEqualToString:@"applemusic"]) { app = @"music://"; web = @"https://music.apple.com"; }
    if (app == nil) return;
    UIApplication *ua = UIApplication.sharedApplication;
    NSURL *webURL = [NSURL URLWithString:web];
    [ua openURL:[NSURL URLWithString:app] options:@{} completionHandler:^(BOOL ok) {
        if (!ok) [ua openURL:webURL options:@{} completionHandler:nil];
    }];
}

- (void)publish {
    MPMusicPlayerController *p = MPMusicPlayerController.systemMusicPlayer;
    NSString *auth = crmAuth();
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"auth"] = auth;
    NSString *st = @"stopped";
    switch (p.playbackState) {
        case MPMusicPlaybackStatePlaying: st = @"playing"; break;
        case MPMusicPlaybackStatePaused: st = @"paused"; break;
        case MPMusicPlaybackStateInterrupted: st = @"paused"; break;
        case MPMusicPlaybackStateSeekingForward:
        case MPMusicPlaybackStateSeekingBackward: st = @"playing"; break;
        default: break;
    }
    d[@"state"] = st;
    d[@"shuffle"] = @(p.shuffleMode == MPMusicShuffleModeSongs || p.shuffleMode == MPMusicShuffleModeAlbums);
    MPMusicRepeatMode rm = p.repeatMode;
    d[@"repeat"] = rm == MPMusicRepeatModeOne ? @"one" : (rm == MPMusicRepeatModeAll ? @"all" : @"off");
    if (crmIcons != nil) d[@"icons"] = crmIcons;
    d[@"other"] = @(AVAudioSession.sharedInstance.otherAudioPlaying);
    MPMediaItem *it = p.nowPlayingItem;
    if (it != nil) {
        d[@"title"] = it.title ?: @"";
        d[@"artist"] = it.artist ?: @"";
        d[@"album"] = it.albumTitle ?: @"";
        d[@"dur"] = @(it.playbackDuration);
        double t = p.currentPlaybackTime;
        d[@"pos"] = @(isnan(t) ? 0.0 : t);
        NSString *iid = [NSString stringWithFormat:@"%llu", it.persistentID];
        if (![iid isEqualToString:crmArtId]) {
            crmArtId = iid;
            crmArtPath = @"";
            UIImage *img = [it.artwork imageWithSize:CGSizeMake(240, 240)];
            NSData *png = img != nil ? UIImagePNGRepresentation(img) : nil;
            if (png != nil) {
                NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"cr_art_%@.png", iid]];
                if ([png writeToFile:path atomically:YES]) crmArtPath = path;
            }
        }
        d[@"art"] = crmArtPath;
    }
    if ([auth isEqualToString:@"ok"]) {
        if (crmLists == nil) {
            NSMutableArray *ls = [NSMutableArray array];
            for (MPMediaPlaylist *pl in [MPMediaQuery playlistsQuery].collections) {
                if (pl.count == 0 || pl.name.length == 0) continue;
                [ls addObject:@[pl.name, [NSString stringWithFormat:@"%llu", pl.persistentID]]];
                if (ls.count >= 80) break;
            }
            crmLists = ls;
        }
        d[@"lists"] = crmLists;
    }
    NSData *js = [NSJSONSerialization dataWithJSONObject:d options:0 error:nil];
    if (js != nil) {
        NSString *s = [[NSString alloc] initWithData:js encoding:NSUTF8StringEncoding];
        setenv("CR_MUSIC_STATE", s.UTF8String, 1);
    }
}

@end

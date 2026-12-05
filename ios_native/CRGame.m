// Crust Rush on the iPhone: Game Center. Signs the player in when the game starts (Apple's "Welcome back" banner)
// and reports the game's own achievements (scripts/ach.gd) to it, with how far along each one is.
// Compiled into the Xcode project by .github/workflows/ios.yml, like CRMusic.m. The achievements themselves are made
// in App Store Connect by tools/gamecenter_setup.py, run by ios.yml (ids "crustrush.<the game's id>").
//
// It talks to the game through the process's environment, on the main thread:
//   CR_GC_NATIVE  "1" once this code is in the app (scripts/game_center.gd checks it)
//   CR_GC_CMD     from the game, one per line: "sync first_win=100,podium10=40,...", "show" (Game Center's own screen)
//   CR_GC_STATE   "in" once signed in, "out" when not (no account, or the player said no)
//   CR_THERMAL    how warm the phone is, as iOS reports it: 0 cool, 1 warm, 2 hot, 3 very hot (Settings > Frame rate:
//                 Auto drops to 60 when it's warm and slipping, or hot)

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <GameKit/GameKit.h>
#include <stdlib.h>

@interface CRGame : NSObject <GKGameCenterControllerDelegate>
@end

static CRGame *crg;
static NSTimer *crgTimer;
static NSMutableDictionary<NSString *, NSNumber *> *crgSent;   // what Game Center already has: id -> percent
static NSString *crgPending = nil;                               // the last sync asked for before signing in

static UIViewController *crgTop(void) {
    UIWindow *win = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) { if (w.isKeyWindow) { win = w; break; } }
        if (win == nil) win = ((UIWindowScene *)s).windows.firstObject;
        if (win != nil) break;
    }
    UIViewController *vc = win.rootViewController;
    while (vc.presentedViewController != nil) vc = vc.presentedViewController;
    return vc;
}

@implementation CRGame

+ (void)load {
    setenv("CR_GC_NATIVE", "1", 1);
    dispatch_async(dispatch_get_main_queue(), ^{
        crg = [CRGame new];
        crgSent = [NSMutableDictionary dictionary];
        crgTimer = [NSTimer timerWithTimeInterval:0.5 target:crg selector:@selector(tick) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:crgTimer forMode:NSRunLoopCommonModes];
        // a moment after launch, so the game's own screen is up to present Apple's sign-in over
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [crg signIn]; });
    });
}

- (void)signIn {
    GKLocalPlayer.localPlayer.authenticateHandler = ^(UIViewController *vc, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (vc != nil) {
                UIViewController *top = crgTop();
                if (top != nil) [top presentViewController:vc animated:YES completion:nil];
                return;
            }
            BOOL in = GKLocalPlayer.localPlayer.isAuthenticated;
            setenv("CR_GC_STATE", in ? "in" : "out", 1);
            if (err != nil) NSLog(@"CRGame sign-in: %@", err);
            if (in) {
                // what Game Center already has, so only changes are sent
                [GKAchievement loadAchievementsWithCompletionHandler:^(NSArray<GKAchievement *> *list, NSError *e2) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        for (GKAchievement *a in list) crgSent[a.identifier] = @(a.percentComplete);
                        if (crgPending != nil) { NSString *p = crgPending; crgPending = nil; [self sync:p]; }
                    });
                }];
            }
        });
    };
}

- (void)tick {
    char th[4];
    snprintf(th, sizeof th, "%d", (int)NSProcessInfo.processInfo.thermalState);
    setenv("CR_THERMAL", th, 1);
    const char *c = getenv("CR_GC_CMD");
    if (c == NULL || c[0] == 0) return;
    NSString *all = [NSString stringWithUTF8String:c] ?: @"";
    unsetenv("CR_GC_CMD");
    for (NSString *line in [all componentsSeparatedByString:@"\n"]) {
        if (line.length == 0) continue;
        NSRange r = [line rangeOfString:@" "];
        NSString *cmd = r.location == NSNotFound ? line : [line substringToIndex:r.location];
        NSString *arg = r.location == NSNotFound ? @"" : [line substringFromIndex:r.location + 1];
        @try {
            if ([cmd isEqualToString:@"sync"]) [self sync:arg];
            else if ([cmd isEqualToString:@"show"]) [self show];
        } @catch (NSException *e) { NSLog(@"CRGame %@: %@", cmd, e); }
    }
}

// "first_win=100,podium10=40": report the ones that moved on (Game Center shows its banner when one reaches 100)
- (void)sync:(NSString *)arg {
    if (!GKLocalPlayer.localPlayer.isAuthenticated) { crgPending = arg; return; }
    NSMutableArray<GKAchievement *> *out = [NSMutableArray array];
    for (NSString *pair in [arg componentsSeparatedByString:@","]) {
        NSArray *kv = [pair componentsSeparatedByString:@"="];
        if (kv.count != 2) continue;
        NSString *gid = [@"crustrush." stringByAppendingString:kv[0]];
        double pct = MAX(0.0, MIN(100.0, [kv[1] doubleValue]));
        if (pct <= [crgSent[gid] doubleValue]) continue;
        GKAchievement *a = [[GKAchievement alloc] initWithIdentifier:gid];
        a.percentComplete = pct;
        a.showsCompletionBanner = YES;
        [out addObject:a];
        crgSent[gid] = @(pct);
    }
    if (out.count == 0) return;
    [GKAchievement reportAchievements:out withCompletionHandler:^(NSError *e) {
        if (e != nil) NSLog(@"CRGame report: %@", e);
    }];
}

// Game Center's own screen: the player's achievements and friends
- (void)show {
    if (!GKLocalPlayer.localPlayer.isAuthenticated) { [self signIn]; return; }
    GKGameCenterViewController *vc = [[GKGameCenterViewController alloc] initWithState:GKGameCenterViewControllerStateAchievements];
    vc.gameCenterDelegate = self;
    [crgTop() presentViewController:vc animated:YES completion:nil];
}

- (void)gameCenterViewControllerDidFinish:(GKGameCenterViewController *)vc {
    [vc dismissViewControllerAnimated:YES completion:nil];
}

@end

/* Native iOS device helpers for KOReader on iPad mini 4 (iOS 15.6.1):
 *   1. Native screen brightness (UIScreen.mainScreen.brightness)
 *   2. Native battery level & charging state (UIDevice)
 *   3. Real Retina DPI reporting (326 PPI for iPad mini 4)
 *   4. First-launch seeding of writable Documents/{Books,plugins,fonts,patches}
 *      + copying bundled SimpleUI into writable Documents/plugins/
 *   5. Hardware volume-button page turning (AVAudioSession + hidden MPVolumeView)
 *   6. Auto-Lock prevention while reading (idleTimerDisabled)
 *   7. "Share -> Open in KOReader" Documents/Inbox -> Documents/Books auto-import
 *   8. iOS memory-warning flag for 2 GB RAM Jetsam protection
 *   9. Orientation lock synced via SDL_HINT_ORIENTATIONS (iOS 15 compatible)
 *
 * Exported with visibility("default") + used so Release builds never strip
 * symbols invoked via LuaJIT FFI (ffi.C.ko_ios_*).
 */

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#include <SDL3/SDL.h>
#include <sys/utsname.h>
#include <stdatomic.h>
#include <string.h>

#define KO_EXPORT __attribute__((visibility("default"), used))

static atomic_int g_memory_warnings = 0;
static BOOL g_want_idle_disabled = YES;
static BOOL g_volume_keys_enabled = YES;
static NSString *g_home_dir = nil;
static NSMutableArray<NSString *> *g_pending_open_files = nil;
static char g_last_open_path[PATH_MAX];

static void ko_run_on_main_sync(void (^block)(void)) {
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

static void ko_push_sdl_key(SDL_Keycode keycode, SDL_Scancode scancode) {
    SDL_Event down;
    SDL_zero(down);
    down.type = SDL_EVENT_KEY_DOWN;
    down.key.key = keycode;
    down.key.scancode = scancode;
    down.key.down = true;
    SDL_PushEvent(&down);

    SDL_Event up;
    SDL_zero(up);
    up.type = SDL_EVENT_KEY_UP;
    up.key.key = keycode;
    up.key.scancode = scancode;
    up.key.down = false;
    SDL_PushEvent(&up);
}

static void ko_import_inbox_files(void) {
    if (!g_home_dir) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *inboxDir = [g_home_dir stringByAppendingPathComponent:@"Inbox"];
    NSString *booksDir = [g_home_dir stringByAppendingPathComponent:@"Books"];
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:inboxDir error:nil];
    if (items.count == 0) return;

    [fm createDirectoryAtPath:booksDir
  withIntermediateDirectories:YES
                   attributes:nil
                        error:nil];

    for (NSString *name in items) {
        if ([name hasPrefix:@"."]) continue;
        NSString *src = [inboxDir stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:src isDirectory:&isDir] || isDir) continue;

        NSString *dst = [booksDir stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:dst]) {
            NSString *stem = [name stringByDeletingPathExtension];
            NSString *ext = [name pathExtension];
            for (int n = 1; n < 1000; n++) {
                NSString *alt = ext.length > 0
                    ? [NSString stringWithFormat:@"%@-%d.%@", stem, n, ext]
                    : [NSString stringWithFormat:@"%@-%d", stem, n];
                NSString *cand = [booksDir stringByAppendingPathComponent:alt];
                if (![fm fileExistsAtPath:cand]) {
                    dst = cand;
                    break;
                }
            }
        }

        NSError *err = nil;
        if ([fm moveItemAtPath:src toPath:dst error:&err]) {
            @synchronized (g_pending_open_files) {
                [g_pending_open_files addObject:dst];
            }
        }
    }
}

@interface KOiOSRuntimeObserver : NSObject
@property (nonatomic, strong) MPVolumeView *volumeView;
@property (nonatomic, weak) UISlider *volumeSlider;
@property (nonatomic, assign) float baselineVolume;
@property (nonatomic, assign) BOOL resettingVolume;
@property (nonatomic, assign) BOOL observingVolume;
+ (instancetype)shared;
- (void)start;
- (void)updateVolumeObserver;
@end

@implementation KOiOSRuntimeObserver

+ (instancetype)shared {
    static KOiOSRuntimeObserver *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[KOiOSRuntimeObserver alloc] init];
        g_pending_open_files = [NSMutableArray array];
    });
    return inst;
}

- (void)start {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self
           selector:@selector(onMemoryWarning:)
               name:UIApplicationDidReceiveMemoryWarningNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(onDidBecomeActive:)
               name:UIApplicationDidBecomeActiveNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(onWillResignActive:)
               name:UIApplicationWillResignActiveNotification
             object:nil];

    [UIApplication sharedApplication].idleTimerDisabled = g_want_idle_disabled;
    [self updateVolumeObserver];
}

- (void)onMemoryWarning:(NSNotification *)note {
    (void)note;
    atomic_fetch_add(&g_memory_warnings, 1);
}

- (void)onDidBecomeActive:(NSNotification *)note {
    (void)note;
    [UIApplication sharedApplication].idleTimerDisabled = g_want_idle_disabled;
    ko_import_inbox_files();
    [self updateVolumeObserver];
}

- (void)onWillResignActive:(NSNotification *)note {
    (void)note;
    [UIApplication sharedApplication].idleTimerDisabled = NO;
}

- (void)setupHiddenVolumeView {
    if (self.volumeView) return;
    MPVolumeView *vv = [[MPVolumeView alloc] initWithFrame:CGRectMake(-2000.0, -2000.0, 1.0, 1.0)];
    vv.alpha = 0.01;
    UIWindow *win = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *w in ws.windows) {
                if (w.isKeyWindow) { win = w; break; }
            }
            if (!win && ws.windows.count > 0) win = ws.windows.firstObject;
        }
        if (win) break;
    }
    if (win) {
        [win addSubview:vv];
        self.volumeView = vv;
        for (UIView *sub in vv.subviews) {
            if ([sub isKindOfClass:[UISlider class]]) {
                self.volumeSlider = (UISlider *)sub;
                break;
            }
        }
    }
}

- (void)updateVolumeObserver {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    if (!g_volume_keys_enabled) {
        if (self.observingVolume) {
            @try { [session removeObserver:self forKeyPath:@"outputVolume"]; } @catch (NSException *e) {}
            self.observingVolume = NO;
        }
        return;
    }

    NSError *err = nil;
    [session setCategory:AVAudioSessionCategoryAmbient
             withOptions:AVAudioSessionCategoryOptionMixWithOthers
                   error:&err];
    [session setActive:YES error:&err];

    [self setupHiddenVolumeView];

    float cur = session.outputVolume;
    /* Keep baseline away from 0.0/1.0 rails so both up & down presses register. */
    if (cur < 0.1f || cur > 0.9f) {
        cur = 0.5f;
        if (self.volumeSlider) {
            self.resettingVolume = YES;
            self.volumeSlider.value = cur;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(150 * NSEC_PER_MSEC)),
                           dispatch_get_main_queue(), ^{
                self.resettingVolume = NO;
            });
        }
    }
    self.baselineVolume = cur;

    if (!self.observingVolume) {
        [session addObserver:self
                  forKeyPath:@"outputVolume"
                     options:NSKeyValueObservingOptionNew
                     context:nil];
        self.observingVolume = YES;
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context {
    (void)object; (void)context;
    if (![keyPath isEqualToString:@"outputVolume"]) return;
    if (!g_volume_keys_enabled || self.resettingVolume) return;
    if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) return;

    float newVol = [change[NSKeyValueChangeNewKey] floatValue];
    float delta = newVol - self.baselineVolume;
    if (fabsf(delta) < 0.005f) return;

    if (delta > 0.0f) {
        ko_push_sdl_key(SDLK_PAGEUP, SDL_SCANCODE_PAGEUP);
    } else {
        ko_push_sdl_key(SDLK_PAGEDOWN, SDL_SCANCODE_PAGEDOWN);
    }

    if (self.volumeSlider) {
        float target = self.baselineVolume;
        self.resettingVolume = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            self.volumeSlider.value = target;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(120 * NSEC_PER_MSEC)),
                           dispatch_get_main_queue(), ^{
                self.resettingVolume = NO;
            });
        });
    }
}

@end

KO_EXPORT double ko_ios_get_brightness(void) {
    __block double val = 0.5;
    ko_run_on_main_sync(^{
        val = (double)[UIScreen mainScreen].brightness;
    });
    if (val < 0.0) val = 0.0;
    if (val > 1.0) val = 1.0;
    return val;
}

KO_EXPORT void ko_ios_set_brightness(double level) {
    if (level < 0.0) level = 0.0;
    if (level > 1.0) level = 1.0;
    CGFloat target = (CGFloat)level;
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIScreen mainScreen].brightness = target;
    });
}

KO_EXPORT int ko_ios_get_battery_capacity(void) {
    __block int pct = 100;
    ko_run_on_main_sync(^{
        UIDevice *dev = [UIDevice currentDevice];
        if (!dev.batteryMonitoringEnabled) {
            dev.batteryMonitoringEnabled = YES;
        }
        float lvl = dev.batteryLevel;
        if (lvl >= 0.0f) {
            pct = (int)(lvl * 100.0f + 0.5f);
            if (pct < 0) pct = 0;
            if (pct > 100) pct = 100;
        }
    });
    return pct;
}

KO_EXPORT int ko_ios_is_charging(void) {
    __block int charging = 0;
    ko_run_on_main_sync(^{
        UIDevice *dev = [UIDevice currentDevice];
        if (!dev.batteryMonitoringEnabled) {
            dev.batteryMonitoringEnabled = YES;
        }
        UIDeviceBatteryState state = dev.batteryState;
        charging = (state == UIDeviceBatteryStateCharging ||
                    state == UIDeviceBatteryStateFull) ? 1 : 0;
    });
    return charging;
}

KO_EXPORT double ko_ios_get_screen_dpi(void) {
    struct utsname sysinfo;
    if (uname(&sysinfo) == 0) {
        const char *m = sysinfo.machine;
        /* iPad mini 2/3/4/5/6/7 all have 326 PPI Retina displays:
         * iPad mini 4 is iPad5,1 (Wi-Fi) and iPad5,2 (Cellular). */
        if (strncmp(m, "iPad4,4", 7) == 0 || strncmp(m, "iPad4,5", 7) == 0 ||
            strncmp(m, "iPad4,6", 7) == 0 || strncmp(m, "iPad4,7", 7) == 0 ||
            strncmp(m, "iPad4,8", 7) == 0 || strncmp(m, "iPad4,9", 7) == 0 ||
            strncmp(m, "iPad5,1", 7) == 0 || strncmp(m, "iPad5,2", 7) == 0 ||
            strncmp(m, "iPad11,1", 8) == 0 || strncmp(m, "iPad11,2", 8) == 0 ||
            strncmp(m, "iPad14,1", 8) == 0 || strncmp(m, "iPad14,2", 8) == 0 ||
            strncmp(m, "iPad16,1", 8) == 0 || strncmp(m, "iPad16,2", 8) == 0) {
            return 326.0;
        }
    }

    __block double dpi = 264.0;
    ko_run_on_main_sync(^{
        CGFloat scale = [UIScreen mainScreen].nativeScale;
        if ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad) {
            dpi = (scale >= 2.0) ? 264.0 : 132.0;
        } else {
            dpi = (scale >= 3.0) ? 458.0 : ((scale >= 2.0) ? 326.0 : 163.0);
        }
    });
    return dpi;
}

KO_EXPORT void ko_ios_set_idle_timer_disabled(int disabled) {
    g_want_idle_disabled = (disabled != 0);
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIApplication sharedApplication].idleTimerDisabled = g_want_idle_disabled;
    });
}

KO_EXPORT void ko_ios_set_volume_keys_enabled(int enabled) {
    g_volume_keys_enabled = (enabled != 0);
    dispatch_async(dispatch_get_main_queue(), ^{
        [[KOiOSRuntimeObserver shared] updateVolumeObserver];
    });
}

KO_EXPORT int ko_ios_consume_memory_warning(void) {
    return atomic_exchange(&g_memory_warnings, 0);
}

/* mode: 0 = unlocked (all), 1 = portrait, 2 = landscape */
KO_EXPORT void ko_ios_set_orientation_lock(int mode) {
    const char *orient = "Portrait PortraitUpsideDown LandscapeLeft LandscapeRight";
    if (mode == 1) {
        orient = "Portrait PortraitUpsideDown";
    } else if (mode == 2) {
        orient = "LandscapeLeft LandscapeRight";
    }
    SDL_SetHint(SDL_HINT_ORIENTATIONS, orient);
    dispatch_async(dispatch_get_main_queue(), ^{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [UIViewController attemptRotationToDeviceOrientation];
#pragma clang diagnostic pop
    });
}

KO_EXPORT const char *ko_ios_pop_pending_open_file(void) {
    if (!g_pending_open_files) return NULL;
    NSString *next = nil;
    @synchronized (g_pending_open_files) {
        if (g_pending_open_files.count > 0) {
            next = g_pending_open_files.firstObject;
            [g_pending_open_files removeObjectAtIndex:0];
        }
    }
    if (!next) return NULL;
    const char *utf8 = [next fileSystemRepresentation];
    if (!utf8) return NULL;
    strncpy(g_last_open_path, utf8, PATH_MAX - 1);
    g_last_open_path[PATH_MAX - 1] = '\0';
    return g_last_open_path;
}

KO_EXPORT void ko_ios_seed_user_dirs(const char *app_dir_c, const char *home_dir_c) {
    if (!app_dir_c || !home_dir_c) return;

    @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *appDir = [NSString stringWithUTF8String:app_dir_c];
        NSString *homeDir = [NSString stringWithUTF8String:home_dir_c];
        g_home_dir = homeDir;

        /* Create user-accessible directories in Documents/ (visible in Files app). */
        for (NSString *sub in @[@"Books", @"plugins", @"fonts", @"patches"]) {
            NSString *dir = [homeDir stringByAppendingPathComponent:sub];
            [fm createDirectoryAtPath:dir
          withIntermediateDirectories:YES
                           attributes:nil
                                error:nil];
        }

        /* Seed bundled plugins (e.g. simpleui.koplugin) into writable Documents/plugins/
         * on first launch so SimpleUI's built-in updater works in-place. */
        NSString *bundledRoot = [appDir stringByAppendingPathComponent:@"bundled_plugins"];
        NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:bundledRoot error:nil];
        for (NSString *name in items) {
            if (![name hasSuffix:@".koplugin"]) continue;
            NSString *src = [bundledRoot stringByAppendingPathComponent:name];
            NSString *dst = [[homeDir stringByAppendingPathComponent:@"plugins"]
                                stringByAppendingPathComponent:name];
            if (![fm fileExistsAtPath:dst]) {
                NSError *err = nil;
                if (![fm copyItemAtPath:src toPath:dst error:&err]) {
                    fprintf(stderr, "[iOS loader]: failed to seed %s: %s\n",
                            [name UTF8String],
                            [[err localizedDescription] UTF8String]);
                }
            }
        }

        /* Import any books dropped into Documents/Inbox/ via Share Sheet. */
        ko_import_inbox_files();

        /* Start runtime observer (volume keys, idle timer, memory warnings, inbox). */
        dispatch_async(dispatch_get_main_queue(), ^{
            [[KOiOSRuntimeObserver shared] start];
        });
    }
}

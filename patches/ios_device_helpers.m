/* Native iOS device helpers for KOReader (brightness, battery, Retina DPI,
 * and first-launch seeding of writable Documents/{plugins,fonts,patches}).
 *
 * Exported with visibility("default") + used so Release builds never strip
 * symbols invoked via LuaJIT FFI (ffi.C.ko_ios_*).
 */

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <sys/utsname.h>
#include <string.h>

#define KO_EXPORT __attribute__((visibility("default"), used))

static void ko_run_on_main_sync(void (^block)(void)) {
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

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

KO_EXPORT void ko_ios_seed_user_dirs(const char *app_dir_c, const char *home_dir_c) {
    if (!app_dir_c || !home_dir_c) return;

    @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *appDir = [NSString stringWithUTF8String:app_dir_c];
        NSString *homeDir = [NSString stringWithUTF8String:home_dir_c];

        /* Create user-accessible directories in Documents/ (visible in Files app). */
        for (NSString *sub in @[@"plugins", @"fonts", @"patches"]) {
            NSString *dir = [homeDir stringByAppendingPathComponent:sub];
            [fm createDirectoryAtPath:dir
          withIntermediateDirectories:YES
                           attributes:nil
                                error:nil];
        }

        /* Seed bundled plugins (e.g. simpleui.koplugin) into writable Documents/plugins/
         * on first launch so in-app updates (SimpleUI About -> Check for Updates) work
         * without needing to rebuild the IPA. */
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
    }
}

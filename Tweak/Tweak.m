// 滚 Gun tweak: injected into SpringBoard. Triggered by the Control
// Center module via Darwin notification. Cleans background apps and
// removes their app-switcher cards.
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <sys/sysctl.h>
#import <signal.h>
#import <objc/runtime.h>

#define PROC_PIDTASKINFO 4
struct proc_taskinfo {
    uint64_t pti_virtual_size;
    uint64_t pti_resident_size;
    uint64_t pti_total_user;
    uint64_t pti_total_system;
    uint64_t pti_threads_user;
    uint64_t pti_threads_system;
    int32_t pti_policy;
    int32_t pti_faults;
    int32_t pti_pageins;
    int32_t pti_cow_faults;
    int32_t pti_messages_sent;
    int32_t pti_messages_received;
    int32_t pti_messages_mach;
    int32_t pti_csw;
    int32_t pti_threadnum;
    int32_t pti_numrunning;
    int32_t pti_priority;
};
extern int proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int buffersize);
extern int proc_pidpath(int pid, void *buffer, uint32_t buffersize);

static void GunLog(NSString *event) {
    NSString *dir = @"/var/mobile/Library/Gun";
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
        withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *line = [NSString stringWithFormat:@"%@ %@\n",
        [NSDate date], event];
    NSString *path = [dir stringByAppendingPathComponent:@"debug.log"];
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!fh) {
        [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        return;
    }
    [fh seekToEndOfFile];
    [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    [fh closeFile];
}

static BOOL GunIsProtected(NSString *bundleID) {
    if (!bundleID.length) return YES;
    if ([bundleID hasPrefix:@"com.opa334."]) return YES; // TrollStore/Dopamine/CCSupport
    if ([bundleID isEqualToString:@"com.apple.springboard"]) return YES;
    if ([bundleID isEqualToString:@"com.jiong.gun"]) return YES;
    if ([bundleID isEqualToString:@"com.jiong.gun.tweak"]) return YES;
    return NO;
}

// bundleID -> bundlePath for all installed apps except protected ones.
static NSDictionary<NSString *, NSString *> *GunTargetApps(void) {
    NSMutableDictionary<NSString *, NSString *> *result = [NSMutableDictionary dictionary];
    Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
    if (!wsClass) return result;
    id ws = [wsClass performSelector:@selector(defaultWorkspace)];
    NSArray *apps = [ws performSelector:@selector(allApplications)];
    for (id proxy in apps) {
        NSString *bundleID = [proxy performSelector:@selector(bundleIdentifier)];
        if (GunIsProtected(bundleID)) continue;
        NSURL *url = [proxy performSelector:@selector(bundleURL)];
        if (url.path) result[bundleID] = url.path;
    }
    return result;
}

// pid -> bundleID for running target-app processes; resident bytes out.
static NSDictionary<NSNumber *, NSString *> *GunTargetProcesses(
        NSDictionary<NSString *, NSString *> *apps, uint64_t *residentOut) {
    NSMutableDictionary<NSNumber *, NSString *> *result = [NSMutableDictionary dictionary];
    uint64_t resident = 0;
    NSArray<NSString *> *paths = [apps.allValues sortedArrayUsingComparator:
        ^NSComparisonResult(NSString *a, NSString *b) {
            return [@(b.length) compare:@(a.length)];
        }];
    NSMutableDictionary<NSString *, NSString *> *idByPath = [NSMutableDictionary dictionary];
    for (NSString *bundleID in apps) idByPath[apps[bundleID]] = bundleID;

    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
    size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0 || size == 0) {
        if (residentOut) *residentOut = 0;
        return result;
    }
    size += size / 8;
    struct kinfo_proc *procs = malloc(size);
    if (!procs) { if (residentOut) *residentOut = 0; return result; }
    if (sysctl(mib, 4, procs, &size, NULL, 0) != 0) {
        free(procs);
        if (residentOut) *residentOut = 0;
        return result;
    }
    pid_t selfPid = getpid();
    size_t count = size / sizeof(struct kinfo_proc);
    for (size_t i = 0; i < count; i++) {
        pid_t pid = procs[i].kp_proc.p_pid;
        if (pid <= 1 || pid == selfPid) continue;
        char pathBuf[4096] = {0};
        if (proc_pidpath(pid, pathBuf, sizeof(pathBuf)) <= 0) continue;
        NSString *path = [NSString stringWithUTF8String:pathBuf];
        for (NSString *bundle in paths) {
            if ([path hasPrefix:bundle]) {
                result[@(pid)] = idByPath[bundle];
                struct proc_taskinfo info;
                if (proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, sizeof(info)) == sizeof(info)) {
                    resident += info.pti_resident_size;
                }
                break;
            }
        }
    }
    free(procs);
    if (residentOut) *residentOut = resident;
    return result;
}

// Extract bundle ID from an SBAppLayout, trying several private shapes.
static NSString *GunLayoutBundleID(id layout) {
    // rolesToLayoutItemsMap: NSDictionary role -> SBDisplayItem
    id map = nil;
    if ([layout respondsToSelector:@selector(rolesToLayoutItemsMap)]) {
        map = [layout performSelector:@selector(rolesToLayoutItemsMap)];
    }
    if (!map) {
        @try { map = [layout valueForKey:@"rolesToLayoutItemsMap"]; } @catch (__unused NSException *e) {}
    }
    if ([map isKindOfClass:[NSDictionary class]]) {
        for (id item in [(NSDictionary *)map allValues]) {
            if ([item respondsToSelector:@selector(bundleIdentifier)]) {
                NSString *bid = [item performSelector:@selector(bundleIdentifier)];
                if (bid.length) return bid;
            }
        }
    }
    // allItems / displayItems: NSArray of SBDisplayItem
    for (NSString *selName in @[@"allItems", @"displayItems", @"items"]) {
        SEL sel = NSSelectorFromString(selName);
        if (![layout respondsToSelector:sel]) continue;
        id items = [layout performSelector:sel];
        if (![items isKindOfClass:[NSArray class]]) continue;
        for (id item in (NSArray *)items) {
            if ([item respondsToSelector:@selector(bundleIdentifier)]) {
                NSString *bid = [item performSelector:@selector(bundleIdentifier)];
                if (bid.length) return bid;
            }
        }
    }
    if ([layout respondsToSelector:@selector(bundleIdentifier)]) {
        return [layout performSelector:@selector(bundleIdentifier)];
    }
    return nil;
}

// Remove app-switcher cards for every non-protected app layout.
// Cards outlive processes, so this is not limited to just-killed apps.
static NSUInteger GunRemoveSwitcherCards(void) {
    Class cls = NSClassFromString(@"SBMainSwitcherViewController");
    if (!cls || ![cls respondsToSelector:@selector(sharedInstance)]) {
        GunLog(@"switcher class unavailable");
        return 0;
    }
    id switcher = [cls performSelector:@selector(sharedInstance)];
    if (!switcher) { GunLog(@"switcher instance nil"); return 0; }
    NSArray *layouts = nil;
    for (NSString *selName in @[@"recentAppLayouts", @"appLayouts", @"_recentAppLayouts"]) {
        SEL sel = NSSelectorFromString(selName);
        if ([switcher respondsToSelector:sel]) {
            layouts = [switcher performSelector:sel];
            if (layouts.count) break;
        }
    }
    if (!layouts.count) {
        @try { layouts = [switcher valueForKey:@"recentAppLayouts"]; } @catch (__unused NSException *e) {}
    }
    GunLog([NSString stringWithFormat:@"switcher layouts=%lu deleteApi=%d",
        (unsigned long)layouts.count,
        [switcher respondsToSelector:@selector(_deleteAppLayout:forReason:)]]);
    if (!layouts.count ||
        ![switcher respondsToSelector:@selector(_deleteAppLayout:forReason:)]) {
        return 0;
    }
    NSUInteger removed = 0;
    for (id layout in [layouts copy]) {
        NSString *bundleID = GunLayoutBundleID(layout);
        if (!bundleID) { GunLog(@"layout bundleID unknown"); continue; }
        if (GunIsProtected(bundleID)) continue;
        NSMethodSignature *sig = [switcher methodSignatureForSelector:
            @selector(_deleteAppLayout:forReason:)];
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
        inv.target = switcher;
        inv.selector = @selector(_deleteAppLayout:forReason:);
        long long reason = 1;
        [inv setArgument:&layout atIndex:2];
        [inv setArgument:&reason atIndex:3];
        [inv invoke];
        removed++;
    }
    return removed;
}

static void GunShowToast(NSString *text) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = nil;
        for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive) {
                for (UIWindow *w in scene.windows) {
                    if (w.isKeyWindow) { window = w; break; }
                }
            }
            if (window) break;
        }
        if (!window) window = [UIApplication sharedApplication].windows.firstObject;
        if (!window) return;
        UILabel *label = [[UILabel alloc] init];
        label.text = text;
        label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        label.textColor = [UIColor whiteColor];
        label.textAlignment = NSTextAlignmentCenter;
        label.backgroundColor = [UIColor colorWithWhite:0 alpha:0.72];
        label.layer.cornerRadius = 18;
        label.layer.masksToBounds = YES;
        label.numberOfLines = 2;
        CGFloat w = MIN(window.bounds.size.width - 64, 340);
        label.frame = CGRectMake((window.bounds.size.width - w) / 2,
                                 window.bounds.size.height - 170, w, 56);
        label.alpha = 0;
        [window addSubview:label];
        [UIView animateWithDuration:0.25 animations:^{ label.alpha = 1; }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.3 animations:^{ label.alpha = 0; }
                             completion:^(BOOL finished) { [label removeFromSuperview]; }];
        });
    });
}

static void GunClean(void) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary<NSString *, NSString *> *apps = GunTargetApps();
        uint64_t resident = 0;
        NSDictionary<NSNumber *, NSString *> *targets = GunTargetProcesses(apps, &resident);
        NSSet<NSString *> *hitApps = [NSSet setWithArray:targets.allValues];
        for (NSNumber *pid in targets) kill(pid.intValue, SIGTERM);
        usleep(450000);
        NSDictionary<NSNumber *, NSString *> *survivors = GunTargetProcesses(apps, NULL);
        for (NSNumber *pid in survivors) {
            if (targets[pid]) kill(pid.intValue, SIGKILL);
        }
        __block NSUInteger cards = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            cards = GunRemoveSwitcherCards();
        });
        double mb = resident / 1048576.0;
        GunLog([NSString stringWithFormat:
            @"clean apps=%lu procs=%lu cards=%lu mb=%.0f",
            (unsigned long)hitApps.count, (unsigned long)targets.count,
            (unsigned long)cards, mb]);
        GunShowToast(hitApps.count > 0
            ? [NSString stringWithFormat:@"滚 · 已清理 %lu 个应用 · %lu 个进程\n释放约 %.0f MB",
               (unsigned long)hitApps.count, (unsigned long)targets.count, mb]
            : @"滚 · 后台很干净，无需清理");
    });
}

static void GunNotificationCallback(CFNotificationCenterRef center, void *observer,
                                    CFNotificationName name, const void *object,
                                    CFDictionaryRef userInfo) {
    GunClean();
}

__attribute__((constructor)) static void GunInit(void) {
    @autoreleasepool {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
            NULL, GunNotificationCallback,
            CFSTR("com.jiong.gun.clean"), NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
        GunLog(@"loaded");
    }
}

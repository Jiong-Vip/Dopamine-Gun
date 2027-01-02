// 滚 Gun tweak: injected into SpringBoard. Triggered by the Control
// Center module via Darwin notification. Cleans background apps and
// removes their app-switcher cards and clears all notifications.
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <sys/sysctl.h>
#import <signal.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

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
// iOS 16: SBMainSwitcherControllerCoordinator; older: ViewController.
// Cards outlive processes, so this is not limited to just-killed apps.
static NSUInteger GunRemoveSwitcherCards(void) {
    id switcher = nil;
    for (NSString *clsName in @[@"SBMainSwitcherControllerCoordinator",
                                @"SBMainSwitcherViewController"]) {
        Class cls = NSClassFromString(clsName);
        if (cls && [cls respondsToSelector:@selector(sharedInstance)]) {
            switcher = [cls performSelector:@selector(sharedInstance)];
            if (switcher) break;
        }
    }
    if (!switcher) { GunLog(@"switcher instance nil"); return 0; }
    if (![switcher respondsToSelector:@selector(recentAppLayouts)]) {
        GunLog(@"switcher recentAppLayouts unavailable");
        return 0;
    }
    NSArray *layouts = [switcher performSelector:@selector(recentAppLayouts)];
    BOOL canDeleteByID = [switcher respondsToSelector:
        @selector(_deleteAppLayoutsMatchingBundleIdentifier:)];
    GunLog([NSString stringWithFormat:@"switcher class=%@ layouts=%lu deleteByID=%d",
        NSStringFromClass([switcher class]),
        (unsigned long)layouts.count, canDeleteByID]);
    if (!layouts.count || !canDeleteByID) return 0;
    NSMutableSet<NSString *> *done = [NSMutableSet set];
    NSUInteger removed = 0;
    for (id layout in [layouts copy]) {
        NSString *bundleID = GunLayoutBundleID(layout);
        if (!bundleID || GunIsProtected(bundleID)) continue;
        if ([done containsObject:bundleID]) continue;
        [done addObject:bundleID];
        [switcher performSelector:@selector(_deleteAppLayoutsMatchingBundleIdentifier:)
                       withObject:bundleID];
        removed++;
    }
    return removed;
}


// --- Notification Center clearing ---
// Capture the NCNotificationMasterList instance SpringBoard creates, then
// ask its section lists to clear all requests (same path as the system
// "Clear All Notifications" action). All calls are guarded; if the
// instance or methods are unavailable we only log and skip.
static __weak id GunMasterList = nil;
static __weak id GunListVC = nil;
static NSMutableArray *GunSections = nil;
// Hooks are added directly on the target class (never swizzling an
// inherited method, which would affect the superclass globally) and
// call through to super.
static id GunSuperInit(id self, SEL _cmd) {
    struct objc_super sup = { self, class_getSuperclass(object_getClass(self)) };
    return ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
}
static IMP GunOrigMasterInit = NULL;
static IMP GunOrigSectionInit = NULL;
static id GunMasterInitHook(id self, SEL _cmd) {
    id result = GunOrigMasterInit
        ? ((id (*)(id, SEL))GunOrigMasterInit)(self, _cmd)
        : GunSuperInit(self, _cmd);
    GunMasterList = result ?: self;
    return result;
}

static id GunSectionInitWithTitleHook(id self, SEL _cmd, id title, unsigned long long type) {
    id result = GunOrigSectionInit
        ? ((id (*)(id, SEL, id, unsigned long long))GunOrigSectionInit)(self, _cmd, title, type)
        : self;
    id obj = result ?: self;
    if (!GunSections) GunSections = [NSMutableArray array];
    if (![GunSections containsObject:obj]) [GunSections addObject:obj];
    return result;
}
static NSMutableDictionary *GunOrigIMPs = nil;
static IMP GunOrigFor(id self, SEL _cmd) {
    NSString *key = [NSString stringWithFormat:@"%@/%@",
                     NSStringFromClass(object_getClass(self)),
                     NSStringFromSelector(_cmd)];
    NSValue *v = GunOrigIMPs[key];
    return v ? (IMP)v.pointerValue : NULL;
}
static id GunVCInitHook(id self, SEL _cmd) {
    IMP orig = GunOrigFor(self, _cmd);
    id result = orig ? ((id (*)(id, SEL))orig)(self, _cmd)
                     : GunSuperInit(self, _cmd);
    GunListVC = result ?: self;
    return result;
}
static void GunVCViewDidLoadHook(id self, SEL _cmd) {
    GunListVC = self;
    IMP orig = GunOrigFor(self, _cmd);
    if (orig) { ((void (*)(id, SEL))orig)(self, _cmd); return; }
    struct objc_super sup = { self, class_getSuperclass(object_getClass(self)) };
    ((void (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
}
// Swizzle only if the method is defined directly on cls; otherwise add
// an override. Never touch an inherited method implementation.
static IMP GunHookMethod(Class cls, SEL sel, IMP hook, const char *types) {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    Method found = NULL;
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(methods[i]) == sel) { found = methods[i]; break; }
    }
    IMP orig = NULL;
    if (found) {
        orig = method_setImplementation(found, hook);
        if (!GunOrigIMPs) GunOrigIMPs = [NSMutableDictionary dictionary];
        NSString *key = [NSString stringWithFormat:@"%@/%@",
                         NSStringFromClass(cls), NSStringFromSelector(sel)];
        GunOrigIMPs[key] = [NSValue valueWithPointer:(void *)orig];
    }
    else class_addMethod(cls, sel, hook, types);
    free(methods);
    return orig;
}
static BOOL GunCaptureInstalled = NO;
static void GunMasterSetDelegateHook(id self, SEL _cmd, id delegate) {
    GunMasterList = self;
    IMP orig = GunOrigFor(self, _cmd);
    if (orig) ((void (*)(id, SEL, id))orig)(self, _cmd, delegate);
}
static void GunMasterScrollHook(id self, SEL _cmd, id scrollView) {
    GunMasterList = self;
    IMP orig = GunOrigFor(self, _cmd);
    if (orig) ((void (*)(id, SEL, id))orig)(self, _cmd, scrollView);
}
static void GunInstallNotificationCapture(void) {
    if (GunCaptureInstalled) return;
    // Notification classes may not be loaded when the tweak constructor
    // runs; load the framework explicitly so NSClassFromString works.
    dlopen("/System/Library/PrivateFrameworks/UserNotificationsUIKit.framework/UserNotificationsUIKit",
           RTLD_NOW);
    Class cls = NSClassFromString(@"NCNotificationMasterList");
    if (cls) {
        GunOrigMasterInit = GunHookMethod(cls, @selector(init),
                                          (IMP)GunMasterInitHook, "@@:");
        GunHookMethod(cls, @selector(setDelegate:),
                      (IMP)GunMasterSetDelegateHook, "v@:@");
        GunHookMethod(cls, @selector(scrollViewDidScroll:),
                      (IMP)GunMasterScrollHook, "v@:@");
    }
    Class secCls = NSClassFromString(@"NCNotificationStructuredSectionList");
    if (secCls) GunOrigSectionInit = GunHookMethod(
        secCls, @selector(initWithTitle:sectionType:),
        (IMP)GunSectionInitWithTitleHook, "@@:@Q");
    for (NSString *name in @[@"NCNotificationStructuredListViewController",
                             @"NCNotificationCombinedListViewController",
                             @"CSCombinedListViewController"]) {
        Class vcCls = NSClassFromString(name);
        if (!vcCls) continue;
        GunHookMethod(vcCls, @selector(init), (IMP)GunVCInitHook, "@@:");
        GunHookMethod(vcCls, @selector(viewDidLoad), (IMP)GunVCViewDidLoadHook, "v@:");
    }
    GunCaptureInstalled = (cls != nil);
    GunLog([NSString stringWithFormat:@"notif capture installed=%d master=%@ sec=%@",
            GunCaptureInstalled, cls, secCls]);
}

static NSUInteger GunSectionCount(id section) {
    NSUInteger total = 0;
    @try {
        NSArray *groups = [section valueForKey:@"notificationGroups"];
        for (id group in groups) {
            NSArray *reqs = nil;
            @try { reqs = [group valueForKey:@"notificationRequests"]; } @catch (__unused id e) {}
            total += reqs.count ?: 1;
        }
    } @catch (__unused id e) {}
    return total;
}


static void GunLogClearSelectors(id obj, NSString *label) {
    if (!obj) return;
    NSMutableArray *hits = [NSMutableArray array];
    Class cls = object_getClass(obj);
    while (cls && cls != [NSObject class]) {
        unsigned int count = 0;
        Method *methods = class_copyMethodList(cls, &count);
        for (unsigned int i = 0; i < count; i++) {
            NSString *name = NSStringFromSelector(method_getName(methods[i]));
            NSString *low = name.lowercaseString;
            if ([low containsString:@"clear"] || [low containsString:@"dismissall"] ||
                [low containsString:@"removeall"])
                [hits addObject:[NSString stringWithFormat:@"%@.%@", NSStringFromClass(cls), name]];
        }
        free(methods);
        cls = class_getSuperclass(cls);
    }
    GunLog([NSString stringWithFormat:@"notif selectors %@ %@", label,
            [hits componentsJoinedByString:@","]]);
}

// Returns number of notifications cleared, or -1 if unavailable.
static NSInteger GunClearNotifications(void) {
    NSMutableArray *sections = [NSMutableArray array];
    if (GunSections) [sections addObjectsFromArray:GunSections];
    id master = GunMasterList;
    if (master) {
        for (NSString *key in @[@"incomingSectionList", @"historySectionList",
                                @"missedSectionList", @"currentDigestSectionList",
                                @"upcomingDigestSectionList", @"upcomingMissedSectionList"]) {
            id section = nil;
            @try { section = [master valueForKey:key]; } @catch (__unused id e) {}
            if (section && ![sections containsObject:section]) [sections addObject:section];
        }
    }
    NSUInteger total = 0;
    for (id section in sections) total += GunSectionCount(section);
    GunLogClearSelectors(master, @"master");
    GunLogClearSelectors(GunListVC, @"vc");
    GunLogClearSelectors(sections.firstObject, @"section");
    BOOL acted = NO;
    // Preferred: list view controller / master clear-all (system path).
    for (id target in @[GunListVC ?: [NSNull null], master ?: [NSNull null]]) {
        if ([target isKindOfClass:[NSNull class]]) continue;
        for (NSString *selName in @[@"_clearAllNotificationRequests",
                                    @"clearAllNotificationRequests",
                                    @"clearAllNotifications",
                                    @"_clearAllNotifications",
                                    @"removeAllNotificationRequests",
                                    @"clearNotificationRequests",
                                    @"dismissAllNotifications",
                                    @"clearAll"]) {
            SEL sel = NSSelectorFromString(selName);
            if ([target respondsToSelector:sel]) {
                [target performSelector:sel];
                acted = YES;
                GunLog([NSString stringWithFormat:@"notif clear via %@ %@",
                        NSStringFromClass([target class]), selName]);
                break;
            }
        }
        if (acted) break;
    }
    if (!acted) {
        for (id section in sections) {
            for (NSString *selName in @[@"clearAllNotificationRequests",
                                        @"_clearAllNotificationRequests",
                                        @"clearAllNotifications",
                                        @"removeAllNotificationRequests",
                                        @"clearNotificationRequests",
                                        @"clearAll"]) {
                SEL sel = NSSelectorFromString(selName);
                if ([section respondsToSelector:sel]) {
                    [section performSelector:sel];
                    acted = YES;
                    break;
                }
            }
        }
        if (acted) GunLog(@"notif clear via sections");
    }
    GunLog([NSString stringWithFormat:
        @"notif master=%@ vc=%@ sections=%lu counted=%lu acted=%d",
        master, GunListVC, (unsigned long)sections.count,
        (unsigned long)total, acted]);
    return acted ? (NSInteger)total : -1;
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
        label.layer.cornerRadius = 22;
        label.layer.masksToBounds = YES;
        label.numberOfLines = 1;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.7;
        CGSize textSize = [text sizeWithAttributes:@{NSFontAttributeName: label.font}];
        CGFloat w = MIN(window.bounds.size.width - 48, textSize.width + 40);
        label.frame = CGRectMake((window.bounds.size.width - w) / 2,
                                 window.bounds.size.height - 140, w, 44);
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
        __block NSInteger notifs = -1;
        dispatch_sync(dispatch_get_main_queue(), ^{
            cards = GunRemoveSwitcherCards();
            notifs = GunClearNotifications();
        });
        double mb = resident / 1048576.0;
        GunLog([NSString stringWithFormat:
            @"clean apps=%lu procs=%lu cards=%lu mb=%.0f notifs=%ld",
            (unsigned long)hitApps.count, (unsigned long)targets.count,
            (unsigned long)cards, mb, (long)notifs]);
        if (hitApps.count > 0 || notifs > 0) {
            GunShowToast([NSString stringWithFormat:
                @"滚 · %lu 应用 · %lu 进程 · %.0f MB · 通知 %ld",
                (unsigned long)hitApps.count, (unsigned long)targets.count,
                mb, (long)MAX(notifs, 0)]);
        } else {
            GunShowToast(@"滚 · 后台很干净 · 通知 0");
        }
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
        GunInstallNotificationCapture();
        // Retry shortly after SpringBoard finishes launching, in case the
        // notification stack was not ready at constructor time.
        for (NSNumber *delay in @[@2, @10]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                dispatch_get_main_queue(), ^{ GunInstallNotificationCapture(); });
        }
        GunLog(@"loaded");
    }
}

#import "MTWQAccess.h"
#import "MTHotd0g.h"
#import "MTBuildFlags.h"
#import <dlfcn.h>
#import <errno.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <sys/file.h>
#import <unistd.h>
typedef void *xpc_object_t;
extern xpc_object_t xpc_string_create(const char *string);

typedef struct __SecTask *SecTaskRef;
extern SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task, CFStringRef entitlement, CFErrorRef *error);

static NSString *gAppGroup = nil;
static BOOL gCheckedGroup = NO;
static NSString *gLastError = nil;
static NSMutableDictionary<NSString *, NSNumber *> *gGrants = nil;
static NSMutableArray<NSString *> *gGrantOrder = nil;
static NSRecursiveLock *gLock = nil;

static NSString *MTWQCanonical(NSString *path) {
    NSString *p = path.stringByStandardizingPath;
    if ([p hasPrefix:@"/var/"]) p = [@"/private" stringByAppendingString:p];
    return p;
}

static NSString *MTWQGroup(void) {
    if (gCheckedGroup) return gAppGroup;
    gCheckedGroup = YES;
    SecTaskRef task = SecTaskCreateFromSelf(kCFAllocatorDefault);
    if (!task) return nil;
    CFTypeRef value = SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.security.application-groups"), NULL);
    if (value) {
        NSArray *groups = (__bridge_transfer NSArray *)value;
        for (id g in groups) {
            if (![g isKindOfClass:NSString.class]) continue;
            if ([NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:g].path.length) {
                gAppGroup = [g copy];
                break;
            }
        }
    }
    CFRelease(task);
    return gAppGroup;
}

static void *MTWQLib(void) {
    static void *mgr;
    if (!mgr) mgr = dlopen("/usr/lib/system/libsystem_containermanager.dylib", RTLD_NOW | RTLD_LOCAL);
    return mgr;
}

static BOOL MTWQIsDir(NSString *p) {
    struct stat st;
    return p.length && lstat(p.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode);
}

BOOL MTWQAvailable(void) {
    if (MTHotdAvailable()) return YES;      // hotd0g 优先：不需要 App Group，覆盖 15–27.3RC
    if (MTIsHotd0gBuild()) { gLastError = MTHotdStatusText(); return NO; }
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26) {
        gLastError = @"iOS 26 以下没有 worse_query";
        return NO;
    }
    if (!MTWQLib()) { gLastError = @"没有 libsystem_containermanager"; return NO; }
    if (!MTWQGroup()) { gLastError = @"缺少 App Group 权限（需 AltStore/SideStore 签名）"; return NO; }
    return YES;
}

NSString *MTWQProbeSummary(void);

NSString *MTWQStatusText(void) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];

    // hotd0g：不需要 App Group，iOS 15+
    [parts addObject:MTHotdStatusText()];

    // Hotd0g 专用构建（独立 ipa）：不掺 worse_query 的原因，避免误导
    if (MTIsHotd0gBuild()) return [parts componentsJoinedByString:@"\n"];

    // worse_query：需要 App Group，iOS 26/27
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26) {
        [parts addObject:@"worse_query 仅 iOS 26/27 有效"];
    } else if (!MTWQGroup()) {
        [parts addObject:@"worse_query 缺少 App Group（需 AltStore / SideStore 这类会建 App Group 的工具签名）"];
    } else {
        NSString *tail = gLastError.length ? gLastError : @"可用";
        NSOperatingSystemVersion m = NSProcessInfo.processInfo.operatingSystemVersion;
        [parts addObject:[NSString stringWithFormat:@"worse_query：%@（iOS %ld.%ld.%ld / group %@）",
                          tail, (long)m.majorVersion, (long)m.minorVersion, (long)m.patchVersion, MTWQGroup()]];
        [parts addObject:MTWQProbeSummary()];
    }
    return [parts componentsJoinedByString:@"\n"];
}


#pragma mark - 探针

// 用同一条查询分别试「自己的 App Group」和「别的应用容器」，
// 好判断是 daemon 全拒，还是只拒越界的那次。
static int64_t MTWQQueryToken(NSString *group, NSString *target, BOOL altFlags);

NSString *MTWQProbeSummary(void) {
    NSString *g = MTWQGroup();
    if (!g) return @"probe: 没有 App Group";
    NSString *root = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:g].path;
    if (!root.length) return @"probe: group 容器路径取不到";
    int64_t self = MTWQQueryToken(g, root, NO);          // 自己的容器，理论必过
    int64_t a = MTWQQueryToken(g, @"/var/mobile/Containers/Data/Application", YES);
    int64_t b = MTWQQueryToken(g, @"/var/mobile/Containers/Data/Application", NO);
    return [NSString stringWithFormat:@"probe self=%lld A=%lld B=%lld（-5 查询被拒 / -6 token 被拒 / 正数成功）",
            self, a, b];
}

#pragma mark - 核心

typedef void *(*cq_create_fn)(void);
typedef void (*cq_set_u64_fn)(void *, uint64_t);
typedef void (*cq_set_ids_fn)(void *, xpc_object_t);
typedef void *(*cq_result_fn)(void *);
typedef void (*cq_free_fn)(void *);
typedef char *(*cq_token_fn)(void *);
typedef int64_t (*ext_consume_fn)(const char *);
typedef int (*ext_release_fn)(int64_t);

static int64_t MTWQQueryToken(NSString *group, NSString *target, BOOL altFlags) {
    void *mgr = MTWQLib();
    if (!mgr) return -2;
    cq_create_fn create = (cq_create_fn)dlsym(mgr, "container_query_create");
    cq_set_u64_fn setClass = (cq_set_u64_fn)dlsym(mgr, "container_query_set_class");
    cq_set_ids_fn setGroups = (cq_set_ids_fn)dlsym(mgr, "container_query_set_group_identifiers");
    cq_set_u64_fn setFlags = (cq_set_u64_fn)dlsym(mgr, "container_query_operation_set_flags");
    cq_set_u64_fn setPart = (cq_set_u64_fn)dlsym(mgr, "container_query_operation_set_part");
    cq_result_fn single = (cq_result_fn)dlsym(mgr, "container_query_get_single_result");
    cq_free_fn freeQuery = (cq_free_fn)dlsym(mgr, "container_query_free");
    cq_token_fn copyToken = (cq_token_fn)dlsym(mgr, "container_copy_sandbox_token");
    ext_consume_fn consume = (ext_consume_fn)dlsym(RTLD_DEFAULT, "sandbox_extension_consume");
    if (!create || !setClass || !setGroups || !setFlags || !setPart || !single || !freeQuery || !copyToken || !consume)
        return -3;

    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *root = [fm containerURLForSecurityApplicationGroupIdentifier:group].path;
    if (!root.length) return -1;
    NSString *library = [root stringByAppendingPathComponent:@"Library"];
    NSString *caches = [library stringByAppendingPathComponent:@"Caches"];
    NSString *away = [library stringByAppendingPathComponent:@".mt-wq-caches-away"];
    [fm createDirectoryAtPath:library withIntermediateDirectories:YES attributes:nil error:nil];

    NSError *e = nil;
    if ([fm fileExistsAtPath:away]) [fm removeItemAtPath:away error:&e];   // 上次中断残留
    BOOL swapped = NO;
    if ([fm fileExistsAtPath:caches]) {
        if ([fm moveItemAtPath:caches toPath:away error:&e]) swapped = YES;
        else { gLastError = @"无法移开 App Group 的 Library/Caches"; return -4; }
    }
    // 目标若是文件，链接到它所在目录（token 是给目录用的）
    NSString *linkTarget = MTWQIsDir(target) ? MTWQCanonical(target)
                                             : MTWQCanonical(target.stringByDeletingLastPathComponent);
    NSError *le = nil;
    BOOL linked = [fm createSymbolicLinkAtPath:caches withDestinationPath:linkTarget error:&le];
    if (!linked) {
        gLastError = @"无法建立 Caches 链接";
        if (swapped) [fm moveItemAtPath:away toPath:caches error:nil];
        return -5;
    }

    int libraryFD = open(library.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    int lockFD = libraryFD >= 0 ? openat(libraryFD, ".mt-wq-lock", O_RDWR | O_CREAT, 0600) : -1;
    if (lockFD >= 0) flock(lockFD, LOCK_EX);

    int64_t handle = -6;
    @try {
        void *query = create();
        if (query) {
            char *token = NULL;
            setClass(query, 7);                                  // 7 = App Group 容器
            setGroups(query, xpc_string_create(group.UTF8String));
            setPart(query, 3);                                   // 3 = Library/Caches
            setFlags(query, altFlags ? 0x0000000800000000ULL : 0x0000008000000000ULL);
            void *result = single(query);
            if (!result) gLastError = @"查询没有结果（daemon 不给这个容器，系统可能已修）";
            if (result && copyToken) token = copyToken(result);
            if (token) {
                int64_t h = consume(token);
                handle = h;
                if (h < 0) gLastError = @"沙盒扩展被拒绝（token 无法消费）";
                free(token);
            } else if (result) {
                gLastError = @"查询有结果但 token 为空（token 接口被拒，系统可能已修）";
            }
            if (!token) handle = result ? -6 : -5;
            freeQuery(query);
        }
    } @catch (NSException *ex) {
        gLastError = ex.reason ?: @"worse_query 查询异常";
        handle = -7;
    } @finally {
        if (lockFD >= 0) close(lockFD);
        if (libraryFD >= 0) close(libraryFD);
        // 复原 Caches，不把 App Group 留成软链状态
        unlink(caches.fileSystemRepresentation);
        if (swapped) rename(away.fileSystemRepresentation, caches.fileSystemRepresentation);
    }
    return handle;
}

void MTWQGrantRoots(void) {
    if (!MTWQAvailable()) return;
    if (MTHotdAvailable()) { MTHotdGrantRoots(); return; }
    // worse_query 的 token 是按目录给的，App Group 容器同样能拿（part=3 就是 App Group 的 Library/Caches），
    // 所以 /var/mobile/Containers/Shared/AppGroup 也能列、能读写
    for (NSString *root in @[@"/var/containers/Bundle/Application",
                             @"/var/mobile/Containers/Data/Application",
                             @"/var/mobile/Containers/Shared/AppGroup",
                             @"/Applications"]) {
        MTWQGrant(root);
    }
}

BOOL MTWQGrant(NSString *path) {
    if (!path.length) return NO;
    if (MTHotdAvailable()) {
        if (MTHotdGrant(path)) return YES;
        if (MTIsHotd0gBuild()) return NO;      // 专用构建到此为止
        // hotd0g 只是首选后端，被拒时还要让 worse_query 试一次
        if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26) return NO;
        if (!MTWQLib()) return NO;
        if (!MTWQGroup()) return NO;
    }
    if (!MTWQAvailable()) return NO;

    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gGrants = [NSMutableDictionary new];
        gGrantOrder = [NSMutableArray new];
        gLock = [NSRecursiveLock new];
    });

    NSString *key = MTWQCanonical(path);
    [gLock lock];
    if (gGrants[key]) {
        [gGrantOrder removeObject:key];
        [gGrantOrder addObject:key];
        [gLock unlock];
        return YES;
    }
    while (gGrantOrder.count >= 128) {          // 内核限制进程持有的沙盒扩展数量
        NSString *oldest = gGrantOrder.firstObject;
        int64_t h = gGrants[oldest].longLongValue;
        ext_release_fn release = (ext_release_fn)dlsym(RTLD_DEFAULT, "sandbox_extension_release");
        if (release && h >= 0) release(h);
        [gGrants removeObjectForKey:oldest];
        [gGrantOrder removeObjectAtIndex:0];
    }
    stat((char *)key.fileSystemRepresentation, &(struct stat){0});   // 目标必须已存在
    [gLock unlock];

    BOOL altFirst = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27;
    int64_t handle = MTWQQueryToken(MTWQGroup(), path, altFirst);
    if (handle < 0) handle = MTWQQueryToken(MTWQGroup(), path, !altFirst);

    [gLock lock];
    if (handle >= 0) {
        gGrants[key] = @(handle);
        [gGrantOrder addObject:key];
    }
    [gLock unlock];
    return handle >= 0;
}

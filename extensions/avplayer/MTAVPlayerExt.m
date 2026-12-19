//  AV 播放器扩展（MTFile Extension Framework v2.1）  v1.1.0
//  内置 FFmpeg（包内 bin/ffmpeg，iOS arm64），不依赖设备上另外装 ffmpeg：
//    · AVFoundation 能吃下的封装直接播；
//    · MKV / AVI / RMVB / WMV / FLV / TS / OGV / ASF / MXF / WTV / VOB / DV …
//      先用内置 ffmpeg「只换封装」转成 mp4（几秒），不行再硬件编码 H.264；
//    · APE / WV / TTA / MPC / DSF / RA / AMR … 等冷门音频先转 AAC 再播。
//  「打开方式…」里提供：AV 播放器、格式转换。
//
//  宿主 API 用 dlsym 拿（扩展编译时 -undefined dynamic_lookup）：
//    MTExtProcessSpawn / MTExtProcessKill / MTExtProcessAvailable / MTExtProcessUnavailableReason

#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <math.h>
#import <sys/stat.h>

#pragma mark - 宿主协议

@protocol MTExtAVExtension <NSObject>
- (UIViewController *)mt_makePageForItem:(NSString *)itemID context:(NSDictionary *)ctx;
@optional
- (UIViewController *)mt_makeEditorForPath:(NSString *)path;
- (NSArray<NSDictionary *> *)mt_openWithItemsForPath:(NSString *)path;
@end

// 进程内转码（MTAVTranscode.m，静态链接 libav*）：返回 nil 表示成功
// mode: 0 换封装 / 1 硬件编码 / 2 软件编码
extern NSString *MTAVConvertToMP4(NSString *inPath, NSString *outPath, int mode,
                                  void (^prog)(double p));

typedef void (^MTExtOutBlock)(NSString *chunk, BOOL isStderr);
typedef void (^MTExtExitBlock)(int status);

static pid_t (*MTExtProcessSpawn)(NSString *, NSArray *, NSDictionary *, NSString *,
                                  MTExtOutBlock, MTExtExitBlock);
static void (*MTExtProcessKill)(pid_t);
static BOOL (*MTExtProcessAvailable)(void);
static NSString *(*MTExtProcessUnavailableReason)(void);

static UIViewController *MTTopVC(void);
static void MTPresentModal(UIViewController *vc, NSString *title);

#pragma mark - 主题色 / 小工具

static UIColor *MTColor(NSString *sel, UIColor *fb) {
    Class c = NSClassFromString(@"MTTheme");
    SEL s = NSSelectorFromString(sel);
    if (!c || ![c respondsToSelector:s]) return fb;
    IMP imp = [c methodForSelector:s];
    UIColor *(*fn)(id, SEL) = (void *)imp;
    return fn(c, s) ?: fb;
}

static NSString *MTFmtTime(double sec) {
    if (!isfinite(sec) || sec < 0) sec = 0;
    NSInteger t = (NSInteger)sec;
    if (t >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)(t / 3600), (long)((t % 3600) / 60), (long)(t % 60)];
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)(t / 60), (long)(t % 60)];
}

static NSString *MTFmtSize(long long bytes) {
    if (bytes < 1024) return [NSString stringWithFormat:@"%lld B", bytes];
    if (bytes < 1024 * 1024) return [NSString stringWithFormat:@"%.1f KB", bytes / 1024.0];
    if (bytes < 1024LL * 1024 * 1024) return [NSString stringWithFormat:@"%.1f MB", bytes / 1048576.0];
    return [NSString stringWithFormat:@"%.2f GB", bytes / 1073741824.0];
}

static BOOL MTIsAudioOnly(NSString *path) {
    static NSSet *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [NSSet setWithArray:@[@"mp3", @"m4a", @"m4b", @"aac", @"flac", @"wav", @"aiff", @"aif",
                                  @"aifc", @"caf", @"opus", @"ogg", @"oga", @"wma", @"ape", @"wv",
                                  @"tta", @"mpc", @"dsf", @"dff", @"ra", @"amr", @"au", @"snd",
                                  @"ac3", @"eac3", @"dts", @"mka", @"tak", @"spx"]];
    });
    return [s containsObject:path.pathExtension.lowercaseString];
}

// AVFoundation 原生能吃下的封装（其余走 ffmpeg）
static BOOL MTIsNativeContainer(NSString *path) {
    static NSSet *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [NSSet setWithArray:@[@"mp4", @"mov", @"m4v", @"3gp", @"3g2", @"mp3", @"m4a", @"m4b",
                                  @"aac", @"flac", @"wav", @"aiff", @"aif", @"aifc", @"caf",
                                  @"opus", @"ts", @"m2ts"]];
    });
    return [s containsObject:path.pathExtension.lowercaseString];
}

// 交给 ffmpeg 处理的扩展名（播放器 / 转换器共用）
static NSSet *MTHandledExts(void) {
    static NSSet *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [NSSet setWithArray:@[@"mp4",@"mov",@"m4v",@"mkv",@"mka",@"webm",@"avi",@"divx",@"xvid",
                                  @"ts",@"m2ts",@"mts",@"m2t",@"tp",@"trp",@"flv",@"f4v",@"wmv",@"asf",
                                  @"rm",@"rmvb",@"3gp",@"3g2",@"mpg",@"mpeg",@"mpe",@"m1v",@"m2v",@"vob",
                                  @"mp3",@"m4a",@"m4b",@"aac",@"flac",@"wav",@"aiff",@"aif",@"aifc",@"caf",
                                  @"ape",@"wv",@"tta",@"mpc",@"dsf",@"dff",@"ra",@"amr",@"au",@"snd",
                                  @"ac3",@"eac3",@"dts",@"opus",@"ogg",@"oga",@"ogv",@"ogm",@"spx",
                                  @"wma",@"tak",@"mxf",@"wtv",@"nut",@"dv",@"ivf",@"swf",@"thp",@"vivo",
                                  @"mmf",@"oma",@"smjpeg",@"filmstrip",@"y4m",@"h264",@"h265",@"hevc",
                                  @"av1",@"vp8",@"vp9",@"gif",@"apng",@"png",@"jpg",@"jpeg",@"bmp",
                                  @"tiff",@"tif",@"webp",@"yuv"]];
    });
    return s;
}

#pragma mark - 内置 ffmpeg

// ---- 定位自己 + 内置 ffmpeg ----

static NSMutableString *gFFTrace = nil;   // 查找过程，出错时直接给用户看

// 候选目录：dylib 所在目录 + 宿主扩展根目录下每个已装扩展目录
static NSArray<NSString *> *MTCandidateDirs(void) {
    NSMutableArray *dirs = [NSMutableArray array];
    Dl_info info;
    if (dladdr((void *)&MTCandidateDirs, &info) && info.dli_fname) {
        NSString *d = [@(info.dli_fname) stringByDeletingLastPathComponent];
        if (d.length && ![dirs containsObject:d]) [dirs addObject:d];
    }
    Class store = NSClassFromString(@"MTExtV2Store");
    SEL rs = NSSelectorFromString(@"rootPath");
    if (store && [store respondsToSelector:rs]) {
        NSString *root = ((NSString *(*)(id, SEL))[store methodForSelector:rs])(store, rs);
        if (root.length) {
            NSFileManager *fm = [NSFileManager defaultManager];
            for (NSString *sub in [fm contentsOfDirectoryAtPath:root error:NULL] ?: @[]) {
                NSString *p = [root stringByAppendingPathComponent:sub];
                BOOL isDir = NO;
                if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir && ![dirs containsObject:p])
                    [dirs addObject:p];
            }
        }
    }
    return dirs;
}

static NSString *MTFindSystemFFmpeg(void) {
    NSArray *cands = @[@"/var/jb/usr/bin/ffmpeg", @"/usr/bin/ffmpeg", @"/var/jb/usr/local/bin/ffmpeg",
                       @"/opt/procursus/bin/ffmpeg", @"/usr/local/bin/ffmpeg"];
    for (NSString *p in cands) if ([[NSFileManager defaultManager] isExecutableFileAtPath:p]) return p;
    return nil;
}

// 把包里 bin/ffmpeg 释放到可执行目录；找不到内置的才退回系统 ffmpeg
static NSString *MTFFPath(void) {
    static NSString *cached = nil;
    static BOOL tried = NO;
    if (tried) return cached;
    tried = YES;

    NSMutableString *trace = [NSMutableString string];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bundled = nil;
    long long bsize = 0;

    for (NSString *dir in MTCandidateDirs()) {
        NSArray *rels = @[@"bin/ffmpeg", @"ffmpeg"];
        BOOL hit = NO;
        for (NSString *rel in rels) {
            NSString *p = [dir stringByAppendingPathComponent:rel];
            NSDictionary *a = [fm attributesOfItemAtPath:p error:NULL];
            if (!a) { [trace appendFormat:@"· %@  不存在\n", p]; continue; }
            [trace appendFormat:@"· %@  ✔ %lld 字节\n", p, [a[NSFileSize] longLongValue]];
            bundled = p;
            bsize = [a[NSFileSize] longLongValue];
            hit = YES;
            break;
        }
        if (hit) break;
    }

    if (bundled) {
        NSArray *dirs = @[@"/var/mobile/Library/MTFileExtTools",
                          [NSTemporaryDirectory() stringByAppendingPathComponent:@"mtexttools"]];
        for (NSString *dir in dirs) {
            NSError *de = nil;
            [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&de];
            NSString *dst = [dir stringByAppendingPathComponent:@"ffmpeg"];
            NSDictionary *da = [fm attributesOfItemAtPath:dst error:NULL];
            NSError *ce = nil;
            if (!da || [da[NSFileSize] longLongValue] != bsize) {
                [fm removeItemAtPath:dst error:NULL];
                if (![fm copyItemAtPath:bundled toPath:dst error:&ce]) {
                    [trace appendFormat:@"· 释放到 %@ 失败：%@\n", dst, ce.localizedDescription ?: @"未知"];
                    continue;
                }
            }
            chmod(dst.fileSystemRepresentation, 0755);
            [fm setAttributes:@{NSFilePosixPermissions: @(0755)} ofItemAtPath:dst error:NULL];
            if ([fm isExecutableFileAtPath:dst]) {
                cached = dst;
                [trace appendFormat:@"· 已释放：%@\n", dst];
                break;
            }
            [trace appendFormat:@"· %@ 不可执行\n", dst];
        }
        if (!cached) {
            // 直接跑包里的（先补执行位，再判断）
            chmod(bundled.fileSystemRepresentation, 0755);
            [fm setAttributes:@{NSFilePosixPermissions: @(0755)} ofItemAtPath:bundled error:NULL];
            if ([fm isExecutableFileAtPath:bundled]) {
                cached = bundled;
                [trace appendFormat:@"· 直接用包内：%@\n", bundled];
            }
        }
    }

    if (!cached) {
        cached = MTFindSystemFFmpeg();
        [trace appendFormat:@"· 系统 ffmpeg：%@\n", cached ?: @"没有"];
    }
    gFFTrace = [trace copy];
    return cached;
}

static NSString *MTFFTrace(void) { return gFFTrace ?: @""; }

static NSString *MTFFVersion(void) {
    return @"扩展 1.2.3 · 进程内 libav（静态链接，无子进程）";
}

// ---- 日志 + 线程安全缓冲 ----

static NSString *MTLogPath(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *d in @[@"/var/mobile/Documents/MTFile", [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"]]) {
        if ([fm createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:NULL])
            return [d stringByAppendingPathComponent:@"avplayer.log"];
    }
    return nil;
}

void MTAVLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[mtav] %@", msg);
    NSString *p = MTLogPath();
    if (!p) return;
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"HH:mm:ss";
    NSString *line = [NSString stringWithFormat:@"%@ %@\n", [df stringFromDate:[NSDate date]], msg];
    NSFileManager *fm = [NSFileManager defaultManager];
    @try {
        if ([fm fileExistsAtPath:p]) {
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:p];
            [fh seekToEndOfFile];
            [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
            [fh closeFile];
        } else {
            [line writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        }
    } @catch (__unused NSException *e) {}
}

// 给 C 侧（MTAVTranscode.m）用的日志入口
void MTAVLogf(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    MTAVLog(@"%@", msg);
}

static void MTBufAppend(NSMutableString *buf, NSString *s, NSUInteger cap) {
    if (!s.length) return;
    @synchronized (buf) { if (buf.length < cap) [buf appendString:s]; }
}

static NSString *MTBufText(NSMutableString *buf) {
    NSString *t = nil;
    @synchronized (buf) { t = [buf copy]; }
    return t ?: @"";
}

#pragma mark - ffmpeg 运行封装

static void MTFFRun(NSString *exe, NSArray *args, NSString *cwd,
                    MTExtOutBlock onOut, MTExtExitBlock onExit, pid_t *outPid) {
    if (!MTExtProcessSpawn) {
        if (onExit) onExit(-3);
        return;
    }
    // 关键：越狱环境里宿主带 DYLD_INSERT_LIBRARIES（ElleKit/libhooker 等），
    // 子进程继承后 dyld 会尝试把 tweak 注入 ffmpeg，签到不匹配就静默秒退（几乎没有输出）。
    NSDictionary *envFix = @{@"DYLD_INSERT_LIBRARIES": @"",
                             @"DYLD_LIBRARY_PATH": @"",
                             @"DYLD_FALLBACK_LIBRARY_PATH": @"",
                             @"DYLD_FORCE_FLAT_NAMESPACE": @"",
                             @"DYLD_PRINT_LIBRARIES": @""};
    pid_t pid = MTExtProcessSpawn(exe, args, envFix, cwd ?: @"/var/mobile", onOut, onExit);
    if (outPid) *outPid = pid;
}

// 探测时长（ffmpeg -i 的 stderr 里有 "Duration: 00:01:23.45"）
static void MTFFProbeDuration(NSString *exe, NSString *path, void (^done)(double dur)) {
    __block NSMutableString *buf = [NSMutableString string];
    __block BOOL fired = NO;
    void (^finish)(void) = ^{
        if (fired) return; fired = YES;
        double dur = 0;
        NSString *bufTxt = MTBufText(buf);
        NSRange r = [bufTxt rangeOfString:@"Duration: "];
        if (r.location != NSNotFound) {
            NSString *rest = [bufTxt substringFromIndex:r.location + 10];
            if (rest.length >= 11) {
                NSString *t = [rest substringToIndex:11];   // HH:MM:SS.ss
                NSArray *p = [t componentsSeparatedByString:@":"];
                if (p.count == 3)
                    dur = [p[0] doubleValue] * 3600 + [p[1] doubleValue] * 60 + [p[2] doubleValue];
            }
        }
        if (done) done(dur);
    };
    MTFFRun(exe, @[@"-hide_banner", @"-i", path], @"/var/mobile",
            ^(NSString *chunk, BOOL isStderr) {
                MTBufAppend(buf, chunk, 20000);
            },
            ^(int status) { dispatch_async(dispatch_get_main_queue(), finish); }, NULL);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12 * NSEC_PER_SEC)), dispatch_get_main_queue(), finish);
}

#pragma mark - 播放器

@interface MTAVPlayerViewController : UIViewController
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *playPath;
@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, strong) AVPlayerLayer *playerLayer;
@property (nonatomic, strong) id timeObserver;
@property (nonatomic, strong) UIView *controls;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIView *bottomBar;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *durationLabel;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) UIButton *playBtn;
@property (nonatomic, strong) UIButton *speedBtn;
@property (nonatomic, strong) UIButton *muteBtn;
@property (nonatomic, strong) UIButton *fitBtn;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) NSTimer *hideTimer;
@property (nonatomic, strong) NSTimer *transcodeTimer;
@property (nonatomic, assign) BOOL dragging;
@property (nonatomic, assign) BOOL controlsVisible;
@property (nonatomic, assign) BOOL seeking;
@property (nonatomic, copy) void (^onClose)(void);
@property (nonatomic, assign) pid_t transcodePid;
@property (nonatomic, assign) BOOL transcoding;
@property (nonatomic, assign) NSTimeInterval transcodeStart;
@property (nonatomic, assign) double transcodeDuration;
@property (nonatomic, assign) float playbackRate;
@property (nonatomic, copy) NSString *transcodeStepName;
@property (nonatomic, assign) double transcodeProgress;
@property (nonatomic, copy) NSString *transcodeLastErr;
@property (nonatomic, assign) NSTimeInterval stepStartedAt;
@property (nonatomic, assign) BOOL stepOutputSeen;
@end

@implementation MTAVPlayerViewController

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _path = [path copy];
        _playPath = [path copy];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    self.view.multipleTouchEnabled = YES;

    _playerLayer = [AVPlayerLayer layer];
    _playerLayer.videoGravity = AVLayerVideoGravityResizeAspect;
    _playerLayer.backgroundColor = [UIColor blackColor].CGColor;
    [self.view.layer addSublayer:_playerLayer];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(singleTap)];
    UITapGestureRecognizer *dbl = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(togglePlay)];
    dbl.numberOfTapsRequired = 2;
    [tap requireGestureRecognizerToFail:dbl];
    [self.view addGestureRecognizer:tap];
    [self.view addGestureRecognizer:dbl];

    [self buildControls];
    [self buildHintAndSpinner];
    [self startPlayback];
    [self showControls];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(itemEnded:)
                                                 name:AVPlayerItemDidPlayToEndTimeNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:NULL];
    [[AVAudioSession sharedInstance] setActive:YES error:NULL];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self teardown];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopTimeObserver];
    if (_transcodePid > 0 && MTExtProcessKill) MTExtProcessKill(_transcodePid);
}

#pragma mark 准备

- (void)startPlayback {
    if (MTIsNativeContainer(self.playPath)) {
        [self loadPlayerWithPath:self.playPath];
        return;
    }
    [self beginTranscode];
}

- (void)loadPlayerWithPath:(NSString *)p {
    NSURL *url = [NSURL fileURLWithPath:p];
    if (![[NSFileManager defaultManager] fileExistsAtPath:p]) {
        [self showError:@"文件不存在或没有读取权限"];
        return;
    }
    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
    [item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:NULL];
    _player = [AVPlayer playerWithPlayerItem:item];
    _playerLayer.player = _player;
    if (self.playbackRate > 0) _player.rate = self.playbackRate;
    [_player play];

    __weak typeof(self) ws = self;
    _timeObserver = [_player addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(0.25, 600)
                                                         queue:dispatch_get_main_queue()
                                                    usingBlock:^(CMTime t) { [ws tick]; }];
    [self updateTitle];
}

- (void)updateTitle {
    NSString *name = self.path.lastPathComponent ?: @"";
    if (self.transcoding) name = [name stringByAppendingString:@"（处理中…）"];
    else if (![self.playPath isEqualToString:self.path]) name = [name stringByAppendingString:@"（已转码）"];
    self.titleLabel.text = name;
}

#pragma mark 控制条

- (UIButton *)iconButton:(NSString *)sym action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[UIImage systemImageNamed:sym] forState:UIControlStateNormal];
    b.tintColor = [UIColor whiteColor];
    b.frame = CGRectMake(0, 0, 40, 40);
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)buildControls {
    _controls = [[UIView alloc] initWithFrame:CGRectZero];
    _controls.backgroundColor = [UIColor clearColor];
    [self.view addSubview:_controls];

    _topBar = [[UIView alloc] initWithFrame:CGRectZero];
    _topBar.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    [_controls addSubview:_topBar];

    UIButton *close = [self iconButton:@"xmark" action:@selector(closeTapped)];
    close.frame = CGRectMake(8, 6, 40, 40);
    [_topBar addSubview:close];

    _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _titleLabel.textColor = [UIColor whiteColor];
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_topBar addSubview:_titleLabel];

    _bottomBar = [[UIView alloc] initWithFrame:CGRectZero];
    _bottomBar.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    [_controls addSubview:_bottomBar];

    _playBtn = [self iconButton:@"pause.fill" action:@selector(togglePlay)];
    [_bottomBar addSubview:_playBtn];

    _timeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular];
    _timeLabel.textColor = [UIColor colorWithWhite:1 alpha:0.9];
    _timeLabel.text = @"00:00";
    [_bottomBar addSubview:_timeLabel];

    _slider = [[UISlider alloc] initWithFrame:CGRectZero];
    _slider.minimumValue = 0;
    _slider.maximumValue = 1;
    _slider.minimumTrackTintColor = [UIColor whiteColor];
    _slider.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.25];
    [_slider addTarget:self action:@selector(sliderDown) forControlEvents:UIControlEventTouchDown];
    [_slider addTarget:self action:@selector(sliderChanged) forControlEvents:UIControlEventValueChanged];
    [_slider addTarget:self action:@selector(sliderUp) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [_bottomBar addSubview:_slider];

    _durationLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _durationLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular];
    _durationLabel.textColor = [UIColor colorWithWhite:1 alpha:0.7];
    _durationLabel.textAlignment = NSTextAlignmentRight;
    _durationLabel.text = @"--:--";
    [_bottomBar addSubview:_durationLabel];

    _speedBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_speedBtn setTitle:@"1.0×" forState:UIControlStateNormal];
    [_speedBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _speedBtn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [_speedBtn addTarget:self action:@selector(speedTapped) forControlEvents:UIControlEventTouchUpInside];
    [_bottomBar addSubview:_speedBtn];

    _muteBtn = [self iconButton:@"speaker.wave.2.fill" action:@selector(muteTapped)];
    [_bottomBar addSubview:_muteBtn];

    _fitBtn = [self iconButton:@"rectangle.arrowtriangle.2.outward" action:@selector(fitTapped)];
    [_bottomBar addSubview:_fitBtn];
}

- (void)buildHintAndSpinner {
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    _spinner.color = [UIColor whiteColor];
    _spinner.hidesWhenStopped = YES;
    [self.view addSubview:_spinner];

    _hintLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _hintLabel.numberOfLines = 0;
    _hintLabel.textAlignment = NSTextAlignmentCenter;
    _hintLabel.textColor = [UIColor colorWithWhite:0.8 alpha:1];
    _hintLabel.font = [UIFont systemFontOfSize:13];
    _hintLabel.hidden = YES;
    [self.view addSubview:_hintLabel];
}

- (void)layoutForSize:(CGSize)size {
    CGFloat w = size.width, h = size.height;
    _playerLayer.frame = CGRectMake(0, 0, w, h);
    _controls.frame = CGRectMake(0, 0, w, h);
    CGFloat safeTop = 0, safeBot = 0;
    if (@available(iOS 11.0, *)) {
        safeTop = self.view.safeAreaInsets.top;
        safeBot = self.view.safeAreaInsets.bottom;
    }
    _topBar.frame = CGRectMake(0, 0, w, safeTop + 52);
    _titleLabel.frame = CGRectMake(56, safeTop + 6, w - 108, 40);
    CGFloat barH = safeBot + 92;
    _bottomBar.frame = CGRectMake(0, h - barH, w, barH);

    CGFloat y = 12;
    _playBtn.frame = CGRectMake(8, y, 40, 40);
    _timeLabel.frame = CGRectMake(50, y, 48, 40);
    _durationLabel.frame = CGRectMake(w - 108, y, 52, 40);
    _slider.frame = CGRectMake(100, y, w - 210, 40);

    CGFloat y2 = y + 46;
    _speedBtn.frame = CGRectMake(12, y2, 52, 32);
    _muteBtn.frame = CGRectMake(w - 148, y2, 40, 32);
    _fitBtn.frame = CGRectMake(w - 100, y2, 40, 32);

    _spinner.center = CGPointMake(w / 2, h / 2);
    _hintLabel.frame = CGRectMake(24, h / 2 - 40, w - 48, 80);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutForSize:self.view.bounds.size];
}

#pragma mark 交互

- (void)singleTap {
    if (self.controlsVisible) [self hideControls];
    else [self showControls];
}

- (void)showControls {
    self.controlsVisible = YES;
    _controls.hidden = NO;
    [UIView animateWithDuration:0.18 animations:^{ _controls.alpha = 1; }];
    [self scheduleHide];
}

- (void)hideControls {
    self.controlsVisible = NO;
    [UIView animateWithDuration:0.22 animations:^{ _controls.alpha = 0; } completion:^(BOOL f) {
        if (!self.controlsVisible) self.controls.hidden = YES;
    }];
    [_hideTimer invalidate];
    _hideTimer = nil;
}

- (void)scheduleHide {
    [_hideTimer invalidate];
    if (self.dragging) return;
    __weak typeof(self) ws = self;
    _hideTimer = [NSTimer scheduledTimerWithTimeInterval:3.2 repeats:NO block:^(NSTimer *t) {
        if (ws.player.rate > 0) [ws hideControls];
    }];
}

- (void)closeTapped {
    [self teardown];
    if (self.onClose) self.onClose();
    if (self.navigationController) [self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)togglePlay {
    if (!self.player) return;
    if (self.player.rate > 0) {
        [self.player pause];
        [_playBtn setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
        [self showControls];
    } else {
        [self.player play];
        [_playBtn setImage:[UIImage systemImageNamed:@"pause.fill"] forState:UIControlStateNormal];
        [self scheduleHide];
    }
}

- (void)sliderDown {
    self.dragging = YES;
    [_hideTimer invalidate];
}

- (void)sliderChanged {
    double dur = CMTimeGetSeconds(self.player.currentItem.duration);
    if (!isfinite(dur) || dur <= 0) return;
    double target = dur * self.slider.value;
    self.timeLabel.text = MTFmtTime(target);
}

- (void)sliderUp {
    self.dragging = NO;
    double dur = CMTimeGetSeconds(self.player.currentItem.duration);
    if (isfinite(dur) && dur > 0) {
        double target = dur * self.slider.value;
        [self.player seekToTime:CMTimeMakeWithSeconds(target, 600)
                toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero
              completionHandler:^(BOOL finished) { [self scheduleHide]; }];
    }
}

- (void)speedTapped {
    static NSArray *speeds = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ speeds = @[@0.5, @0.75, @1.0, @1.25, @1.5, @2.0]; });
    CGFloat cur = self.player.rate > 0 ? self.player.rate : 1.0;
    CGFloat now = 1.0;
    for (NSNumber *n in speeds) if (fabs(n.doubleValue - cur) < 0.01) { now = n.doubleValue; break; }
    NSUInteger idx = [speeds indexOfObjectPassingTest:^BOOL(NSNumber *n, NSUInteger i, BOOL *stop) {
        return fabs(n.doubleValue - now) < 0.01;
    }];
    idx = (idx == NSNotFound) ? 2 : (idx + 1) % speeds.count;
    float v = [speeds[idx] floatValue];
    if (self.player.rate > 0) self.player.rate = v;
    self.playbackRate = v;
    [_speedBtn setTitle:[self rateTitle:v] forState:UIControlStateNormal];
    [self scheduleHide];
}

- (NSString *)rateTitle:(float)v {
    if (fabsf(v - roundf(v)) < 0.01f) return [NSString stringWithFormat:@"%.0f.0×", v];
    return [NSString stringWithFormat:@"%.2f×", v];
}

- (void)muteTapped {
    self.player.muted = !self.player.muted;
    [_muteBtn setImage:[UIImage systemImageNamed:(self.player.muted ? @"speaker.slash.fill" : @"speaker.wave.2.fill")]
              forState:UIControlStateNormal];
    [self scheduleHide];
}

- (void)fitTapped {
    BOOL fill = [self.playerLayer.videoGravity isEqualToString:AVLayerVideoGravityResizeAspect];
    self.playerLayer.videoGravity = fill ? AVLayerVideoGravityResizeAspectFill : AVLayerVideoGravityResizeAspect;
    [self.fitBtn setImage:[UIImage systemImageNamed:(fill ? @"rectangle.arrowtriangle.2.inward" : @"rectangle.arrowtriangle.2.outward")]
                 forState:UIControlStateNormal];
    [self scheduleHide];
}

#pragma mark 进度刷新

- (void)tick {
    AVPlayerItem *it = self.player.currentItem;
    if (!it) return;
    double dur = CMTimeGetSeconds(it.duration);
    double cur = CMTimeGetSeconds(it.currentTime);
    if (isfinite(dur) && dur > 0) {
        self.durationLabel.text = MTFmtTime(dur);
        if (!self.dragging) {
            self.slider.value = (float)MAX(0, MIN(1, cur / dur));
            self.timeLabel.text = MTFmtTime(cur);
        }
    } else {
        self.durationLabel.text = @"--:--";
    }
    if (self.player.rate <= 0) {
        [_playBtn setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
    } else {
        [_playBtn setImage:[UIImage systemImageNamed:@"pause.fill"] forState:UIControlStateNormal];
    }
}

- (void)itemEnded:(NSNotification *)n {
    if (n.object != self.player.currentItem) return;
    [self.player seekToTime:kCMTimeZero];
    [_playBtn setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
    [self showControls];
}

- (void)observeValueForKeyPath:(NSString *)kp ofObject:(id)obj change:(NSDictionary *)ch context:(void *)ctx {
    if ([kp isEqualToString:@"status"] && [obj isKindOfClass:[AVPlayerItem class]]) {
        AVPlayerItem *it = (AVPlayerItem *)obj;
        if (it.status == AVPlayerItemStatusFailed) {
            // AVFoundation 打不开 → 有内置 ffmpeg 就自动转码兜底
            if (!self.transcoding && [self.playPath isEqualToString:self.path] && MTFFPath()) {
                AVPlayerItem *bad = it;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self stopTimeObserver];
                    @try { [bad removeObserver:self forKeyPath:@"status"]; } @catch (__unused NSException *e) {}
                    [self.player pause];
                    self.playerLayer.player = nil;
                    self.player = nil;
                    [self beginTranscode];
                });
                return;
            }
            NSString *msg = it.error.localizedDescription ?: @"未知错误";
            [self showError:[NSString stringWithFormat:@"这个文件解不开\n%@", msg]];
        } else if (it.status == AVPlayerItemStatusReadyToPlay) {
            [_spinner stopAnimating];
            self.hintLabel.hidden = YES;
        }
        return;
    }
}

- (void)showError:(NSString *)msg {
    dispatch_async(dispatch_get_main_queue(), ^{
        [_spinner stopAnimating];
        self.hintLabel.hidden = NO;
        self.hintLabel.text = msg;
        [self showControls];
    });
}

#pragma mark 内置 ffmpeg 自检 + 转码

// 一次性自检：内置 ffmpeg 能不能在这个设备上真的跑起来
static void MTFFSelfTest(NSString *exe, void (^done)(BOOL ok, NSString *msg)) {
    static BOOL sChecked = NO;
    static BOOL sOK = NO;
    static NSString *sMsg = nil;
    if (sChecked) { if (done) done(sOK, sMsg); return; }
    __block NSMutableString *buf = [NSMutableString string];
    __block BOOL fired = NO;
    void (^finish)(int) = ^(int status) {
        if (fired) return;
        fired = YES;
        sChecked = YES;
        NSString *txt = MTBufText(buf);
        BOOL ok = ([txt rangeOfString:@"ffmpeg version"].location != NSNotFound);
        sOK = ok;
        sMsg = ok ? [txt componentsSeparatedByString:@"\n"].firstObject : (txt.length ? txt : @"进程没有输出");
        if (done) done(ok, sMsg);
    };
    MTFFRun(exe, @[@"-hide_banner", @"-version"], @"/var/mobile",
            ^(NSString *chunk, BOOL isStderr) {
                MTBufAppend(buf, chunk, 4000);
            },
            ^(int status) { dispatch_async(dispatch_get_main_queue(), ^{ finish(status); }); }, NULL);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ finish(-9); });
}

// ---- 探针：分三步跑，定位到底哪一环坏掉 ----

static NSString *MTShPath(void) {
    NSArray *c = @[@"/bin/sh", @"/var/jb/bin/sh", @"/var/jb/usr/bin/sh", @"/usr/bin/sh", @"/var/jb/usr/bin/dash", @"/var/jb/usr/bin/bash"];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in c) if ([fm isExecutableFileAtPath:p]) return p;
    return nil;
}

static void MTFFProbeOnce(NSString *exe, NSArray *args, NSTimeInterval secs, void (^done)(NSString *text)) {
    __block NSMutableString *b = [NSMutableString string];
    __block BOOL fired = NO;
    void (^fin)(void) = ^{
        if (fired) return;
        fired = YES;
        NSString *t = MTBufText(b);
        done(t.length ? t : @"（没有任何输出）");
    };
    MTFFRun(exe, args, @"/var/mobile", ^(NSString *c, BOOL e) {
        MTBufAppend(b, c, 1500);
    }, ^(int st) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [b appendFormat:@"\n〔退出码 %d〕", st];
            fin();
        });
    }, NULL);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(secs * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        MTBufAppend(b, @"\n〔超时，进程没动静〕", 2000);
        fin();
    });
}

static void MTFFDiagnose(NSString *ff, void (^done)(NSString *report)) {
    NSMutableString *r = [NSMutableString string];
    __block int step = 0;
    __block void (^next)(void);
    void (^runOne)(NSString *, NSArray *, NSString *) = ^(NSString *exe, NSArray *args, NSString *title) {
        [r appendFormat:@"【%d】%@\n", ++step, title];
        MTFFProbeOnce(exe, args, 15, ^(NSString *txt) {
            [r appendFormat:@"%@\n\n", txt];
            if (next) next();
        });
    };
    next = ^{
        NSString *sh = MTShPath();
        if (step == 0) {
            if (!sh) { [r appendString:@"【1】设备上没有找到 sh（/bin/sh、/var/jb/bin/sh 都不存在）\n\n"]; next(); return; }
            runOne(sh, @[@"-c", @"echo MT_SH_OK"], [NSString stringWithFormat:@"%@ -c echo MT_SH_OK", sh]); return;
        }
        if (step == 1) {
            if (!sh) { next(); return; }
            runOne(sh, @[@"-c", [NSString stringWithFormat:@"'%@' -hide_banner -version 2>&1", ff]], [NSString stringWithFormat:@"%@ -c '%@ -version'", sh, ff.lastPathComponent]); return;
        }
        if (step == 2) { runOne(ff, @[@"-hide_banner", @"-version"], @"直接 exec ffmpeg -version"); return; }
        if (step == 3) { [r appendFormat:@"【4】文件中是否带 platform-application 权限：%@\n", @"已用 platform-application / no-sandbox 重签"]; next(); return; }
        if (done) done([r copy]);
    };
    // 先补一条静态信息
    NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:ff error:NULL];
    [r appendFormat:@"路径：%@\n大小：%@  权限：%@\n\n", ff,
     a[NSFileSize] ?: @"?", [NSString stringWithFormat:@"%o", [a[NSFilePosixPermissions] unsignedShortValue]]];
    next();
}

// 进程内转码（默认路径）：不 spawn 任何进程
- (void)beginTranscode {
    self.transcoding = YES;
    [self.spinner startAnimating];
    self.hintLabel.hidden = NO;
    [self updateTitle];

    NSString *src = [self.path copy];
    NSString *out = [NSTemporaryDirectory() stringByAppendingPathComponent:
                     [NSString stringWithFormat:@"mt_av_%u.mp4", arc4random()]];
    MTAVLog(@"进程内转码开始：%@ → %@", src, out);

    self.transcodeStart = [NSDate timeIntervalSinceReferenceDate];
    self.stepStartedAt = self.transcodeStart;
    self.transcodeStepName = @"换封装为 MP4";
    self.transcodeProgress = 0;
    self.hintLabel.text = @"正在换封装…";
    __weak typeof(self) ws = self;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *e1 = MTAVConvertToMP4(src, out, 0, ^(double p) {
            dispatch_async(dispatch_get_main_queue(), ^{
                ws.transcodeProgress = p;
                [ws refreshTranscodeHint];
            });
        });
        if (!e1) {
            MTAVLog(@"换封装成功：%@", out);
            dispatch_async(dispatch_get_main_queue(), ^{ [ws finishTranscodeWithPath:out]; });
            return;
        }
        MTAVLog(@"换封装失败：%@，改用重编码", e1);
        [[NSFileManager defaultManager] removeItemAtPath:out error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{
            ws.transcodeStepName = @"重编码 H.264";
            ws.transcodeProgress = 0;
            ws.hintLabel.text = [NSString stringWithFormat:@"%@\n正在重编码…", e1 ?: @""];
        });
        NSString *e2 = MTAVConvertToMP4(src, out, 1, ^(double p) {
            dispatch_async(dispatch_get_main_queue(), ^{
                ws.transcodeProgress = p;
                [ws refreshTranscodeHint];
            });
        });
        if (!e2) {
            MTAVLog(@"硬件重编码成功：%@", out);
            dispatch_async(dispatch_get_main_queue(), ^{ [ws finishTranscodeWithPath:out]; });
            return;
        }
        MTAVLog(@"硬件重编码失败：%@，改用软件编码", e2);
        [[NSFileManager defaultManager] removeItemAtPath:out error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{
            ws.transcodeStepName = @"软件编码 MPEG-4";
            ws.transcodeProgress = 0;
            ws.hintLabel.text = @"正在用软件编码…";
        });
        NSString *e3 = MTAVConvertToMP4(src, out, 2, ^(double p) {
            dispatch_async(dispatch_get_main_queue(), ^{
                ws.transcodeProgress = p;
                [ws refreshTranscodeHint];
            });
        });
        if (!e3) {
            MTAVLog(@"软件编码成功：%@", out);
            dispatch_async(dispatch_get_main_queue(), ^{ [ws finishTranscodeWithPath:out]; });
            return;
        }
        MTAVLog(@"软件编码失败：%@", e3);
        dispatch_async(dispatch_get_main_queue(), ^{
            ws.transcoding = NO;
            [ws.transcodeTimer invalidate];
            ws.transcodeTimer = nil;
            [ws showError:[NSString stringWithFormat:@"这个文件转不了：\n%@", e3 ?: e2 ?: @"未知错误"]];
        });
    });

    dispatch_async(dispatch_get_main_queue(), ^{
        if (ws.transcodeTimer) [ws.transcodeTimer invalidate];
        ws.transcodeTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
            [ws refreshTranscodeHint];
        }];
    });
}

// 旧的子进程版（保留做对照，默认不再走）
- (void)beginTranscodeSpawnFFmpeg {
    self.transcoding = YES;
    [self.spinner startAnimating];
    self.hintLabel.hidden = NO;
    [self updateTitle];

    NSString *ff = MTFFPath();
    if (!ff) {
        self.transcoding = NO;
        [self showError:[NSString stringWithFormat:@"没有可用的 ffmpeg。\n\n查找过程：\n%@\n（装的是 1.1.x 就说明 bin/ffmpeg 没被解出来，把这段发我）", MTFFTrace()]];
        return;
    }
    if (!MTExtProcessAvailable || !MTExtProcessAvailable()) {
        self.transcoding = NO;
        NSString *why = MTExtProcessUnavailableReason ? MTExtProcessUnavailableReason() : @"";
        [self showError:[NSString stringWithFormat:@"转码要用宿主的子进程接口，当前环境不支持。\n%@", why ?: @""]];
        return;
    }

    MTAVLog(@"开始转码：%@  ffmpeg=%@", self.path, ff);
    self.transcodeStart = [NSDate timeIntervalSinceReferenceDate];
    self.stepStartedAt = self.transcodeStart;
    self.hintLabel.text = @"正在检查内置 FFmpeg…";
    __weak typeof(self) ws = self;

    MTFFSelfTest(ff, ^(BOOL ok, NSString *msg) {
        if (!ok) {
            MTAVLog(@"自检失败：%@  路径=%@", msg, ff);
            ws.transcoding = NO;
            [ws showError:[NSString stringWithFormat:@"内置 FFmpeg 跑不起来：\n%@", msg ?: @""]];
            MTFFDiagnose(ff, ^(NSString *report) {
                MTAVLog(@"探测报告：\n%@", report);
                dispatch_async(dispatch_get_main_queue(), ^{
                    UIViewController *top = ws;
                    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed)
                        top = top.presentedViewController;
                    NSString *shortTxt = report.length > 700 ? [[report substringToIndex:700] stringByAppendingString:@"…"] : report;
                    [ws showError:[NSString stringWithFormat:@"%@\n\n（完整记录已写入 MTFile 里的 avplayer.log）", shortTxt]];
                });
            });
            return;
        }
        MTAVLog(@"自检通过：%@", msg);
        ws.hintLabel.text = [NSString stringWithFormat:@"正在分析文件…\n%@", msg ?: @""];
        MTFFProbeDuration(ff, ws.path, ^(double dur) {
            MTAVLog(@"探测时长：%.1f 秒", dur);
            ws.transcodeDuration = dur;
            [ws transcodeStep:0 ff:ff];
        });
    });

    dispatch_async(dispatch_get_main_queue(), ^{
        if (ws.transcodeTimer) [ws.transcodeTimer invalidate];
        ws.transcodeTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
            [ws refreshTranscodeHint];
        }];
    });
}

- (void)refreshTranscodeHint {
    if (!self.transcoding) return;
    NSTimeInterval el = [NSDate timeIntervalSinceReferenceDate] - self.transcodeStart;
    NSString *stepText = (_transcodeStepName.length ? _transcodeStepName : @"正在分析文件");
    NSMutableString *s = [NSMutableString stringWithFormat:@"%@ · 已用时 %@", stepText, MTFmtTime(el)];
    if (_transcodeProgress > 0.01 && self.transcodeDuration > 0.5) {
        double done = self.transcodeDuration * _transcodeProgress;
        [s appendFormat:@"\n%d%%  %@ / %@", (int)(MAX(0, MIN(1, _transcodeProgress)) * 100),
         MTFmtTime(done), MTFmtTime(self.transcodeDuration)];
    }
    NSString *last = _transcodeLastErr;
    if (last.length) [s appendFormat:@"\n%@", last];
    self.hintLabel.text = s;

    // 看门狗：只针对子进程版；进程内转码不会出现"零输出"
    if (_transcodePid > 0 && !_stepOutputSeen && el > 45) {
        self.transcoding = NO;
        [self.transcodeTimer invalidate];
        self.transcodeTimer = nil;
        if (MTExtProcessKill) MTExtProcessKill(_transcodePid);
        _transcodePid = 0;
        [self showError:[NSString stringWithFormat:
            @"内置 FFmpeg 45 秒没有任何输出，进程没跑起来。\n路径：%@\n\n"
            @"可以到「格式转换 → 诊断」里点一下自检，把结果发我。", MTFFPath() ?: @"(未知)"]];
    }
}

- (void)transcodeStep:(NSInteger)step ff:(NSString *)ff {
    NSString *out = [NSTemporaryDirectory() stringByAppendingPathComponent:
                     [NSString stringWithFormat:@"mt_av_%u.mp4", arc4random()]];
    BOOL audio = MTIsAudioOnly(self.path);
    NSMutableArray *args = [NSMutableArray arrayWithArray:
        @[@"-y", @"-hide_banner", @"-nostdin", @"-loglevel", @"error", @"-i", self.path]];

    if (audio) {
        [args addObjectsFromArray:@[@"-vn", @"-c:a", @"aac", @"-b:a", @"192k", out]];
    } else if (step == 0) {
        // 1) 视频原样复制 + 音频转 AAC（AVI/Xvid 这类最快，几秒到几十秒）
        [args addObjectsFromArray:@[@"-sn", @"-dn", @"-map", @"0:v:0?", @"-map", @"0:a:0?"]];
        [args addObjectsFromArray:@[@"-c:v", @"copy", @"-c:a", @"aac", @"-b:a", @"192k",
                                    @"-movflags", @"+faststart", @"-max_muxing_queue_size", @"2048", out]];
    } else if (step == 1) {
        // 2) 硬件 H.264 + AAC
        [args addObjectsFromArray:@[@"-sn", @"-dn", @"-map", @"0:v:0?", @"-map", @"0:a:0?"]];
        [args addObjectsFromArray:@[@"-vf", @"scale=trunc(iw/2)*2:trunc(ih/2)*2",
                                    @"-c:v", @"h264_videotoolbox", @"-b:v", @"6M",
                                    @"-c:a", @"aac", @"-b:a", @"192k",
                                    @"-movflags", @"+faststart", @"-max_muxing_queue_size", @"2048", out]];
    } else {
        // 3) 软件 MPEG-4 兜底
        [args addObjectsFromArray:@[@"-sn", @"-dn", @"-map", @"0:v:0?", @"-map", @"0:a:0?"]];
        [args addObjectsFromArray:@[@"-vf", @"scale=trunc(iw/2)*2:trunc(ih/2)*2",
                                    @"-c:v", @"mpeg4", @"-q:v", @"3",
                                    @"-c:a", @"aac", @"-b:a", @"192k",
                                    @"-movflags", @"+faststart", @"-max_muxing_queue_size", @"2048", out]];
    }

    static NSArray *names = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @[@"换封装 + 音频转 AAC", @"硬件编码 H.264", @"软件编码 MPEG-4"];
    });
    _transcodeStepName = names[MIN((NSUInteger)step, names.count - 1)];
    _transcodeProgress = 0;
    _transcodeLastErr = nil;
    _stepStartedAt = [NSDate timeIntervalSinceReferenceDate];
    _stepOutputSeen = NO;
    [self refreshTranscodeHint];

    __weak typeof(self) ws = self;
    [args addObjectsFromArray:@[@"-progress", @"pipe:1", @"-nostats"]];

    __block NSMutableString *lineBuf = [NSMutableString string];
    __block NSMutableString *errBuf = [NSMutableString string];

    MTAVLog(@"第 %ld 档：%@", (long)step, [args componentsJoinedByString:@" "]);
    MTFFRun(ff, args, NSTemporaryDirectory(), ^(NSString *chunk, BOOL isStderr) {
        if (!chunk.length) return;
        ws.stepOutputSeen = YES;
        if (isStderr) {
            MTBufAppend(errBuf, chunk, 3000);
            NSArray *ls = [MTBufText(errBuf) componentsSeparatedByString:@"\n"];
            NSString *last = @"";
            for (NSString *l in ls) if ([l stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length) last = l;
            if (last.length) {
                if (last.length > 90) last = [[last substringToIndex:90] stringByAppendingString:@"…"];
                dispatch_async(dispatch_get_main_queue(), ^{
                    ws.transcodeLastErr = last;
                    [ws refreshTranscodeHint];
                });
            }
            return;
        }
        @synchronized (lineBuf) {
            [lineBuf appendString:chunk];
        }
        NSArray *lines = [MTBufText(lineBuf) componentsSeparatedByString:@"\n"];
        if (lines.count > 1) { @synchronized (lineBuf) { [lineBuf setString:lines.lastObject]; } }
        for (NSUInteger i = 0; i + 1 < lines.count; i++) {
            NSString *ln = lines[i];
            double sec = -1;
            if ([ln hasPrefix:@"out_time_us="]) sec = [ln substringFromIndex:12].doubleValue / 1e6;
            else if ([ln hasPrefix:@"out_time_ms="]) sec = [ln substringFromIndex:12].doubleValue / 1e6;
            if (sec < 0 || ws.transcodeDuration <= 0.5) continue;
            dispatch_async(dispatch_get_main_queue(), ^{
                ws.transcodeProgress = MAX(0, MIN(0.999, sec / ws.transcodeDuration));
            });
        }
    }, ^(int status) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ws.transcoding) return;
            NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:out error:NULL];
            long long size = [a[NSFileSize] longLongValue];
            MTAVLog(@"第 %ld 档退出：status=%d 产物=%lld 字节", (long)step, status, size);
            if (size > 1024) {
                [ws finishTranscodeWithPath:out];
                return;
            }
            NSString *tail = MTBufText(errBuf);
            [[NSFileManager defaultManager] removeItemAtPath:out error:NULL];
            if (step < 2) {
                ws.transcodeLastErr = [NSString stringWithFormat:@"上一档失败（%d），换下一档…", status];
                [ws transcodeStep:step + 1 ff:ff];
            } else {
                [ws failTranscode:status detail:tail];
            }
        });
    }, &_transcodePid);
}

- (void)finishTranscodeWithPath:(NSString *)p {
    self.transcoding = NO;
    [_transcodeTimer invalidate];
    _transcodeTimer = nil;
    [_spinner stopAnimating];
    self.hintLabel.hidden = YES;
    self.playPath = p;
    [self updateTitle];
    [self loadPlayerWithPath:p];
}

- (void)failTranscode:(int)status detail:(NSString *)detail {
    self.transcoding = NO;
    [_transcodeTimer invalidate];
    _transcodeTimer = nil;
    NSString *tail = detail ?: @"";
    if (tail.length > 400) tail = [tail substringFromIndex:tail.length - 400];
    [self showError:[NSString stringWithFormat:@"转码失败（退出码 %d）\n%@", status,
                     tail.length ? tail : @"ffmpeg 没有输出错误信息"]];
}

#pragma mark 收尾

- (void)stopTimeObserver {
    if (_timeObserver && _player) [_player removeTimeObserver:_timeObserver];
    _timeObserver = nil;
}

- (void)teardown {
    [self stopTimeObserver];
    [_hideTimer invalidate];
    _hideTimer = nil;
    [_transcodeTimer invalidate];
    _transcodeTimer = nil;
    @try {
        if (_player.currentItem) [_player.currentItem removeObserver:self forKeyPath:@"status"];
    } @catch (__unused NSException *e) {}
    [_player pause];
    _playerLayer.player = nil;
    _player = nil;
    if (_transcodePid > 0 && MTExtProcessKill) { MTExtProcessKill(_transcodePid); _transcodePid = 0; }
}

@end

#pragma mark - 格式转换器

@interface MTConvertPreset : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *sub;
@property (nonatomic, copy) NSString *ext;
@property (nonatomic, copy) NSArray *(^build)(NSString *in, NSString *out);
// 0=走子进程 ffmpeg；1=进程内换封装；2=进程内重编码
@property (nonatomic, assign) int inproc;
@end

@implementation MTConvertPreset
@end

static NSArray<MTConvertPreset *> *MTVideoPresets(void) {
    NSMutableArray *a = [NSMutableArray array];
    void (^add)(NSString *, NSString *, NSString *, NSArray *(^)(NSString *, NSString *)) =
    ^(NSString *t, NSString *s, NSString *e, NSArray *(^b)(NSString *, NSString *)) {
        MTConvertPreset *p = [MTConvertPreset new];
        p.title = t; p.sub = s; p.ext = e; p.build = b;
        [a addObject:p];
    };
    add(@"MP4 · H.264 + AAC", @"硬件编码，兼容性最好，速度最快", @"mp4", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-c:v", @"h264_videotoolbox", @"-b:v", @"6M",
                 @"-c:a", @"aac", @"-b:a", @"192k", @"-movflags", @"+faststart", out];
    });
    add(@"MP4 · 720p 压缩", @"缩到 720p + 2.5Mbps，体积大幅变小", @"mp4", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-vf", @"scale=-2:720:flags=lanczos",
                 @"-c:v", @"h264_videotoolbox", @"-b:v", @"2500k",
                 @"-c:a", @"aac", @"-b:a", @"128k", @"-movflags", @"+faststart", out];
    });
    add(@"MP4 · 无损换封装", @"不重新编码，只换封装（几秒完成）", @"mp4", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-c", @"copy", @"-movflags", @"+faststart", @"-max_muxing_queue_size", @"2048", out];
    });
    for (MTConvertPreset *pp in a) {
        if ([pp.title hasPrefix:@"MP4"]) pp.inproc = [pp.title containsString:@"无损"] ? 1 : 2;
    }
    add(@"MOV · H.264 + AAC", @"苹果生态常用容器", @"mov", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-c:v", @"h264_videotoolbox", @"-b:v", @"6M",
                 @"-c:a", @"aac", @"-b:a", @"192k", out];
    });
    add(@"MKV · H.264 + AAC", @"多音轨/字幕友好", @"mkv", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-c:v", @"h264_videotoolbox", @"-b:v", @"6M",
                 @"-c:a", @"aac", @"-b:a", @"192k", out];
    });
    add(@"AVI · MPEG-4 + PCM", @"老播放器/老设备兼容", @"avi", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-c:v", @"mpeg4", @"-q:v", @"4", @"-c:a", @"pcm_s16le", out];
    });
    add(@"GIF · 480px 动图", @"转成微信/聊天能直接发的动图", @"gif", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-vf", @"fps=12,scale=480:-2:flags=lanczos", @"-loop", @"0", out];
    });
    add(@"提取音频 · M4A（AAC 192k）", @"只留声音", @"m4a", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-vn", @"-c:a", @"aac", @"-b:a", @"192k", out];
    });
    add(@"提取音频 · WAV（无损 PCM）", @"不压缩，体积大", @"wav", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-vn", @"-c:a", @"pcm_s16le", out];
    });
    add(@"提取音频 · FLAC（无损压缩）", @"无损但比 WAV 小一半", @"flac", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-vn", @"-c:a", @"flac", out];
    });
    add(@"提取音频 · Opus（64k）", @"体积极小，语音/播客首选", @"opus", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-vn", @"-c:a", @"opus", @"-b:a", @"64k", @"-strict", @"-2", out];
    });
    add(@"截图 · 首帧 PNG", @"导出第一帧图片", @"png", ^NSArray *(NSString *in, NSString *out) {
        return @[@"-i", in, @"-frames:v", @"1", out];
    });
    return a;
}

@interface MTConverterController : UITableViewController
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) NSArray<MTConvertPreset *> *presets;

// 进度态
@property (nonatomic, strong) UIView *mask;
@property (nonatomic, strong) UIProgressView *bar;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *cancelBtn;
@property (nonatomic, assign) pid_t pid;
@property (nonatomic, assign) double duration;
@property (nonatomic, copy) NSString *outPath;
@property (nonatomic, copy) NSString *partial;
@property (nonatomic, assign) BOOL cancelled;
@property (nonatomic, copy) NSString *selfTestText;
@property (nonatomic, copy) NSString *failDetail;
@property (nonatomic, strong) NSTimer *elapsedTimer;
@property (nonatomic, assign) NSTimeInterval startedAt;
@end

@implementation MTConverterController

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _path = [path copy];
        _presets = MTVideoPresets();
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"格式转换";
    self.tableView.backgroundColor = MTColor(@"bg", [UIColor colorWithWhite:0.09 alpha:1]);
    self.tableView.separatorColor = [UIColor colorWithWhite:1 alpha:0.08];
    if (self.presentingViewController) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                             target:self action:@selector(dismissSelf)];
    }
    self.selfTestText = @"FFmpeg：检查中…";
    NSString *ff = MTFFPath();
    __weak typeof(self) ws = self;
    if (!ff) { self.selfTestText = @"FFmpeg：未找到（包里缺 bin/ffmpeg）"; }
    else {
        MTFFSelfTest(ff, ^(BOOL ok, NSString *msg) {
            ws.selfTestText = ok ? [NSString stringWithFormat:@"FFmpeg：%@  ✔", msg]
                                 : [NSString stringWithFormat:@"FFmpeg：跑不起来 ✘  %@", msg ?: @""];
            [ws.tableView reloadData];
        });
    }
}

- (void)dismissSelf { [self dismissViewControllerAnimated:YES completion:nil]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 2; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    return s == 0 ? self.presets.count : 1;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    if (s == 0)
        return [NSString stringWithFormat:@"%@\n%@\n%@", self.path.lastPathComponent ?: @"",
                MTFFVersion(), self.selfTestText ?: @""];
    return @"诊断";
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    static NSString *cid = @"c";
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:cid];
    if (!c) c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
    if (ip.section == 1) {
        c.textLabel.text = @"FFmpeg 自检 / 支持格式";
        c.textLabel.textColor = MTColor(@"text", [UIColor whiteColor]);
        c.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        c.detailTextLabel.text = @"看内置 ffmpeg 能不能跑、带哪些解码器";
        c.detailTextLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1];
        c.detailTextLabel.font = [UIFont systemFontOfSize:11];
        c.backgroundColor = MTColor(@"cell", [UIColor colorWithWhite:0.14 alpha:1]);
        return c;
    }
    MTConvertPreset *p = self.presets[ip.row];
    c.textLabel.text = p.title;
    c.textLabel.textColor = MTColor(@"text", [UIColor whiteColor]);
    c.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    c.detailTextLabel.text = p.sub;
    c.detailTextLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1];
    c.detailTextLabel.font = [UIFont systemFontOfSize:11];
    c.backgroundColor = MTColor(@"cell", [UIColor colorWithWhite:0.14 alpha:1]);
    c.selectionStyle = UITableViewCellSelectionStyleDefault;
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 1) { [self runDiagnostics]; return; }
    [self startWithPreset:self.presets[ip.row]];
}

- (void)startWithPreset:(MTConvertPreset *)p {
    if (p.inproc > 0) { [self startInprocPreset:p]; return; }
    NSString *ff = MTFFPath();
    if (!ff) { [self alert:@"这个预设走的是子进程 ffmpeg，当前 1.2.0 已把转码改成进程内，只有 MP4 系列预设可用（其它预设后续补）。"]; return; }
    if (!MTExtProcessAvailable || !MTExtProcessAvailable()) {
        [self alert:[NSString stringWithFormat:@"当前宿主环境不能起子进程。\n%@",
                     MTExtProcessUnavailableReason ? (MTExtProcessUnavailableReason() ?: @"") : @""]];
        return;
    }
    NSString *dir = self.path.stringByDeletingLastPathComponent ?: @"/var/mobile";
    NSString *base = self.path.lastPathComponent.stringByDeletingPathExtension ?: @"output";
    NSString *out = [dir stringByAppendingPathComponent:[base stringByAppendingPathExtension:p.ext]];
    NSFileManager *fm = [NSFileManager defaultManager];
    int i = 2;
    while ([fm fileExistsAtPath:out]) {
        out = [dir stringByAppendingPathComponent:
               [NSString stringWithFormat:@"%@-%d.%@", base, i++, p.ext]];
    }
    self.outPath = out;
    self.cancelled = NO;
    [self showProgressUI:p];

    __weak typeof(self) ws = self;
    MTFFProbeDuration(ff, self.path, ^(double dur) {
        ws.duration = dur;
        [ws runPreset:p ff:ff];
    });
}

- (void)startInprocPreset:(MTConvertPreset *)p {
    NSString *dir = self.path.stringByDeletingLastPathComponent ?: @"/var/mobile";
    NSString *base = self.path.lastPathComponent.stringByDeletingPathExtension ?: @"output";
    NSString *out = [dir stringByAppendingPathComponent:[base stringByAppendingPathExtension:p.ext]];
    NSFileManager *fm = [NSFileManager defaultManager];
    int i = 2;
    while ([fm fileExistsAtPath:out]) {
        out = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%d.%@", base, i++, p.ext]];
    }
    self.outPath = out;
    self.cancelled = NO;
    [self showProgressUI:p];
    MTAVLog(@"进程内预设开始：%@ → %@（%d）", self.path, out, p.inproc);

    NSString *src = [self.path copy];
    int mode = (p.inproc == 2) ? 1 : 0;
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *e = MTAVConvertToMP4(src, out, mode, ^(double pr) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [ws.bar setProgress:(float)pr animated:YES];
                ws.statusLabel.text = [NSString stringWithFormat:@"%d%%  %@", (int)(pr * 100), p.title];
            });
        });
        if (e && mode == 1) e = MTAVConvertToMP4(src, out, 2, nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            ws.failDetail = e;
            [ws finishWithStatus:e ? -1 : 0];
        });
    });
}

- (void)runPreset:(MTConvertPreset *)p ff:(NSString *)ff {
    NSMutableArray *args = [NSMutableArray arrayWithArray:@[@"-y", @"-hide_banner", @"-nostdin", @"-loglevel", @"error"]];
    [args addObjectsFromArray:p.build(self.path, self.outPath)];
    [args addObjectsFromArray:@[@"-progress", @"pipe:1", @"-nostats"]];

    __block NSMutableString *lineBuf = [NSMutableString string];
    __block NSMutableString *errBuf = [NSMutableString string];
    __weak typeof(self) ws = self;
    MTFFRun(ff, args, self.path.stringByDeletingLastPathComponent, ^(NSString *chunk, BOOL isStderr) {
        if (!chunk.length) return;
        if (isStderr) {
            if (errBuf.length < 3000) [errBuf appendString:chunk];
            return;
        }
        @synchronized (lineBuf) {
            [lineBuf appendString:chunk];
        }
        // 按行取 out_time_ms / out_time_us
        NSArray *lines = [MTBufText(lineBuf) componentsSeparatedByString:@"\n"];
        if (lines.count > 1) { @synchronized (lineBuf) { [lineBuf setString:lines.lastObject]; } }
        for (NSUInteger i = 0; i + 1 < lines.count; i++) {
            NSString *ln = lines[i];
            double sec = -1;
            if ([ln hasPrefix:@"out_time_us="]) sec = [ln substringFromIndex:12].doubleValue / 1e6;
            else if ([ln hasPrefix:@"out_time_ms="]) sec = [ln substringFromIndex:12].doubleValue / 1e6;
            if (sec < 0) continue;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (ws.duration > 0.1) {
                    double f = MAX(0, MIN(0.999, sec / ws.duration));
                    [ws.bar setProgress:(float)f animated:YES];
                    ws.statusLabel.text = [NSString stringWithFormat:@"%d%%  %@ / %@",
                                           (int)(f * 100), MTFmtTime(sec), MTFmtTime(ws.duration)];
                } else {
                    ws.statusLabel.text = MTFmtTime(sec);
                }
            });
        }
    }, ^(int status) {
        dispatch_async(dispatch_get_main_queue(), ^{
            ws.failDetail = errBuf;
            [ws finishWithStatus:status];
        });
    }, &_pid);

    self.startedAt = [NSDate timeIntervalSinceReferenceDate];
    [self.elapsedTimer invalidate];
    self.elapsedTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
        if (!ws.mask.superview) { [t invalidate]; return; }
        NSTimeInterval el = [NSDate timeIntervalSinceReferenceDate] - ws.startedAt;
        NSString *base = ws.statusLabel.text ?: @"";
        NSRange r = [base rangeOfString:@"　已用时"];
        if (r.location != NSNotFound) base = [base substringToIndex:r.location];
        ws.statusLabel.text = [NSString stringWithFormat:@"%@　已用时 %@", base, MTFmtTime(el)];
    }];
}

- (void)runDiagnostics {
    NSString *ff = MTFFPath();
    if (!ff) { [self alert:@"这个预设走的是子进程 ffmpeg，当前 1.2.0 已把转码改成进程内，只有 MP4 系列预设可用（其它预设后续补）。"]; return; }
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"路径：%@\n\n查找过程：\n%@\n\n", ff, MTFFTrace()];
    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectZero];
    tv.editable = NO;
    tv.backgroundColor = MTColor(@"bg", [UIColor colorWithWhite:0.09 alpha:1]);
    tv.textColor = MTColor(@"text", [UIColor whiteColor]);
    tv.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    tv.text = [out copy];
    UIViewController *page = [UIViewController new];
    page.title = @"FFmpeg 诊断";
    tv.frame = page.view.bounds;
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [page.view addSubview:tv];
    page.view.backgroundColor = tv.backgroundColor;
    [self.navigationController pushViewController:page animated:YES];

    __weak typeof(tv) wtv = tv;
    MTFFRun(ff, @[@"-hide_banner", @"-version"], @"/var/mobile", ^(NSString *c, BOOL e) {
        dispatch_async(dispatch_get_main_queue(), ^{ wtv.text = [wtv.text stringByAppendingString:c ?: @""]; });
    }, ^(int st) {
        dispatch_async(dispatch_get_main_queue(), ^{
            wtv.text = [wtv.text stringByAppendingFormat:@"\n\n[version 退出码 %d]\n\n==== 支持的格式 ====\n", st];
        });
        MTFFRun(ff, @[@"-hide_banner", @"-formats"], @"/var/mobile", ^(NSString *c, BOOL e) {
            dispatch_async(dispatch_get_main_queue(), ^{ wtv.text = [wtv.text stringByAppendingString:c ?: @""]; });
        }, ^(int st2) {
            dispatch_async(dispatch_get_main_queue(), ^{
                wtv.text = [wtv.text stringByAppendingFormat:@"\n[formats 退出码 %d]\n", st2];
            });
        }, NULL);
    }, NULL);
}

- (void)finishWithStatus:(int)status {
    NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:self.outPath error:NULL];
    long long size = [a[NSFileSize] longLongValue];
    [self hideProgressUI];
    if (self.cancelled) {
        [[NSFileManager defaultManager] removeItemAtPath:self.outPath error:NULL];
        return;
    }
    if (size > 0) {
        NSString *msg = [NSString stringWithFormat:@"已保存：\n%@\n\n大小 %@",
                         self.outPath.lastPathComponent, MTFmtSize(size)];
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"转换完成"
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
        __weak typeof(self) ws = self;
        [ac addAction:[UIAlertAction actionWithTitle:@"播放" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            NSString *p = ws.outPath;
            [ws dismissViewControllerAnimated:YES completion:^{
                [ws openPlayerForPath:p];
            }];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    } else {
        [[NSFileManager defaultManager] removeItemAtPath:self.outPath error:NULL];
        NSString *tail = self.failDetail ?: @"";
        if (tail.length > 600) tail = [tail substringFromIndex:tail.length - 600];
        [self alert:[NSString stringWithFormat:@"转换失败（ffmpeg 退出码 %d）\n%@", status,
                     tail.length ? tail : @"ffmpeg 没有输出错误信息，换一个预设再试。"]];
    }
}

- (void)openPlayerForPath:(NSString *)p {
    MTPresentModal([[MTAVPlayerViewController alloc] initWithPath:p], @"播放");
}

#pragma mark 进度界面

- (void)showProgressUI:(MTConvertPreset *)p {
    if (!self.mask) {
        _mask = [[UIView alloc] initWithFrame:CGRectZero];
        _mask.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
        _bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
        _bar.progressTintColor = [UIColor whiteColor];
        _bar.trackTintColor = [UIColor colorWithWhite:1 alpha:0.2];
        _statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _statusLabel.textColor = [UIColor whiteColor];
        _statusLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
        _statusLabel.textAlignment = NSTextAlignmentCenter;
        _statusLabel.numberOfLines = 2;
        _cancelBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_cancelBtn setTitle:@"取消" forState:UIControlStateNormal];
        [_cancelBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        _cancelBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        [_cancelBtn addTarget:self action:@selector(cancelConvert) forControlEvents:UIControlEventTouchUpInside];
        [_mask addSubview:_bar];
        [_mask addSubview:_statusLabel];
        [_mask addSubview:_cancelBtn];
    }
    _mask.frame = self.view.bounds;
    _mask.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _bar.frame = CGRectMake(28, self.view.bounds.size.height / 2 - 30, self.view.bounds.size.width - 56, 3);
    _statusLabel.frame = CGRectMake(24, self.view.bounds.size.height / 2 - 70, self.view.bounds.size.width - 48, 34);
    _cancelBtn.frame = CGRectMake(0, self.view.bounds.size.height / 2 + 6, self.view.bounds.size.width, 34);
    _statusLabel.text = [NSString stringWithFormat:@"%@\n正在转换…", p.title];
    [_bar setProgress:0 animated:NO];
    [self.view addSubview:_mask];
    self.navigationItem.leftBarButtonItem.enabled = NO;
}

- (void)hideProgressUI {
    [_mask removeFromSuperview];
    self.navigationItem.leftBarButtonItem.enabled = YES;
}

- (void)cancelConvert {
    self.cancelled = YES;
    if (self.pid > 0 && MTExtProcessKill) MTExtProcessKill(self.pid);
    [self hideProgressUI];
    [[NSFileManager defaultManager] removeItemAtPath:self.outPath error:NULL];
}

- (void)alert:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"格式转换"
                                                               message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

#pragma mark - 关于页

@interface MTAVAboutController : UIViewController
@end

@implementation MTAVAboutController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = MTColor(@"bg", [UIColor colorWithWhite:0.09 alpha:1]);
    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectZero];
    tv.backgroundColor = [UIColor clearColor];
    tv.editable = NO;
    tv.textColor = MTColor(@"text", [UIColor whiteColor]);
    tv.font = [UIFont systemFontOfSize:13];
    tv.text =
    [NSString stringWithFormat:
     @"AV 播放器扩展 1.1.0\n%@\n\n"
     @"· 扩展包内自带 ffmpeg，不用另外装\n"
     @"· 双击音视频文件直接开播；长按 →「打开方式」里有 播放器 / 格式转换\n"
     @"· 手势：单击显隐控制条，双击播放/暂停\n"
     @"· 控制条：进度拖动、0.5×~2× 倍速、静音、适应/填充\n\n"
     @"原生直接播（AVFoundation）：mp4 / mov / m4v / 3gp / 3g2 / ts / m2ts / mp3 / m4a / aac / flac / wav / aiff / caf / opus\n\n"
     @"自动转码后播：mkv / avi / divx / xvid / rmvb / rm / wmv / asf / flv / webm / mpg / vob / mxf / wtv / dv / ogv / swf / thp …\n"
     @"冷门音频：ape / wv / tta / mpc / dsf / dff / ra / amr / au / ac3 / dts / wma / tak …\n\n"
     @"转码顺序：只换封装 → 硬件 H.264（VideoToolbox）→ 软件 MPEG-4。\n"
     @"大文件转码会比较久，转码结果放临时目录，退出播放器自动清理。", MTFFVersion()];
    tv.frame = CGRectInset(self.view.bounds, 12, 12);
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:tv];
}
@end

#pragma mark - 顶层控制器

static UIViewController *MTTopVC(void) {
    UIWindow *win = nil;
    if (@available(iOS 13.0, *)) {
        for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
            if (![sc isKindOfClass:[UIWindowScene class]]) continue;
            if (sc.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *w in ((UIWindowScene *)sc).windows) {
                if (w.isKeyWindow) { win = w; break; }
            }
            if (win) break;
        }
    }
    if (!win) win = UIApplication.sharedApplication.keyWindow;
    UIViewController *vc = win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

static void MTPresentNav(UIViewController *nav, int tries) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *top = MTTopVC();
        if (!top || !top.view.window) {
            if (tries > 0) { MTPresentNav(nav, tries - 1); return; }
            top = UIApplication.sharedApplication.keyWindow.rootViewController ?: top;
            if (!top) return;
        }
        UIViewController *busy = top.presentedViewController;
        if (busy && tries > 0) {
            // 「打开方式」面板正在关、或别的弹窗还在 → 等一下再弹，别硬弹（会静默失败）
            MTPresentNav(nav, tries - 1);
            return;
        }
        @try { [top presentViewController:nav animated:YES completion:nil]; }
        @catch (__unused NSException *e) {}
    });
}

static void MTPresentModal(UIViewController *vc, NSString *title) {
    if (title.length && !vc.title.length) vc.title = title;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    MTPresentNav(nav, 25);
}

#pragma mark - 扩展入口

@interface MTAVPlayerExt : NSObject <MTExtAVExtension>
@end

@implementation MTAVPlayerExt

- (UIViewController *)mt_makePageForItem:(NSString *)itemID context:(NSDictionary *)ctx {
    return [MTAVAboutController new];
}

- (UIViewController *)mt_makeEditorForPath:(NSString *)path {
    if (!path.length) return nil;
    MTAVLog(@"打开编辑器：%@", path);
    @try {
        // 宿主 presentEditor: 自己会套一层 UINavigationController，这里只返回播放页
        return [[MTAVPlayerViewController alloc] initWithPath:path];
    } @catch (NSException *ex) {
        MTAVLog(@"创建播放页异常：%@ %@", ex.name, ex.reason);
        return nil;
    }
}

- (NSArray<NSDictionary *> *)mt_openWithItemsForPath:(NSString *)path {
    if (!path.length) return @[];
    if (![MTHandledExts() containsObject:path.pathExtension.lowercaseString]) return @[];
    NSString *p = [path copy];
    return @[
        @{ @"title": @"AV 播放器",
           @"sym": @"play.rectangle.fill",
           @"cat": @"video",
           @"desc": @"内置 FFmpeg 解码，冷门格式也能播",
           @"handler": ^(NSString *pp) {
               MTAVLog(@"打开方式→播放：%@", pp ?: p);
               @try {
                   MTPresentModal([[MTAVPlayerViewController alloc] initWithPath:pp ?: p], @"播放");
               } @catch (NSException *ex) { MTAVLog(@"播放页异常：%@ %@", ex.name, ex.reason); }
           } },
        @{ @"title": @"格式转换",
           @"sym": @"arrow.triangle.2.circlepath",
           @"cat": @"video",
           @"desc": @"MP4/MOV/MKV/AVI/GIF/M4A/WAV/FLAC…",
           @"handler": ^(NSString *pp) {
               MTConverterController *vc = [[MTConverterController alloc] initWithPath:pp ?: p];
               MTPresentModal(vc, @"格式转换");
           } },
    ];
}

@end

__attribute__((constructor)) static void MTAVInit(void) {
    MTExtProcessSpawn = (void *)dlsym(RTLD_DEFAULT, "MTExtProcessSpawn");
    MTExtProcessKill = (void *)dlsym(RTLD_DEFAULT, "MTExtProcessKill");
    MTExtProcessAvailable = (void *)dlsym(RTLD_DEFAULT, "MTExtProcessAvailable");
    MTExtProcessUnavailableReason = (void *)dlsym(RTLD_DEFAULT, "MTExtProcessUnavailableReason");
}

id<MTExtAVExtension> MTCreateExtension(void) { return [MTAVPlayerExt new]; }

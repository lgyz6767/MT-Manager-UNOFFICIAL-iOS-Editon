//  AV 播放器扩展（MTFile Extension Framework v2.1）
//  用 AVFoundation 播放视频/音频；AVI/MKV/RMVB 等封装 AVFoundation 解不了的，
//  若设备上有 ffmpeg（/var/jb/usr/bin/ffmpeg 或 /usr/bin/ffmpeg），先无损转封装成 mp4 再播。
//
//  依赖宿主 API 只用 dlsym 拿（扩展编译时 -undefined dynamic_lookup）：
//    MTExtProcessSpawn / MTExtProcessKill

#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <math.h>

#pragma mark - 宿主协议（和 MTExtV2.h 保持一致，扩展里自带一份声明）

@protocol MTExtAVExtension <NSObject>
- (UIViewController *)mt_makePageForItem:(NSString *)itemID context:(NSDictionary *)ctx;
@optional
- (UIViewController *)mt_makeEditorForPath:(NSString *)path;
- (NSArray<NSDictionary *> *)mt_openWithItemsForPath:(NSString *)path;
@end

typedef void (^MTExtOutBlock)(NSString *chunk, BOOL isStderr);
typedef void (^MTExtExitBlock)(int status);

static pid_t (*MTExtProcessSpawn)(NSString *, NSArray *, NSDictionary *, NSString *,
                                  MTExtOutBlock, MTExtExitBlock);
static void (*MTExtProcessKill)(pid_t);

#pragma mark - 主题色（宿主有 MTTheme 就用，没有就用内置暗色）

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

static BOOL MTIsAudioOnly(NSString *path) {
    static NSSet *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [NSSet setWithArray:@[@"mp3", @"m4a", @"aac", @"flac", @"wav", @"aiff", @"caf", @"opus", @"ogg"]];
    });
    return [s containsObject:path.pathExtension.lowercaseString];
}

// AVFoundation 原生能吃下的封装
static BOOL MTIsNativeContainer(NSString *path) {
    static NSSet *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [NSSet setWithArray:@[@"mp4", @"mov", @"m4v", @"3gp", @"mp3", @"m4a", @"aac",
                                  @"flac", @"wav", @"aiff", @"caf", @"opus", @"ts", @"m2ts"]];
    });
    return [s containsObject:path.pathExtension.lowercaseString];
}

static NSString *MTFindFFmpeg(void) {
    NSArray *cands = @[@"/var/jb/usr/bin/ffmpeg", @"/usr/bin/ffmpeg", @"/var/jb/usr/local/bin/ffmpeg",
                       @"/opt/procursus/bin/ffmpeg", @"/usr/local/bin/ffmpeg"];
    for (NSString *p in cands) if ([[NSFileManager defaultManager] isExecutableFileAtPath:p]) return p;
    return nil;
}

#pragma mark - 播放器界面

@interface MTAVPlayerViewController : UIViewController
@property (nonatomic, copy) NSString *path;                 // 原始文件（用于标题）
@property (nonatomic, copy) NSString *playPath;              // 实际播放的文件（可能是转码结果）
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
@property (nonatomic, assign) BOOL dragging;
@property (nonatomic, assign) BOOL controlsVisible;
@property (nonatomic, assign) BOOL seeking;
@property (nonatomic, copy) void (^onClose)(void);
@property (nonatomic, assign) pid_t transcodePid;
@property (nonatomic, assign) BOOL transcoding;
@property (nonatomic, assign) float playbackRate;   // 记住倍速，切文件后沿用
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

    // 点按显隐控制条 + 双击切换播放/暂停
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

#pragma mark 准备工作

- (void)startPlayback {
    if (!MTIsNativeContainer(self.playPath) && ![self tryTranscodeIfNeeded]) {
        return;   // 转码中或已显示错误
    }
    [self loadPlayerWithPath:self.playPath];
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
    if (self.transcoding) name = [name stringByAppendingString:@"（转码中…）"];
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
    if (self.player.rate <= 0 && !self.seeking) {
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
            NSError *err = it.error;
            NSString *msg = err.localizedDescription ?: @"未知错误";
            [self showError:[NSString stringWithFormat:@"AVFoundation 无法解码这个文件\n%@", msg]];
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

#pragma mark ffmpeg 转码兜底（AVI / RMVB / WMV / FLV / 大多数 MKV）

- (BOOL)tryTranscodeIfNeeded {
    if (MTIsNativeContainer(self.playPath)) return YES;
    NSString *ff = MTFindFFmpeg();
    if (!ff) {
        [self showError:[NSString stringWithFormat:
            @"%@ 不是 AVFoundation 支持的封装。\n\n要播这种格式请在设备上装 ffmpeg（/var/jb/usr/bin/ffmpeg），扩展会自动先转成 mp4 再播。",
            self.playPath.pathExtension.uppercaseString]];
        return NO;
    }
    self.transcoding = YES;
    [self.spinner startAnimating];
    self.hintLabel.hidden = NO;
    self.hintLabel.text = @"正在转码（首次会慢一些）…";
    [self updateTitle];

    NSString *out = [NSTemporaryDirectory() stringByAppendingPathComponent:
                     [NSString stringWithFormat:@"mt_av_%u.mp4", arc4random()]];
    __weak typeof(self) ws = self;

    void (^run)(NSArray *) = ^(NSArray *args) {
        if (!MTExtProcessSpawn) {
            [ws showError:@"宿主未提供进程接口（沙盒版不支持转码）"];
            return;
        }
        __block NSMutableString *errBuf = [NSMutableString string];
        ws.transcodePid = MTExtProcessSpawn(ff, args, nil, NSTemporaryDirectory(),
            ^(NSString *chunk, BOOL isStderr) {
                if (!isStderr) return;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (errBuf.length < 4000) [errBuf appendString:chunk];
                });
            },
            ^(int status) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    NSFileManager *fm = [NSFileManager defaultManager];
                    NSDictionary *a = [fm attributesOfItemAtPath:out error:NULL];
                    if ([a[NSFileSize] longLongValue] > 1024) {
                        ws.transcoding = NO;
                        [ws.spinner stopAnimating];
                        ws.hintLabel.hidden = YES;
                        ws.playPath = out;
                        [ws updateTitle];
                        [ws loadPlayerWithPath:out];
                        return;
                    }
                    // 无损转封装失败 → 再试一次重编码
                    if ([args containsObject:@"-c"]) [ws retryReencodeTo:out ffmpeg:ff];
                    else [ws showError:[NSString stringWithFormat:@"转码失败（ffmpeg 退出码 %d）", status]];
                });
            });
    };

    // 第一轮：只换封装，不动编码（几秒到几十秒）
    run(@[@"-y", @"-hide_banner", @"-loglevel", @"error",
          @"-i", self.playPath, @"-c", @"copy",
          @"-movflags", @"+faststart", out]);
    return NO;   // 异步，先不加载
}

- (void)retryReencodeTo:(NSString *)out ffmpeg:(NSString *)ff {
    self.hintLabel.text = @"换封装失败，正在重编码（较慢）…";
    [self.spinner startAnimating];
    __weak typeof(self) ws = self;
    NSArray *args = @[@"-y", @"-hide_banner", @"-loglevel", @"error",
                      @"-i", self.playPath,
                      @"-c:v", @"libx264", @"-preset", @"veryfast", @"-crf", @"24",
                      @"-c:a", @"aac", @"-b:a", @"128k", @"-movflags", @"+faststart", out];
    if (!MTExtProcessSpawn) return;
    ws.transcodePid = MTExtProcessSpawn(ff, args, nil, NSTemporaryDirectory(), nil, ^(int status) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:out error:NULL];
            if ([a[NSFileSize] longLongValue] > 1024) {
                ws.transcoding = NO;
                [ws.spinner stopAnimating];
                ws.hintLabel.hidden = YES;
                ws.playPath = out;
                [ws updateTitle];
                [ws loadPlayerWithPath:out];
            } else {
                [ws showError:[NSString stringWithFormat:@"转码失败（ffmpeg 退出码 %d）", status]];
            }
        });
    });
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
    @try {
        if (_player.currentItem) [_player.currentItem removeObserver:self forKeyPath:@"status"];
    } @catch (__unused NSException *e) {}
    [_player pause];
    _playerLayer.player = nil;
    _player = nil;
    if (_transcodePid > 0 && MTExtProcessKill) { MTExtProcessKill(_transcodePid); _transcodePid = 0; }
}

@end

#pragma mark - 扩展入口

/// 支持格式页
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
    @"AV 播放器扩展 1.0.0\n\n"
    @"· 双击视频/音频文件，默认用本扩展打开（可在 扩展管理 → 本扩展 里按格式关闭接管）\n"
    @"· 长按 →「打开方式」里也会出现「AV 播放器」\n"
    @"· 手势：单击显隐控制条，双击播放/暂停\n"
    @"· 控制条：进度拖动、0.5×~2× 倍速、静音、适应/填充切换\n\n"
    @"原生可解（AVFoundation）：mp4 / mov / m4v / 3gp / ts / mp3 / m4a / aac / flac / wav / aiff / caf\n\n"
    @"需要转码才能播：avi / mkv / rmvb / wmv / flv / webm\n"
    @"  设备上装了 ffmpeg（/var/jb/usr/bin/ffmpeg 或 /usr/bin/ffmpeg）时，\n"
    @"  扩展会先尝试「只换封装（-c copy，快）」；不行再「重编码成 H.264（较慢）」，\n"
    @"  转码结果放临时目录，播放结束自动清理。\n\n"
    @"没有 ffmpeg 时，AVI 这类文件会直接提示原因，不会卡住。\n"
    @"提示：转码用宿主提供的进程接口，沙盒版 IPA 里不可用（会提示）。";
    tv.frame = CGRectInset(self.view.bounds, 12, 12);
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:tv];
}
@end

@interface MTAVPlayerExt : NSObject <MTExtAVExtension>
@end

@implementation MTAVPlayerExt

- (UIViewController *)mt_makePageForItem:(NSString *)itemID context:(NSDictionary *)ctx {
    return [MTAVAboutController new];
}

- (UIViewController *)mt_makeEditorForPath:(NSString *)path {
    if (!path.length) return nil;
    // 宿主 presentEditor: 自己会套一层 UINavigationController，这里只返回播放页
    MTAVPlayerViewController *vc = [[MTAVPlayerViewController alloc] initWithPath:path];
    return vc;
}

- (NSArray<NSDictionary *> *)mt_openWithItemsForPath:(NSString *)path {
    if (!path.length) return @[];
    static NSSet *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [NSSet setWithArray:@[@"mp4",@"mov",@"m4v",@"mkv",@"avi",@"ts",@"m2ts",@"webm",@"flv",@"wmv",
                                  @"rmvb",@"rm",@"3gp",@"mpg",@"mpeg",@"mp3",@"m4a",@"aac",@"flac",
                                  @"wav",@"aiff",@"caf",@"opus",@"ogg"]];
    });
    if (![s containsObject:path.pathExtension.lowercaseString]) return @[];
    return @[@{
        @"title": @"AV 播放器",
        @"sym": @"play.rectangle.fill",
        @"cat": @"video",
        @"desc": @"AVFoundation 播放（AVI/ MKV 需 ffmpeg 转码）"
    }];
}

@end

__attribute__((constructor)) static void MTAVInit(void) {
    MTExtProcessSpawn = (void *)dlsym(RTLD_DEFAULT, "MTExtProcessSpawn");
    MTExtProcessKill = (void *)dlsym(RTLD_DEFAULT, "MTExtProcessKill");
}

id<MTExtAVExtension> MTCreateExtension(void) { return [MTAVPlayerExt new]; }

#import "MTVideoEditorController.h"
#import "MTAlertCenter.h"
#import "MTProgressHUD.h"
#import <AVFoundation/AVFoundation.h>

@interface MTVideoEditorController ()
@property (nonatomic, strong) NSString *path;
@property (nonatomic, strong) AVAsset *asset;
@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, strong) AVPlayerLayer *playerLayer;
@property (nonatomic, strong) UISlider *startSlider;
@property (nonatomic, strong) UISlider *endSlider;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UISlider *rotateSlider;
@property (nonatomic) CGFloat rotation;      // 度
@property (nonatomic) double duration;
@property (nonatomic) double startAt;
@property (nonatomic) double endAt;
@property (nonatomic, strong) id timeObserver;
@end

@implementation MTVideoEditorController

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) _path = path;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.title = self.path.lastPathComponent;

    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"导出" style:UIBarButtonItemStyleDone target:self action:@selector(exportVideo)];

    self.asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:self.path] options:nil];
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:self.asset];
    self.player = [AVPlayer playerWithPlayerItem:item];
    self.playerLayer = [AVPlayerLayer playerLayerWithPlayer:self.player];
    self.playerLayer.videoGravity = AVLayerVideoGravityResizeAspect;
    [self.view.layer addSublayer:self.playerLayer];

    [self buildControls];
    __weak typeof(self) ws = self;
    [self.asset loadValuesAsynchronouslyForKeys:@[@"duration", @"tracks"] completionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) ss = ws; if (!ss) return;
            ss.duration = CMTimeGetSeconds(ss.asset.duration);
            if (!isfinite(ss.duration) || ss.duration <= 0) ss.duration = 0.1;
            ss.startAt = 0;
            ss.endAt = ss.duration;
            ss.startSlider.maximumValue = ss.duration;
            ss.endSlider.maximumValue = ss.duration;
            ss.startSlider.value = 0;
            ss.endSlider.value = ss.duration;
            [ss updateTimeLabel];
        });
    }];
}

- (void)dealloc {
    if (_timeObserver) [_player removeTimeObserver:_timeObserver];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    CGFloat bottomH = 250;
    self.playerLayer.frame = CGRectMake(0, 0, b.size.width, b.size.height - bottomH);
    CGFloat y = b.size.height - bottomH + 10;
    self.playButton.frame = CGRectMake(16, y, 44, 44);
    self.timeLabel.frame = CGRectMake(70, y + 8, b.size.width - 100, 28);
    y += 54;
    self.startSlider.frame = CGRectMake(16, y, b.size.width - 32, 30);
    y += 34;
    self.endSlider.frame = CGRectMake(16, y, b.size.width - 32, 30);
    y += 40;
    self.rotateSlider.frame = CGRectMake(16, y, b.size.width - 32, 30);
}

- (void)buildControls {
    self.playButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.playButton setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
    self.playButton.tintColor = UIColor.whiteColor;
    [self.playButton addTarget:self action:@selector(togglePlay) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.playButton];

    self.timeLabel = [UILabel new];
    self.timeLabel.textColor = UIColor.whiteColor;
    self.timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
    [self.view addSubview:self.timeLabel];

    self.startSlider = [UISlider new];
    self.startSlider.minimumTrackTintColor = [UIColor colorWithRed:0.2 green:0.55 blue:1 alpha:1];
    [self.startSlider addTarget:self action:@selector(trimChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.startSlider];

    self.endSlider = [UISlider new];
    self.endSlider.minimumTrackTintColor = [UIColor colorWithRed:0.2 green:0.55 blue:1 alpha:1];
    [self.endSlider addTarget:self action:@selector(trimChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.endSlider];

    self.rotateSlider = [UISlider new];
    self.rotateSlider.minimumValue = 0;
    self.rotateSlider.maximumValue = 3;
    self.rotateSlider.minimumTrackTintColor = [UIColor colorWithRed:1 green:0.6 blue:0.2 alpha:1];
    [self.rotateSlider addTarget:self action:@selector(rotateChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.rotateSlider];

    // 播放头跟随
    __weak typeof(self) ws = self;
    self.timeObserver = [self.player addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(0.2, 600)
                                                                   queue:dispatch_get_main_queue()
                                                              usingBlock:^(CMTime t) {
        typeof(self) ss = ws; if (!ss) return;
        double cur = CMTimeGetSeconds(t);
        if (cur >= ss.endAt - 0.05) {
            [ss.player pause];
            [ss.player seekToTime:CMTimeMakeWithSeconds(ss.startAt, 600)];
            [ss updatePlayIcon];
        }
        [ss updateTimeLabel];
    }];
}

- (void)togglePlay {
    if (self.player.rate > 0.05) { [self.player pause]; }
    else {
        [self.player seekToTime:CMTimeMakeWithSeconds(self.startAt, 600)];
        [self.player play];
    }
    [self updatePlayIcon];
}

- (void)updatePlayIcon {
    NSString *name = self.player.rate > 0.05 ? @"pause.fill" : @"play.fill";
    [self.playButton setImage:[UIImage systemImageNamed:name] forState:UIControlStateNormal];
}

- (void)updateTimeLabel {
    double cur = self.player.rate > 0.05 ? CMTimeGetSeconds(self.player.currentTime) : self.startAt;
    self.timeLabel.text = [NSString stringWithFormat:@"%.1fs / 区间 %.1f–%.1fs（总 %.1fs）",
                           cur, self.startAt, self.endAt, self.duration];
}

- (void)trimChanged:(UISlider *)s {
    if (s == self.startSlider) {
        if (s.value > self.endAt - 0.2) s.value = MAX(0, self.endAt - 0.2);
        self.startAt = s.value;
    } else {
        if (s.value < self.startAt + 0.2) s.value = MIN(self.duration, self.startAt + 0.2);
        self.endAt = s.value;
    }
    [self.player seekToTime:CMTimeMakeWithSeconds(s == self.startSlider ? self.startAt : self.endAt, 600)];
    [self updateTimeLabel];
}

- (void)rotateChanged:(UISlider *)s {
    self.rotation = round(s.value) * 90;
    [UIView animateWithDuration:0.2 animations:^{
        self.playerLayer.transform = CATransform3DMakeRotation(self.rotation / 180.0 * M_PI, 0, 0, 1);
    }];
}

#pragma mark - 导出

- (void)exportVideo {
    if (self.duration <= 0) { [MTAlertCenter showWithTitle:@"还没准备好" message:@"视频还没读完元数据，稍等一下再导出。"]; return; }
    [self.player pause];

    AVMutableComposition *comp = [AVMutableComposition composition];
    NSError *e = nil;
    NSArray *tracks = [self.asset tracksWithMediaType:AVMediaTypeVideo];
    AVAssetTrack *vTrack = tracks.firstObject;
    NSArray *aTracks = [self.asset tracksWithMediaType:AVMediaTypeAudio];
    AVAssetTrack *aTrack = [aTracks isKindOfClass:[NSArray class]] ? aTracks.firstObject : nil;

    CMTimeRange range = CMTimeRangeMake(CMTimeMakeWithSeconds(self.startAt, 600),
                                        CMTimeMakeWithSeconds(self.endAt - self.startAt, 600));
    if (vTrack) {
        AVMutableCompositionTrack *cv = [comp addMutableTrackWithMediaType:AVMediaTypeVideo
                                                              preferredTrackID:kCMPersistentTrackID_Invalid];
        if (![cv insertTimeRange:range ofTrack:vTrack atTime:kCMTimeZero error:&e]) {
            [MTAlertCenter showWithTitle:@"导出失败" message:e.localizedDescription ?: @"无法写入视频轨"]; return;
        }
    }
    if (aTrack) {
        AVMutableCompositionTrack *ca = [comp addMutableTrackWithMediaType:AVMediaTypeAudio
                                                              preferredTrackID:kCMPersistentTrackID_Invalid];
        [ca insertTimeRange:range ofTrack:aTrack atTime:kCMTimeZero error:NULL];
    }

    AVMutableVideoComposition *vc = [AVMutableVideoComposition videoComposition];
    vc.frameDuration = CMTimeMake(1, 30);
    vc.renderSize = [self renderSizeForTrack:vTrack];
    AVMutableVideoCompositionInstruction *ins = [AVMutableVideoCompositionInstruction videoCompositionInstruction];
    ins.timeRange = CMTimeRangeMake(kCMTimeZero, comp.duration);
    AVMutableVideoCompositionLayerInstruction *li =
        [AVMutableVideoCompositionLayerInstruction videoCompositionLayerInstructionWithAssetTrack:comp.tracks.firstObject];
    CGFloat deg = fmod(self.rotation, 360.0);
    if (deg != 0 && vTrack) {
        CGAffineTransform t = [self transformForRotation:deg size:vc.renderSize];
        [li setTransform:t atTime:kCMTimeZero];
    }
    ins.layerInstructions = @[li];
    vc.instructions = @[ins];

    NSString *out = [self outputPath];
    [[NSFileManager defaultManager] removeItemAtPath:out error:NULL];
    AVAssetExportSession *sess = [AVAssetExportSession exportSessionWithAsset:comp presetName:AVAssetExportPresetHighestQuality];
    sess.outputURL = [NSURL fileURLWithPath:out];
    sess.outputFileType = AVFileTypeMPEG4;
    sess.videoComposition = vc;
    sess.shouldOptimizeForNetworkUse = YES;

    [[MTProgressHUD shared] showWithTitle:@"导出中"];
    __weak typeof(self) ws = self;
    [sess exportAsynchronouslyWithCompletionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [[MTProgressHUD shared] hide];
            typeof(self) ss = ws; if (!ss) return;
            if (sess.status == AVAssetExportSessionStatusCompleted) {
                [MTAlertCenter showWithTitle:@"导出完成"
                                      message:[NSString stringWithFormat:@"已保存到：\n%@", out]];
                [ss.navigationController popViewControllerAnimated:YES];
            } else {
                [MTAlertCenter showWithTitle:@"导出失败" message:sess.error.localizedDescription ?: @"导出会话失败"];
            }
        });
    }];
}

- (CGSize)renderSizeForTrack:(AVAssetTrack *)t {
    CGSize s = t ? t.naturalSize : CGSizeMake(720, 1280);
    if (!isfinite(s.width) || !isfinite(s.height) || s.width < 2 || s.height < 2) s = CGSizeMake(720, 1280);
    if (fmod(self.rotation, 180.0) != 0) return CGSizeMake(s.height, s.width);
    return s;
}

- (CGAffineTransform)transformForRotation:(CGFloat)deg size:(CGSize)size {
    if (deg == 90) return CGAffineTransformMakeTranslation(size.width, 0);
    if (deg == 180) return CGAffineTransformMakeTranslation(size.width, size.height);
    if (deg == 270) return CGAffineTransformMakeTranslation(0, size.height);
    return CGAffineTransformIdentity;
}

- (NSString *)outputPath {
    NSString *dir = self.path.stringByDeletingLastPathComponent;
    NSString *base = self.path.lastPathComponent.stringByDeletingPathExtension;
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSInteger i = 0; i < 200; i++) {
        NSString *n = i == 0 ? [NSString stringWithFormat:@"%@ 剪辑.mp4", base]
                             : [NSString stringWithFormat:@"%@ 剪辑 %ld.mp4", base, (long)i];
        NSString *p = [dir stringByAppendingPathComponent:n];
        if (![fm fileExistsAtPath:p]) return p;
    }
    return [dir stringByAppendingPathComponent:@"export.mp4"];
}

- (void)close {
    [self.player pause];
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

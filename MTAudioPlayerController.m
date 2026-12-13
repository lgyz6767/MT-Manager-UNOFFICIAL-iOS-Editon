#import "MTAudioPlayerController.h"
#import "MTTheme.h"
#import "MTAlertCenter.h"
#import <AVFoundation/AVFoundation.h>
#import "MTiPadCompat.h"

@interface MTAudioPlayerController () <AVAudioPlayerDelegate>
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) AVAudioPlayer *player;
@property (nonatomic, strong) NSArray<NSString *> *playlist;
@property (nonatomic, assign) NSInteger index;
@property (nonatomic, assign) NSInteger loopMode;   // 0 随机 / 1 单次 / 2 列表
@property (nonatomic, strong) UIButton *playBtn;
@property (nonatomic, strong) UIButton *loopBtn;
@property (nonatomic, strong) UISlider *progress;
@property (nonatomic, strong) UILabel *curLabel;
@property (nonatomic, strong) UILabel *durLabel;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) UILabel *modeTip;
@property (nonatomic, weak) UIView *card;
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) CAGradientLayer *coverGradient;
@end

@implementation MTAudioPlayerController

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) { _path = [path copy]; _loopMode = 2; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    [self buildPlaylist];
    [self buildCard];
    [self loadTrackAtIndex:_index autoplay:YES];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)];
    [self.view addGestureRecognizer:tap];
    _card.userInteractionEnabled = YES;
    [_card addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:nil action:nil]];   // 吃掉点击
    MTAutoresizeForResize(self.view, YES);
}


#pragma mark - 音频标签（ID3 / AVAsset）

static NSString *MTDecodeTag(const uint8_t *p, NSUInteger len) {
    if (len == 0) return nil;
    uint8_t enc = p[0];
    p++; len--;
    NSString *r = nil;
    switch (enc) {
        case 0: r = [[NSString alloc] initWithBytes:p length:len encoding:NSISOLatin1StringEncoding]; break;
        case 1: r = [[NSString alloc] initWithBytes:p length:len encoding:NSUTF16StringEncoding]; break;
        case 2: r = [[NSString alloc] initWithBytes:p length:len encoding:NSUTF16BigEndianStringEncoding]; break;
        default: r = [[NSString alloc] initWithBytes:p length:len encoding:NSUTF8StringEncoding]; break;
    }
    return [r stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSDictionary *MTReadID3Tags(NSData *d) {
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    if (!d || d.length < 10) return r;
    const uint8_t *b = d.bytes;
    NSUInteger n = d.length;
    if (b[0] != 'I' || b[1] != 'D' || b[2] != '3') return r;
    NSInteger ver = b[3];
    NSUInteger size = ((NSUInteger)(b[6] & 0x7f) << 21) | ((NSUInteger)(b[7] & 0x7f) << 14) |
                     ((NSUInteger)(b[8] & 0x7f) << 7) | (NSUInteger)(b[9] & 0x7f);
    NSUInteger p = 10, end = MIN(n, 10 + size);
    while (p < end) {
        if (ver >= 3) {
            if (p + 10 > end) break;
            NSString *fid = [[NSString alloc] initWithBytes:b + p length:4 encoding:NSUTF8StringEncoding];
            NSUInteger flen;
            if (ver == 4) flen = ((NSUInteger)(b[p+4] & 0x7f) << 21) | ((NSUInteger)(b[p+5] & 0x7f) << 14) |
                                 ((NSUInteger)(b[p+6] & 0x7f) << 7) | (NSUInteger)(b[p+7] & 0x7f);
            else flen = ((NSUInteger)b[p+4] << 24) | ((NSUInteger)b[p+5] << 16) | ((NSUInteger)b[p+6] << 8) | (NSUInteger)b[p+7];
            if (flen == 0 || p + 10 + flen > end) break;
            NSString *val = MTDecodeTag(b + p + 10, flen);
            if ([fid isEqualToString:@"TIT2"]) r[@"title"] = val ?: @"";
            if ([fid isEqualToString:@"TPE1"]) r[@"artist"] = val ?: @"";
            if ([fid isEqualToString:@"TALB"]) r[@"album"] = val ?: @"";
            p += 10 + flen;
        } else {
            if (p + 6 > end) break;
            NSString *fid = [[NSString alloc] initWithBytes:b + p length:3 encoding:NSUTF8StringEncoding];
            NSUInteger flen = ((NSUInteger)b[p+3] << 16) | ((NSUInteger)b[p+4] << 8) | (NSUInteger)b[p+5];
            if (flen == 0 || p + 6 + flen > end) break;
            NSString *val = MTDecodeTag(b + p + 6, flen);
            if ([fid isEqualToString:@"TT2"]) r[@"title"] = val ?: @"";
            if ([fid isEqualToString:@"TP1"]) r[@"artist"] = val ?: @"";
            p += 6 + flen;
        }
    }
    return r;
}

static UIImage *MTReadID3Artwork(NSData *d) {
    if (!d || d.length < 10) return nil;
    const uint8_t *b = d.bytes;
    NSUInteger n = d.length;
    if (b[0] != 'I' || b[1] != 'D' || b[2] != '3') return nil;
    NSInteger ver = b[3];
    NSUInteger size = ((NSUInteger)(b[6] & 0x7f) << 21) | ((NSUInteger)(b[7] & 0x7f) << 14) |
                     ((NSUInteger)(b[8] & 0x7f) << 7) | (NSUInteger)(b[9] & 0x7f);
    NSUInteger p = 10, end = MIN(n, 10 + size);
    while (p < end) {
        if (ver < 3) break;
        if (p + 10 > end) break;
        NSString *fid = [[NSString alloc] initWithBytes:b + p length:4 encoding:NSUTF8StringEncoding];
        NSUInteger flen;
        if (ver == 4) flen = ((NSUInteger)(b[p+4] & 0x7f) << 21) | ((NSUInteger)(b[p+5] & 0x7f) << 14) |
                             ((NSUInteger)(b[p+6] & 0x7f) << 7) | (NSUInteger)(b[p+7] & 0x7f);
        else flen = ((NSUInteger)b[p+4] << 24) | ((NSUInteger)b[p+5] << 16) | ((NSUInteger)b[p+6] << 8) | (NSUInteger)b[p+7];
        if (flen == 0 || p + 10 + flen > end) break;
        if ([fid isEqualToString:@"APIC"]) {
            NSUInteger q = p + 10, fe = p + 10 + flen;
            q++;                                   // 文本编码
            while (q < fe && b[q] != 0) q++;       // MIME
            q++;
            q++;                                   // 图片类型
            while (q < fe && b[q] != 0) q++;       // 描述
            q++;
            if (q < fe) {
                NSData *img = [NSData dataWithBytes:b + q length:fe - q];
                UIImage *u = [UIImage imageWithData:img];
                if (u) return u;
            }
        }
        p += 10 + flen;
    }
    return nil;
}

static NSDictionary *MTReadMediaTags(NSString *path) {
    NSMutableDictionary *tags = [NSMutableDictionary dictionary];
    NSData *d = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];
    if (!d) return tags;
    [tags addEntriesFromDictionary:MTReadID3Tags(d)];
    UIImage *art = MTReadID3Artwork(d);
    if (art) tags[@"artwork"] = art;
    // ID3v1（文件尾部 128 字节 TAG 段）
    if (![tags[@"title"] length] || ![tags[@"artist"] length]) {
        if (d.length >= 128) {
            const uint8_t *b = d.bytes;
            const uint8_t *tail = b + d.length - 128;
            if (tail[0] == 'T' && tail[1] == 'A' && tail[2] == 'G') {
                if (![tags[@"title"] length]) {
                    NSString *t = [[NSString alloc] initWithBytes:tail + 3 length:30 encoding:NSISOLatin1StringEncoding];
                    tags[@"title"] = [t stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
                }
                if (![tags[@"artist"] length]) {
                    NSString *a = [[NSString alloc] initWithBytes:tail + 33 length:30 encoding:NSISOLatin1StringEncoding];
                    tags[@"artist"] = [a stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
                }
            }
        }
    }
    // m4a / mp4 等：交给 AVAsset 读 commonMetadata
    if (![tags[@"title"] length] || ![tags[@"artist"] length]) {
        NSString *ext = path.pathExtension.lowercaseString;
        if ([ext isEqualToString:@"m4a"] || [ext isEqualToString:@"mp4"] || [ext isEqualToString:@"aac"]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
            for (AVMetadataItem *it in asset.commonMetadata) {
                if ([it.commonKey isEqualToString:AVMetadataCommonKeyTitle] && ![tags[@"title"] length]) tags[@"title"] = it.stringValue ?: @"";
                if ([it.commonKey isEqualToString:AVMetadataCommonKeyArtist] && ![tags[@"artist"] length]) tags[@"artist"] = it.stringValue ?: @"";
            }
#pragma clang diagnostic pop
        }
    }
    return tags;
}

- (void)buildPlaylist {
    NSString *dir = _path.stringByDeletingLastPathComponent;
    NSArray *exts = @[@"mp3", @"m4a", @"aac", @"wav", @"flac", @"ogg", @"opus"];
    NSMutableArray *list = [NSMutableArray array];
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL]) {
        if ([exts containsObject:f.pathExtension.lowercaseString]) [list addObject:[dir stringByAppendingPathComponent:f]];
    }
    [list sortUsingSelector:@selector(localizedStandardCompare:)];
    if (![list containsObject:_path]) [list insertObject:_path atIndex:0];
    _playlist = list;
    _index = [list indexOfObject:_path];
    if (_index == NSNotFound) _index = 0;
}

- (void)buildCard {
    CGFloat w = self.view.bounds.size.width;
    CGFloat cw = MIN(w - 36, 420);
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, cw, 0)];
    card.backgroundColor = [MTTheme isGlass] ? [UIColor colorWithWhite:0.16 alpha:0.98] : [MTTheme panel];
    card.layer.cornerRadius = 6;
    card.clipsToBounds = YES;
    _card = card;

    CGFloat y = 22;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(12, y, cw - 24, 34)];
    title.textAlignment = NSTextAlignmentCenter;
    title.font = [UIFont systemFontOfSize:24 weight:UIFontWeightRegular];
    title.textColor = [MTTheme text];
    title.tag = 1001;
    title.adjustsFontSizeToFitWidth = YES;
    title.minimumScaleFactor = 0.6;
    [card addSubview:title];
    y += 38;

    UILabel *artist = [[UILabel alloc] initWithFrame:CGRectMake(12, y, cw - 24, 20)];
    artist.text = @"unknown";
    artist.textAlignment = NSTextAlignmentCenter;
    artist.font = [UIFont systemFontOfSize:14];
    artist.textColor = [MTTheme textDim];
    artist.tag = 1004;
    [card addSubview:artist];
    y += 26;

    CGFloat d = MIN(cw - 60, 280);
    UIView *coverWrap = [[UIView alloc] initWithFrame:CGRectMake((cw - d) / 2, y, d, d)];
    coverWrap.layer.cornerRadius = d / 2;
    coverWrap.clipsToBounds = YES;
    coverWrap.backgroundColor = [UIColor blackColor];
    coverWrap.tag = 1002;
    [card addSubview:coverWrap];

    // 无封面时：旋转的彩色渐变底 + 音符
    UIView *spin = [[UIView alloc] initWithFrame:coverWrap.bounds];
    spin.tag = 1007;
    spin.userInteractionEnabled = NO;
    [coverWrap addSubview:spin];

    CAGradientLayer *g = [CAGradientLayer layer];
    g.frame = CGRectMake(-d * 0.3, -d * 0.3, d * 1.6, d * 1.6);
    g.colors = @[(id)[UIColor colorWithRed:0.54 green:0.90 blue:0.79 alpha:1.0].CGColor,
                 (id)[UIColor colorWithRed:0.74 green:0.89 blue:0.64 alpha:1.0].CGColor,
                 (id)[UIColor colorWithRed:0.80 green:0.72 blue:0.92 alpha:1.0].CGColor,
                 (id)[UIColor colorWithRed:0.90 green:0.86 blue:0.55 alpha:1.0].CGColor,
                 (id)[UIColor colorWithRed:0.60 green:0.85 blue:0.90 alpha:1.0].CGColor,
                 (id)[UIColor colorWithRed:0.54 green:0.90 blue:0.79 alpha:1.0].CGColor];
    g.startPoint = CGPointMake(0.1, 0.05);
    g.endPoint = CGPointMake(0.95, 0.95);
    [spin.layer addSublayer:g];
    self.coverGradient = g;

    CABasicAnimation *rot = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    rot.fromValue = @(0.0);
    rot.toValue = @(M_PI * 2.0);
    rot.duration = 18.0;
    rot.repeatCount = HUGE_VALF;
    rot.removedOnCompletion = NO;
    [g addAnimation:rot forKey:@"mtSpin"];

    UIImageView *art = [[UIImageView alloc] initWithFrame:coverWrap.bounds];
    art.tag = 1006;
    art.contentMode = UIViewContentModeScaleAspectFill;
    art.hidden = YES;
    [coverWrap addSubview:art];

    UIImage *noteImg = [UIImage imageNamed:@"mt_note"];
    if (noteImg) {
        noteImg = [noteImg imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    } else {
        noteImg = [self noteImageWithSize:CGSizeMake(d * 0.52, d * 0.46)];
    }
    UIImageView *note = [[UIImageView alloc] initWithImage:noteImg];
    note.tintColor = [[UIColor blackColor] colorWithAlphaComponent:0.24];
    note.tag = 1005;
    note.frame = CGRectMake((d - d * 0.46) / 2.0, (d - d * 0.46) / 2.0 + d * 0.03, d * 0.46, d * 0.46);
    note.contentMode = UIViewContentModeScaleAspectFit;
    [coverWrap addSubview:note];
    y += d + 22;

    _progress = [[UISlider alloc] initWithFrame:CGRectMake(26, y, cw - 52, 24)];
    _progress.minimumTrackTintColor = [UIColor colorWithRed:0.13 green:0.52 blue:1 alpha:1];
    _progress.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.25];
    [_progress setThumbImage:[self thumbImage] forState:UIControlStateNormal];
    [_progress addTarget:self action:@selector(seekChanged:) forControlEvents:UIControlEventValueChanged];
    _progress.tag = 1003;
    [card addSubview:_progress];
    y += 30;

    _curLabel = [[UILabel alloc] initWithFrame:CGRectMake(26, y, 60, 18)];
    _curLabel.text = @"0:00";
    _curLabel.font = [UIFont systemFontOfSize:13];
    _curLabel.textColor = [MTTheme text];
    [card addSubview:_curLabel];

    _durLabel = [[UILabel alloc] initWithFrame:CGRectMake(cw - 26 - 70, y, 70, 18)];
    _durLabel.text = @"0:00";
    _durLabel.font = [UIFont systemFontOfSize:13];
    _durLabel.textColor = [MTTheme text];
    _durLabel.textAlignment = NSTextAlignmentRight;
    [card addSubview:_durLabel];
    y += 34;

    UIView *buttons = [[UIView alloc] initWithFrame:CGRectMake(0, y, cw, 62)];
    CGFloat bw = cw / 5.0;
    NSArray *icons = @[@"shuffle", @"backward.end.fill", @"play.fill", @"forward.end.fill", @"list.bullet"];
    for (NSInteger i = 0; i < 5; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(i * bw, 0, bw, 62);
        [b setImage:[UIImage systemImageNamed:icons[i]] forState:UIControlStateNormal];
        b.tintColor = [MTTheme text];
        b.imageView.contentMode = UIViewContentModeScaleAspectFit;
        b.tag = 200 + i;
        [b addTarget:self action:@selector(buttonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [buttons addSubview:b];
        if (i == 0) _loopBtn = b;
        if (i == 2) _playBtn = b;
    }
    [card addSubview:buttons];
    y += 66;

    card.frame = CGRectMake(0, 0, cw, y);
    card.center = CGPointMake(w / 2, self.view.bounds.size.height / 2);
    [self.view addSubview:card];
    [self updateLoopIcon];
}

- (UIImage *)noteImageWithSize:(CGSize)sz {
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:sz];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        UIColor *c = [[UIColor blackColor] colorWithAlphaComponent:0.22];
        [c setFill];
        CGFloat w = sz.width, h = sz.height;
        // 两个符头
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(w * 0.02, h * 0.74, w * 0.30, h * 0.24)] fill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(w * 0.56, h * 0.64, w * 0.30, h * 0.24)] fill];
        // 符干
        [[UIBezierPath bezierPathWithRect:CGRectMake(w * 0.27, h * 0.10, w * 0.055, h * 0.80)] fill];
        [[UIBezierPath bezierPathWithRect:CGRectMake(w * 0.81, h * 0.00, w * 0.055, h * 0.80)] fill];
        // 顶梁
        UIBezierPath *beam = [UIBezierPath bezierPath];
        [beam moveToPoint:CGPointMake(w * 0.27, h * 0.10)];
        [beam addLineToPoint:CGPointMake(w * 0.865, h * 0.00)];
        [beam addLineToPoint:CGPointMake(w * 0.865, h * 0.16)];
        [beam addLineToPoint:CGPointMake(w * 0.27, h * 0.26)];
        [beam closePath];
        [beam fill];
    }];
}

- (UIImage *)thumbImage {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(16, 16), NO, 0);
    [[UIColor colorWithRed:0.13 green:0.52 blue:1 alpha:1] setFill];
    UIBezierPath *p = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, 16, 16)];
    [p fill];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

- (void)loadTrackAtIndex:(NSInteger)idx autoplay:(BOOL)play {
    if (_playlist.count == 0) return;
    _index = ((idx % (NSInteger)_playlist.count) + _playlist.count) % _playlist.count;
    NSString *p = _playlist[_index];
    NSError *err = nil;
    _player = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:p] error:&err];
    if (!_player) {
        [MTAlertCenter showWithTitle:@"无法播放" message:err.localizedDescription ?: @"文件损坏或格式不支持"];
        return;
    }
    _player.delegate = self;
    [_player prepareToPlay];
    if (play) [_player play];

    NSDictionary *tags = MTReadMediaTags(p);
    NSString *mtTitle = [tags[@"title"] length] ? tags[@"title"] : p.lastPathComponent.stringByDeletingPathExtension;
    NSString *mtArtist = [tags[@"artist"] length] ? tags[@"artist"] : @"unknown";
    UILabel *t = (UILabel *)[_card viewWithTag:1001];
    t.text = mtTitle;
    ((UILabel *)[_card viewWithTag:1004]).text = mtArtist;
    _progress.maximumValue = MAX(0.1, _player.duration);
    _progress.value = 0;
    _curLabel.text = @"0:00";
    _durLabel.text = [self timeText:_player.duration];
    [_playBtn setImage:[UIImage systemImageNamed:play ? @"pause.fill" : @"play.fill"] forState:UIControlStateNormal];

    UIImage *artwork = tags[@"artwork"];
    UIImageView *artView = (UIImageView *)[_card viewWithTag:1006];
    UIView *spin = [_card viewWithTag:1007];
    UIImageView *noteView = (UIImageView *)[_card viewWithTag:1005];
    artView.image = artwork;
    artView.hidden = (artwork == nil);
    spin.hidden = (artwork != nil);
    noteView.hidden = (artwork != nil);
    self.coverGradient.speed = play ? 1.0 : 0.0;

    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [self updateLoopIcon];
}

- (NSString *)timeText:(double)s {
    if (s <= 0 || !isfinite(s)) return @"0:00";
    NSInteger total = (NSInteger)s;
    if (total >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", total / 3600, (total / 60) % 60, total % 60];
    return [NSString stringWithFormat:@"%ld:%02ld", total / 60, total % 60];
}

- (void)tick {
    if (!_player.playing) return;
    _progress.value = _player.currentTime;
    _curLabel.text = [self timeText:_player.currentTime];
}

- (void)seekChanged:(UISlider *)sl {
    _player.currentTime = sl.value;
    _curLabel.text = [self timeText:sl.value];
}

- (void)buttonTapped:(UIButton *)b {
    NSInteger i = b.tag - 200;
    if (i == 0) { [self cycleLoopMode]; return; }
    if (i == 1) { [self playNext:-1]; return; }
    if (i == 2) { [self togglePlay]; return; }
    if (i == 3) { [self playNext:+1]; return; }
    if (i == 4) { [self showPlaylist]; return; }
}

- (void)togglePlay {
    if (_player.playing) {
        [_player pause];
        self.coverGradient.speed = 0.0;
        [_playBtn setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
    } else {
        [_player play];
        self.coverGradient.speed = 1.0;
        [_playBtn setImage:[UIImage systemImageNamed:@"pause.fill"] forState:UIControlStateNormal];
    }
}

- (void)playNext:(NSInteger)delta {
    NSInteger next;
    if (_loopMode == 0) {   // 随机
        if (_playlist.count <= 1) return;
        do { next = arc4random_uniform((uint32_t)_playlist.count); } while (next == _index);
    } else {
        next = _index + delta;
        if (next < 0) next = (NSInteger)_playlist.count - 1;
        if (next >= (NSInteger)_playlist.count) next = 0;
    }
    [self loadTrackAtIndex:next autoplay:YES];
}

- (void)cycleLoopMode {
    _loopMode = (_loopMode + 1) % 3;
    [self updateLoopIcon];
    [self showModeTip];
}

- (void)updateLoopIcon {
    NSString *icon = _loopMode == 0 ? @"shuffle" : (_loopMode == 1 ? @"repeat.1" : @"repeat");
    [_loopBtn setImage:[UIImage systemImageNamed:icon] forState:UIControlStateNormal];
    _loopBtn.tintColor = (_loopMode == 2) ? [MTTheme text] : [MTTheme text];
}

- (void)showModeTip {
    NSString *text = _loopMode == 0 ? @"随机播放" : (_loopMode == 1 ? @"单次播放" : @"列表循环");
    if (_modeTip) [_modeTip removeFromSuperview];
    UILabel *tip = [[UILabel alloc] initWithFrame:CGRectZero];
    tip.text = text;
    tip.font = [UIFont systemFontOfSize:15];
    tip.textColor = [UIColor blackColor];
    tip.backgroundColor = [UIColor whiteColor];
    tip.textAlignment = NSTextAlignmentCenter;
    tip.layer.cornerRadius = 2;
    tip.clipsToBounds = YES;
    CGSize sz = [tip sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    CGFloat tw = sz.width + 40, th = 34;
    tip.frame = CGRectMake((_card.bounds.size.width - tw) / 2,
                           CGRectGetMinY(_progress.frame) - 16,
                           tw, th);
    [_card addSubview:tip];
    _modeTip = tip;
    tip.alpha = 1;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.3 animations:^{ tip.alpha = 0; } completion:^(BOOL fin) {
            [tip removeFromSuperview];
            if (self->_modeTip == tip) self->_modeTip = nil;
        }];
    });
}

- (void)showPlaylist {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"播放列表" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i = 0; i < (NSInteger)_playlist.count; i++) {
        NSString *name = _playlist[i].lastPathComponent;
        NSString *mark = (i == _index) ? @"  ▶" : @"";
        [ac addAction:[UIAlertAction actionWithTitle:[name stringByAppendingString:mark] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self loadTrackAtIndex:i autoplay:YES];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = self.view;
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - AVAudioPlayerDelegate

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    if (_loopMode == 1) {
        [_player setCurrentTime:0];
        [_player play];
        return;
    }
    [self playNext:+1];
}

#pragma mark - 关闭

- (void)close {
    [_timer invalidate];
    [_player stop];
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

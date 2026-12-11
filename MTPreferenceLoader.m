#import "MTPreferenceLoader.h"
#import "MTTheme.h"
#import "MTJBPath.h"
#import <CoreFoundation/CoreFoundation.h>

static NSArray<NSString *> *MTPLPreferenceDirs(void) {
    return @[ @"/var/jb/Library/PreferenceLoader/Preferences",
              @"/Library/PreferenceLoader/Preferences" ];
}
static NSArray<NSString *> *MTPLBundleDirs(void) {
    return @[ @"/var/jb/Library/PreferenceBundles",
              @"/Library/PreferenceBundles" ];
}

static NSString *MTPLLabelForBundle(NSString *bundle, NSDictionary *entry) {
    NSString *l = entry[@"label"];
    if (l.length) return l;
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
        [bundle stringByAppendingPathComponent:@"Info.plist"]];
    NSString *dn = info[@"CFBundleDisplayName"];
    if (!dn.length) dn = info[@"CFBundleName"];
    if (dn.length) return dn;
    return [bundle.lastPathComponent stringByDeletingPathExtension];
}

static NSString *MTPLDomainForBundle(NSString *bundle, NSDictionary *entry) {
    NSString *d = entry[@"defaults"];
    if (d.length) return d;
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
        [bundle stringByAppendingPathComponent:@"Info.plist"]];
    NSString *bid = info[@"CFBundleIdentifier"];
    if (bid.length) return bid;
    NSString *s = [bundle.lastPathComponent stringByDeletingPathExtension];
    return s.length ? s : @"com.apple.Preferences";
}

static NSString *MTPLResolveBundlePath(NSString *name) {
    if (!name.length) return nil;
    if ([name hasSuffix:@".bundle"] && [[NSFileManager defaultManager] fileExistsAtPath:name]) return name;
    for (NSString *dir in MTPLBundleDirs()) {
        NSString *p = [dir stringByAppendingPathComponent:[name hasSuffix:@".bundle"] ? name : [name stringByAppendingString:@".bundle"]];
        if ([[NSFileManager defaultManager] fileExistsAtPath:p]) return p;
        p = [dir stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] fileExistsAtPath:p]) return p;
    }
    return nil;
}

static NSString *MTPLStr(id v) {
    if ([v isKindOfClass:[NSString class]]) return v;
    if ([v isKindOfClass:[NSNumber class]]) return [v stringValue];
    return nil;
}

// 把 PreferenceLoader 的 spec 转成统一的行描述
static NSArray<NSDictionary *> *MTPLNormalizeSpecifiers(NSArray *specs) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *s in specs) {
        if (![s isKindOfClass:[NSDictionary class]]) continue;
        NSString *cls = s[@"cell"] ?: s[@"type"] ?: @"";
        NSString *label = MTPLStr(s[@"label"]) ?: @"";
        NSString *key = MTPLStr(s[@"key"]);
        NSMutableDictionary *r = [NSMutableDictionary dictionary];
        r[@"raw"] = s;
        r[@"label"] = label;
        if (key.length) r[@"key"] = key;

        if ([cls isEqualToString:@"PSGroupSpecifier"] || [cls isEqualToString:@"PSGroup"]) {
            r[@"type"] = @"group";
            r[@"title"] = label;
            NSString *foot = MTPLStr(s[@"footerText"]);
            if (foot.length) r[@"footer"] = foot;
        } else if ([cls isEqualToString:@"PSSwitchSpecifier"] || [cls isEqualToString:@"PSSwitchCell"]) {
            r[@"type"] = @"switch";
            r[@"default"] = s[@"default"] ?: @NO;
        } else if ([cls isEqualToString:@"PSSliderSpecifier"] || [cls isEqualToString:@"PSSliderCell"]) {
            r[@"type"] = @"slider";
            r[@"min"] = s[@"min"] ?: @0;
            r[@"max"] = s[@"max"] ?: @1;
            r[@"default"] = s[@"default"] ?: @0;
        } else if ([cls isEqualToString:@"PSTextFieldSpecifier"] || [cls isEqualToString:@"PSTextFieldCell"]) {
            r[@"type"] = @"text";
            r[@"default"] = MTPLStr(s[@"default"]) ?: @"";
            r[@"placeholder"] = MTPLStr(s[@"placeholder"]) ?: @"";
        } else if ([cls isEqualToString:@"PSTitleValueSpecifier"] || [cls isEqualToString:@"PSTitleValueCell"]) {
            r[@"type"] = @"title";
            r[@"default"] = s[@"default"] ?: @"";
        } else if ([cls isEqualToString:@"PSListSpecifier"] || [cls isEqualToString:@"PSListCell"]
                   || [cls isEqualToString:@"PSMultiValueSpecifier"] || [cls isEqualToString:@"PSLinkListCell"]) {
            r[@"type"] = @"list";
            r[@"values"] = s[@"values"] ?: @[];
            r[@"titles"] = s[@"titles"] ?: @[];
            r[@"default"] = s[@"default"];
        } else if ([cls isEqualToString:@"PSChildPaneSpecifier"] || [cls isEqualToString:@"PSChildPaneCell"]) {
            r[@"type"] = @"child";
            r[@"file"] = MTPLStr(s[@"file"]) ?: MTPLStr(s[@"path"]) ?: @"";
        } else if ([cls isEqualToString:@"PSStaticTextSpecifier"] || [cls isEqualToString:@"PSStaticTextCell"]) {
            r[@"type"] = @"static";
        } else if ([cls isEqualToString:@"PSButtonCell"] || [cls isEqualToString:@"PSButtonSpecifier"]) {
            r[@"type"] = @"button";
        } else {
            r[@"type"] = @"unknown";
        }
        [out addObject:r];
    }
    return out;
}

static NSArray<MTPSection *> *MTPLSectionsFromPlist(NSString *plistPath, NSString *fallbackTitle) {
    NSDictionary *root = [NSDictionary dictionaryWithContentsOfFile:plistPath];
    NSArray *specs = root[@"PreferenceSpecifiers"];
    if (![specs isKindOfClass:[NSArray class]]) return @[];
    NSArray *rows = MTPLNormalizeSpecifiers(specs);
    NSMutableArray *sections = [NSMutableArray array];
    MTPSection *cur = nil;
    NSUInteger idx = 0;
    for (NSDictionary *r in rows) {
        if ([r[@"type"] isEqualToString:@"group"]) {
            if (cur) [sections addObject:cur];
            cur = [MTPSection new];
            cur.title = [r[@"title"] length] ? r[@"title"] : fallbackTitle;
            cur.footer = r[@"footer"];
            cur.rows = @[];
            idx++;
            continue;
        }
        if (!cur) {
            cur = [MTPSection new];
            cur.title = fallbackTitle.length ? fallbackTitle : @"设置";
            cur.rows = @[];
            idx++;
        }
        cur.rows = [cur.rows arrayByAddingObject:r];
    }
    if (cur) [sections addObject:cur];
    // 给每段一个稳定 ident，供侧栏引用
    idx = 0;
    for (MTPSection *s in sections) {
        s.ident = [NSString stringWithFormat:@"g%lu", (unsigned long)idx];
        if (!s.title.length) s.title = [NSString stringWithFormat:@"设置 %lu", (unsigned long)idx + 1];
        idx++;
    }
    return sections;
}

@implementation MTPSection @end
@implementation MTPBundleInfo @end

@implementation MTPreferenceLoader

+ (NSArray<MTPBundleInfo *> *)bundles {
    static NSArray *cached = nil;
    static NSDate *stamp = nil;
    if (cached && stamp && -[stamp timeIntervalSinceNow] < 60) return cached;
    NSMutableArray *list = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSFileManager *fm = [NSFileManager defaultManager];

    // 1) PreferenceLoader 的注册 plist（一般情况下真实入口）
    for (NSString *dir in MTPLPreferenceDirs()) {
        NSArray *names = [fm contentsOfDirectoryAtPath:dir error:NULL];
        for (NSString *n in names) {
            if (![n.pathExtension.lowercaseString isEqualToString:@"plist"]) continue;
            NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:n]];
            NSDictionary *entry = d[@"entry"];
            if (![entry isKindOfClass:[NSDictionary class]]) continue;
            NSString *bp = MTPLResolveBundlePath(MTPLStr(entry[@"bundle"]));
            if (!bp.length || [seen containsObject:bp]) continue;
            [seen addObject:bp];
            NSString *plist = MTPLStr(entry[@"path"]) ?: @"Root.plist";
            MTPBundleInfo *b = [MTPBundleInfo new];
            b.bundleID = bp.lastPathComponent.stringByDeletingPathExtension;
            b.label = MTPLLabelForBundle(bp, entry);
            b.domain = MTPLDomainForBundle(bp, entry);
            b.path = bp;
            b.rootPlist = plist;
            b.source = [dir stringByAppendingPathComponent:n];
            NSString *pp = [bp stringByAppendingPathComponent:plist];
            b.sections = MTPLSectionsFromPlist(pp, b.label);
            if (b.sections.count) [list addObject:b];
        }
    }
    // 2) 没有注册 plist 但装了 bundle 的（模拟器兜底）
    for (NSString *dir in MTPLBundleDirs()) {
        NSArray *names = [fm contentsOfDirectoryAtPath:dir error:NULL];
        for (NSString *n in names) {
            if (![n.pathExtension.lowercaseString isEqualToString:@"bundle"]) continue;
            NSString *bp = [dir stringByAppendingPathComponent:n];
            if ([seen containsObject:bp]) continue;
            if (![fm fileExistsAtPath:[bp stringByAppendingPathComponent:@"Root.plist"]]) continue;
            [seen addObject:bp];
            MTPBundleInfo *b = [MTPBundleInfo new];
            b.bundleID = n.stringByDeletingPathExtension;
            b.label = MTPLLabelForBundle(bp, nil);
            b.domain = MTPLDomainForBundle(bp, nil);
            b.path = bp;
            b.rootPlist = @"Root.plist";
            b.source = dir;
            b.sections = MTPLSectionsFromPlist([bp stringByAppendingPathComponent:@"Root.plist"], b.label);
            if (b.sections.count) [list addObject:b];
        }
    }
    cached = list;
    stamp = [NSDate date];
    return list;
}

+ (NSArray<NSDictionary *> *)sidebarGroups {
    NSMutableArray *groups = [NSMutableArray array];
    NSUInteger remainSections = 10;   // 侧栏别被 tweak 设置撑爆
    for (MTPBundleInfo *b in [self bundles]) {
        if (remainSections == 0) break;
        NSMutableArray *items = [NSMutableArray array];
        for (MTPSection *s in b.sections) {
            if (remainSections == 0) break;
            if (s.rows.count == 0) continue;
            [items addObject:@{@"title": s.title, @"id": s.ident, @"bundle": b.bundleID,
                               @"icon": @"slider.horizontal.3"}];
            remainSections--;
        }
        if (items.count) [groups addObject:@{@"title": b.label ?: b.bundleID, @"items": items}];
    }
    return groups;
}

+ (UIViewController *)pageForBundle:(NSString *)bundleID section:(NSString *)ident {
    for (MTPBundleInfo *b in [self bundles]) {
        if (![b.bundleID isEqualToString:bundleID]) continue;
        return [[MTPreferencePageController alloc] initWithBundle:b section:ident];
    }
    return nil;
}

+ (NSString *)diagnose {
    NSMutableString *s = [NSMutableString string];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *d in MTPLPreferenceDirs()) {
        NSArray *ns = [fm contentsOfDirectoryAtPath:d error:NULL];
        [s appendFormat:@"%@：%@\n", d, ns ? [NSString stringWithFormat:@"%lu 个文件", (unsigned long)ns.count] : @"不存在"];
    }
    for (NSString *d in MTPLBundleDirs()) {
        NSArray *ns = [fm contentsOfDirectoryAtPath:d error:NULL];
        [s appendFormat:@"%@：%@\n", d, ns ? [NSString stringWithFormat:@"%lu 个 bundle", (unsigned long)ns.count] : @"不存在"];
    }
    [s appendFormat:@"已识别：%lu 个偏好 bundle", (unsigned long)[self bundles].count];
    return s;
}

@end

#pragma mark - 页面

@implementation MTPreferencePageController {
    MTPBundleInfo *_bundle;
    MTPSection *_section;
    NSString *_childPlist;
    NSString *_childTitle;
    NSString *_childDomain;
    NSString *_bundlePath;
    UIScrollView *_scroll;
    NSUserDefaults *_defaults;
    NSMutableDictionary<NSNumber *, NSDictionary *> *_rowsByTag;
}

- (instancetype)initWithBundle:(MTPBundleInfo *)info section:(NSString *)ident {
    if ((self = [super init])) {
        _bundle = info;
        for (MTPSection *s in info.sections) if ([s.ident isEqualToString:ident]) _section = s;
        if (!_section) _section = info.sections.firstObject;
        _bundlePath = info.path;
        _childDomain = info.domain;
        _defaults = [[NSUserDefaults alloc] initWithSuiteName:info.domain];
    }
    return self;
}

- (instancetype)initWithBundlePath:(NSString *)bundlePath plist:(NSString *)plist title:(NSString *)title domain:(NSString *)domain {
    if ((self = [super init])) {
        _bundlePath = bundlePath;
        _childPlist = plist;
        _childTitle = title;
        _childDomain = domain;
        _defaults = [[NSUserDefaults alloc] initWithSuiteName:domain];
    }
    return self;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(persist) object:nil];
    [self persist];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _rowsByTag = [NSMutableDictionary dictionary];
    if (_bundle) self.title = _bundle.label;
    else self.title = _childTitle.length ? _childTitle : @"设置";
    self.view.backgroundColor = [MTTheme bg];
    CGFloat w = self.view.bounds.size.width;

    NSArray<MTPSection *> *sections = nil;
    if (_bundle) sections = _section ? @[_section] : @[];
    else sections = MTPLSectionsFromPlist([_bundlePath stringByAppendingPathComponent:_childPlist], _childTitle);

    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];

    CGFloat y = 14;
    if (_bundle) {
        UIView *info = [[UIView alloc] initWithFrame:CGRectMake(12, y, w - 24, 66)];
        info.backgroundColor = [MTTheme cell];
        info.layer.cornerRadius = 10;
        UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(14, 8, w - 52, 18)];
        t.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        t.textColor = [MTTheme textDim];
        t.text = [NSString stringWithFormat:@"PreferenceLoader 模拟 · %@", _bundle.bundleID];
        [info addSubview:t];
        UILabel *d = [[UILabel alloc] initWithFrame:CGRectMake(14, 28, w - 52, 30)];
        d.font = [UIFont systemFontOfSize:11.5];
        d.textColor = [MTTheme textDim];
        d.numberOfLines = 2;
        d.text = [NSString stringWithFormat:@"写入域：%@\n来源：%@", _bundle.domain, _bundle.source.lastPathComponent];
        [info addSubview:d];
        [_scroll addSubview:info];
        y += 78;
    }

    for (MTPSection *s in sections) {
        if (!s.rows.count) continue;
        UILabel *h = [[UILabel alloc] initWithFrame:CGRectMake(18, y, w - 36, 22)];
        h.text = s.title;
        h.font = [UIFont boldSystemFontOfSize:13];
        h.textColor = [MTTheme accent];
        [_scroll addSubview:h];
        y += 26;
        for (NSDictionary *r in s.rows) [self rowView:r y:&y width:w];
        if (s.footer.length) {
            UILabel *f = [[UILabel alloc] initWithFrame:CGRectMake(18, y, w - 36, 34)];
            f.text = s.footer;
            f.font = [UIFont systemFontOfSize:11.5];
            f.textColor = [MTTheme textDim];
            f.numberOfLines = 0;
            [_scroll addSubview:f];
            y += 40;
        }
        y += 8;
    }
    if (!sections.count) {
        UILabel *e = [[UILabel alloc] initWithFrame:CGRectMake(20, y + 20, w - 40, 60)];
        e.text = @"这个 bundle 里没有可识别的 PreferenceSpecifiers。";
        e.textColor = [MTTheme textDim];
        e.numberOfLines = 0;
        [_scroll addSubview:e];
        y += 90;
    }
    _scroll.contentSize = CGSizeMake(w, y + 30);
}

- (UIView *)cardAt:(CGFloat)y width:(CGFloat)w height:(CGFloat)h {
    UIView *c = [[UIView alloc] initWithFrame:CGRectMake(12, y, w - 24, h)];
    c.backgroundColor = [MTTheme cell];
    c.layer.cornerRadius = 10;
    [_scroll addSubview:c];
    return c;
}

- (void)rowView:(NSDictionary *)r y:(CGFloat *)y width:(CGFloat)w {
    NSString *type = r[@"type"];
    NSString *label = r[@"label"] ?: @"";
    NSString *key = r[@"key"];
    CGFloat h = 54;
    if ([type isEqualToString:@"slider"]) h = 74;
    if ([type isEqualToString:@"static"] || [type isEqualToString:@"button"]) h = 44;
    UIView *c = [self cardAt:*y width:w height:h];

    if ([type isEqualToString:@"switch"]) {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, w - 90, h)];
        l.text = label;
        l.font = [UIFont systemFontOfSize:15];
        l.textColor = [MTTheme text];
        [c addSubview:l];
        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(w - 24 - 51 - 12, (h - 31) / 2.0, 51, 31)];
        sw.onTintColor = [MTTheme accent];
        id val = [self valueForKey:key fallback:r[@"default"]];
        sw.on = [val respondsToSelector:@selector(boolValue)] ? [val boolValue] : NO;
        [self bind:sw row:r];
        [c addSubview:sw];
    } else if ([type isEqualToString:@"slider"]) {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(14, 12, w - 110, 20)];
        l.text = label;
        l.font = [UIFont systemFontOfSize:15];
        l.textColor = [MTTheme text];
        [c addSubview:l];
        UILabel *v = [[UILabel alloc] initWithFrame:CGRectMake(w - 24 - 80, 12, 68, 20)];
        v.textAlignment = NSTextAlignmentRight;
        v.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
        v.textColor = [MTTheme textDim];
        v.tag = 9001;
        [c addSubview:v];
        UISlider *s = [[UISlider alloc] initWithFrame:CGRectMake(14, 40, w - 48, 30)];
        s.minimumValue = [r[@"min"] floatValue];
        s.maximumValue = [r[@"max"] floatValue];
        float fallback = [r[@"default"] floatValue];
        s.value = key.length ? [_defaults floatForKey:key] : fallback;
        if (s.value == 0 && fallback != 0) s.value = fallback;
        v.text = [NSString stringWithFormat:@"%.2f", s.value];
        s.tag = 9001;
        s.continuous = YES;
        [self bind:s row:r];
        [c addSubview:s];
    } else if ([type isEqualToString:@"text"]) {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, 120, h)];
        l.text = label;
        l.font = [UIFont systemFontOfSize:15];
        l.textColor = [MTTheme text];
        [c addSubview:l];
        UITextField *t = [[UITextField alloc] initWithFrame:CGRectMake(136, 0, w - 24 - 136 - 14, h)];
        t.font = [UIFont systemFontOfSize:15];
        t.textColor = [MTTheme textDim];
        t.textAlignment = NSTextAlignmentRight;
        t.placeholder = r[@"placeholder"];
        NSString *cur = key.length ? [_defaults stringForKey:key] : nil;
        t.text = cur.length ? cur : (r[@"default"] ?: @"");
        [self bind:t row:r];
        [c addSubview:t];
    } else if ([type isEqualToString:@"list"] || [type isEqualToString:@"child"]) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = c.bounds;
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, w - 100, h)];
        l.text = label;
        l.font = [UIFont systemFontOfSize:15];
        l.textColor = [MTTheme text];
        l.userInteractionEnabled = NO;
        [c addSubview:l];
        UILabel *v = [[UILabel alloc] initWithFrame:CGRectMake(w - 24 - 90, 0, 70, h)];
        v.textAlignment = NSTextAlignmentRight;
        v.font = [UIFont systemFontOfSize:13.5];
        v.textColor = [MTTheme textDim];
        v.userInteractionEnabled = NO;
        if ([type isEqualToString:@"list"]) v.text = [self titleForValue:[self valueForKey:key fallback:r[@"default"]] row:r];
        [c addSubview:v];
        UIImageView *ch = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
        ch.frame = CGRectMake(w - 24 - 20, (h - 16) / 2.0, 10, 16);
        ch.tintColor = [MTTheme textDim];
        ch.userInteractionEnabled = NO;
        [c addSubview:ch];
        [self bind:b row:r];
        [c addSubview:b];
    } else if ([type isEqualToString:@"button"]) {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, w - 80, h)];
        l.text = label.length ? label : @"执行";
        l.textAlignment = NSTextAlignmentCenter;
        l.font = [UIFont systemFontOfSize:15];
        l.textColor = [MTTheme accent];
        l.userInteractionEnabled = NO;
        [c addSubview:l];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = c.bounds;
        [self bind:b row:r];
        [c addSubview:b];
    } else if ([type isEqualToString:@"title"] || [type isEqualToString:@"unknown"] || [type isEqualToString:@"static"]) {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, (w - 24) / 2.0, h)];
        l.text = label;
        l.font = [UIFont systemFontOfSize:15];
        l.textColor = [MTTheme text];
        l.numberOfLines = 2;
        [c addSubview:l];
        UILabel *v = [[UILabel alloc] initWithFrame:CGRectMake((w - 24) / 2.0 + 8, 0, (w - 24) / 2.0 - 20, h)];
        v.textAlignment = NSTextAlignmentRight;
        v.font = [UIFont systemFontOfSize:13.5];
        v.textColor = [MTTheme textDim];
        v.numberOfLines = 2;
        if ([type isEqualToString:@"static"]) v.text = r[@"raw"][@"label"] ?: @"";
        else if ([type isEqualToString:@"unknown"]) v.text = @"暂不支持";
        else v.text = [self valueForKey:key fallback:r[@"default"]] ?: @"";
        [c addSubview:v];
    } else {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, w - 28, h)];
        l.text = label;
        l.textColor = [MTTheme textDim];
        [c addSubview:l];
    }
    *y += h + 6;
}

- (id)valueForKey:(NSString *)key fallback:(id)fallback {
    if (!key.length) return fallback;
    id v = [_defaults objectForKey:key];
    return v ?: fallback;
}

- (NSString *)titleForValue:(id)value row:(NSDictionary *)r {
    NSArray *vals = r[@"values"] ?: @[];
    NSArray *titles = r[@"titles"] ?: @[];
    if (!vals.count) return [value description] ?: @"";
    for (NSUInteger i = 0; i < vals.count; i++) {
        if ([[vals[i] description] isEqualToString:[value description]]) {
            return i < titles.count ? [titles[i] description] : [vals[i] description];
        }
    }
    return [value description] ?: @"";
}

#pragma mark 控件绑定

- (void)bind:(UIControl *)c row:(NSDictionary *)r {
    c.tag = 2000 + _rowsByTag.count;
    _rowsByTag[@(c.tag)] = r;
    SEL sel = NULL;
    if ([c isKindOfClass:[UISwitch class]]) sel = @selector(switchChanged:);
    else if ([c isKindOfClass:[UISlider class]]) sel = @selector(sliderChanged:);
    else if ([c isKindOfClass:[UITextField class]]) sel = @selector(textChanged:);
    else sel = @selector(buttonTapped:);
    [c addTarget:self action:sel forControlEvents:[c isKindOfClass:[UITextField class]] ? UIControlEventEditingDidEnd : UIControlEventTouchUpInside];
    if ([c isKindOfClass:[UISlider class]]) [c addTarget:self action:sel forControlEvents:UIControlEventValueChanged];
}

- (void)writeValue:(id)v forKey:(NSString *)key {
    if (!key.length) return;
    if (v) [_defaults setObject:v forKey:key]; else [_defaults removeObjectForKey:key];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(persist) object:nil];
    [self performSelector:@selector(persist) withObject:nil afterDelay:0.25];
}

- (void)persist {
    [_defaults synchronize];
    NSString *domain = _bundle ? _bundle.domain : _childDomain;
    if (!domain.length) domain = @"com.apple.Preferences";
    NSString *name = [domain stringByAppendingString:@"/prefsChanged"];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)name, NULL, NULL, true);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.apple.preferences.changed"), NULL, NULL, true);
}

- (void)switchChanged:(UISwitch *)s {
    NSDictionary *r = _rowsByTag[@(s.tag)];
    [self writeValue:@(s.on) forKey:r[@"key"]];
}

- (void)sliderChanged:(UISlider *)s {
    NSDictionary *r = _rowsByTag[@(s.tag)];
    UILabel *v = [s.superview viewWithTag:9001];
    if (!v) for (UIView *x in s.superview.subviews) if ([x isKindOfClass:[UILabel class]] && CGRectGetMinY(x.frame) < 30) { v = (UILabel *)x; break; }
    // 值标签
    for (UIView *x in s.superview.subviews) {
        if ([x isKindOfClass:[UILabel class]] && x.tag == 9001) { v = (UILabel *)x; break; }
    }
    if (v) v.text = [NSString stringWithFormat:@"%.2f", s.value];
    [self writeValue:@(s.value) forKey:r[@"key"]];
}

- (void)textChanged:(UITextField *)t {
    NSDictionary *r = _rowsByTag[@(t.tag)];
    [self writeValue:(t.text ?: @"") forKey:r[@"key"]];
}

- (void)buttonTapped:(UIButton *)b {
    NSDictionary *r = _rowsByTag[@(b.tag)];
    NSString *type = r[@"type"];
    if ([type isEqualToString:@"list"]) {
        NSArray *vals = r[@"values"] ?: @[];
        NSArray *titles = r[@"titles"] ?: @[];
        UIAlertController *a = [UIAlertController alertControllerWithTitle:r[@"label"] message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        for (NSUInteger i = 0; i < vals.count; i++) {
            NSString *t = i < titles.count ? [titles[i] description] : [vals[i] description];
            [a addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
                [self writeValue:vals[i] forKey:r[@"key"]];
                [self reloadRows];
            }]];
        }
        [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        a.popoverPresentationController.sourceView = b;
        a.popoverPresentationController.sourceRect = b.bounds;
        [self presentViewController:a animated:YES completion:nil];
    } else if ([type isEqualToString:@"child"]) {
        NSString *file = r[@"file"];
        if (!file.length) return;
        MTPreferencePageController *vc = [[MTPreferencePageController alloc] initWithBundlePath:_bundlePath ?: (_bundle.path) plist:file title:r[@"label"] domain:_bundle ? _bundle.domain : _childDomain];
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([type isEqualToString:@"button"]) {
        // PreferenceLoader 的按钮一般是动作（执行脚本/重置），模拟器里只提示，避免误执行
        UIAlertController *a = [UIAlertController alertControllerWithTitle:r[@"label"] message:@"模拟器不执行按钮动作（PreferenceLoader 的 PSButtonCell 通常绑定自定义 action）。" preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
    }
}

- (void)reloadRows {
    // 值标签刷新：走一次 viewDidLoad 太重，直接刷新可见控件
    for (UIView *c in _scroll.subviews) {
        for (UIView *x in c.subviews) {
            if (![x isKindOfClass:[UILabel class]]) continue;
        }
    }
    [self viewDidLoadForReload];
}

- (void)viewDidLoadForReload {
    for (UIView *v in _scroll.subviews) [v removeFromSuperview];
    [_scroll removeFromSuperview];
    _scroll = nil;
    [self viewDidLoad];
}

@end

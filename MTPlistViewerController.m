#import "MTPlistViewerController.h"
#import "MTTheme.h"
#import "MTAlertCenter.h"

// ============ 树节点模型（Filos PlistItem 的 ObjC 移植） ============
typedef NS_ENUM(NSInteger, MTNodeType) {
    MTNodeTypeString,
    MTNodeTypeInt,
    MTNodeTypeDouble,
    MTNodeTypeBool,
    MTNodeTypeData,
    MTNodeTypeDict,
    MTNodeTypeArray,
    MTNodeTypeUnknown,
};

@interface MTNode : NSObject
@property (nonatomic, copy) NSString *key;        // dict 键 / 数组 "Item N"
@property (nonatomic, strong) id value;           // 原始值
@property (nonatomic, assign) MTNodeType type;
@property (nonatomic, strong) NSMutableArray<MTNode *> *children;
@property (nonatomic, assign) BOOL expanded;
@property (nonatomic, weak) MTNode *parent;
@property (nonatomic, assign) NSInteger arrayIndex; // 数组元素索引（-1 表示非数组元素）
+ (NSString *)typeLabel:(MTNodeType)t;
@end

@implementation MTNode
+ (NSString *)typeLabel:(MTNodeType)t {
    switch (t) {
        case MTNodeTypeString: return @"String";
        case MTNodeTypeInt: return @"Integer";
        case MTNodeTypeDouble: return @"Double";
        case MTNodeTypeBool: return @"Boolean";
        case MTNodeTypeData: return @"Data";
        case MTNodeTypeDict: return @"Dictionary";
        case MTNodeTypeArray: return @"Array";
        default: return @"Unknown";
    }
}
- (instancetype)init {
    self = [super init];
    if (self) { _children = [NSMutableArray array]; _arrayIndex = -1; }
    return self;
}
- (NSString *)summary {
    switch (self.type) {
        case MTNodeTypeString: return self.value ?: @"";
        case MTNodeTypeInt: return [NSString stringWithFormat:@"%lld", [self.value longLongValue]];
        case MTNodeTypeDouble: return [NSString stringWithFormat:@"%g", [self.value doubleValue]];
        case MTNodeTypeBool: return [self.value boolValue] ? @"true" : @"false";
        case MTNodeTypeData: {
            NSData *d = self.value;
            return [NSString stringWithFormat:@"%lu bytes", (unsigned long)d.length];
        }
        case MTNodeTypeDict: return [NSString stringWithFormat:@"%lu keys", (unsigned long)self.children.count];
        case MTNodeTypeArray: return [NSString stringWithFormat:@"%lu items", (unsigned long)self.children.count];
        default: return @"";
    }
}
@end

// 根据任意对象建树
static MTNode *MTNodeFromValue(id value, NSString *key, NSInteger arrayIndex, MTNode *parent) {
    MTNode *n = [[MTNode alloc] init];
    n.key = key;
    n.value = value;
    n.parent = parent;
    n.arrayIndex = arrayIndex;
    if ([value isKindOfClass:[NSString class]]) n.type = MTNodeTypeString;
    else if ([value isKindOfClass:[NSNumber class]]) {
        // CFBoolean 判断
        if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) n.type = MTNodeTypeBool;
        else {
            const char *t = [(NSNumber *)value objCType];
            if ((t && strcmp(t, @encode(double)) == 0) || (t && strcmp(t, @encode(float)) == 0)) n.type = MTNodeTypeDouble;
            else n.type = MTNodeTypeInt;
        }
    }
    else if ([value isKindOfClass:[NSData class]]) n.type = MTNodeTypeData;
    else if ([value isKindOfClass:[NSDictionary class]]) {
        n.type = MTNodeTypeDict;
        NSDictionary *d = value;
        NSArray *keys = [d.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
        for (NSString *k in keys) {
            MTNode *c = MTNodeFromValue(d[k], k, -1, n);
            [n.children addObject:c];
        }
    }
    else if ([value isKindOfClass:[NSArray class]]) {
        n.type = MTNodeTypeArray;
        NSArray *a = value;
        for (NSUInteger i = 0; i < a.count; i++) {
            MTNode *c = MTNodeFromValue(a[i], [NSString stringWithFormat:@"Item %lu", (unsigned long)i], (NSInteger)i, n);
            [n.children addObject:c];
        }
    }
    else n.type = MTNodeTypeUnknown;
    return n;
}

// 节点 → 原始值（编辑后回写）
static id MTRawValueFromNode(MTNode *n) {
    switch (n.type) {
        case MTNodeTypeString: return n.value ?: @"";
        case MTNodeTypeInt: return n.value ?: @(0);
        case MTNodeTypeDouble: return n.value ?: @(0.0);
        case MTNodeTypeBool: return n.value ?: @NO;
        case MTNodeTypeData: return n.value ?: [NSData data];
        case MTNodeTypeDict: {
            NSMutableDictionary *d = [NSMutableDictionary dictionary];
            for (MTNode *c in n.children) d[c.key] = MTRawValueFromNode(c);
            return d;
        }
        case MTNodeTypeArray: {
            NSMutableArray *a = [NSMutableArray array];
            for (MTNode *c in n.children) [a addObject:MTRawValueFromNode(c)];
            return a;
        }
        default: return n.value ?: @"";
    }
}

static NSString *MTIconForNodeType(MTNodeType t) {
    switch (t) {
        case MTNodeTypeString: return @"textformat";
        case MTNodeTypeInt: return @"number";
        case MTNodeTypeDouble: return @"number";
        case MTNodeTypeBool: return @"switch.2";
        case MTNodeTypeData: return @"doc.richtext";
        case MTNodeTypeDict: return @"folder";
        case MTNodeTypeArray: return @"list.bullet";
        default: return @"questionmark.circle";
    }
}

@interface MTPlistViewerController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) MTNode *root;
@property (nonatomic, strong) NSMutableArray<MTNode *> *flat; // 可见节点（含层级）
@property (nonatomic, assign) NSPropertyListFormat format;
@property (nonatomic, assign) BOOL writable;
@property (nonatomic, assign) BOOL isArrayRoot;
@end

@implementation MTPlistViewerController

- (instancetype)initWithPath:(NSString *)path {
    self = [super init];
    if (self) {
        _path = [path copy];
        self.title = path.lastPathComponent;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [MTTheme bg];
    _tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    _tableView.backgroundColor = [MTTheme bg];
    _tableView.separatorColor = [MTTheme separator];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [self.view addSubview:_tableView];

    UIBarButtonItem *save = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"checkmark"] style:UIBarButtonItemStylePlain target:self action:@selector(saveTapped)];
    save.tintColor = [MTTheme accent];
    UIBarButtonItem *close = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(closeTapped)];
    UIBarButtonItem *add = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus"] style:UIBarButtonItemStylePlain target:self action:@selector(addTapped)];
    self.navigationItem.rightBarButtonItems = @[close, save, add];

    [self loadPlist];
}

- (void)loadPlist {
    NSError *err = nil;
    NSData *data = [NSData dataWithContentsOfFile:self.path options:NSDataReadingMappedIfSafe error:&err];
    if (!data) { [MTAlertCenter showWithTitle:@"读取失败" message:err.localizedDescription ?: @""]; [self closeTapped]; return; }
    id obj = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainersAndLeaves format:&_format error:&err];
    if (!obj) {
        [MTAlertCenter showWithTitle:@"不是 plist" message:err.localizedDescription ?: @"无法解析"];
        [self closeTapped]; return;
    }
    _isArrayRoot = [obj isKindOfClass:[NSArray class]];
    id rootVal = _isArrayRoot ? @{@"__root_array__": obj} : obj;
    _root = MTNodeFromValue(rootVal, @"Root", -1, nil);
    _root.expanded = YES;
    if (_isArrayRoot) {
        // 顶层数组：包一层 dict 后把第一个键改回显示为数组
        MTNode *arrNode = _root.children.firstObject;
        arrNode.key = @"Root Array";
        arrNode.expanded = YES;
        _root = arrNode;
        _root.parent = nil;
    }
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:self.path error:NULL];
    _writable = ([[NSFileManager defaultManager] isWritableFileAtPath:self.path] && attrs.fileSize <= 4 * 1024 * 1024);
    if (!_writable) self.navigationItem.prompt = @"只读（无写权限或超过 4MB）";
    [self rebuildFlat];
    [self.tableView reloadData];
}

// 递归展开可见节点
- (void)rebuildFlat {
    _flat = [NSMutableArray array];
    [self appendVisibleNodes:_root];
}
- (void)appendVisibleNodes:(MTNode *)n {
    [_flat addObject:n];
    if (n.expanded && n.children.count) {
        for (MTNode *c in n.children) [self appendVisibleNodes:c];
    }
}

- (NSInteger)nodeDepth:(MTNode *)n {
    NSInteger d = 0;
    MTNode *p = n.parent;
    while (p) { d++; p = p.parent; }
    return d;
}

#pragma mark - TableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.flat.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"plistnode";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
    MTNode *n = self.flat[indexPath.row];
    NSInteger depth = [self nodeDepth:n];
    BOOL isContainer = (n.type == MTNodeTypeDict || n.type == MTNodeTypeArray);
    cell.textLabel.text = n.key;
    cell.textLabel.textColor = [MTTheme text];
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    cell.detailTextLabel.text = isContainer ? [NSString stringWithFormat:@"%@ · %@", [MTNode typeLabel:n.type], [n summary]] : [n summary];
    cell.detailTextLabel.textColor = [MTTheme textDim];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
    cell.backgroundColor = [MTTheme cell];
    cell.imageView.image = [UIImage systemImageNamed:isContainer ? (n.expanded ? @"chevron.down" : @"chevron.right") : MTIconForNodeType(n.type)];
    cell.imageView.tintColor = isContainer ? [MTTheme accent] : [MTTheme textDim];
    // 用 UITableView 原生的缩进层级，展开项随层级右移（之前手改 frame 会被 layout 覆盖，等于没缩进）
    cell.indentationLevel = depth;
    cell.indentationWidth = 16.0;
    cell.accessoryType = isContainer ? UITableViewCellAccessoryNone : UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    MTNode *n = self.flat[indexPath.row];
    BOOL isContainer = (n.type == MTNodeTypeDict || n.type == MTNodeTypeArray);
    if (isContainer) {
        n.expanded = !n.expanded;
        [self rebuildFlat];
        [tableView reloadData];
    } else {
        [self editNode:n];
    }
}

#pragma mark - 编辑

- (void)editNode:(MTNode *)n {
    if (!self.writable) { [MTAlertCenter showWithTitle:@"只读" message:@"当前文件无写权限，不能编辑。"]; return; }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"编辑 %@（%@）", n.key, [MTNode typeLabel:n.type]]
                                                                message:nil preferredStyle:UIAlertControllerStyleAlert];
    switch (n.type) {
        case MTNodeTypeBool: {
            [ac addAction:[UIAlertAction actionWithTitle:@"设为 true" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { n.value = @YES; [self saveAfterEdit]; }]];
            [ac addAction:[UIAlertAction actionWithTitle:@"设为 false" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { n.value = @NO; [self saveAfterEdit]; }]];
            break;
        }
        case MTNodeTypeData: {
            [MTAlertCenter showWithTitle:@"Data 类型" message:@"二进制数据不支持在此编辑，仅显示大小。"];
            return;
        }
        default: {
            [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
                tf.keyboardAppearance = UIKeyboardAppearanceDark;
                tf.autocorrectionType = UITextAutocorrectionTypeNo;
                tf.placeholder = [MTNode typeLabel:n.type];
                if (n.value) tf.text = [n summary];
            }];
            [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                NSString *s = ac.textFields.firstObject.text;
                if (n.type == MTNodeTypeInt) n.value = @(s.longLongValue);
                else if (n.type == MTNodeTypeDouble) n.value = @(s.doubleValue);
                else n.value = s;
                [self saveAfterEdit];
            }]];
            break;
        }
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"删除此条目" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        MTNode *p = n.parent;
        if (!p) { [MTAlertCenter showWithTitle:@"不能删除" message:@"根节点不可删除。"]; return; }
        [p.children removeObject:n];
        [self saveAfterEdit];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)saveAfterEdit {
    [self saveTapped];
}

// 保存：按原格式写回
- (void)saveTapped {
    if (!self.writable) { [MTAlertCenter showWithTitle:@"只读" message:@"当前文件无写权限。"]; return; }
    id obj = MTRawValueFromNode(self.root);
    NSError *err = nil;
    NSData *out = [NSPropertyListSerialization dataWithPropertyList:obj format:self.format options:0 error:&err];
    if (!out) {
        [MTAlertCenter showWithTitle:@"保存失败" message:err.localizedDescription ?: @"序列化失败"];
        return;
    }
    if (![out writeToFile:self.path atomically:YES]) {
        [MTAlertCenter showWithTitle:@"保存失败" message:@"写入文件失败（无权限或磁盘满）"];
        return;
    }
    [self toast:@"已保存"];
    [self rebuildFlat];
    [self.tableView reloadData];
}

- (void)addTapped {
    if (!self.writable) { [MTAlertCenter showWithTitle:@"只读" message:@"当前文件无写权限。"]; return; }
    // 在最后展开的 dict/array 下添加；没有展开容器则加在根
    MTNode *target = nil;
    for (MTNode *n in self.flat) {
        if ((n.type == MTNodeTypeDict || n.type == MTNodeTypeArray) && n.expanded) { target = n; }
    }
    if (!target) {
        if (self.root.type == MTNodeTypeDict || self.root.type == MTNodeTypeArray) target = self.root;
    }
    if (!target) { [MTAlertCenter showWithTitle:@"无法添加" message:@"没有可添加的字典/数组容器。"]; return; }
    BOOL isArr = (target.type == MTNodeTypeArray);
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:isArr ? @"添加数组项" : @"添加键值对"
                                                                message:[NSString stringWithFormat:@"目标：%@", target.key]
                                                        preferredStyle:UIAlertControllerStyleAlert];
    if (!isArr) {
        [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.placeholder = @"键名";
            tf.keyboardAppearance = UIKeyboardAppearanceDark;
        }];
    }
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"值（字符串）";
        tf.keyboardAppearance = UIKeyboardAppearanceDark;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"添加（String）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *k = isArr ? [NSString stringWithFormat:@"Item %lu", (unsigned long)target.children.count] : ac.textFields[0].text;
        NSString *v = isArr ? ac.textFields[0].text : ac.textFields[1].text;
        if (!k.length) { [MTAlertCenter showWithTitle:@"键名不能为空" message:@""]; return; }
        MTNode *new = MTNodeFromValue(v ?: @"", k, -1, target);
        [target.children addObject:new];
        target.expanded = YES;
        [self saveAfterEdit];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)toast:(NSString *)msg {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 200, 36)];
    l.text = msg;
    l.textColor = [UIColor whiteColor];
    l.backgroundColor = [UIColor colorWithWhite:0 alpha:0.75];
    l.layer.cornerRadius = 8;
    l.clipsToBounds = YES;
    l.textAlignment = NSTextAlignmentCenter;
    l.font = [UIFont systemFontOfSize:13];
    l.center = CGPointMake(self.view.bounds.size.width / 2, self.view.bounds.size.height - 90);
    [self.view addSubview:l];
    [UIView animateWithDuration:0.25 delay:1.2 options:0 animations:^{ l.alpha = 0; } completion:^(BOOL f) { [l removeFromSuperview]; }];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

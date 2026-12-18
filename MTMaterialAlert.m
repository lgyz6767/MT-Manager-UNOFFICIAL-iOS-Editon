#import "MTMaterialAlert.h"
#import "MTTheme.h"
#import "MTMaterialRipple.h"
#import "MTM3Controls.h"

@interface MTMaterialAlert ()
@property (nonatomic, copy) NSString *alertTitle;
@property (nonatomic, copy) NSString *alertMessage;
@property (nonatomic, copy) NSString *confirmTitle;
@property (nonatomic, copy) NSString *cancelTitle;
@property (nonatomic, copy) void (^confirmHandler)(BOOL);
@property (nonatomic, assign) BOOL isConfirm;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIView *dimView;
@property (nonatomic, assign) BOOL didAnimateIn;
@property (nonatomic, assign) CGRect cardFinalFrame;
@property (nonatomic, assign) BOOL isInput;
@property (nonatomic, copy) NSString *initialText;
@property (nonatomic, copy) NSString *placeholderText;
@property (nonatomic, strong) UITextField *inputField;
@property (nonatomic, copy) void (^inputHandler)(NSString *text);
@property (nonatomic, assign) BOOL isSearch;
@property (nonatomic, copy) NSString *toggleTitle;
@property (nonatomic, assign) BOOL toggleOn;
@property (nonatomic, strong) UISwitch *toggleSwitch;
@property (nonatomic, copy) void (^searchHandler)(NSString *text, BOOL recursive);
@end

@implementation MTMaterialAlert

+ (void)showInViewController:(UIViewController *)vc
                       title:(NSString *)title
                     message:(NSString *)message {
    // 开了「使用安卓 Material 3 控件」就统一走 M3 对话框（present hook 会换成 M3 卡片）
    if (MTM3Enabled()) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [vc presentViewController:ac animated:YES completion:nil];
        return;
    }
    MTMaterialAlert *a = [[MTMaterialAlert alloc] init];
    a.alertTitle = title;
    a.alertMessage = message;
    a.isConfirm = NO;
    a.confirmTitle = @"确定";
    [vc presentViewController:a animated:NO completion:nil];
}

+ (void)searchInViewController:(UIViewController *)vc
                         title:(NSString *)title
                        toggle:(NSString *)toggleTitle
                      toggleOn:(BOOL)toggleOn
                       handler:(void (^)(NSString *, BOOL))handler {
    MTMaterialAlert *a = [[MTMaterialAlert alloc] init];
    a.alertTitle = title;
    a.isInput = YES;
    a.isSearch = YES;
    a.isConfirm = YES;
    a.initialText = @"";
    a.placeholderText = @"文件名关键词";
    a.toggleTitle = toggleTitle;
    a.toggleOn = toggleOn;
    a.searchHandler = handler;
    a.confirmTitle = @"搜索";
    a.cancelTitle = @"取消";
    a.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [vc presentViewController:a animated:NO completion:nil];
}

+ (void)inputInViewController:(UIViewController *)vc
                         title:(NSString *)title
                       initial:(NSString *)initial
                   placeholder:(NSString *)placeholder
                      handler:(void (^)(NSString *))handler {
    if (MTM3Enabled()) {
        __block UITextField *box = nil;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.text = initial ?: @"";
            tf.placeholder = placeholder ?: @"";
            tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
            tf.autocorrectionType = UITextAutocorrectionTypeNo;
            box = tf;
        }];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            if (handler) handler(box.text ?: @"");
        }]];
        [vc presentViewController:ac animated:YES completion:nil];
        return;
    }
    MTMaterialAlert *a = [[MTMaterialAlert alloc] init];
    a.alertTitle = title;
    a.isInput = YES;
    a.isConfirm = YES;
    a.initialText = initial ?: @"";
    a.placeholderText = placeholder ?: @"";
    a.confirmTitle = @"确定";
    a.cancelTitle = @"取消";
    a.inputHandler = handler;
    a.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [vc presentViewController:a animated:NO completion:nil];
}

+ (void)confirmInViewController:(UIViewController *)vc
                           title:(NSString *)title
                         message:(NSString *)message
                    confirmTitle:(NSString *)confirmTitle
                     cancelTitle:(NSString *)cancelTitle
                         handler:(void (^)(BOOL))handler {
    if (MTM3Enabled()) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:cancelTitle ?: @"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) {
            if (handler) handler(NO);
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:confirmTitle ?: @"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            if (handler) handler(YES);
        }]];
        [vc presentViewController:ac animated:YES completion:nil];
        return;
    }
    MTMaterialAlert *a = [[MTMaterialAlert alloc] init];
    a.alertTitle = title;
    a.alertMessage = message;
    a.isConfirm = YES;
    a.confirmTitle = confirmTitle ?: @"确定";
    a.cancelTitle = cancelTitle ?: @"取消";
    a.confirmHandler = handler;
    a.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [vc presentViewController:a animated:NO completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // 遮罩是纯渐显的独立层，不跟着卡片一起从下面上来
    self.dimView = [[UIView alloc] initWithFrame:self.view.bounds];
    self.dimView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
    self.dimView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.dimView.alpha = 0;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dimTapped)];
    [self.dimView addGestureRecognizer:tap];
    [self.view addSubview:self.dimView];
    self.view.backgroundColor = [UIColor clearColor];

    CGFloat W = MIN(self.view.bounds.size.width - 56, 300);
    self.card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 0)];
    self.card.backgroundColor = [MTTheme panel];
    self.card.layer.cornerRadius = 10;
    self.card.clipsToBounds = YES;
    [self.view addSubview:self.card];

    CGFloat x = 20;
    CGFloat y = 22;

    if (self.alertTitle.length) {
        UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(x, y, W - 2 * x, 24)];
        t.font = [UIFont boldSystemFontOfSize:17];
        t.textColor = [MTTheme text];
        t.text = self.alertTitle;
        [self.card addSubview:t];
        y += 30;
    }

    if (self.alertMessage.length) {
        UILabel *m = [[UILabel alloc] initWithFrame:CGRectMake(x, y, W - 2 * x, 0)];
        m.font = [UIFont systemFontOfSize:14];
        m.textColor = [MTTheme textDim];
        m.numberOfLines = 0;
        m.text = self.alertMessage;
        [m sizeToFit];
        m.frame = CGRectMake(x, y, W - 2 * x, MAX(m.frame.size.height, 20));
        [self.card addSubview:m];
        y += m.frame.size.height + 22;
    }

    if (self.isInput) {
        UITextField *tf = [[UITextField alloc] initWithFrame:CGRectMake(x, y, W - 2 * x, 40)];
        tf.text = self.initialText;
        tf.placeholder = self.placeholderText;
        tf.textColor = [MTTheme text];
        tf.tintColor = [MTTheme accent];
        tf.font = [UIFont systemFontOfSize:15];
        tf.backgroundColor = [MTTheme cell];
        tf.layer.cornerRadius = 4;
        tf.keyboardAppearance = UIKeyboardAppearanceDark;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.spellCheckingType = UITextSpellCheckingTypeNo;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
        UIView *pad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 40)];
        tf.leftView = pad;
        tf.leftViewMode = UITextFieldViewModeAlways;
        [self.card addSubview:tf];
        self.inputField = tf;
        y += 52;

        if (self.isSearch && self.toggleTitle.length) {
            UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(x, y, W - 2 * x - 60, 32)];
            tl.text = self.toggleTitle;
            tl.font = [UIFont systemFontOfSize:14];
            tl.textColor = [MTTheme text];
            [self.card addSubview:tl];

            UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
            sw.onTintColor = [MTTheme accent];
            sw.on = self.toggleOn;
            CGSize ss = sw.intrinsicContentSize.width > 0 ? sw.intrinsicContentSize : CGSizeMake(51, 31);
            sw.frame = CGRectMake(W - x - ss.width, y + (32 - ss.height) / 2.0, ss.width, ss.height);
            sw.autoresizingMask = UIViewAutoresizingNone;
            [self.card addSubview:sw];
            self.toggleSwitch = sw;
            y += 40;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [tf becomeFirstResponder];
        });
    }

    // 按钮区
    CGFloat btnH = 40;
    UIButton *confirm = [UIButton buttonWithType:UIButtonTypeSystem];
    [confirm setTitle:self.confirmTitle forState:UIControlStateNormal];
    [confirm setTitleColor:[MTTheme accent] forState:UIControlStateNormal];
    confirm.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [confirm addTarget:self action:@selector(confirmTapped) forControlEvents:UIControlEventTouchUpInside];
    [MTMaterialRipple enableOnButton:confirm style:2];

    UIButton *cancel = nil;
    if (self.isConfirm) {
        cancel = [UIButton buttonWithType:UIButtonTypeSystem];
        [cancel setTitle:self.cancelTitle forState:UIControlStateNormal];
        [cancel setTitleColor:[MTTheme textDim] forState:UIControlStateNormal];
        cancel.titleLabel.font = [UIFont systemFontOfSize:15];
        [cancel addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
        [MTMaterialRipple enableOnButton:cancel style:2];
    }

    CGFloat btnW = 84;
    if (self.isConfirm) {
        cancel.frame = CGRectMake(W - 2 * btnW - 24, y, btnW, btnH);
        confirm.frame = CGRectMake(W - btnW - 16, y, btnW, btnH);
        [self.card addSubview:cancel];
    } else {
        confirm.frame = CGRectMake(W - btnW - 16, y, btnW, btnH);
    }
    [self.card addSubview:confirm];
    y += btnH + 14;

    self.card.frame = CGRectMake((self.view.bounds.size.width - W) / 2.0,
                                 (self.view.bounds.size.height - y) / 2.0, W, y);

    // 只记录终点位置，真正动画放到 viewDidAppear（viewDidLoad 里做动画会被呈现过程吞掉）
    self.cardFinalFrame = self.card.frame;
    self.card.frame = CGRectMake(self.cardFinalFrame.origin.x, self.view.bounds.size.height,
                                 self.cardFinalFrame.size.width, self.cardFinalFrame.size.height);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // 键盘弹出时把卡片整体上移，避免被键盘挡住（输入类弹窗必踩）
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(mtKeyboardChanged:)
                                                 name:UIKeyboardWillChangeFrameNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(mtKeyboardChanged:)
                                                 name:UIKeyboardWillHideNotification object:nil];
    if (self.didAnimateIn) return;
    self.didAnimateIn = YES;
    CGRect finalFrame = self.cardFinalFrame;
    self.dimView.alpha = 0;
    [UIView animateWithDuration:0.20 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.dimView.alpha = 1.0;
    } completion:nil];
    [UIView animateWithDuration:0.28 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.card.frame = finalFrame;
    } completion:nil];
}

- (void)mtKeyboardChanged:(NSNotification *)n {
    if (!self.card) return;
    CGFloat kbTop = self.view.bounds.size.height;
    if (n.name == UIKeyboardWillChangeFrameNotification) {
        CGRect kf = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
        kbTop = [self.view convertRect:kf fromView:nil].origin.y;
    }
    CGRect base = self.cardFinalFrame;
    CGFloat shift = 0;
    CGFloat overflow = (CGRectGetMaxY(base) + 12.0) - kbTop;
    if (overflow > 0 && kbTop < self.view.bounds.size.height) shift = -overflow;

    NSTimeInterval dur = [n.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    if (dur <= 0) dur = 0.25;
    [UIView animateWithDuration:dur delay:0
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ self.card.transform = CGAffineTransformMakeTranslation(0, shift); }
                     completion:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)dimTapped {
    if (self.isConfirm) [self cancelTapped];
    else [self confirmTapped];
}

- (void)animateOut:(void (^)(void))done {
    [self.view endEditing:YES];
    CGRect f = self.card.frame;
    f.origin.y = self.view.bounds.size.height;
    [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        self.dimView.alpha = 0;
        self.card.frame = f;
    } completion:^(BOOL finished) { if (done) done(); }];
}

- (void)confirmTapped {
    NSString *text = self.isInput ? (self.inputField.text ?: @"") : nil;
    if (self.isSearch) {
        BOOL rec = self.toggleSwitch ? self.toggleSwitch.isOn : YES;
        void (^h)(NSString *, BOOL) = self.searchHandler;
        [self dismissViewControllerAnimated:NO completion:nil];
        if (h && text.length) h(text, rec);
        return;
    }
    [self animateOut:^{ [self dismissViewControllerAnimated:NO completion:^{
        if (self.isInput) {
            if (self.inputHandler) self.inputHandler(text);
        } else if (self.confirmHandler) {
            self.confirmHandler(YES);
        }
    }]; }];
}

- (void)cancelTapped {
    [self animateOut:^{ [self dismissViewControllerAnimated:NO completion:^{
        if (self.confirmHandler) self.confirmHandler(NO);
    }]; }];
}

@end

#import "FChatViewController.h"
#import "FCAboutViewController.h"
#import "FChatBubbleCell.h"
#import "FChatDateCell.h"
#import "FChatStore.h"
#import "FChatSystemCell.h"
#import "FCService.h"
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <PhotosUI/PhotosUI.h>
#import <QuartzCore/QuartzCore.h>
#import <UserNotifications/UserNotifications.h>

typedef NS_ENUM(NSInteger, FChatRowKind) {
    FChatRowKindDate = 0,
    FChatRowKindMessage = 1,
};

@interface FChatRow : NSObject
@property (nonatomic) FChatRowKind kind;
@property (nonatomic, strong) FChatMessage *message;
@property (nonatomic, strong) NSDate *date;
@end

@implementation FChatRow
@end

@interface FCImageViewerController : UIViewController
@property (nonatomic, copy) NSString *urlString;
@end

@implementation FCImageViewerController {
    UIImageView *_imageView;
    UIActivityIndicatorView *_spinner;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    _imageView = [[UIImageView alloc] initWithFrame:self.view.bounds];
    _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _imageView.contentMode = UIViewContentModeScaleAspectFit;
    [self.view addSubview:_imageView];

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    _spinner.center = self.view.center;
    _spinner.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin |
                                UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [_spinner startAnimating];
    [self.view addSubview:_spinner];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    [close setTitle:@"关闭" forState:UIControlStateNormal];
    [close setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont systemFontOfSize:16];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:close];
    [NSLayoutConstraint activateConstraints:@[
        [close.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
        [close.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16]
    ]];

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithURL:[NSURL URLWithString:self.urlString]
                                                             completionHandler:^(NSData *data,
                                                                                 NSURLResponse *response,
                                                                                 NSError *error) {
        (void)response;
        (void)error;
        UIImage *image = data.length > 0 ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            FCImageViewerController *strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf->_spinner stopAnimating];
            strongSelf->_imageView.image = image;
        });
    }];
    [task resume];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

@interface FChatViewController () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate,
                                   FCServiceDelegate, PHPickerViewControllerDelegate>
@property (nonatomic, strong) UIView *statusBar;
@property (nonatomic, strong) UIView *statusDot;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UITextField *inputField;
@property (nonatomic, strong) UIButton *sendButton;
@property (nonatomic, strong) NSArray<FChatMessage *> *messages;
@property (nonatomic, strong) NSArray<FChatRow *> *rows;
@property (nonatomic, copy) NSString *statusText;
@property (nonatomic) BOOL online;
@property (nonatomic) NSUInteger peerCount;
- (void)reloadMessages;
- (void)scrollToBottomAnimated:(BOOL)animated;
- (void)sendTapped;
- (void)settingsTapped;
- (void)showConnectionSettings;
- (void)showAbout;
- (void)copyTopic;
- (void)setupTitleView;
- (void)refreshStatusBar;
- (void)showEmptyHintIfNeeded;
- (void)addSystemText:(NSString *)text;
- (NSString *)dateTitle:(NSDate *)day;
- (void)pickMedia;
- (void)uploadMediaData:(NSData *)data type:(NSString *)type name:(NSString *)name mime:(NSString *)mime;
- (NSData *)jpegDataForImage:(UIImage *)image;
- (void)openMedia:(FChatMessage *)message;
- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture;
- (void)recallMessage:(FChatMessage *)message;
- (BOOL)ownerMode;
- (void)toggleOwnerMode;
- (void)promptOwnerPassword;
- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message;
- (void)postNotificationForMessage:(FChatMessage *)message;
@end

@implementation FChatViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"远聊";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.messages = @[];
    self.rows = @[];
    self.statusText = @"连接中…";

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"]
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(settingsTapped)];

    UIView *statusBar = [UIView new];
    statusBar.translatesAutoresizingMaskIntoConstraints = NO;
    statusBar.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    self.statusBar = statusBar;
    [self.view addSubview:statusBar];

    UIView *dot = [UIView new];
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    dot.layer.cornerRadius = 4;
    dot.backgroundColor = [UIColor systemOrangeColor];
    self.statusDot = dot;
    [statusBar addSubview:dot];

    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [UIFont systemFontOfSize:12];
    label.textColor = [UIColor secondaryLabelColor];
    self.statusLabel = label;
    [statusBar addSubview:label];

    UIButton *copy = [UIButton buttonWithType:UIButtonTypeSystem];
    copy.translatesAutoresizingMaskIntoConstraints = NO;
    [copy setImage:[UIImage systemImageNamed:@"square.on.square"] forState:UIControlStateNormal];
    copy.tintColor = [UIColor secondaryLabelColor];
    [copy addTarget:self action:@selector(copyTopic) forControlEvents:UIControlEventTouchUpInside];
    [statusBar addSubview:copy];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    self.tableView.contentInset = UIEdgeInsetsMake(8, 0, 10, 0);
    [self.tableView registerClass:FChatBubbleCell.class forCellReuseIdentifier:@"mine"];
    [self.tableView registerClass:FChatBubbleCell.class forCellReuseIdentifier:@"other"];
    [self.tableView registerClass:FChatSystemCell.class forCellReuseIdentifier:@"system"];
    [self.tableView registerClass:FChatDateCell.class forCellReuseIdentifier:@"date"];
    [self.view addSubview:self.tableView];

    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                                           action:@selector(handleLongPress:)];
    [self.tableView addGestureRecognizer:longPress];

    UIView *bar = [UIView new];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    [self.view addSubview:bar];

    UIView *separator = [UIView new];
    separator.translatesAutoresizingMaskIntoConstraints = NO;
    separator.backgroundColor = [UIColor separatorColor];
    [bar addSubview:separator];

    UIButton *media = [UIButton buttonWithType:UIButtonTypeSystem];
    media.translatesAutoresizingMaskIntoConstraints = NO;
    [media setImage:[UIImage systemImageNamed:@"photo.on.rectangle"] forState:UIControlStateNormal];
    media.tintColor = [UIColor systemOrangeColor];
    [media addTarget:self action:@selector(pickMedia) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:media];

    UITextField *field = [UITextField new];
    field.translatesAutoresizingMaskIntoConstraints = NO;
    field.placeholder = @"说点什么…";
    field.font = [UIFont systemFontOfSize:16];
    field.backgroundColor = [UIColor systemGroupedBackgroundColor];
    field.layer.cornerRadius = 18;
    field.layer.masksToBounds = YES;
    field.returnKeyType = UIReturnKeySend;
    field.delegate = self;
    field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 36)];
    field.leftViewMode = UITextFieldViewModeAlways;
    self.inputField = field;
    [bar addSubview:field];

    UIButton *send = [UIButton buttonWithType:UIButtonTypeSystem];
    send.translatesAutoresizingMaskIntoConstraints = NO;
    [send setImage:[UIImage systemImageNamed:@"arrow.up.circle.fill"] forState:UIControlStateNormal];
    send.tintColor = [UIColor systemOrangeColor];
    send.imageView.contentMode = UIViewContentModeScaleAspectFit;
    [send addTarget:self action:@selector(sendTapped) forControlEvents:UIControlEventTouchUpInside];
    self.sendButton = send;
    [bar addSubview:send];

    [NSLayoutConstraint activateConstraints:@[
        [statusBar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [statusBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [statusBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [statusBar.heightAnchor constraintEqualToConstant:34],

        [dot.leadingAnchor constraintEqualToAnchor:statusBar.leadingAnchor constant:16],
        [dot.centerYAnchor constraintEqualToAnchor:statusBar.centerYAnchor],
        [dot.widthAnchor constraintEqualToConstant:8],
        [dot.heightAnchor constraintEqualToConstant:8],

        [label.leadingAnchor constraintEqualToAnchor:dot.trailingAnchor constant:6],
        [label.centerYAnchor constraintEqualToAnchor:statusBar.centerYAnchor],
        [label.trailingAnchor constraintLessThanOrEqualToAnchor:copy.leadingAnchor constant:-8],

        [copy.trailingAnchor constraintEqualToAnchor:statusBar.trailingAnchor constant:-14],
        [copy.centerYAnchor constraintEqualToAnchor:statusBar.centerYAnchor],
        [copy.widthAnchor constraintEqualToConstant:30],
        [copy.heightAnchor constraintEqualToConstant:30],

        [self.tableView.topAnchor constraintEqualToAnchor:statusBar.bottomAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:bar.topAnchor],

        [bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bar.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],
        [bar.heightAnchor constraintEqualToConstant:56],

        [separator.topAnchor constraintEqualToAnchor:bar.topAnchor],
        [separator.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
        [separator.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor],
        [separator.heightAnchor constraintEqualToConstant:0.5],

        [media.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:12],
        [media.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [media.widthAnchor constraintEqualToConstant:30],
        [media.heightAnchor constraintEqualToConstant:30],

        [field.leadingAnchor constraintEqualToAnchor:media.trailingAnchor constant:8],
        [field.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [field.heightAnchor constraintEqualToConstant:36],

        [send.leadingAnchor constraintEqualToAnchor:field.trailingAnchor constant:8],
        [send.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-14],
        [send.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [send.widthAnchor constraintEqualToConstant:34],
        [send.heightAnchor constraintEqualToConstant:34]
    ]];

    [FCService shared].delegate = self;
    [[FCService shared] start];

    [self reloadMessages];
    [self refreshStatusBar];

    if (self.messages.count == 0) {
        NSString *guide = [NSString stringWithFormat:
                           @"频道口令：%@\n服务器：%@\n\n把口令发给对方；对方点右上角齿轮，填入同样的口令，就能跨网络聊天。\n\n图片/视频优先上传自建 relay，没有 relay 时上传到公共文件站再发链接。",
                           [FCService shared].topic, [FCService shared].server];
        [self addSystemText:guide];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadMessages];
    [self refreshStatusBar];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self scrollToBottomAnimated:NO];
}

- (BOOL)ownerMode {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:@"FCOwnerMode"] == nil) return NO;
    return [defaults boolForKey:@"FCOwnerMode"];
}

- (void)promptOwnerPassword {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"管理员密码"
                                                                   message:@"输入密码开启/关闭管理员权限"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"密码";
        field.secureTextEntry = YES;
        field.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        (void)action;
        NSString *password = alert.textFields.firstObject.text ?: @"";
        if ([password isEqualToString:@"2580"]) {
            [weakSelf toggleOwnerMode];
        } else {
            [weakSelf showAlertWithTitle:@"密码错误" message:@"管理员密码不对"];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)toggleOwnerMode {
    BOOL next = ![self ownerMode];
    [[NSUserDefaults standardUserDefaults] setBool:next forKey:@"FCOwnerMode"];
    [self addSystemText:next ? @"管理员权限已开启（可撤回任何人的消息）" : @"管理员权限已关闭"];
}

- (void)reloadMessages {
    self.messages = [FChatStore shared].messages;

    NSMutableArray<FChatRow *> *rows = [NSMutableArray array];
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSDate *lastDay = nil;
    for (FChatMessage *message in self.messages) {
        NSDate *day = [calendar startOfDayForDate:[NSDate dateWithTimeIntervalSince1970:message.timestamp]];
        if (!lastDay || ![calendar isDate:day inSameDayAsDate:lastDay]) {
            FChatRow *dateRow = [FChatRow new];
            dateRow.kind = FChatRowKindDate;
            dateRow.date = day;
            [rows addObject:dateRow];
            lastDay = day;
        }
        FChatRow *row = [FChatRow new];
        row.kind = FChatRowKindMessage;
        if (message.recalled) {
            NSString *name = message.isMine ? @"你" : (message.sender.length > 0 ? message.sender : @"对方");
            FChatMessage *notice = [FChatMessage systemMessageWithText:
                                    [NSString stringWithFormat:@"%@ 撤回了一条消息", name]];
            notice.key = message.key;
            row.message = notice;
        } else {
            row.message = message;
        }
        [rows addObject:row];
    }
    self.rows = rows;
    [self.tableView reloadData];
    [self showEmptyHintIfNeeded];
}

- (NSString *)dateTitle:(NSDate *)day {
    NSCalendar *calendar = NSCalendar.currentCalendar;
    if ([calendar isDateInToday:day]) return @"今天";
    if ([calendar isDateInYesterday:day]) return @"昨天";
    static NSDateFormatter *formatter;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
        formatter.dateFormat = @"M月d日 EEEE";
    });
    return [formatter stringFromDate:day];
}

- (void)addSystemText:(NSString *)text {
    FChatMessage *message = [FChatMessage systemMessageWithText:text];
    message.key = NSUUID.UUID.UUIDString;
    [[FChatStore shared] addMessage:message];
    [self reloadMessages];
}

- (void)showEmptyHintIfNeeded {
    if (self.messages.count > 0) {
        self.tableView.backgroundView = nil;
        return;
    }
    UILabel *hint = [UILabel new];
    hint.text = @"把频道口令发给对方，两边都填同一个口令就能聊天。";
    hint.numberOfLines = 0;
    hint.textAlignment = NSTextAlignmentCenter;
    hint.font = [UIFont systemFontOfSize:14];
    hint.textColor = [UIColor secondaryLabelColor];
    hint.frame = self.tableView.bounds;
    self.tableView.backgroundView = hint;
}

- (void)scrollToBottomAnimated:(BOOL)animated {
    if (self.rows.count == 0) return;
    NSIndexPath *last = [NSIndexPath indexPathForRow:(NSInteger)self.rows.count - 1 inSection:0];
    [self.tableView scrollToRowAtIndexPath:last atScrollPosition:UITableViewScrollPositionBottom animated:animated];
}

- (void)setupTitleView {
    UILabel *titleLabel = [UILabel new];
    titleLabel.text = @"远聊";
    titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.navigationItem.titleView = titleLabel;
}

- (void)refreshStatusBar {
    self.statusDot.backgroundColor = self.online ? [UIColor systemGreenColor] : [UIColor systemOrangeColor];
    NSString *topic = [FCService shared].topic;
    NSString *status = self.statusText.length > 0 ? self.statusText : @"连接中…";
    NSUInteger people = self.peerCount + 1;
    self.statusLabel.text = [NSString stringWithFormat:@"频道 %@ · %@ · %lu 人",
                             topic, status, (unsigned long)people];
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    (void)section;
    return (NSInteger)self.rows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FChatRow *row = self.rows[(NSUInteger)indexPath.row];
    if (row.kind == FChatRowKindDate) {
        FChatDateCell *cell = [tableView dequeueReusableCellWithIdentifier:@"date" forIndexPath:indexPath];
        [cell configureWithText:[self dateTitle:row.date]];
        return cell;
    }

    FChatMessage *message = row.message;
    if (message.isSystem) {
        FChatSystemCell *cell = [tableView dequeueReusableCellWithIdentifier:@"system" forIndexPath:indexPath];
        [cell configureWithText:message.text];
        return cell;
    }
    NSString *identifier = message.isMine ? @"mine" : @"other";
    FChatBubbleCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier forIndexPath:indexPath];
    [cell configureWithMessage:message];
    __weak typeof(self) weakSelf = self;
    cell.onMediaTap = ^(FChatMessage *tapped) {
        [weakSelf openMedia:tapped];
    };
    return cell;
}

#pragma mark - Actions

- (void)sendTapped {
    NSString *text = [self.inputField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length == 0) return;

    NSString *key = [[FCService shared] sendText:text];
    if (key.length == 0) {
        [self showAlertWithTitle:@"还没配置好" message:@"点右上角齿轮，先确认服务器和频道口令。"];
        return;
    }

    FChatMessage *message = [FChatMessage messageWithSender:[FCService shared].nickname
                                                        text:text
                                                        mine:YES];
    message.key = key;
    [[FChatStore shared] addMessage:message];
    self.inputField.text = @"";
    [self reloadMessages];
    [self scrollToBottomAnimated:YES];
}

- (void)copyTopic {
    [UIPasteboard generalPasteboard].string = [FCService shared].topic;
    [self addSystemText:[NSString stringWithFormat:@"已复制频道口令：%@", [FCService shared].topic]];
}

- (void)settingsTapped {
    NSString *ownerTitle = [NSString stringWithFormat:@"管理员权限（%@）", [self ownerMode] ? @"已开启" : @"已关闭"];
    NSArray<NSString *> *items = @[@"连接设置", @"复制频道口令", ownerTitle, @"关于远聊", @"清空聊天记录"];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"远聊"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    for (NSString *title in items) {
        UIAlertActionStyle style = [title isEqualToString:@"清空聊天记录"] ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault;
        [sheet addAction:[UIAlertAction actionWithTitle:title style:style handler:^(UIAlertAction *action) {
            (void)action;
            if ([title isEqualToString:@"连接设置"]) {
                [weakSelf showConnectionSettings];
            } else if ([title isEqualToString:@"复制频道口令"]) {
                [weakSelf copyTopic];
            } else if ([title hasPrefix:@"管理员权限"]) {
                [weakSelf promptOwnerPassword];
            } else if ([title isEqualToString:@"关于远聊"]) {
                [weakSelf showAbout];
            } else {
                [[FChatStore shared] clearAll];
                [weakSelf reloadMessages];
            }
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)showAbout {
    FCAboutViewController *about = [FCAboutViewController new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:about];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)showConnectionSettings {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"连接设置"
                                                                   message:@"服务器默认 ntfy.sh；也可以填自建 relay 地址，如 http://1.2.3.4:8080（图片/视频需要 relay）"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [FCService shared].server;
        field.placeholder = @"服务器地址";
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [FCService shared].topic;
        field.placeholder = @"频道口令（双方一致）";
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [FCService shared].nickname;
        field.placeholder = @"昵称";
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        (void)action;
        NSString *server = alert.textFields[0].text;
        NSString *topic = alert.textFields[1].text;
        NSString *name = alert.textFields[2].text;
        [[FCService shared] configureWithServer:server topic:topic nickname:name];
        [weakSelf addSystemText:[NSString stringWithFormat:@"已切换频道：%@（%@）",
                                 [FCService shared].topic, [FCService shared].nickname]];
        weakSelf.statusText = @"连接中…";
        weakSelf.online = NO;
        weakSelf.peerCount = 0;
        [weakSelf refreshStatusBar];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Media

- (void)pickMedia {
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter,
                                                                        PHPickerFilter.videosFilter]];
    configuration.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (results.count == 0) return;
    PHPickerResult *result = results.firstObject;
    NSItemProvider *provider = result.itemProvider;
    __weak typeof(self) weakSelf = self;

    if ([provider hasItemConformingToTypeIdentifier:@"public.image"]) {
        [provider loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
            (void)error;
            if (![object isKindOfClass:UIImage.class]) return;
            UIImage *image = (UIImage *)object;
            NSData *data = [weakSelf jpegDataForImage:image];
            [weakSelf uploadMediaData:data type:@"image" name:@"photo.jpg" mime:@"image/jpeg"];
        }];
    } else if ([provider hasItemConformingToTypeIdentifier:@"public.movie"]) {
        [provider loadFileRepresentationForTypeIdentifier:@"public.movie" completionHandler:^(NSURL *fileURL, NSError *error) {
            (void)error;
            if (!fileURL) return;
            NSData *data = [NSData dataWithContentsOfURL:fileURL];
            if (data.length == 0) return;
            if (data.length > 20 * 1024 * 1024) {
                [weakSelf showAlertWithTitle:@"视频太大" message:@"单个视频请控制在 20MB 以内。"];
                return;
            }
            NSString *name = fileURL.lastPathComponent.length > 0 ? fileURL.lastPathComponent : @"video.mp4";
            [weakSelf uploadMediaData:data type:@"video" name:name mime:@"video/mp4"];
        }];
    }
}

- (NSData *)jpegDataForImage:(UIImage *)image {
    CGFloat maxSide = 1280;
    CGSize size = image.size;
    if (MAX(size.width, size.height) > maxSide) {
        CGFloat scale = maxSide / MAX(size.width, size.height);
        CGSize target = CGSizeMake(size.width * scale, size.height * scale);
        UIGraphicsBeginImageContextWithOptions(target, NO, 1.0);
        [image drawInRect:CGRectMake(0, 0, target.width, target.height)];
        UIImage *small = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        if (small) image = small;
    }
    return UIImageJPEGRepresentation(image, 0.75);
}

- (void)uploadMediaData:(NSData *)data type:(NSString *)type name:(NSString *)name mime:(NSString *)mime {
    if (data.length == 0) return;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        FChatViewController *strong = weakSelf;
        if (!strong) return;
        strong.statusText = @"上传中…";
        [strong refreshStatusBar];
        [[FCService shared] uploadData:data name:name contentType:mime completion:^(NSString *url, NSError *error) {
        FChatViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (url.length == 0 || error) {
            strongSelf.statusText = @"在线";
            [strongSelf refreshStatusBar];
            [strongSelf showAlertWithTitle:@"上传失败" message:error.localizedDescription ?: @"服务器没有响应"];
            return;
        }
        NSString *key = [[FCService shared] sendMediaURL:url type:type name:name size:(double)data.length];
        if (key.length == 0) {
            strongSelf.statusText = @"在线";
            [strongSelf refreshStatusBar];
            [strongSelf showAlertWithTitle:@"发送失败" message:@"检查频道和服务器"];
            return;
        }
        FChatMessage *message = [FChatMessage messageWithSender:[FCService shared].nickname
                                                            text:@""
                                                            mine:YES];
        message.key = key;
        message.mediaURL = url;
        message.mediaType = type;
        message.mediaName = name;
        message.mediaSize = (double)data.length;
        [[FChatStore shared] addMessage:message];
        strongSelf.statusText = @"在线";
        [strongSelf reloadMessages];
        [strongSelf scrollToBottomAnimated:YES];
        [strongSelf refreshStatusBar];
    }];
    });
}

- (void)openMedia:(FChatMessage *)message {
    if (message.mediaURL.length == 0) return;
    if ([message.mediaType isEqualToString:@"video"]) {
        AVPlayerViewController *player = [AVPlayerViewController new];
        player.player = [AVPlayer playerWithURL:[NSURL URLWithString:message.mediaURL]];
        [self presentViewController:player animated:YES completion:^{
            [player.player play];
        }];
    } else {
        FCImageViewerController *viewer = [FCImageViewerController new];
        viewer.urlString = message.mediaURL;
        viewer.modalPresentationStyle = UIModalPresentationFullScreen;
        [self presentViewController:viewer animated:YES completion:nil];
    }
}

#pragma mark - Long press / recall

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    CGPoint point = [gesture locationInView:self.tableView];
    NSIndexPath *indexPath = [self.tableView indexPathForRowAtPoint:point];
    if (!indexPath || indexPath.row >= (NSInteger)self.rows.count) return;
    FChatRow *row = self.rows[(NSUInteger)indexPath.row];
    if (row.kind != FChatRowKindMessage) return;
    FChatMessage *message = row.message;
    if (message.isSystem) return;

    BOOL canRecall = message.isMine || [self ownerMode];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"复制" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        (void)action;
        [UIPasteboard generalPasteboard].string = message.text;
    }]];
    if (canRecall) {
        NSString *title = message.isMine ? @"撤回" : @"撤回（管理员）";
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            (void)action;
            [self recallMessage:message];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.tableView;
    sheet.popoverPresentationController.sourceRect = [self.tableView rectForRowAtIndexPath:indexPath];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)recallMessage:(FChatMessage *)message {
    if (message.key.length == 0) return;
    [[FCService shared] sendRecallForKey:message.key];
    [[FChatStore shared] markRecalledForKey:message.key];
    [self reloadMessages];
}

#pragma mark - UITextFieldDelegate

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    (void)textField;
    [self sendTapped];
    return YES;
}

#pragma mark - FCServiceDelegate

- (void)service:(FCService *)service didChangeStatus:(NSString *)status online:(BOOL)online {
    (void)service;
    self.statusText = status;
    self.online = online;
    [self refreshStatusBar];
}

- (void)service:(FCService *)service didReceiveMessage:(FChatMessage *)message {
    (void)service;
    [[FChatStore shared] addMessage:message];
    [self reloadMessages];
    [self scrollToBottomAnimated:YES];
    [self postNotificationForMessage:message];
}

- (void)service:(FCService *)service didUpdatePeerCount:(NSUInteger)count {
    (void)service;
    self.peerCount = count;
    [self refreshStatusBar];
}

- (void)service:(FCService *)service didReceiveRecallForKey:(NSString *)key {
    (void)service;
    [[FChatStore shared] markRecalledForKey:key];
    [self reloadMessages];
}

- (void)postNotificationForMessage:(FChatMessage *)message {
    if (message.isMine || message.isSystem) return;
    if (message.text.length == 0 && message.mediaURL.length == 0) return;
    UNMutableNotificationContent *content = [UNMutableNotificationContent new];
    content.title = message.sender.length > 0 ? message.sender : @"新消息";
    content.body = message.text.length > 0 ? message.text : @"发来一条图片/视频";
    content.sound = [UNNotificationSound defaultSound];
    content.threadIdentifier = @"farchat";
    NSString *identifier = message.key.length > 0 ? message.key : NSUUID.UUID.UUIDString;
    UNNotificationRequest *request = [UNNotificationRequest requestWithIdentifier:identifier
                                                                          content:content
                                                                          trigger:nil];
    [[UNUserNotificationCenter currentNotificationCenter] addNotificationRequest:request withCompletionHandler:nil];
}

@end
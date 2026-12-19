#import "FCAboutViewController.h"

@implementation FCAboutViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"关于远聊";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(close)];

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:28],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:28],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-28],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-28],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-56]
    ]];

    UIImage *avatarImage = [UIImage imageWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"author" ofType:@"png"]];
    if (avatarImage) {
        UIImageView *avatarView = [[UIImageView alloc] initWithImage:avatarImage];
        avatarView.contentMode = UIViewContentModeScaleAspectFill;
        avatarView.translatesAutoresizingMaskIntoConstraints = NO;
        [NSLayoutConstraint activateConstraints:@[
            [avatarView.widthAnchor constraintEqualToConstant:76],
            [avatarView.heightAnchor constraintEqualToConstant:76]
        ]];
        avatarView.layer.cornerRadius = 38;
        avatarView.layer.masksToBounds = YES;
        [stack addArrangedSubview:avatarView];
        [stack setCustomSpacing:18 afterView:avatarView];
    }

    UILabel *nameLabel = [UILabel new];
    nameLabel.text = @"远聊";
    nameLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightSemibold];
    nameLabel.textColor = [UIColor labelColor];
    nameLabel.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:nameLabel];

    UILabel *authorLabel = [UILabel new];
    authorLabel.text = @"作者 豪 hao";
    authorLabel.font = [UIFont systemFontOfSize:14];
    authorLabel.textColor = [UIColor secondaryLabelColor];
    authorLabel.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:authorLabel];

    UILabel *versionLabel = [UILabel new];
    versionLabel.text = @"版本 2.1.0";
    versionLabel.font = [UIFont systemFontOfSize:11];
    versionLabel.textColor = [UIColor tertiaryLabelColor];
    versionLabel.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:versionLabel];

    UIView *card = [UIView new];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 16;
    card.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *body = [UILabel new];
    body.numberOfLines = 0;
    body.font = [UIFont systemFontOfSize:14];
    body.textColor = [UIColor secondaryLabelColor];
    body.text = @"跨网络文本聊天，消息经中转服务器转发，不需要双方在同一网络。\n\n"
                @"默认服务器 ntfy.sh，也可以改成自建 relay（http://IP:8080）。\n\n"
                @"频道口令相当于房间名，双方填同一个口令即可聊天。默认公共服务器不加密，知道口令的人都能看到消息。\n\n图片/视频优先上传自建 relay；没有 relay 时会上传到公共文件站（外链公开，注意隐私）。管理员权限需要密码开启。";
    body.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:body];

    [NSLayoutConstraint activateConstraints:@[
        [body.topAnchor constraintEqualToAnchor:card.topAnchor constant:16],
        [body.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16],
        [body.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [body.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16]
    ]];

    [stack addArrangedSubview:card];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
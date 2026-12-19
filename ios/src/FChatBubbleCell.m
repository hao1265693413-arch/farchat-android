#import "FChatBubbleCell.h"
#import <QuartzCore/QuartzCore.h>

static NSCache<NSString *, UIImage *> *FCImageCache(void) {
    static NSCache *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [NSCache new];
        cache.countLimit = 120;
    });
    return cache;
}

@implementation FChatBubbleCell {
    BOOL _mine;
    UIView *_bubble;
    UILabel *_senderLabel;
    UILabel *_messageLabel;
    UILabel *_timeLabel;
    UIView *_mediaContainer;
    UIImageView *_mediaView;
    UILabel *_playLabel;
    FChatMessage *_message;
    NSString *_loadingURL;
}

+ (NSDateFormatter *)timeFormatter {
    static NSDateFormatter *formatter;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [NSDateFormatter new];
        formatter.dateFormat = @"HH:mm";
    });
    return formatter;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        _mine = [reuseIdentifier isEqualToString:@"mine"];
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _bubble = [UIView new];
        _bubble.translatesAutoresizingMaskIntoConstraints = NO;
        _bubble.layer.cornerRadius = 16;
        _bubble.backgroundColor = _mine ? [UIColor systemOrangeColor]
                                       : [UIColor secondarySystemGroupedBackgroundColor];
        if (_mine) {
            _bubble.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner;
        } else {
            _bubble.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner;
        }
        [self.contentView addSubview:_bubble];

        _senderLabel = [UILabel new];
        _senderLabel.font = [UIFont systemFontOfSize:11];
        _senderLabel.textColor = [UIColor secondaryLabelColor];
        _senderLabel.hidden = _mine;

        _mediaContainer = [UIView new];
        _mediaContainer.translatesAutoresizingMaskIntoConstraints = NO;
        _mediaContainer.layer.cornerRadius = 10;
        _mediaContainer.layer.masksToBounds = YES;
        _mediaContainer.backgroundColor = [UIColor colorWithWhite:0 alpha:0.18];
        _mediaContainer.hidden = YES;
        _mediaContainer.userInteractionEnabled = YES;
        [_mediaContainer addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self
                                                                                     action:@selector(mediaTapped)]];

        _mediaView = [UIImageView new];
        _mediaView.translatesAutoresizingMaskIntoConstraints = NO;
        _mediaView.contentMode = UIViewContentModeScaleAspectFill;
        _mediaView.clipsToBounds = YES;
        _mediaView.backgroundColor = [UIColor clearColor];
        [_mediaContainer addSubview:_mediaView];

        _playLabel = [UILabel new];
        _playLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _playLabel.text = @"▶";
        _playLabel.font = [UIFont systemFontOfSize:34];
        _playLabel.textColor = [UIColor whiteColor];
        _playLabel.layer.shadowColor = [UIColor blackColor].CGColor;
        _playLabel.layer.shadowOpacity = 0.5f;
        _playLabel.layer.shadowRadius = 3;
        _playLabel.layer.shadowOffset = CGSizeMake(0, 1);
        _playLabel.hidden = YES;
        [_mediaContainer addSubview:_playLabel];

        _messageLabel = [UILabel new];
        _messageLabel.font = [UIFont systemFontOfSize:16];
        _messageLabel.numberOfLines = 0;
        _messageLabel.textColor = _mine ? [UIColor whiteColor] : [UIColor labelColor];

        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_senderLabel, _mediaContainer, _messageLabel]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.spacing = 5;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [_bubble addSubview:stack];

        _timeLabel = [UILabel new];
        _timeLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _timeLabel.font = [UIFont systemFontOfSize:10];
        _timeLabel.textColor = [UIColor tertiaryLabelColor];
        [self.contentView addSubview:_timeLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_bubble.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
            [_bubble.widthAnchor constraintLessThanOrEqualToAnchor:self.contentView.widthAnchor multiplier:0.74],

            [_mediaContainer.widthAnchor constraintEqualToConstant:200],
            [_mediaContainer.heightAnchor constraintEqualToConstant:140],
            [_mediaView.topAnchor constraintEqualToAnchor:_mediaContainer.topAnchor],
            [_mediaView.bottomAnchor constraintEqualToAnchor:_mediaContainer.bottomAnchor],
            [_mediaView.leadingAnchor constraintEqualToAnchor:_mediaContainer.leadingAnchor],
            [_mediaView.trailingAnchor constraintEqualToAnchor:_mediaContainer.trailingAnchor],
            [_playLabel.centerXAnchor constraintEqualToAnchor:_mediaContainer.centerXAnchor],
            [_playLabel.centerYAnchor constraintEqualToAnchor:_mediaContainer.centerYAnchor],

            [stack.topAnchor constraintEqualToAnchor:_bubble.topAnchor constant:9],
            [stack.bottomAnchor constraintEqualToAnchor:_bubble.bottomAnchor constant:-9],
            [stack.leadingAnchor constraintEqualToAnchor:_bubble.leadingAnchor constant:12],
            [stack.trailingAnchor constraintEqualToAnchor:_bubble.trailingAnchor constant:-12],

            [_timeLabel.topAnchor constraintEqualToAnchor:_bubble.bottomAnchor constant:3],
            [_timeLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-7]
        ]];

        if (_mine) {
            [_bubble.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16].active = YES;
            [_timeLabel.trailingAnchor constraintEqualToAnchor:_bubble.trailingAnchor].active = YES;
        } else {
            [_bubble.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16].active = YES;
            [_timeLabel.leadingAnchor constraintEqualToAnchor:_bubble.leadingAnchor].active = YES;
        }
    }
    return self;
}

- (void)mediaTapped {
    if (self.onMediaTap && _message && _message.mediaURL.length > 0) {
        self.onMediaTap(_message);
    }
}

- (void)loadImageURL:(NSString *)urlString {
    _loadingURL = urlString;
    UIImage *cached = [FCImageCache() objectForKey:urlString];
    if (cached) {
        _mediaView.image = cached;
        return;
    }
    _mediaView.image = nil;
    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithURL:[NSURL URLWithString:urlString]
                                                             completionHandler:^(NSData *data,
                                                                                 NSURLResponse *response,
                                                                                 NSError *error) {
        (void)response;
        (void)error;
        if (data.length == 0) return;
        UIImage *image = [UIImage imageWithData:data];
        if (!image) return;
        [FCImageCache() setObject:image forKey:urlString];
        dispatch_async(dispatch_get_main_queue(), ^{
            FChatBubbleCell *strongSelf = weakSelf;
            if (!strongSelf) return;
            if ([strongSelf->_loadingURL isEqualToString:urlString]) {
                strongSelf->_mediaView.image = image;
            }
        });
    }];
    [task resume];
}

- (void)configureWithMessage:(FChatMessage *)message {
    _message = message;
    NSString *name = message.sender.length > 0 ? message.sender : @"对方";
    _senderLabel.text = name;
    _messageLabel.text = message.text;
    _messageLabel.hidden = message.text.length == 0;
    _timeLabel.text = [[FChatBubbleCell timeFormatter] stringFromDate:
                       [NSDate dateWithTimeIntervalSince1970:message.timestamp]];

    BOOL hasMedia = message.mediaURL.length > 0;
    _mediaContainer.hidden = !hasMedia;
    if (hasMedia) {
        if ([message.mediaType isEqualToString:@"video"]) {
            _mediaView.image = nil;
            _mediaView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.25];
            _playLabel.hidden = NO;
            _loadingURL = nil;
        } else {
            _playLabel.hidden = YES;
            _mediaView.backgroundColor = [UIColor clearColor];
            [self loadImageURL:message.mediaURL];
        }
    }
}

@end
#import "FChatSystemCell.h"

@implementation FChatSystemCell {
    UILabel *_label;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _label = [UILabel new];
        _label.font = [UIFont systemFontOfSize:12];
        _label.textColor = [UIColor secondaryLabelColor];
        _label.textAlignment = NSTextAlignmentCenter;
        _label.numberOfLines = 0;
        _label.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_label];

        [NSLayoutConstraint activateConstraints:@[
            [_label.centerXAnchor constraintEqualToAnchor:self.contentView.centerXAnchor],
            [_label.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:8],
            [_label.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-8],
            [_label.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.contentView.leadingAnchor constant:40],
            [_label.trailingAnchor constraintLessThanOrEqualToAnchor:self.contentView.trailingAnchor constant:-40]
        ]];
    }
    return self;
}

- (void)configureWithText:(NSString *)text {
    _label.text = text;
}

@end
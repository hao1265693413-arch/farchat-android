#import <UIKit/UIKit.h>
#import "FChatMessage.h"

NS_ASSUME_NONNULL_BEGIN
@interface FChatBubbleCell : UITableViewCell
@property (nonatomic, copy, nullable) void (^onMediaTap)(FChatMessage *message);
- (void)configureWithMessage:(FChatMessage *)message;
@end
NS_ASSUME_NONNULL_END
#import <Foundation/Foundation.h>
#import "FChatMessage.h"

NS_ASSUME_NONNULL_BEGIN

@interface FChatStore : NSObject
@property (nonatomic, readonly) NSArray<FChatMessage *> *messages;

+ (instancetype)shared;

/// Returns NO when the message is a duplicate (same key) and was not stored.
- (BOOL)addMessage:(FChatMessage *)message;
- (void)markRecalledForKey:(NSString *)key;
- (void)clearAll;
@end

NS_ASSUME_NONNULL_END
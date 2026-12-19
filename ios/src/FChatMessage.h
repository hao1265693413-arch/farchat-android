#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FChatMessage : NSObject
@property (nonatomic, copy) NSString *uid;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *sender;
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSTimeInterval timestamp;
@property (nonatomic) BOOL isMine;
@property (nonatomic) BOOL isSystem;
@property (nonatomic) BOOL recalled;
@property (nonatomic, copy) NSString *mediaURL;
@property (nonatomic, copy) NSString *mediaType;
@property (nonatomic, copy) NSString *mediaName;
@property (nonatomic) double mediaSize;

+ (instancetype)messageWithSender:(NSString *)sender text:(NSString *)text mine:(BOOL)mine;
+ (instancetype)systemMessageWithText:(NSString *)text;

- (NSDictionary *)dictionaryRepresentation;
+ (nullable instancetype)messageWithDictionary:(NSDictionary *)dict;
@end

NS_ASSUME_NONNULL_END
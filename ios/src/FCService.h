#import <Foundation/Foundation.h>
#import "FChatMessage.h"

NS_ASSUME_NONNULL_BEGIN

@class FCService;

@protocol FCServiceDelegate <NSObject>
- (void)service:(FCService *)service didChangeStatus:(NSString *)status online:(BOOL)online;
- (void)service:(FCService *)service didReceiveMessage:(FChatMessage *)message;
- (void)service:(FCService *)service didUpdatePeerCount:(NSUInteger)count;
- (void)service:(FCService *)service didReceiveRecallForKey:(NSString *)key;
@end

@interface FCService : NSObject
@property (nonatomic, weak, nullable) id<FCServiceDelegate> delegate;
@property (nonatomic, readonly) NSString *server;
@property (nonatomic, readonly) NSString *topic;
@property (nonatomic, readonly) NSString *nickname;
@property (nonatomic, readonly) NSString *deviceID;
@property (nonatomic, readonly) NSUInteger peerCount;

+ (instancetype)shared;

- (void)start;
- (void)stop;
- (void)configureWithServer:(NSString *)server topic:(NSString *)topic nickname:(NSString *)nickname;
- (nullable NSString *)sendText:(NSString *)text;
- (nullable NSString *)sendMediaURL:(NSString *)url type:(NSString *)type name:(NSString *)name size:(double)size;
- (void)sendRecallForKey:(NSString *)key;
- (BOOL)supportsMedia;
- (void)uploadData:(NSData *)data
              name:(NSString *)name
       contentType:(NSString *)contentType
        completion:(void (^)(NSString * _Nullable url, NSError * _Nullable error))completion;
- (NSString *)makeTopic;
@end

NS_ASSUME_NONNULL_END
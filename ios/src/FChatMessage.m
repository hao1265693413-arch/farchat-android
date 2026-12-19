#import "FChatMessage.h"

@implementation FChatMessage

- (instancetype)init {
    if ((self = [super init])) {
        _uid = NSUUID.UUID.UUIDString;
        _key = @"";
        _sender = @"";
        _text = @"";
        _mediaURL = @"";
        _mediaType = @"";
        _mediaName = @"";
        _timestamp = NSDate.date.timeIntervalSince1970;
    }
    return self;
}

+ (instancetype)messageWithSender:(NSString *)sender text:(NSString *)text mine:(BOOL)mine {
    FChatMessage *m = [FChatMessage new];
    m.sender = sender ?: @"";
    m.text = text ?: @"";
    m.isMine = mine;
    m.isSystem = NO;
    return m;
}

+ (instancetype)systemMessageWithText:(NSString *)text {
    FChatMessage *m = [FChatMessage new];
    m.sender = @"";
    m.text = text ?: @"";
    m.isMine = NO;
    m.isSystem = YES;
    return m;
}

- (NSDictionary *)dictionaryRepresentation {
    return @{@"id": self.uid,
             @"k": self.key,
             @"sender": self.sender,
             @"text": self.text,
             @"ts": @(self.timestamp),
             @"mine": @(self.isMine),
             @"system": @(self.isSystem),
             @"recalled": @(self.recalled),
             @"mediaURL": self.mediaURL ?: @"",
             @"mediaType": self.mediaType ?: @"",
             @"mediaName": self.mediaName ?: @"",
             @"mediaSize": @(self.mediaSize)};
}

+ (instancetype)messageWithDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    id text = dict[@"text"];
    id mediaURL = dict[@"mediaURL"];
    BOOL hasMedia = [mediaURL isKindOfClass:NSString.class] && [mediaURL length] > 0;
    if ((![text isKindOfClass:NSString.class] || [text length] == 0) && !hasMedia) return nil;
    FChatMessage *m = [FChatMessage new];
    id uid = dict[@"id"];
    if ([uid isKindOfClass:NSString.class]) m.uid = uid;
    id key = dict[@"k"];
    if ([key isKindOfClass:NSString.class]) m.key = key;
    id sender = dict[@"sender"];
    if ([sender isKindOfClass:NSString.class]) m.sender = sender;
    if ([text isKindOfClass:NSString.class]) m.text = text;
    id ts = dict[@"ts"];
    if ([ts isKindOfClass:NSNumber.class]) m.timestamp = [ts doubleValue];
    id mine = dict[@"mine"];
    if ([mine isKindOfClass:NSNumber.class]) m.isMine = [mine boolValue];
    id system = dict[@"system"];
    if ([system isKindOfClass:NSNumber.class]) m.isSystem = [system boolValue];
    id recalled = dict[@"recalled"];
    if ([recalled isKindOfClass:NSNumber.class]) m.recalled = [recalled boolValue];
    if ([mediaURL isKindOfClass:NSString.class]) m.mediaURL = mediaURL;
    id mediaType = dict[@"mediaType"];
    if ([mediaType isKindOfClass:NSString.class]) m.mediaType = mediaType;
    id mediaName = dict[@"mediaName"];
    if ([mediaName isKindOfClass:NSString.class]) m.mediaName = mediaName;
    id mediaSize = dict[@"mediaSize"];
    if ([mediaSize isKindOfClass:NSNumber.class]) m.mediaSize = [mediaSize doubleValue];
    return m;
}

@end
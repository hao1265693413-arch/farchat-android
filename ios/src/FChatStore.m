#import "FChatStore.h"

@interface FChatStore ()
@property (nonatomic, strong) NSMutableArray<FChatMessage *> *mutableMessages;
- (NSURL *)fileURL;
- (void)load;
- (void)save;
- (BOOL)containsKey:(NSString *)key;
@end

@implementation FChatStore

+ (instancetype)shared {
    static FChatStore *store;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        store = [FChatStore new];
    });
    return store;
}

- (instancetype)init {
    if ((self = [super init])) {
        _mutableMessages = [NSMutableArray array];
        [self load];
    }
    return self;
}

- (NSArray<FChatMessage *> *)messages {
    return [self.mutableMessages copy];
}

- (NSURL *)fileURL {
    NSURL *docs = [[NSFileManager defaultManager] URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    return [docs URLByAppendingPathComponent:@"chat.json"];
}

- (void)load {
    NSData *data = [NSData dataWithContentsOfURL:self.fileURL];
    if (!data) return;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![obj isKindOfClass:NSArray.class]) return;
    NSMutableArray<FChatMessage *> *list = [NSMutableArray array];
    NSMutableSet<NSString *> *signatures = [NSMutableSet set];
    for (id item in (NSArray *)obj) {
        FChatMessage *m = [FChatMessage messageWithDictionary:item];
        if (!m) continue;
        NSString *signature = [NSString stringWithFormat:@"%@|%@|%.0f", m.sender, m.text, m.timestamp];
        if ([signatures containsObject:signature]) continue;
        [signatures addObject:signature];
        [list addObject:m];
    }
    self.mutableMessages = list;
}

- (void)save {
    NSMutableArray *array = [NSMutableArray arrayWithCapacity:self.mutableMessages.count];
    for (FChatMessage *m in self.mutableMessages) {
        [array addObject:[m dictionaryRepresentation]];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:array options:0 error:NULL];
    if (data) {
        [data writeToURL:self.fileURL atomically:YES];
    }
}

- (BOOL)containsKey:(NSString *)key {
    if (key.length == 0) return NO;
    for (FChatMessage *m in self.mutableMessages) {
        if ([m.key isEqualToString:key]) return YES;
    }
    return NO;
}

- (BOOL)addMessage:(FChatMessage *)message {
    if (!message) return NO;
    if ([self containsKey:message.key]) return NO;
    [self.mutableMessages addObject:message];
    if (self.mutableMessages.count > 600) {
        [self.mutableMessages removeObjectsInRange:NSMakeRange(0, self.mutableMessages.count - 600)];
    }
    [self save];
    return YES;
}

- (void)markRecalledForKey:(NSString *)key {
    if (key.length == 0) return;
    BOOL changed = NO;
    for (FChatMessage *message in self.mutableMessages) {
        if ([message.key isEqualToString:key]) {
            message.recalled = YES;
            changed = YES;
        }
    }
    if (changed) [self save];
}

- (void)clearAll {
    [self.mutableMessages removeAllObjects];
    [self save];
}

@end
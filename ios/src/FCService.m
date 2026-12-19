#import "FCService.h"
#import <UIKit/UIKit.h>

static NSString * const kFCServerKey = @"FChatServer";
static NSString * const kFCTopicKey = @"FChatTopic";
static NSString * const kFCNicknameKey = @"FChatNickname";
static NSString * const kFCDeviceKey = @"FChatDeviceID";
static NSString * const kFCDefaultServer = @"https://ntfy.sh";
static const NSTimeInterval kFCPollInterval = 3.0;
static const NSTimeInterval kFCPresenceInterval = 20.0;
static const NSTimeInterval kFCPeerTimeout = 45.0;

@interface FCService ()
@property (nonatomic, readwrite) NSString *server;
@property (nonatomic, readwrite) NSString *topic;
@property (nonatomic, readwrite) NSString *nickname;
@property (nonatomic, readwrite) NSString *deviceID;
@property (nonatomic) BOOL running;
@property (nonatomic, copy) NSString *since;
@property (nonatomic, strong) NSMutableSet<NSString *> *seenKeys;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *peerLastSeen;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *peerNames;
@property (nonatomic, strong) NSTimer *presenceTimer;
- (void)poll;
- (void)schedulePoll:(NSTimeInterval)delay;
- (void)handlePollData:(NSData *)data response:(NSURLResponse *)response error:(NSError *)error;
- (void)consumeObject:(NSDictionary *)obj;
- (void)reportStatus:(NSString *)status online:(BOOL)online;
- (NSString *)normalizedServer:(NSString *)server;
- (NSString *)sanitizedTopic:(NSString *)topic;
- (void)sendPresence;
- (void)presenceTick;
- (void)touchPeerWithUID:(id)uid name:(id)name;
- (void)notifyPeerCount;
- (BOOL)postPayload:(NSDictionary *)payload;
- (void)uploadToRelay:(NSData *)data name:(NSString *)name contentType:(NSString *)contentType
           completion:(void (^)(NSString * _Nullable url, NSError * _Nullable error))completion;
- (void)uploadToPublicHost:(NSData *)data name:(NSString *)name contentType:(NSString *)contentType
                completion:(void (^)(NSString * _Nullable url, NSError * _Nullable error))completion;
@end

@implementation FCService

+ (instancetype)shared {
    static FCService *service;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        service = [FCService new];
    });
    return service;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

        _server = [self normalizedServer:[defaults stringForKey:kFCServerKey] ?: kFCDefaultServer];
        [defaults setObject:_server forKey:kFCServerKey];

        NSString *topic = [defaults stringForKey:kFCTopicKey];
        if (topic.length == 0) {
            topic = [self makeTopic];
            [defaults setObject:topic forKey:kFCTopicKey];
        }
        _topic = topic;

        NSString *name = [defaults stringForKey:kFCNicknameKey];
        if (name.length == 0) {
            name = @"豪";
            [defaults setObject:name forKey:kFCNicknameKey];
        }
        _nickname = name;

        NSString *device = [defaults stringForKey:kFCDeviceKey];
        if (device.length == 0) {
            device = NSUUID.UUID.UUIDString;
            [defaults setObject:device forKey:kFCDeviceKey];
        }
        _deviceID = device;

        _seenKeys = [NSMutableSet set];
        _peerLastSeen = [NSMutableDictionary dictionary];
        _peerNames = [NSMutableDictionary dictionary];
        _since = [NSString stringWithFormat:@"%ld", (long)[[NSDate date] timeIntervalSince1970]];
    }
    return self;
}

- (NSString *)makeTopic {
    static NSString * const alphabet = @"abcdefghjkmnpqrstuvwxyz23456789";
    NSMutableString *s = [NSMutableString stringWithString:@"fc-"];
    for (NSInteger i = 0; i < 8; i++) {
        uint32_t index = arc4random_uniform((uint32_t)alphabet.length);
        unichar c = [alphabet characterAtIndex:index];
        [s appendFormat:@"%C", c];
    }
    return s;
}

- (NSString *)normalizedServer:(NSString *)server {
    NSString *text = [server stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length == 0) return kFCDefaultServer;
    if ([text rangeOfString:@"://"].location == NSNotFound) {
        text = [@"http://" stringByAppendingString:text];
    }
    while ([text hasSuffix:@"/"]) {
        text = [text substringToIndex:text.length - 1];
    }
    return text;
}

- (NSString *)sanitizedTopic:(NSString *)topic {
    NSString *text = [topic stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableString *out = [NSMutableString string];
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
                               @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"];
    for (NSUInteger i = 0; i < text.length && out.length < 60; i++) {
        unichar c = [text characterAtIndex:i];
        if ([allowed characterIsMember:c]) [out appendFormat:@"%C", c];
    }
    return out;
}

- (void)configureWithServer:(NSString *)server topic:(NSString *)topic nickname:(NSString *)nickname {
    NSString *base = [self normalizedServer:server];
    NSString *cleanTopic = [self sanitizedTopic:topic];
    NSString *name = [nickname stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (name.length == 0) name = self.nickname;
    if (name.length > 30) name = [name substringToIndex:30];

    self.server = base;
    self.topic = cleanTopic.length > 0 ? cleanTopic : self.topic;
    self.nickname = name;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:self.server forKey:kFCServerKey];
    [defaults setObject:self.topic forKey:kFCTopicKey];
    [defaults setObject:self.nickname forKey:kFCNicknameKey];

    [self start];
}

- (void)start {
    [self stop];
    [self.seenKeys removeAllObjects];
    [self.peerLastSeen removeAllObjects];
    [self.peerNames removeAllObjects];
    self.running = YES;
    self.since = [NSString stringWithFormat:@"%ld", (long)[[NSDate date] timeIntervalSince1970]];
    [self poll];
    [self sendPresence];

    self.presenceTimer = [NSTimer scheduledTimerWithTimeInterval:kFCPresenceInterval
                                                          target:self
                                                        selector:@selector(presenceTick)
                                                        userInfo:nil
                                                         repeats:YES];
    [self notifyPeerCount];
}

- (void)stop {
    self.running = NO;
    [self.presenceTimer invalidate];
    self.presenceTimer = nil;
}

- (NSUInteger)peerCount {
    double cutoff = [[NSDate date] timeIntervalSince1970] - kFCPeerTimeout;
    NSMutableArray<NSString *> *stale = [NSMutableArray array];
    for (NSString *uid in self.peerLastSeen) {
        if (self.peerLastSeen[uid].doubleValue < cutoff) [stale addObject:uid];
    }
    for (NSString *uid in stale) {
        [self.peerLastSeen removeObjectForKey:uid];
        [self.peerNames removeObjectForKey:uid];
    }
    return self.peerLastSeen.count;
}

- (void)notifyPeerCount {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.delegate service:self didUpdatePeerCount:self.peerCount];
    });
}

- (void)presenceTick {
    [self sendPresence];
    [self notifyPeerCount];
}

- (void)sendPresence {
    NSDictionary *payload = @{@"type": @"presence",
                              @"u": self.deviceID,
                              @"n": self.nickname,
                              @"ts": @([[NSDate date] timeIntervalSince1970])};
    [self postPayload:payload];
}

- (void)touchPeerWithUID:(id)uid name:(id)name {
    if (![uid isKindOfClass:NSString.class] || [uid length] == 0) return;
    if ([uid isEqualToString:self.deviceID]) return;
    self.peerLastSeen[(NSString *)uid] = @([[NSDate date] timeIntervalSince1970]);
    if ([name isKindOfClass:NSString.class] && [name length] > 0) {
        self.peerNames[(NSString *)uid] = name;
    }
    [self notifyPeerCount];
}

- (void)schedulePoll:(NSTimeInterval)delay {
    if (!self.running) return;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [weakSelf poll];
    });
}

- (void)poll {
    if (!self.running) return;
    NSString *base = self.server;
    NSString *topic = self.topic;
    if (base.length == 0 || topic.length == 0) {
        [self reportStatus:@"未配置频道" online:NO];
        [self schedulePoll:5];
        return;
    }

    NSString *encodedSince = [self.since stringByAddingPercentEncodingWithAllowedCharacters:
                              NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"";
    NSString *urlString = [NSString stringWithFormat:@"%@/%@/json?poll=1&since=%@", base, topic, encodedSince];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        [self reportStatus:@"服务器地址无效" online:NO];
        [self schedulePoll:5];
        return;
    }

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.timeoutInterval = 12;
    request.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
                                                                 completionHandler:^(NSData *data,
                                                                                     NSURLResponse *response,
                                                                                     NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf handlePollData:data response:response error:error];
        });
    }];
    [task resume];
}

- (void)handlePollData:(NSData *)data response:(NSURLResponse *)response error:(NSError *)error {
    if (!self.running) return;
    NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
    if (error || http.statusCode != 200) {
        [self reportStatus:@"离线 · 正在重试" online:NO];
        [self schedulePoll:5];
        return;
    }

    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *lastID = nil;
    double latestTime = 0;
    if (text.length > 0) {
        NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"];
        for (NSString *line in lines) {
            if (line.length == 0) continue;
            NSData *lineData = [line dataUsingEncoding:NSUTF8StringEncoding];
            NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:lineData options:0 error:NULL];
            if (![obj isKindOfClass:NSDictionary.class]) continue;

            id event = obj[@"event"];
            if ([event isKindOfClass:NSString.class] && ![event isEqualToString:@"message"]) continue;

            id mid = obj[@"id"];
            if ([mid isKindOfClass:NSString.class] && [mid length] > 0) lastID = mid;
            id stamp = obj[@"time"];
            if ([stamp isKindOfClass:NSNumber.class]) latestTime = MAX(latestTime, [stamp doubleValue]);

            [self consumeObject:obj];
        }
    }

    if (latestTime > 0) {
        self.since = [NSString stringWithFormat:@"%.0f", latestTime];
    } else if (lastID.length > 0) {
        self.since = lastID;
    }
    [self reportStatus:@"在线" online:YES];
    [self schedulePoll:kFCPollInterval];
}

- (void)consumeObject:(NSDictionary *)obj {
    id body = obj[@"message"];
    if (![body isKindOfClass:NSString.class] || [body length] == 0) return;

    NSString *payloadText = body;
    NSDictionary *payload = nil;
    if ([payloadText hasPrefix:@"{"]) {
        NSData *payloadData = [payloadText dataUsingEncoding:NSUTF8StringEncoding];
        id decoded = [NSJSONSerialization JSONObjectWithData:payloadData options:0 error:NULL];
        if ([decoded isKindOfClass:NSDictionary.class]) payload = decoded;
    }

    if (payload) {
        NSString *type = payload[@"type"];
        if ([type isKindOfClass:NSString.class] && [type isEqualToString:@"presence"]) {
            [self touchPeerWithUID:payload[@"u"] name:payload[@"n"]];
            return;
        }
        if ([type isKindOfClass:NSString.class] && [type isEqualToString:@"recall"]) {
            id key = payload[@"k"];
            if ([key isKindOfClass:NSString.class] && [key length] > 0) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self.delegate service:self didReceiveRecallForKey:key];
                });
            }
            return;
        }
    }

    NSString *sender = @"对方";
    NSString *text = payloadText;
    NSString *uid = nil;
    NSString *key = nil;
    NSString *mediaURL = nil;
    NSString *mediaType = nil;
    NSString *mediaName = nil;
    double mediaSize = 0;
    double ts = [obj[@"time"] doubleValue];

    if (payload) {
        id u = payload[@"u"];
        id n = payload[@"n"];
        id t = payload[@"t"];
        id p = payload[@"ts"];
        id k = payload[@"k"];
        if ([u isKindOfClass:NSString.class]) uid = u;
        if ([n isKindOfClass:NSString.class] && [n length] > 0) sender = n;
        if ([t isKindOfClass:NSString.class]) text = t;
        if ([p isKindOfClass:NSNumber.class]) ts = [p doubleValue];
        if ([k isKindOfClass:NSString.class] && [k length] > 0) key = k;

        id media = payload[@"media"];
        if ([media isKindOfClass:NSDictionary.class]) {
            id url = media[@"url"];
            id mtype = media[@"type"];
            id mname = media[@"name"];
            id msize = media[@"size"];
            if ([url isKindOfClass:NSString.class]) mediaURL = url;
            if ([mtype isKindOfClass:NSString.class]) mediaType = mtype;
            if ([mname isKindOfClass:NSString.class]) mediaName = mname;
            if ([msize isKindOfClass:NSNumber.class]) mediaSize = [msize doubleValue];
        }
    }

    [self touchPeerWithUID:uid name:sender];

    if ([uid isEqualToString:self.deviceID]) return;
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length == 0 && mediaURL.length == 0) return;

    if (key.length == 0) {
        id mid = obj[@"id"];
        if ([mid isKindOfClass:NSString.class] && [mid length] > 0) {
            key = [@"srv-" stringByAppendingString:mid];
        } else {
            key = [NSString stringWithFormat:@"%@|%@|%.0f", sender, text, ts];
        }
    }
    if ([self.seenKeys containsObject:key]) return;
    [self.seenKeys addObject:key];
    if (self.seenKeys.count > 3000) {
        [self.seenKeys removeAllObjects];
        [self.seenKeys addObject:key];
    }

    FChatMessage *message = [FChatMessage messageWithSender:sender text:text mine:NO];
    message.key = key;
    message.mediaURL = mediaURL ?: @"";
    message.mediaType = mediaType ?: @"";
    message.mediaName = mediaName ?: @"";
    message.mediaSize = mediaSize;
    if (ts > 0) message.timestamp = ts;
    [self.delegate service:self didReceiveMessage:message];
}

- (BOOL)postPayload:(NSDictionary *)payload {
    if (self.server.length == 0 || self.topic.length == 0) return NO;
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/%@", self.server, self.topic]];
    if (!url) return NO;
    NSData *body = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
    if (!body) return NO;

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"POST";
    request.timeoutInterval = 15;
    [request setValue:@"text/plain; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
    request.HTTPBody = body;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request];
    [task resume];
    return YES;
}

- (NSString *)sendText:(NSString *)text {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0) return nil;
    NSString *key = NSUUID.UUID.UUIDString;
    NSDictionary *payload = @{@"type": @"chat",
                              @"u": self.deviceID,
                              @"n": self.nickname,
                              @"t": trimmed,
                              @"ts": @([[NSDate date] timeIntervalSince1970]),
                              @"k": key};
    if (![self postPayload:payload]) return nil;
    return key;
}

- (NSString *)sendMediaURL:(NSString *)url type:(NSString *)type name:(NSString *)name size:(double)size {
    if (url.length == 0) return nil;
    NSString *key = NSUUID.UUID.UUIDString;
    NSDictionary *media = @{@"url": url,
                            @"type": type ?: @"image",
                            @"name": name ?: @"",
                            @"size": @(size)};
    NSDictionary *payload = @{@"type": @"chat",
                              @"u": self.deviceID,
                              @"n": self.nickname,
                              @"t": @"",
                              @"ts": @([[NSDate date] timeIntervalSince1970]),
                              @"k": key,
                              @"media": media};
    if (![self postPayload:payload]) return nil;
    return key;
}

- (void)sendRecallForKey:(NSString *)key {
    if (key.length == 0) return;
    NSDictionary *payload = @{@"type": @"recall",
                              @"u": self.deviceID,
                              @"k": key,
                              @"ts": @([[NSDate date] timeIntervalSince1970])};
    [self postPayload:payload];
}

- (BOOL)supportsMedia {
    return YES;
}

- (void)uploadData:(NSData *)data
              name:(NSString *)name
       contentType:(NSString *)contentType
        completion:(void (^)(NSString * _Nullable url, NSError * _Nullable error))completion {
    if (data.length == 0) {
        completion(nil, [NSError errorWithDomain:@"FCService" code:400 userInfo:@{NSLocalizedDescriptionKey: @"空文件"}]);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [self uploadToRelay:data name:name contentType:contentType completion:^(NSString *url, NSError *relayError) {
        (void)relayError;
        if (url.length > 0) {
            completion(url, nil);
            return;
        }
        [weakSelf uploadToPublicHost:data name:name contentType:contentType completion:completion];
    }];
}

- (void)uploadToRelay:(NSData *)data
                 name:(NSString *)name
          contentType:(NSString *)contentType
           completion:(void (^)(NSString * _Nullable url, NSError * _Nullable error))completion {
    NSString *encodedName = [name stringByAddingPercentEncodingWithAllowedCharacters:
                             NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"file";
    NSString *encodedType = [contentType stringByAddingPercentEncodingWithAllowedCharacters:
                             NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"application/octet-stream";
    NSString *urlString = [NSString stringWithFormat:@"%@/upload?name=%@&type=%@",
                           self.server, encodedName, encodedType];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        completion(nil, nil);
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"POST";
    request.timeoutInterval = 45;
    [request setValue:contentType forHTTPHeaderField:@"Content-Type"];

    NSURLSessionUploadTask *task = [[NSURLSession sharedSession] uploadTaskWithRequest:request
                                                                             fromData:data
                                                                    completionHandler:^(NSData *responseData,
                                                                                        NSURLResponse *response,
                                                                                        NSError *error) {
        (void)error;
        NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
        if (http.statusCode != 200) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil); });
            return;
        }
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:responseData options:0 error:NULL];
        NSString *relative = nil;
        if ([json isKindOfClass:NSDictionary.class]) {
            id value = json[@"url"];
            if ([value isKindOfClass:NSString.class]) relative = value;
        }
        if (relative.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil); });
            return;
        }
        NSString *absolute = [self.server stringByAppendingString:relative];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(absolute, nil); });
    }];
    [task resume];
}

- (void)uploadToPublicHost:(NSData *)data
                      name:(NSString *)name
               contentType:(NSString *)contentType
                completion:(void (^)(NSString * _Nullable url, NSError * _Nullable error))completion {
    NSString *boundary = [NSString stringWithFormat:@"FarChatBoundary%@", NSUUID.UUID.UUIDString];
    NSMutableData *body = [NSMutableData data];
    [body appendData:[[NSString stringWithFormat:@"--%@\r\n", boundary] dataUsingEncoding:NSUTF8StringEncoding]];
    [body appendData:[[NSString stringWithFormat:
                       @"Content-Disposition: form-data; name=\"files[]\"; filename=\"%@\"\r\n", name]
                      dataUsingEncoding:NSUTF8StringEncoding]];
    [body appendData:[[NSString stringWithFormat:@"Content-Type: %@\r\n\r\n", contentType]
                      dataUsingEncoding:NSUTF8StringEncoding]];
    [body appendData:data];
    [body appendData:[[NSString stringWithFormat:@"\r\n--%@--\r\n", boundary] dataUsingEncoding:NSUTF8StringEncoding]];

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:
                                    [NSURL URLWithString:@"https://pomf.lain.la/upload.php"]];
    request.HTTPMethod = @"POST";
    request.timeoutInterval = 90;
    [request setValue:[NSString stringWithFormat:@"multipart/form-data; boundary=%@", boundary]
   forHTTPHeaderField:@"Content-Type"];
    [request setValue:@"FarChat/2.1 (iOS)" forHTTPHeaderField:@"User-Agent"];

    NSURLSessionUploadTask *task = [[NSURLSession sharedSession] uploadTaskWithRequest:request
                                                                             fromData:body
                                                                    completionHandler:^(NSData *responseData,
                                                                                        NSURLResponse *response,
                                                                                        NSError *error) {
        NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
        if (error || http.statusCode != 200 || responseData.length == 0) {
            NSString *message = @"上传失败：自建 relay 和公共文件站都不可用，检查网络后再试";
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, [NSError errorWithDomain:@"FCService" code:http.statusCode ?: 0
                                                userInfo:@{NSLocalizedDescriptionKey: message}]);
            });
            return;
        }
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:responseData options:0 error:NULL];
        NSString *url = nil;
        if ([json isKindOfClass:NSDictionary.class]) {
            id files = json[@"files"];
            if ([files isKindOfClass:NSArray.class] && [files count] > 0) {
                id first = files[0];
                if ([first isKindOfClass:NSDictionary.class]) {
                    id value = first[@"url"];
                    if ([value isKindOfClass:NSString.class]) url = value;
                }
            }
        }
        if (url.length == 0) {
            NSString *message = @"上传失败：公共文件站返回格式不对";
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, [NSError errorWithDomain:@"FCService" code:500
                                                userInfo:@{NSLocalizedDescriptionKey: message}]);
            });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(url, nil); });
    }];
    [task resume];
}

- (void)reportStatus:(NSString *)status online:(BOOL)online {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.delegate service:self didChangeStatus:status online:online];
    });
}

@end
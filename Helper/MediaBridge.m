// MediaBridge: /usr/bin/perl 안에서 로드되는 dylib.
// macOS 15.4+ 는 com.apple.* 프로세스에게만 재생 정보를 주기 때문에 perl 을 숙주로 쓴다.
//   stdout: 상태가 바뀔 때마다 JSON 한 줄
//   stdin : 명령 한 줄 ("cmd 2", "seek 31.5"). 닫히면(앱 종료) 같이 끝난다.
#import <CommonCrypto/CommonDigest.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>

typedef void (*RegisterFn)(dispatch_queue_t);
typedef void (*GetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*GetPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*GetClientFn)(dispatch_queue_t, void (^)(id));
typedef Boolean (*SendFn)(int, NSDictionary *);
typedef void (*SeekFn)(double);

static GetInfoFn getInfo;
static GetPlayingFn getPlaying;
static GetClientFn getClient;
static SendFn sendCommand;
static SeekFn setElapsed;
static dispatch_queue_t queue;
static NSString *lastArtHash;
static NSData *lastLine;
static BOOL scheduled;

static id val(id obj, NSString *key) {
    @try { return [obj valueForKey:key]; } @catch (NSException *e) { return nil; }
}

static NSString *hashOf(NSData *d) {
    unsigned char h[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(d.bytes, (CC_LONG)d.length, h);
    NSMutableString *s = [NSMutableString string];
    for (int i = 0; i < 8; i++) [s appendFormat:@"%02x", h[i]];
    return s;
}

static void writeLine(NSDictionary *obj, BOOL dedupe) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:obj options:NSJSONWritingSortedKeys error:nil];
    if (!json) return;
    if (dedupe) {
        if ([json isEqual:lastLine]) return;
        lastLine = json;
    }
    NSMutableData *out = [json mutableCopy];
    [out appendBytes:"\n" length:1];
    const char *p = out.bytes;
    size_t left = out.length;
    while (left > 0) {
        ssize_t n = write(STDOUT_FILENO, p, left);
        if (n <= 0) exit(0);
        p += n;
        left -= n;
    }
}

static void emitState(void) {
    getClient(queue, ^(id client) {
        NSString *bundle = val(client, @"bundleIdentifier");
        NSString *parent = val(client, @"parentApplicationBundleIdentifier");
        NSString *name = val(client, @"displayName");
        getPlaying(queue, ^(Boolean playing) {
            getInfo(queue, ^(NSDictionary *info) {
                NSMutableDictionary *o = [NSMutableDictionary dictionary];
                o[@"type"] = @"state";
                o[@"playing"] = @((BOOL)playing);
                if (bundle) o[@"bundle"] = bundle;
                if (parent) o[@"parent"] = parent;
                if (name) o[@"app"] = name;
                NSDictionary *map = @{
                    @"title" : @"kMRMediaRemoteNowPlayingInfoTitle",
                    @"artist" : @"kMRMediaRemoteNowPlayingInfoArtist",
                    @"album" : @"kMRMediaRemoteNowPlayingInfoAlbum",
                    @"duration" : @"kMRMediaRemoteNowPlayingInfoDuration",
                    @"elapsed" : @"kMRMediaRemoteNowPlayingInfoElapsedTime",
                    @"rate" : @"kMRMediaRemoteNowPlayingInfoPlaybackRate",
                };
                [map enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *src, BOOL *stop) {
                    id v = info[src];
                    if ([v isKindOfClass:NSString.class]) o[k] = v;
                    else if ([v isKindOfClass:NSNumber.class] && isfinite([v doubleValue])) o[k] = v;
                }];
                NSDate *ts = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
                if ([ts isKindOfClass:NSDate.class]) o[@"timestamp"] = @(ts.timeIntervalSince1970);

                NSData *art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
                if ([art isKindOfClass:NSData.class] && art.length > 0) {
                    NSString *h = hashOf(art);
                    o[@"art"] = h;
                    if (![h isEqual:lastArtHash]) {
                        lastArtHash = h;
                        writeLine(@{@"type" : @"art", @"art" : h,
                                    @"data" : [art base64EncodedStringWithOptions:0]}, NO);
                    }
                }
                writeLine(o, YES);
            });
        });
    });
}

// 알림이 한꺼번에 여러 개 오므로 짧게 묶는다.
static void schedule(void) {
    dispatch_async(queue, ^{
        if (scheduled) return;
        scheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), queue, ^{
            scheduled = NO;
            emitState();
        });
    });
}

static void handle(NSString *line) {
    NSArray<NSString *> *p = [line componentsSeparatedByString:@" "];
    if (p.count != 2) return;
    if ([p[0] isEqual:@"cmd"]) sendCommand(p[1].intValue, nil);
    else if ([p[0] isEqual:@"seek"]) setElapsed(p[1].doubleValue);
    schedule();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), queue, ^{ schedule(); });
}

__attribute__((visibility("default"))) void media_bridge_run(void) {
    @autoreleasepool {
        void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
        RegisterFn reg = (RegisterFn)dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
        getInfo = (GetInfoFn)dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
        getPlaying = (GetPlayingFn)dlsym(h, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        getClient = (GetClientFn)dlsym(h, "MRMediaRemoteGetNowPlayingClient");
        sendCommand = (SendFn)dlsym(h, "MRMediaRemoteSendCommand");
        setElapsed = (SeekFn)dlsym(h, "MRMediaRemoteSetElapsedTime");
        if (!h || !reg || !getInfo || !getPlaying || !getClient || !sendCommand || !setElapsed) {
            writeLine(@{@"type" : @"error", @"message" : @"MediaRemote symbols missing"}, NO);
            exit(2);
        }
        queue = dispatch_queue_create("media.bridge", DISPATCH_QUEUE_SERIAL);
        reg(queue);
        for (NSString *n in @[ @"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                               @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                               @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
                               @"kMRMediaRemoteNowPlayingApplicationClientStateDidChange" ]) {
            [NSNotificationCenter.defaultCenter addObserverForName:n object:nil queue:nil
                                                        usingBlock:^(NSNotification *x) { schedule(); }];
        }
        schedule();

        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            char buf[256];
            while (fgets(buf, sizeof buf, stdin)) {
                @autoreleasepool {
                    NSString *s = [[NSString stringWithUTF8String:buf]
                        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                    if (s.length) handle(s);
                }
            }
            exit(0);
        });
        CFRunLoopRun();
    }
}

// Lit et contrôle « À l'écoute » de macOS (Musique, Safari, Zen, VLC…), source par source.
// Depuis macOS 15.4, ce service ne répond qu'aux programmes du système : cette bibliothèque est donc chargée
// par /usr/bin/perl. Une ligne JSON par changement sur la sortie, une commande par ligne sur l'entrée.
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/message.h>

static void (*getClient)(dispatch_queue_t, void (^)(id));
static void (*getClients)(dispatch_queue_t, void (^)(NSArray *));
static void (*registerNotes)(dispatch_queue_t);
static pid_t (*responsiblePid)(pid_t);
static NSString *positionOption;

static SEL askInfo, askCommands, askArt, sendCommand;

/// Une app qui a quelque chose à lire.
@interface Source : NSObject
@property id client, request;
@property NSString *identifier, *sentArt, *artFor;
@property NSDictionary *info;
@property NSArray *commands;
/// Image demandée à part, pour les apps qui ne la joignent pas aux informations (Zen, Firefox).
@property NSData *art;
@end
@implementation Source
@end

static NSMutableDictionary<NSString *, Source *> *sources;
static NSString *lastLine;
static NSUInteger generation;

static void report(void);

static id property(id object, NSString *name) {
    @try { return [object valueForKey:name]; } @catch (NSException *e) { return nil; }
}

static double finite(id number) {
    double d = [number respondsToSelector:@selector(doubleValue)] ? [number doubleValue] : 0;
    return isfinite(d) ? d : 0;
}

/// Le texte peut venir d'une page web : on n'en garde que le début, sans couper un caractère en deux.
static NSString *text(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSString *s = value;
    if (s.length > 1000) s = [s substringToIndex:[s rangeOfComposedCharacterSequenceAtIndex:1000].location];
    // Un demi-caractère (emoji coupé par la page) rendrait illisible le compte rendu de toutes les sources.
    return [s stringByReplacingOccurrencesOfString:@"[\\uD800-\\uDFFF]" withString:@"\uFFFD" options:NSRegularExpressionSearch range:NSMakeRange(0, s.length)];
}

/// Au-delà, ce n'est pas une pochette.
static BOOL isArt(id data) { return [data isKindOfClass:NSData.class] && [data length] > 0 && [data length] <= 30000000; }

static id field(Source *s, NSString *name) {
    return s.info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:name]];
}

static void ask(Source *s, SEL what, void (^done)(id)) {
    // Absent sur certains macOS : on se passe de cette information.
    if (![s.request respondsToSelector:what]) return dispatch_async(dispatch_get_main_queue(), ^{ done(nil); });
    ((void (*)(id, SEL, id))objc_msgSend)(s.request, what, ^(id answer, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(error ? nil : answer); });
    });
}

static NSString *identifierOf(id client) {
    return client ? [NSString stringWithFormat:@"%@|%@", property(client, @"bundleIdentifier"), property(client, @"processIdentifier")] : @"";
}

static Source *makeSource(id client) {
    id origin = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"MROrigin"), NSSelectorFromString(@"localOrigin"));
    id path = ((id (*)(id, SEL, id, id, id))objc_msgSend)([NSClassFromString(@"MRPlayerPath") alloc],
        NSSelectorFromString(@"initWithOrigin:client:player:"), origin, client, nil);
    Source *s = [Source new];
    s.client = client;
    s.identifier = identifierOf(client);
    s.request = ((id (*)(id, SEL, id))objc_msgSend)([NSClassFromString(@"MRNowPlayingRequest") alloc],
        NSSelectorFromString(@"initWithPlayerPath:"), path);
    return s;
}

// MARK: Images

static void fetchArt(Source *s, NSString *media) {
    if (![media isEqualToString:s.artFor] || sources[s.identifier] != s) return;
    ask(s, askArt, ^(id artwork) {
        NSData *data = property(artwork, @"imageData");
        if (!isArt(data)) return;
        if (![media isEqualToString:s.artFor] || [data isEqualToData:s.art]) return;
        s.art = data;
        report();
    });
}

static NSData *artOf(Source *s) {
    NSData *joined = field(s, @"ArtworkData");
    if (isArt(joined)) return joined;
    NSString *media = [NSString stringWithFormat:@"%@|%@", field(s, @"Title"), field(s, @"Artist")];
    if (![media isEqualToString:s.artFor]) {
        s.artFor = media;
        s.art = nil;
        // Le navigateur télécharge l'image après avoir annoncé le titre : on redemande un peu plus tard.
        for (NSNumber *delay in @[@0.3, @1.2, @3, @8, @20])
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay.doubleValue * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ fetchArt(s, media); });
    }
    return s.art;
}

// MARK: Compte rendu

static NSMutableDictionary *describe(Source *s) {
    NSString *title = text(field(s, @"Title"));
    if (!title.length) return nil;
    BOOL next = NO, previous = NO;
    for (id c in s.commands) {
        if (![property(c, @"enabled") boolValue]) continue;
        int command = [property(c, @"command") intValue];
        next |= command == 4;
        previous |= command == 5;
    }
    pid_t pid = [property(s.client, @"processIdentifier") intValue];
    id duration = field(s, @"Duration");
    NSDate *stamp = field(s, @"Timestamp");
    NSMutableDictionary *d = [@{
        @"id": s.identifier,
        @"title": title, @"artist": text(field(s, @"Artist")), @"album": text(field(s, @"Album")),
        @"bundle": property(s.client, @"parentApplicationBundleIdentifier") ?: property(s.client, @"bundleIdentifier") ?: @"",
        // Safari joue ses vidéos dans un processus à part : on remonte à l'app qui l'a lancé.
        @"pid": @(responsiblePid && pid > 0 ? responsiblePid(pid) : pid),
        @"duration": @(finite(duration)),
        @"live": @((BOOL)([field(s, @"IsAlwaysLive") boolValue] || (duration && !isfinite([duration doubleValue])))),
        @"elapsed": @(finite(field(s, @"ElapsedTime"))),
        @"measured": @([stamp isKindOfClass:NSDate.class] ? stamp.timeIntervalSince1970 : 0),
        @"rate": @(finite(field(s, @"PlaybackRate"))),
        @"next": @(next), @"previous": @(previous),
    } mutableCopy];
    NSData *art = artOf(s);
    if (art.length) d[@"artKey"] = [NSString stringWithFormat:@"%lu-%lu", (unsigned long)art.length, (unsigned long)art.hash];
    return d;
}

static NSString *serialize(NSString *active, NSArray *list) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"active": active, @"sources": list} options:NSJSONWritingSortedKeys error:nil];
    return json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : nil;
}

static void emit(NSString *active) {
    NSMutableArray<NSMutableDictionary *> *list = [NSMutableArray array];
    for (NSString *key in [sources.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSMutableDictionary *d = describe(sources[key]);
        if (d) [list addObject:d];
        // Plus rien à lire : l'app oublie cette source, il faudra lui renvoyer l'image.
        else sources[key].sentArt = nil;
    }
    NSString *line = serialize(active, list);
    if (!line || [line isEqualToString:lastLine]) return;
    lastLine = line;

    // Chaque image n'est envoyée qu'une fois.
    BOOL hasArt = NO;
    for (NSMutableDictionary *d in list) {
        Source *s = sources[d[@"id"]];
        if (!d[@"artKey"] || [d[@"artKey"] isEqualToString:s.sentArt]) continue;
        s.sentArt = d[@"artKey"];
        d[@"art"] = [artOf(s) base64EncodedStringWithOptions:0];
        hasArt = YES;
    }
    if (hasArt) line = serialize(active, list);
    puts(line.UTF8String);
    fflush(stdout);
}

static void report(void) {
    dispatch_queue_t q = dispatch_get_main_queue();
    getClient(q, ^(id activeClient) {
        getClients(q, ^(NSArray *clients) {
            NSString *active = identifierOf(activeClient);
            NSMutableSet *present = [NSMutableSet set];
            for (id c in clients) {
                NSString *key = identifierOf(c);
                [present addObject:key];
                if (!sources[key]) sources[key] = makeSource(c);
            }
            for (NSString *key in sources.allKeys) if (![present containsObject:key]) [sources removeObjectForKey:key];

            dispatch_group_t group = dispatch_group_create();
            for (Source *s in sources.allValues) {
                dispatch_group_enter(group);
                ask(s, askInfo, ^(id info) { s.info = [info isKindOfClass:NSDictionary.class] ? info : nil; dispatch_group_leave(group); });
                dispatch_group_enter(group);
                ask(s, askCommands, ^(id commands) { if ([commands isKindOfClass:NSArray.class]) s.commands = commands; dispatch_group_leave(group); });
            }
            // Une app bloquée ne doit pas retenir les autres : au bout d'une seconde, on envoie ce qu'on a.
            __block BOOL sent = NO;
            void (^finish)(void) = ^{ if (!sent) { sent = YES; emit(active); } };
            dispatch_group_notify(group, q, finish);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), q, finish);
        });
    });
}

/// Un changement de morceau déclenche une dizaine de notifications : on n'en traite que la dernière.
static void reportSoon(void) {
    NSUInteger g = ++generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (g == generation) report(); });
}

// MARK: Commandes

static void send(NSString *key, unsigned command, NSDictionary *options) {
    Source *s = sources[key];
    if (!s) return;
    ((void (*)(id, SEL, unsigned, id, id, id))objc_msgSend)(s.request, sendCommand, command, options, dispatch_get_main_queue(),
        ^(void *a, void *b) { reportSoon(); });
}

static void handle(NSString *line) {
    NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
    if (words.count == 3 && [words[0] isEqualToString:@"command"]) send(words[1], words[2].intValue, @{});
    if (words.count == 3 && [words[0] isEqualToString:@"seek"]) send(words[1], 24, @{positionOption: @(words[2].doubleValue)});
    if ([words[0] isEqualToString:@"refresh"]) {
        // L'app a pu manquer des lignes (Mac en veille) : on renvoie tout, images comprises.
        lastLine = nil;
        for (Source *s in sources.allValues) s.sentArt = nil;
    }
    reportSoon();
}

__attribute__((visibility("default"))) void encoche_media_link(void) {
    @autoreleasepool {
        void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
        if (!h) exit(2);
        getClient = dlsym(h, "MRMediaRemoteGetNowPlayingClient");
        getClients = dlsym(h, "MRMediaRemoteGetNowPlayingClients");
        registerNotes = dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
        responsiblePid = dlsym(RTLD_DEFAULT, "responsibility_get_pid_responsible_for_pid");
        NSString *__unsafe_unretained *option = (NSString *__unsafe_unretained *)dlsym(h, "kMRMediaRemoteOptionPlaybackPosition");
        positionOption = option ? *option : @"kMRMediaRemoteOptionPlaybackPosition";
        askInfo = NSSelectorFromString(@"requestNowPlayingInfoWithCompletion:");
        askCommands = NSSelectorFromString(@"requestSupportedCommandsWithCompletion:");
        askArt = NSSelectorFromString(@"requestNowPlayingItemArtworkWithCompletion:");
        sendCommand = NSSelectorFromString(@"sendCommand:options:queue:completion:");

        // Rien de tout ça n'est documenté : s'il manque quoi que ce soit, on s'arrête et l'app passe au secours.
        Class request = NSClassFromString(@"MRNowPlayingRequest");
        BOOL complete = getClient && getClients && registerNotes
            && [NSClassFromString(@"MROrigin") respondsToSelector:NSSelectorFromString(@"localOrigin")]
            && [NSClassFromString(@"MRPlayerPath") instancesRespondToSelector:NSSelectorFromString(@"initWithOrigin:client:player:")]
            && [request instancesRespondToSelector:NSSelectorFromString(@"initWithPlayerPath:")]
            && [request instancesRespondToSelector:askInfo] && [request instancesRespondToSelector:sendCommand];
        if (!complete) exit(3);
        sources = [NSMutableDictionary dictionary];

        [NSNotificationCenter.defaultCenter addObserverForName:nil object:nil queue:nil usingBlock:^(NSNotification *n) {
            if ([n.name containsString:@"MRMediaRemote"]) dispatch_async(dispatch_get_main_queue(), ^{ reportSoon(); });
        }];
        registerNotes(dispatch_get_main_queue());

        // L'entrée se ferme quand Encoche s'arrête, même brutalement : on s'arrête avec elle.
        NSMutableData *buffer = [NSMutableData data];
        dispatch_source_t input = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(input, ^{
            char bytes[1024];
            ssize_t n = read(STDIN_FILENO, bytes, sizeof bytes);
            if (n <= 0) exit(0);
            [buffer appendBytes:bytes length:n];
            const char *p;
            while ((p = memchr(buffer.bytes, '\n', buffer.length))) {
                NSUInteger length = p - (const char *)buffer.bytes;
                NSString *line = [[NSString alloc] initWithBytes:buffer.bytes length:length encoding:NSUTF8StringEncoding];
                [buffer replaceBytesInRange:NSMakeRange(0, length + 1) withBytes:NULL length:0];
                if (line.length) handle(line);
            }
        });
        dispatch_resume(input);
        report();
        CFRunLoopRun();
    }
}

// media-command.c: sends one MediaRemote command in a tvOS simulator, as Siri and Control
// Center send theirs (docs/testing.md, Media commands). Built and run by
// scripts/sim/media-command.py with `simctl spawn`; simulator only.
//
// MediaRemote is a private framework, so its calls are looked up with dlsym, the way WebKit's
// own MediaRemoteSPI.h declares them. mediaremoted drops commands from a client without the
// com.apple.mediaremote.send-commands entitlement, which the script embeds as the simulator's
// simulated entitlements (an __entitlements section; a signature that carries it is refused).
//
//   media-command <bundle id> <command number> [skip|position <seconds>]
//   media-command now-playing <command number> [skip|position <seconds>]
//
// The first form sends to that bundle's player (`com.apple.WebKit.GPU` is WebKit's player of a
// page's media); the second to whatever mediaremoted takes as the now playing app.

#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef Boolean (*SendFn)(uint32_t, CFDictionaryRef);
typedef Boolean (*SendToAppFn)(uint32_t, CFDictionaryRef, void *, CFStringRef, uint32_t, dispatch_queue_t,
                               void (^)(uint32_t, CFArrayRef));
typedef void *(*OriginFn)(void);

int main(int argc, char **argv) {
    if (argc != 3 && argc != 5) {
        fprintf(stderr, "usage: media-command <bundle id>|now-playing <command> [skip|position <seconds>]\n");
        return 2;
    }
    void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!mr) {
        fprintf(stderr, "MediaRemote did not load: %s\n", dlerror());
        return 1;
    }
    uint32_t command = (uint32_t)strtoul(argv[2], NULL, 10);
    CFMutableDictionaryRef options = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks,
                                                               &kCFTypeDictionaryValueCallBacks);
    if (argc == 5) {
        const char *name = strcmp(argv[3], "skip") == 0 ? "kMRMediaRemoteOptionSkipInterval"
                                                        : "kMRMediaRemoteOptionPlaybackPosition";
        CFStringRef *key = (CFStringRef *)dlsym(mr, name);
        double seconds = atof(argv[4]);
        CFNumberRef value = CFNumberCreate(NULL, kCFNumberDoubleType, &seconds);
        if (!key) {
            fprintf(stderr, "no %s\n", name);
            return 1;
        }
        CFDictionarySetValue(options, *key, value);
        CFRelease(value);
    }

    if (strcmp(argv[1], "now-playing") == 0) {
        SendFn send = (SendFn)dlsym(mr, "MRMediaRemoteSendCommand");
        if (!send) return 1;
        Boolean sent = send(command, options);
        printf("command %u to the now playing app: %s\n", command, sent ? "sent" : "not sent");
        // mediaremoted reads the sender's entitlements after the call; stay alive for it.
        sleep(1);
        return sent ? 0 : 1;
    }

    SendToAppFn sendToApp = (SendToAppFn)dlsym(mr, "MRMediaRemoteSendCommandToApp");
    OriginFn localOrigin = (OriginFn)dlsym(mr, "MRMediaRemoteGetLocalOrigin");
    if (!sendToApp || !localOrigin) return 1;
    CFStringRef app = CFStringCreateWithCString(NULL, argv[1], kCFStringEncodingUTF8);
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block int status = 1;
    Boolean sent = sendToApp(command, options, localOrigin(), app, 0, dispatch_queue_create("media-command", NULL),
                             ^(uint32_t error, CFArrayRef statuses) {
        // error 0 and a status of 0 (success) mean the player's handler took it; error 1: no
        // player of that bundle.
        long first = -1;
        if (statuses && CFArrayGetCount(statuses) > 0) {
            CFNumberGetValue((CFNumberRef)CFArrayGetValueAtIndex(statuses, 0), kCFNumberLongType, &first);
        }
        printf("command %u to %s: error %u, status %ld\n", command, argv[1], error, first);
        status = error == 0 && first == 0 ? 0 : 1;
        dispatch_semaphore_signal(done);
    });
    if (!sent) {
        printf("command %u to %s: not sent\n", command, argv[1]);
        return 1;
    }
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC))) {
        printf("command %u to %s: no answer in 5 s\n", command, argv[1]);
        return 1;
    }
    return status;
}

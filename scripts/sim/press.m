// Presses one key of an Apple TV simulator's keyboard, which tvOS takes as the Siri Remote, without a
// window in front. Use it through scripts/sim/press.sh, which builds it.
//
//   press <developer dir> <udid> <HID usage> <seconds held>
//
// It sends Xcode's own keyboard message (IndigoHIDMessageForKeyboardArbitrary) through SimulatorKit's
// SimDeviceLegacyHIDClient, as idb does (MIT, github.com/facebook/idb). Both are private and have moved
// between Xcodes, so they are looked up by name. A simulator that has stopped taking presses gives no error
// (docs/bugs/2026-11-15-sim-stops-taking-key-presses.md): the pool's claim finds that and reboots it.

#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/message.h>

static int fail(NSString *why) {
    fprintf(stderr, "press: %s\n", why.UTF8String);
    return 1;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 5) return fail(@"usage: press <developer dir> <udid> <HID usage> <seconds held>");
        NSString *developer = @(argv[1]);
        void *kit = NULL;
        dlopen("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator", RTLD_NOW);
        for (NSString *place in @[ @"../SharedFrameworks", @"Library/PrivateFrameworks" ]) {
            NSString *path = [NSString stringWithFormat:@"%@/%@/SimulatorKit.framework/SimulatorKit", developer, place];
            if (!kit) kit = dlopen(path.UTF8String, RTLD_NOW);
        }
        Class context = NSClassFromString(@"SimServiceContext");
        Class client = objc_lookUpClass("SimulatorKit.SimDeviceLegacyHIDClient");
        void *(*message)(int usage, int direction) = kit ? dlsym(kit, "IndigoHIDMessageForKeyboardArbitrary") : NULL;
        if (!context || !client || !message) return fail(@"this Xcode's SimulatorKit has no keyboard to send to");

        NSError *error = nil;
        id service = ((id(*)(id, SEL, id, NSError **))objc_msgSend)(
            context, sel_registerName("sharedServiceContextForDeveloperDir:error:"), developer, &error);
        id set = ((id(*)(id, SEL, NSError **))objc_msgSend)(service, sel_registerName("defaultDeviceSetWithError:"), &error);
        id device = nil;
        for (id each in [set valueForKey:@"devices"]) {
            if ([[[each valueForKey:@"UDID"] UUIDString] caseInsensitiveCompare:@(argv[2])] == NSOrderedSame) device = each;
        }
        if (!device) return fail([NSString stringWithFormat:@"no simulator %s %@", argv[2], error ?: @""]);
        id keyboard = ((id(*)(id, SEL, id, NSError **))objc_msgSend)(
            [client alloc], sel_registerName("initWithDevice:error:"), device, &error);
        if (!keyboard) return fail([NSString stringWithFormat:@"no connection, is the simulator booted? %@", error ?: @""]);

        for (int direction = 1; direction <= 2; direction++) {  // down, up
            dispatch_semaphore_t sent = dispatch_semaphore_create(0);
            __block NSError *refused = nil;
            ((void (*)(id, SEL, void *, BOOL, id, id))objc_msgSend)(
                keyboard, sel_registerName("sendWithMessage:freeWhenDone:completionQueue:completion:"),
                message(atoi(argv[3]), direction), YES, dispatch_get_global_queue(0, 0), ^(NSError *problem) {
                  refused = problem;
                  dispatch_semaphore_signal(sent);
                });
            if (dispatch_semaphore_wait(sent, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC))) return fail(@"no answer in 5 s");
            if (refused) return fail(refused.description);
            if (direction == 1) [NSThread sleepForTimeInterval:atof(argv[4])];
        }
        return 0;
    }
}

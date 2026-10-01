#import <AppKit/AppKit.h>

static NSString *runDirectory;
static id productionDelegate;

static void record(NSString *event) {
    NSMutableArray *windows = [NSMutableArray array];
    for (NSWindow *window in NSApp.windows) {
        if (window.visible) [windows addObject:@{@"title": window.title ?: @"", @"level": @(window.level), @"hasSheet": @(window.attachedSheet != nil)}];
    }
    NSDictionary *row = @{@"event": event, @"pid": @(NSProcessInfo.processInfo.processIdentifier), @"time": @([NSDate date].timeIntervalSince1970), @"activationPolicy": @(NSApp.activationPolicy), @"visibleWindows": windows};
    NSData *data = [NSJSONSerialization dataWithJSONObject:row options:NSJSONWritingSortedKeys error:nil];
    NSString *path = [runDirectory stringByAppendingPathComponent:@"events.jsonl"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    [handle seekToEndOfFile];
    [handle writeData:data];
    [handle writeData:[@"\n" dataUsingEncoding:NSUTF8StringEncoding]];
    [handle closeFile];
}

@interface EntryFixtureDelegate : NSObject <NSApplicationDelegate>
@end
@implementation EntryFixtureDelegate
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    Class appDelegateClass = NSClassFromString(@"BalloonSpace.AppDelegate");
    if (!appDelegateClass) { record(@"production-class-not-found"); [NSApp terminate:nil]; return; }
    productionDelegate = [[appDelegateClass alloc] init];
    SEL open = NSSelectorFromString(@"openSettings");
    if (![productionDelegate respondsToSelector:open]) { record(@"settings-selector-not-found"); [NSApp terminate:nil]; return; }
    // Call the real settings entry, while keeping its application startup out of this fixture.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [productionDelegate performSelector:open];
#pragma clang diagnostic pop
    record(@"settings-opened-through-production-delegate");
    [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        record(@"state");
        if ([[NSFileManager defaultManager] fileExistsAtPath:[runDirectory stringByAppendingPathComponent:@"stop"]]) { record(@"stop-requested"); [NSApp terminate:nil]; }
    }];
    [NSTimer scheduledTimerWithTimeInterval:180 repeats:NO block:^(NSTimer *timer) { record(@"automatic-timeout"); [NSApp terminate:nil]; }];
}
- (void)applicationWillTerminate:(NSNotification *)notification { record(@"application-will-terminate"); }
@end

int fixture_entry(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 2) return 2;
        runDirectory = [NSString stringWithUTF8String:argv[1]];
        [NSApplication sharedApplication];
        EntryFixtureDelegate *delegate = [EntryFixtureDelegate new];
        NSApp.delegate = delegate;
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp run];
        return 0;
    }
}

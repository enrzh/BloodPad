#import <AppKit/AppKit.h>
#import "BloodPad.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

// Internal injection point. Never send a launch request to the real workspace.
extern NSString *BPDisplayName(NSURL *, NSDictionary *, NSArray *, NSString *);
extern int32_t BPStart(NSString *, id);
extern int32_t BPRequest(NSString *, id, BPCompletion, void *);

#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "line %d: %s\n", __LINE__, #expr); exit(1); } } while (0)
#define PATH(s) (const uint8_t *)[(s) UTF8String], [(s) lengthOfBytesUsingEncoding:NSUTF8StringEncoding]

static NSString *fixture(NSString *root, NSString *relative, NSDictionary *extra) {
    NSString *path = [root stringByAppendingPathComponent:relative];
    NSString *contents = [path stringByAppendingPathComponent:@"Contents"];
    NSString *bin = [contents stringByAppendingPathComponent:@"MacOS"];
    NSFileManager *fm = NSFileManager.defaultManager;
    CHECK([fm createDirectoryAtPath:bin withIntermediateDirectories:YES attributes:nil error:NULL]);
    NSMutableDictionary *info = [@{@"CFBundlePackageType":@"APPL", @"CFBundleExecutable":@"stub"} mutableCopy];
    [info addEntriesFromDictionary:extra];
    CHECK([info writeToFile:[contents stringByAppendingPathComponent:@"Info.plist"] atomically:YES]);
    NSString *stub = [bin stringByAppendingPathComponent:@"stub"];
    CHECK([fm createFileAtPath:stub contents:[@"fixture" dataUsingEncoding:NSUTF8StringEncoding]
                     attributes:@{NSFilePosixPermissions:@0755}]);
    return path;
}

static NSString *readText(BPData *scan, uint64_t i, uint32_t field) {
    uint64_t n = bp_read(scan, i, field, NULL, 0);
    NSMutableData *data = [NSMutableData dataWithLength:n];
    CHECK(bp_read(scan, i, field, data.mutableBytes, n) == n);
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static void checkPath(NSString *actual, NSString *expected) {
    struct stat a, b;
    CHECK(stat(actual.fileSystemRepresentation, &a) == 0);
    CHECK(stat(expected.fileSystemRepresentation, &b) == 0);
    CHECK(a.st_dev == b.st_dev && a.st_ino == b.st_ino);
    if (![actual isEqual:expected]) {
        fprintf(stderr, "path mismatch: actual=%s expected=%s NFC-equal=%d NFD-actual=%d\n",
                actual.UTF8String, expected.UTF8String,
                [actual.precomposedStringWithCanonicalMapping isEqual:expected],
                [actual isEqual:expected.decomposedStringWithCanonicalMapping]);
    }
    CHECK([actual isEqual:expected]);
    CHECK(strcmp(actual.UTF8String, expected.UTF8String) == 0);
}

@interface FakeWorkspace : NSObject
@property(copy) NSString *expected;
@property BOOL fail;
@end
@implementation FakeWorkspace
- (void)openApplicationAtURL:(NSURL *)url configuration:(NSWorkspaceOpenConfiguration *)config
           completionHandler:(void (^)(NSRunningApplication *, NSError *))reply {
    CHECK(config.activates);
    CHECK(!config.createsNewApplicationInstance);
    CHECK(url.isFileURL);
    checkPath(url.path, self.expected);
    if (self.fail) reply(nil, [NSError errorWithDomain:@"fixture" code:1 userInfo:nil]);
    else reply(NSRunningApplication.currentApplication, nil);
}
@end

static void completed(void *context, int32_t success, const char *error) {
    int *state = context;
    CHECK(*state == 0 && NSThread.isMainThread);
    CHECK(success ? error == NULL : error && strlen(error));
    *state = success ? 1 : -1;
}

static void checkSymbols(void) {
    uint8_t pixels[64*64*4];
    CHECK(!bp_symbol(0, pixels, sizeof pixels - 1));
    CHECK(!bp_symbol(UINT32_MAX, pixels, sizeof pixels));
    for (unsigned i = 0; i < 10; ++i) {
        memset(pixels, 0, sizeof pixels);
        CHECK(bp_symbol(i, pixels, sizeof pixels));
        int left = 64, right = -1, top = 64, bottom = -1, solid = 0;
        for (int y = 0; y < 64; ++y) for (int x = 0; x < 64; ++x) {
            uint8_t *p = pixels + 4*(64*y+x);
            if (p[3] < 32) continue;
            CHECK(p[0] == 255 && p[1] == 255 && p[2] == 255);
            left = MIN(left,x); right = MAX(right,x);
            top = MIN(top,y); bottom = MAX(bottom,y);
            solid += p[3] > 200;
        }
        CHECK(solid > 150 && left >= 1 && top >= 1 && right < 63 && bottom < 63);
        CHECK(abs(left+right-63) <= 2 && abs(top+bottom-63) <= 2);
    }
}

extern NSString *BPIconName(uint32_t);
static void checkAppIcons(void) {
    NSArray *names = @[@"ruby", @"classic", @"ruby-solid", @"classic-solid"];
    NSMutableSet *seen = [NSMutableSet set];
    uint8_t pixels[128*128*4];
    for (uint32_t i = 0; i < names.count; ++i) {
        CHECK([BPIconName(i) isEqual:names[i]]);
        memset(pixels, 0, sizeof pixels);
        CHECK(bp_badge_pixels(i, pixels, sizeof pixels));
        // Transparent margin, opaque centre. Every style is a distinct picture.
        CHECK(pixels[3] == 0 && pixels[4*(128*64+64)+3] > 250);
        [seen addObject:[NSData dataWithBytes:pixels length:sizeof pixels]];
        if (i < 2) continue;
        // Solid styles carry one flat colour across a tile, no gradient or gloss.
        for (int y = 32; y < 44; ++y) for (int x = 32; x < 44; ++x)
            CHECK(!memcmp(pixels + 4*(128*y+x), pixels + 4*(128*38+38), 4));
    }
    CHECK(seen.count == 4);
    CHECK(!BPIconName(4) && !bp_badge(4) && !bp_badge_pixels(4, pixels, sizeof pixels));
    CHECK(!bp_badge_pixels(0, pixels, sizeof pixels - 1) && !bp_badge_pixels(0, NULL, 0));
}

@interface BPMenuProbe : NSObject
@property(nonatomic) NSInteger tag;
@end
@implementation BPMenuProbe
- (void)pick:(NSMenuItem *)item { self.tag = item.tag; }
@end

extern NSMenu *BPTileMenu(id, BOOL);
static void checkMenu(void) {
    BPMenuProbe *probe = [BPMenuProbe new];
    NSMenu *menu = BPTileMenu(probe, YES);
    CHECK(menu.numberOfItems == 3 && menu.itemArray[1].isSeparatorItem);
    CHECK(menu.itemArray[0].enabled && menu.itemArray[2].enabled);
    [NSApplication sharedApplication];
    [menu performActionForItemAtIndex:0];
    CHECK(probe.tag == 1);
    [menu performActionForItemAtIndex:2];
    CHECK(probe.tag == 2);
    CHECK(!BPTileMenu(probe, NO).itemArray[2].enabled);
    CHECK(!bp_menu(1)); // Never tracks while another app is active.
}

extern int BPPanelKey(BOOL, BOOL, BOOL, NSUInteger, NSUInteger);
// Exercise the real event handlers without registering observers or opening windows.
@interface BPTestInput : NSObject
@property(nonatomic) BOOL hasMarkedText;
@end
@implementation BPTestInput
@end

@interface BPTestPanel : NSObject
@property(nonatomic, strong) BPTestInput *firstResponder;
@property(nonatomic) NSUInteger hides;
@end
@implementation BPTestPanel
- (BOOL)isVisible { return self.hides == 0; }
- (void)orderOut:(id)sender { self.hides++; }
@end

@interface BPTestApp : NSObject
@end
@implementation BPTestApp
- (pid_t)processIdentifier { return 1234567; }
- (BOOL)isActive { return YES; }
@end

@interface BPPanelEvents : NSObject
@property(nonatomic, weak) NSWindow *panel;
- (NSEvent *)filterKey:(NSEvent *)event active:(BOOL)active keyWindow:(NSWindow *)keyWindow;
@property(nonatomic, strong) NSMutableArray<NSNumber *> *queue;
@property(nonatomic) BOOL shown;
- (void)reopen:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply;
- (void)resigned:(NSNotification *)note;
- (void)activated:(NSNotification *)note;
@end

static void checkCompositionEscape(void) {
    BPPanelEvents *events = [BPPanelEvents new];
    events.queue = [NSMutableArray array];
    events.shown = YES;
    BPTestPanel *panel = [BPTestPanel new];
    panel.firstResponder = [BPTestInput new];
    events.panel = (id)panel;
    NSEvent *escape = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil characters:@"\033"
        charactersIgnoringModifiers:@"\033" isARepeat:NO keyCode:53];
    CHECK(escape != nil);
    panel.firstResponder.hasMarkedText = YES;
    CHECK([events filterKey:escape active:YES keyWindow:(id)panel] == escape);
    CHECK(events.queue.count == 0);
    panel.firstResponder.hasMarkedText = NO;
    BPTestPanel *other = [BPTestPanel new];
    CHECK([events filterKey:escape active:YES keyWindow:(id)other] == escape);
    CHECK([events filterKey:escape active:NO keyWindow:(id)panel] == escape);
    CHECK([events filterKey:escape active:YES keyWindow:(id)panel] == nil);
    CHECK([events.queue isEqual:@[@3]]);
}

static void checkReopenAcrossFocusLoss(void) {
    BPPanelEvents *events = [BPPanelEvents new];
    events.queue = [NSMutableArray array];
    BPTestPanel *panel = [BPTestPanel new];
    events.panel = (id)panel;
    events.shown = YES;
    [events resigned:nil];
    CHECK(!events.shown && !panel.isVisible && panel.hides == 1);
    [events resigned:nil];
    [events reopen:nil reply:nil];
    CHECK(([events.queue isEqual:@[@2, @1]]));
    // A delayed workspace notification for the original switch is not a new resign.
    NSNotification *activation = [NSNotification notificationWithName:NSWorkspaceDidActivateApplicationNotification
        object:nil userInfo:@{NSWorkspaceApplicationKey: [BPTestApp new]}];
    [events activated:activation];
    CHECK(([events.queue isEqual:@[@2, @1]]));
    // Another app takes focus before Blood has shown the queued reopen.
    [events resigned:nil];
    [events resigned:nil];
    CHECK(([events.queue isEqual:@[@2, @1, @2]]));
    CHECK(panel.hides == 1);
    [events reopen:nil reply:nil];
    CHECK(([events.queue isEqual:@[@2, @1, @2, @1]]));

    [events.queue removeAllObjects];
    events.shown = YES;
    panel.hides = 0;
    [events activated:activation];
    CHECK(!events.shown && panel.hides == 1 && [events.queue isEqual:@[@2]]);

    // Poll after opening, then drain the loss either before or with the next reopen.
    for (NSNumber *split in @[@NO, @YES]) {
        [events.queue removeAllObjects];
        [events reopen:nil reply:nil];
        CHECK([events.queue isEqual:@[@1]]);
        [events.queue removeAllObjects];
        events.shown = YES;
        panel.hides = 0;
        [events resigned:nil];
        CHECK(!events.shown && !panel.isVisible && panel.hides == 1);
        CHECK([events.queue isEqual:@[@2]]);
        if (split.boolValue) [events.queue removeAllObjects];
        [events reopen:nil reply:nil];
        [events activated:activation];
        NSArray *expected = split.boolValue ? @[@1] : @[@2, @1];
        CHECK([events.queue isEqual:expected] && !events.shown && panel.hides == 1);
    }
}

int main(void) {
    @autoreleasepool {
        checkSymbols();
        checkAppIcons();
        checkMenu();
        checkCompositionEscape();
        checkReopenAcrossFocusLoss();
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *root = [[fm.currentDirectoryPath stringByAppendingPathComponent:@".blood/build"] stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        CHECK([fm createDirectoryAtPath:root withIntermediateDirectories:NO attributes:nil error:NULL]);
        atexit_b(^{
            @autoreleasepool {
                if ([fm fileExistsAtPath:root]) [fm removeItemAtPath:root error:NULL];
            }
        });
        NSString *prefs = [root stringByAppendingPathComponent:@"test.plist"];
        BPData *records = bp_load(PATH(prefs));
        CHECK(records && bp_count(records) == 0);
        bp_add(records, PATH(@"v1"), PATH(@"0101"), PATH(@""));
        bp_add(records, PATH(@"fixture.test"), PATH(@"/Test.app"), PATH(@"Über"));
        CHECK(bp_save(records, PATH(prefs)));
        bp_release(records);
        records = bp_load(PATH(prefs));
        CHECK(records && bp_count(records) == 2);
        CHECK([readText(records, 0, 1) isEqual:@"0101"]);
        CHECK([readText(records, 1, 0) isEqual:@"fixture.test"]);
        CHECK([readText(records, 1, 2) isEqual:@"Über"]);
        bp_release(records);
        CHECK([@"broken" writeToFile:prefs atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        CHECK(!bp_load(PATH(prefs)));
        CHECK([[NSString stringWithContentsOfFile:prefs encoding:NSUTF8StringEncoding error:NULL] isEqual:@"broken"]);
        BPData *invalid = bp_decode(PATH(@"not-json"));
        CHECK([readText(invalid, 0, 0) isEqual:@"invalid"]);
        bp_release(invalid);
        NSString *preview = @"{\"draft\":true,\"prerelease\":false}";
        BPData *draft = bp_decode(PATH(preview));
        CHECK([readText(draft, 0, 0) isEqual:@"preview"]);
        bp_release(draft);
        BPData *empty = bp_scan(PATH(root));
        CHECK(empty && bp_count(empty) == 0);
        bp_release(empty);
        NSString *app = fixture(root, @"Utilities/Über.app", @{@"CFBundleIdentifier":@"test.one",
            @"CFBundleDisplayName":@"Café", @"CFBundleName":@"Ignored"});
        fixture(app, @"Contents/Helpers/Child.app", @{});
        fixture(root, @"Copy.APP", @{@"CFBundleIdentifier":@"test.one", @"CFBundleName":@"Copy Name"});
        fixture(root, @"Fallback.app", @{});
        fixture(root, @"Agent.app", @{@"LSUIElement":@YES});
        fixture(root, @"Background.app", @{@"LSBackgroundOnly":@"1"});
        fixture(root, @"Plugin.app", @{@"CFBundlePackageType":@"BNDL"});
        fixture(root, @"Bad.app", @{@"CFBundleExecutable":@42});
        NSString *broken = fixture(root, @"Broken.app", @{});
        CHECK([fm removeItemAtPath:[broken stringByAppendingPathComponent:@"Contents/MacOS/stub"] error:NULL]);
        fixture(broken, @"Child.app", @{});
        CHECK([fm createSymbolicLinkAtPath:[root stringByAppendingPathComponent:@"Link.app"]
                      withDestinationPath:app error:NULL]);
        BPData *scan = bp_scan(PATH(root));
        CHECK(scan && bp_count(scan) == 3);
        NSMutableSet *names = [NSMutableSet set];
        for (uint64_t i = 0; i < 3; i++) {
            NSString *name = readText(scan, i, BP_NAME);
            [names addObject:name];
            CHECK([readText(scan, i, BP_ID) isEqual:[name isEqual:@"Fallback"] ? @"" : @"test.one"]);
            if ([name isEqual:@"Café"]) {
                NSString *actual = readText(scan, i, BP_PATH);
                checkPath(actual, app);
            }
            uint8_t guard = 99;
            CHECK(bp_read(scan, i, BP_NAME, &guard, 1) > 1 && guard == 99);
        }
        CHECK(([names isEqual:[NSSet setWithArray:@[@"Café", @"Copy Name", @"Fallback"]]]));
        CHECK(!bp_read(scan, 3, BP_NAME, NULL, 0) && !bp_read(scan, 0, BP_PNG, NULL, 0));
        bp_release(scan);
        BPData *job = bp_begin(PATH(root));
        CHECK(job);
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
        while (!bp_ready(job) && deadline.timeIntervalSinceNow > 0) [NSThread sleepForTimeInterval:0.01];
        CHECK(bp_ready(job));
        BPData *result = bp_result(job);
        bp_release(job);
        CHECK(result && bp_count(result) == 3);
        bp_release(result);
        uint8_t pixels[128*128*4] = {0};
        CHECK(!bp_pixels(PATH(app), pixels, sizeof pixels - 1));
        CHECK(bp_pixels(PATH(app), pixels, sizeof pixels));
        int visible = 0;
        for (size_t i = 3; i < sizeof pixels; i += 4) visible |= pixels[i];
        CHECK(visible);
        CHECK(!bp_launch(PATH(broken)) && bp_launch_state() == -1);
        bp_release(NULL);
        CHECK(!bp_scan(NULL, 0) && !bp_scan(PATH(@"relative")));
        CHECK(!bp_scan((const uint8_t *)"/\0x", 3));
        CHECK(!bp_icon(PATH(broken)));
        BPData *icon = bp_icon(PATH(app));
        CHECK(icon);
        NSMutableData *png = [NSMutableData dataWithLength:bp_read(icon, 0, BP_PNG, NULL, 0)];
        CHECK(png.length > 8 && bp_read(icon, 0, BP_PNG, png.mutableBytes, png.length) == png.length);
        CHECK(!memcmp(png.bytes, "\211PNG\r\n\032\n", 8));
        bp_release(icon);
        int state = 0;
        CHECK(!bp_open(PATH(broken), completed, &state) && !state);
        CHECK(!bp_open(PATH(app), NULL, NULL));
        FakeWorkspace *fake = [FakeWorkspace new];
        fake.expected = app;
        for (int fail = 0; fail <= 1; fail++) {
            state = 0;
            fake.fail = fail;
            CHECK(BPRequest(app, fake, completed, &state));
            NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2];
            while (!state && limit.timeIntervalSinceNow > 0)
                [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
            CHECK(state == (fail ? -1 : 1));
        }
        fake.fail = NO;
        CHECK(BPStart(app, fake) && bp_launch_state() == 0);
        bp_detach();
        // Queue a marker behind the successful but now stale callback.
        int marker = 0;
        CHECK(BPRequest(app, fake, completed, &marker));
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:2];
        while (!marker && until.timeIntervalSinceNow > 0)
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        CHECK(marker == 1 && bp_launch_state() == -1);
        NSDictionary *meta = @{@"CFBundleDisplayName":@"Calculator", @"CFBundleName":@"Calculator",
            @"CFBundleDevelopmentRegion":@"en", @"CFBundleIdentifier":@"fixture.calc"};
        NSString *calc = fixture(root, @"Calculator.app", meta);
        NSString *de = [calc stringByAppendingPathComponent:@"Contents/Resources/de.lproj"];
        CHECK([fm createDirectoryAtPath:de withIntermediateDirectories:YES attributes:nil error:NULL]);
        CHECK([@{@"CFBundleName":@"Rechner"} writeToFile:[de stringByAppendingPathComponent:@"InfoPlist.strings"] atomically:YES]);
        NSURL *url = [NSURL fileURLWithPath:calc isDirectory:YES];
        CHECK([BPDisplayName(url, meta, @[@"de-DE"], @"Calculator.app") isEqual:@"Rechner"]);
        CHECK([BPDisplayName(url, meta, @[@"en-US"], @"Calculator.app") isEqual:@"Calculator"]);
        CHECK([BPDisplayName(url, meta, @[@"de-DE"], @"Taschenrechner.app") isEqual:@"Taschenrechner"]);
        CHECK([fm removeItemAtPath:root error:NULL]);
        CHECK(!bp_scan(PATH(root)));
        CHECK(BPPanelKey(YES, YES, YES, 53, 0) == 3);
        CHECK(BPPanelKey(YES, YES, YES, 43, NSEventModifierFlagCommand) == 4);
        CHECK(!BPPanelKey(YES, YES, YES, 48, NSEventModifierFlagCommand));
        CHECK(!BPPanelKey(YES, NO, YES, 53, 0));
        CHECK(!BPPanelKey(YES, YES, NO, 53, 0));
        CHECK(!BPPanelKey(NO, YES, YES, 53, 0));
        CHECK(!BPPanelKey(YES, YES, YES, 43, NSEventModifierFlagCommand | NSEventModifierFlagShift));
        BPPanelEvents *panel = [BPPanelEvents new];
        panel.queue = [NSMutableArray array];
        BPTestPanel *window = [BPTestPanel new];
        panel.panel = (id)window;
        panel.shown = YES;
        [panel reopen:nil reply:nil];
        [panel resigned:nil];
        CHECK(!panel.shown && !window.isVisible && window.hides == 1);
        [panel resigned:nil];
        [panel reopen:nil reply:nil];
        [panel reopen:nil reply:nil];
        CHECK(!panel.shown && window.hides == 1);
        CHECK(([panel.queue isEqual:@[@1, @2, @1, @1]]));
        puts("BloodPad native tests passed");
    }
    return 0;
}

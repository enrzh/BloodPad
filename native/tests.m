#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import "BloodPad.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

// Internal injection point. Never send a launch request to the real workspace.
extern NSString *BPDisplayName(NSURL *, NSDictionary *, NSArray *, NSString *);
extern NSString *BPSearchKeys(NSArray<NSString *> *);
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
    // AppKit's Dock icon belongs to the main thread.
    __block int32_t away = 1;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [NSThread detachNewThreadWithBlock:^{ away = bp_badge(0) | bp_badge_pixels(0, NULL, 0); dispatch_semaphore_signal(done); }];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    CHECK(!away);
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

extern void BPAddMoves(NSMenu *, id, NSArray *);
static void addMove(BPData *rows, const char *label, const char *kind) {
    bp_add(rows, (const uint8_t *)label, strlen(label), (const uint8_t *)kind, strlen(kind), (const uint8_t *)"", 0);
}
static void checkMoves(void) {
    BPMenuProbe *probe = [BPMenuProbe new];
    BPData *rows = bp_records();
    NSMenu *plain = BPTileMenu(probe, YES);
    BPAddMoves(plain, probe, (__bridge NSArray *)rows);
    CHECK(plain.numberOfItems == 3); // Nowhere to go, no entry.
    addMove(rows, "Büro", "folder");
    addMove(rows, "Spiele", "folder");
    addMove(rows, "Kalender", "new");
    NSMenu *menu = BPTileMenu(probe, YES);
    BPAddMoves(menu, probe, (__bridge NSArray *)rows);
    CHECK(menu.numberOfItems == 5 && menu.itemArray[1].isSeparatorItem && menu.itemArray[3].isSeparatorItem);
    CHECK(menu.itemArray[0].tag == 1 && menu.itemArray[4].tag == 2);
    NSMenu *places = menu.itemArray[2].submenu;
    CHECK(menu.itemArray[2].enabled && places.numberOfItems == 4 && places.itemArray[2].isSeparatorItem);
    CHECK([places.itemArray[0].title isEqual:@"Büro"] && places.itemArray[1].enabled);
    [places performActionForItemAtIndex:1];
    CHECK(probe.tag == 101);
    NSMenu *partners = places.itemArray[3].submenu;
    CHECK(partners.numberOfItems == 1 && [partners.itemArray[0].title isEqual:@"Kalender"]);
    [partners performActionForItemAtIndex:0];
    CHECK(probe.tag == 102);
    bp_release(rows);
    // Without folders only a new one is on offer.
    rows = bp_records();
    addMove(rows, "Kalender", "new");
    menu = BPTileMenu(probe, YES);
    BPAddMoves(menu, probe, (__bridge NSArray *)rows);
    CHECK(menu.itemArray[2].submenu.numberOfItems == 1 && menu.itemArray[2].submenu.itemArray[0].submenu);
    bp_menu_moves(rows);
    bp_release(rows);
    CHECK(!bp_menu(1));
}

extern NSArray<NSString *> *BPLanguages;
extern BOOL BPEnglish(NSArray<NSString *> *);
static void checkLanguage(void) {
    for (NSString *tag in @[@"de", @"de-DE", @"de_AT", @"DE-ch", @"de-Latn-DE"]) {
        CHECK(!BPEnglish(@[tag, @"en-US"]) && bp_english(PATH(tag)) == 0);
    }
    for (NSString *tag in @[@"en", @"en-DE", @"fr-FR", @"zh-Hans", @"den", @"nds-DE", @"-"]) {
        CHECK(BPEnglish(@[tag, @"de-DE"]) && bp_english(PATH(tag)) == 1);
    }
    CHECK(BPEnglish(@[]) && BPEnglish(nil) && bp_english((const uint8_t *)"\xff", 1) == 1);
    NSDictionary *texts = @{
        @"en-GB":@[@"Open", @"Move to Folder", @"New Folder with", @"Hide from BloodPad"],
        @"de-DE":@[@"Öffnen", @"In Ordner verschieben", @"Neuer Ordner mit", @"Aus BloodPad ausblenden"]};
    BPMenuProbe *probe = [BPMenuProbe new];
    BPData *rows = bp_records();
    addMove(rows, "Büro", "folder");
    addMove(rows, "Mail", "new");
    for (NSString *tag in texts) {
        BPLanguages = @[tag];
        CHECK(bp_english(NULL, 0) == [tag hasPrefix:@"en"]);
        NSMenu *menu = BPTileMenu(probe, YES);
        BPAddMoves(menu, probe, (__bridge NSArray *)rows);
        NSMenu *places = menu.itemArray[2].submenu;
        CHECK(([@[menu.itemArray[0].title, menu.itemArray[2].title, places.itemArray[2].title,
                  menu.itemArray[4].title] isEqual:texts[tag]]));
        CHECK([places.itemArray[0].title isEqual:@"Büro"]); // Names are never translated.
    }
    BPLanguages = nil;
    bp_release(rows);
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

static NSArray<NSString *> *keysOf(NSString *name) {
    return [BPSearchKeys(@[name]) componentsSeparatedByString:@"\n"];
}

static void checkSearchKeys(NSString *root) {
    NSDictionary<NSString *, NSArray *> *expected = @{
        @"微信": @[@"微信", @"weixin", @"wx", @"xin"],
        @"QQ音乐": @[@"qqyinyue", @"qqyy", @"yinyue", @"yy"],
        @"网易云音乐": @[@"wangyiyunyinyue", @"wyyyy"],
        @"招商银行": @[@"zhaoshangyinhang", @"zsyh", @"yinhang"],
        @"重庆": @[@"chongqing", @"cq"],
        @"地图": @[@"ditu", @"dt"],
        @"旅行": @[@"lvxing", @"luxing", @"lx"],
        @"支付宝 Pro": @[@"支付宝Pro", @"zhifubaopro", @"zfbpro", @"pro"],
        @"ミュージック": @[@"myujikku"],
        @"카카오톡": @[@"kakaotog"],
    };
    for (NSString *name in expected) for (NSString *key in expected[name])
        if (![keysOf(name) containsObject:key]) {
            fprintf(stderr, "%s lacks %s: %s\n", name.UTF8String, key.UTF8String, BPSearchKeys(@[name]).UTF8String);
            exit(1);
        }
    // Nothing for other names, and no harm from odd ones.
    for (NSString *name in @[@"", @" ", @"WeChat", @"Über", @"Café", @"Яндекс", @"🎵"]) CHECK(!BPSearchKeys(@[name]).length);
    CHECK([BPSearchKeys(@[@"𠮷"]) hasPrefix:@"\n𠮷"]);
    unichar lone[] = {0xd842, 0x5fae};
    CHECK([keysOf([NSString stringWithCharacters:lone + 1 length:1]) containsObject:@"wei"]);
    (void)BPSearchKeys(@[[NSString stringWithCharacters:lone length:2]]);
    NSString *endless = [@"" stringByPaddingToLength:5000 withString:@"微信" startingAtIndex:0];
    CHECK(BPSearchKeys(@[endless]).length < 20000);
    CHECK(!bp_keys(NULL, 0, NULL, 0) && !bp_keys((const uint8_t *)"\xff\xfe", 2, NULL, 0) && !bp_keys(PATH(@"Mail"), NULL, 0));
    uint8_t guard = 99;
    CHECK(bp_keys(PATH(@"微信"), &guard, 1) > 1 && guard == 99);

    // The Chinese name counts in every interface language, in each spelling of its folder.
    for (NSString *loc in @[@"zh-Hans", @"zh_CN", @"zh-Hant", @"zh_TW", @"zh"]) {
        NSString *folder = [root stringByAppendingPathComponent:[@"Chinese-" stringByAppendingString:loc]];
        NSString *app = fixture(folder, @"WeChat.app", @{@"CFBundleIdentifier":@"fixture.chat", @"CFBundleName":@"WeChat",
            @"CFBundleDevelopmentRegion":@"en"});
        for (NSString *part in @[@"en", loc]) {
            NSString *dir = [app stringByAppendingFormat:@"/Contents/Resources/%@.lproj", part];
            CHECK([NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL]);
            CHECK([@{@"CFBundleDisplayName":[part isEqual:@"en"] ? @"WeChat" : @"微信"}
                writeToFile:[dir stringByAppendingPathComponent:@"InfoPlist.strings"] atomically:YES]);
        }
        NSURL *url = [NSURL fileURLWithPath:app isDirectory:YES];
        CHECK([BPDisplayName(url, @{@"CFBundleName":@"WeChat"}, @[@"de-DE"], nil) isEqual:@"WeChat"]);
        BPData *scan = bp_scan(PATH(folder));
        CHECK(scan && bp_count(scan) == 1 && [readText(scan, 0, BP_ENGLISH) isEqual:@"WeChat"]);
        NSArray *keys = [readText(scan, 0, BP_KEYS) componentsSeparatedByString:@"\n"];
        for (NSString *key in @[@"微信", @"weixin", @"wx"]) CHECK([keys containsObject:key]);
        bp_release(scan);
    }
}

extern uint64_t BPParseCount(void);
extern uint64_t BPParsedApps(void);
static uint64_t scanned(NSString *root, uint64_t rows) {
    BPData *scan = bp_scan(PATH(root));
    CHECK(scan && bp_count(scan) == rows);
    uint64_t digest = bp_digest(scan);
    CHECK(digest);
    bp_release(scan);
    return digest;
}

// A second scan reads no bundle again, and every kind of change is still found.
static void checkIndexRefresh(NSString *root) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *folder = [root stringByAppendingPathComponent:@"Index"];
    NSString *one = fixture(folder, @"One.app", @{@"CFBundleIdentifier":@"index.one"});
    fixture(folder, @"Two.app", @{@"CFBundleIdentifier":@"index.two"});
    fixture(folder, @"Sub/Three.app", @{@"CFBundleIdentifier":@"index.three"});
    bp_forget();
    CHECK(BPParsedApps() == 0);
    uint64_t start = BPParseCount(), first = scanned(folder, 3);
    CHECK(BPParseCount() == start + 3 && BPParsedApps() == 3);
    CHECK(scanned(folder, 3) == first && BPParseCount() == start + 3);

    // An updated bundle is read again, alone.
    fixture(folder, @"One.app", @{@"CFBundleIdentifier":@"index.one", @"CFBundleName":@"Neuer Name"});
    uint64_t renamed = scanned(folder, 3);
    CHECK(renamed != first && BPParseCount() == start + 4);
    BPData *scan = bp_scan(PATH(folder));
    BOOL found = NO;
    for (uint64_t i = 0; i < 3; i++) found |= [readText(scan, i, BP_NAME) isEqual:@"Neuer Name"];
    bp_release(scan);
    CHECK(found && BPParseCount() == start + 4);

    // New, then gone. The cache shrinks with the folder.
    NSString *four = fixture(folder, @"Four.app", @{});
    CHECK(scanned(folder, 4) != renamed && BPParseCount() == start + 5 && BPParsedApps() == 4);
    CHECK([fm removeItemAtPath:four error:NULL]);
    CHECK(scanned(folder, 3) == renamed && BPParseCount() == start + 5 && BPParsedApps() == 3);

    // Losing the execute permission changes no date of the bundle.
    NSString *stub = [one stringByAppendingPathComponent:@"Contents/MacOS/stub"];
    CHECK([fm setAttributes:@{NSFilePosixPermissions:@0644} ofItemAtPath:stub error:NULL]);
    CHECK(scanned(folder, 2) != renamed && BPParsedApps() == 2);
    CHECK([fm setAttributes:@{NSFilePosixPermissions:@0755} ofItemAtPath:stub error:NULL]);
    CHECK(scanned(folder, 3) == renamed);

    // A requested refresh reads everything.
    uint64_t before = BPParseCount();
    bp_forget();
    CHECK(scanned(folder, 3) == renamed && BPParseCount() == before + 3);
    CHECK([fm removeItemAtPath:folder error:NULL]);
}

extern BOOL BPListed(NSDictionary *, NSString *);

// Hex and Tailscale live in the menu bar (LSUIElement). They belong in the launcher, helpers of macOS do not.
static void checkMenuBarApps(NSString *root) {
    for (id on in @[@YES, @"1", @"true"]) {
        NSDictionary *agent = @{@"CFBundlePackageType":@"APPL", @"LSUIElement":on};
        NSDictionary *hidden = @{@"CFBundlePackageType":@"APPL", @"LSBackgroundOnly":on};
        NSDictionary *both = @{@"CFBundlePackageType":@"APPL", @"LSUIElement":on, @"LSBackgroundOnly":on};
        for (NSString *path in @[@"/Applications/Hex.app", @"/Applications/Tools/Hex.app", @"/Users/a/Applications/Hex.app"])
            CHECK(BPListed(agent, path) && !BPListed(hidden, path) && !BPListed(both, path));
        for (NSString *path in @[@"/System/Applications/Siri.app", @"/System/Applications/Utilities/Siri.app"])
            CHECK(!BPListed(agent, path) && !BPListed(hidden, path));
    }
    CHECK(BPListed(@{@"CFBundlePackageType":@"APPL"}, @"/System/Applications/Mail.app"));
    CHECK(!BPListed(@{@"CFBundlePackageType":@"BNDL"}, @"/Applications/Hex.app") && !BPListed(@{}, @"/Applications/Hex.app"));

    // Installed while BloodPad runs: the scan of the next opening finds it, and so does a requested refresh.
    NSString *folder = [root stringByAppendingPathComponent:@"Menu"];
    fixture(folder, @"Mail.app", @{@"CFBundleIdentifier":@"menu.mail"});
    for (int asked = 0; asked <= 1; asked++) {
        uint64_t before = scanned(folder, 1);
        if (asked) bp_forget();
        NSString *hex = fixture(folder, @"Hex.app", @{@"CFBundleIdentifier":@"menu.hex", @"LSUIElement":@YES});
        CHECK(scanned(folder, 2) != before);
        // A copy that was still incomplete during a scan is not remembered as no app.
        NSString *stub = [hex stringByAppendingPathComponent:@"Contents/MacOS/stub"];
        CHECK([NSFileManager.defaultManager removeItemAtPath:stub error:NULL]);
        scanned(folder, 1);
        fixture(folder, @"Hex.app", @{@"CFBundleIdentifier":@"menu.hex", @"LSUIElement":@YES});
        scanned(folder, 2);
        CHECK([NSFileManager.defaultManager removeItemAtPath:hex error:NULL]);
        CHECK(scanned(folder, 1) == before);
    }
    CHECK([NSFileManager.defaultManager removeItemAtPath:folder error:NULL]);
}

static void checkDigest(void) {
    CHECK(bp_digest(NULL) == 0);
    BPData *ab = bp_records(), *ba = bp_records(), *none = bp_records(), *split = bp_records(), *twice = bp_records();
    bp_add(ab, PATH(@"a"), PATH(@"/a"), PATH(@"A")); bp_add(ab, PATH(@"b"), PATH(@"/b"), PATH(@"B"));
    bp_add(ba, PATH(@"b"), PATH(@"/b"), PATH(@"B")); bp_add(ba, PATH(@"a"), PATH(@"/a"), PATH(@"A"));
    bp_add(split, PATH(@"a/"), PATH(@"a"), PATH(@"A")); bp_add(split, PATH(@"b"), PATH(@"/b"), PATH(@"B"));
    for (int i = 0; i < 2; i++) bp_add(twice, PATH(@"a"), PATH(@"/a"), PATH(@"A"));
    CHECK(bp_digest(none) && bp_digest(ab) == bp_digest(ba));
    CHECK(bp_digest(ab) != bp_digest(none) && bp_digest(ab) != bp_digest(split) && bp_digest(twice) != bp_digest(none));
    bp_release(ab); bp_release(ba); bp_release(none); bp_release(split); bp_release(twice);
}

static void checkTileSizes(NSString *app) {
    static uint8_t pixels[512*512*4], same[128*128*4];
    for (NSNumber *n in @[@16, @51, @128, @256, @512]) {
        uint32_t side = n.unsignedIntValue;
        size_t bytes = (size_t)side*side*4;
        memset(pixels, 0xa5, sizeof pixels);
        CHECK(!bp_tile(PATH(app), side, pixels, bytes - 1) && pixels[0] == 0xa5);
        CHECK(bp_tile(PATH(app), side, pixels, bytes));
        int visible = 0;
        for (size_t i = 3; i < bytes; i += 4) visible |= pixels[i];
        CHECK(visible);
        // Nothing is written beyond the requested size.
        for (size_t i = bytes; i < sizeof pixels; i++) CHECK(pixels[i] == 0xa5);
        if (side == 128) CHECK(bp_pixels(PATH(app), same, sizeof same) && !memcmp(pixels, same, sizeof same));
    }
    CHECK(!bp_tile(PATH(app), 15, pixels, sizeof pixels) && !bp_tile(PATH(app), 513, pixels, sizeof pixels));
    CHECK(!bp_tile(PATH(app), 0, pixels, sizeof pixels) && !bp_tile(NULL, 0, 64, pixels, sizeof pixels));
}

// Drawn ahead on all cores, every tile is the same picture as one drawn alone, and is handed out once.
static void checkPreparedTiles(NSString *root) {
    BPData *wanted = bp_records();
    NSMutableArray *paths = [NSMutableArray array];
    for (int i = 0; i < 12; i++) {
        [paths addObject:fixture(root, [NSString stringWithFormat:@"Tiles/%d.app", i], @{})];
        bp_add(wanted, PATH(paths[i]), PATH(@"64"), PATH(@""));
        bp_add(wanted, PATH(paths[i]), PATH(@"128"), PATH(@""));
    }
    // Twice the same, a size out of range and what is no app.
    bp_add(wanted, PATH(paths[0]), PATH(@"64"), PATH(@""));
    bp_add(wanted, PATH(paths[0]), PATH(@"8"), PATH(@""));
    bp_add(wanted, PATH(root), PATH(@"64"), PATH(@""));
    bp_add(wanted, PATH(@"relative"), PATH(@"64"), PATH(@""));
    static uint8_t alone[24][128*128*4], ahead[128*128*4];
    for (int i = 0; i < 24; i++) CHECK(bp_tile(PATH(paths[i/2]), i%2 ? 128 : 64, alone[i], sizeof alone[i]));
    CHECK(bp_tiles(wanted) == 24);
    for (int i = 0; i < 24; i++) {
        size_t side = i%2 ? 128 : 64, bytes = side*side*4;
        memset(ahead, 0xa5, sizeof ahead);
        CHECK(!bp_tile(PATH(paths[i/2]), (uint32_t)side, ahead, bytes - 1) && ahead[0] == 0xa5);
        CHECK(bp_tile(PATH(paths[i/2]), (uint32_t)side, ahead, bytes) && !memcmp(ahead, alone[i], bytes));
    }
    // Handed out means gone: now the missing app counts again.
    CHECK([NSFileManager.defaultManager removeItemAtPath:[root stringByAppendingPathComponent:@"Tiles"] error:NULL]);
    CHECK(!bp_tile(PATH(paths[0]), 64, ahead, sizeof ahead) && bp_tiles(wanted) == 0 && bp_tiles(NULL) == 0);
    bp_release(wanted);
}

extern NSImage *BPDockIcon(uint32_t);
static void checkDockIcon(void) {
    for (uint32_t i = 0; i < 4; i++) {
        NSImage *icon = BPDockIcon(i);
        CHECK(icon.representations.count == 1);
        CHECK(icon.representations[0].pixelsWide == 256 && icon.representations[0].pixelsHigh == 256);
    }
    CHECK(!BPDockIcon(4));
}

extern int BPSurfaces(NSView *, BOOL);
extern void BPFade(NSWindow *, float);
// An own layer and a window that is never ordered in.
static void checkHiddenPanel(void) {
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
    NSView *child = [[NSView alloc] initWithFrame:root.bounds];
    CAMetalLayer *layer = [CAMetalLayer layer];
    child.layer = layer;
    child.wantsLayer = YES;
    layer.frame = root.bounds;
    layer.contentsScale = 2;
    layer.drawableSize = CGSizeMake(600, 400);
    [root addSubview:child];
    CHECK(BPSurfaces(root, YES) == 0 && layer.drawableSize.width == 600);
    CHECK(BPSurfaces(root, NO) == 1 && layer.drawableSize.width == 1 && layer.drawableSize.height == 1);
    CHECK(BPSurfaces(root, NO) == 0);
    CHECK(BPSurfaces(root, YES) == 1 && layer.drawableSize.width == 600 && layer.drawableSize.height == 400);
    CHECK(BPSurfaces(nil, NO) == 0);
    bp_surfaces(0); // No panel yet.
    bp_fade(0.5f);

    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
    window.releasedWhenClosed = NO;
    BPFade(window, 0.5f);
    CHECK(window.alphaValue > 0.49 && window.alphaValue < 0.51 && !window.ignoresMouseEvents);
    BPFade(window, 0.04f);
    CHECK(window.ignoresMouseEvents);
    BPFade(window, -1);
    CHECK(window.alphaValue == 0 && window.ignoresMouseEvents);
    BPFade(window, 2);
    CHECK(window.alphaValue == 1 && !window.ignoresMouseEvents && !window.visible);
}

// Opening again must end the wait of a sleeping event loop at once.
static void checkReopenWakes(void) {
    [NSApplication sharedApplication];
    while ([NSApp nextEventMatchingMask:NSEventMaskApplicationDefined untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES]) {}
    BPPanelEvents *events = [BPPanelEvents new];
    events.queue = [NSMutableArray array];
    [events reopen:nil reply:nil];
    CHECK([NSApp nextEventMatchingMask:NSEventMaskApplicationDefined untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES]);
}

extern void BPSettingsItem(NSMenu *, id);
// The app menu as the host builds it, without touching the real menu bar.
static void checkSettingsItem(void) {
    BPPanelEvents *events = [BPPanelEvents new];
    events.queue = [NSMutableArray array];
    BPSettingsItem(nil, events);
    NSMenu *bar = [NSMenu new];
    BPSettingsItem(bar, events);
    CHECK(bar.numberOfItems == 0);
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"BloodPad"];
    [menu addItemWithTitle:@"Quit BloodPad" action:@selector(terminate:) keyEquivalent:@"q"];
    [bar addItem:[NSMenuItem new]];
    bar.itemArray[0].submenu = menu;
    BPLanguages = @[@"en-US"];
    BPSettingsItem(bar, events);
    NSMenuItem *item = menu.itemArray[0];
    CHECK([item.title isEqual:@"Settings…"] && [item.keyEquivalent isEqual:@","]);
    CHECK(item.keyEquivalentModifierMask == NSEventModifierFlagCommand && item.target == events);
    // Opening again only follows the language.
    BPLanguages = @[@"de-DE"];
    BPSettingsItem(bar, events);
    CHECK(menu.numberOfItems == 3 && menu.itemArray[0] == item && menu.itemArray[1].isSeparatorItem);
    CHECK([item.title isEqual:@"Einstellungen…"]);
    BPLanguages = nil;
    [menu update];
    CHECK(item.enabled);
    [menu performActionForItemAtIndex:0];
    CHECK([events.queue isEqual:@[@5]]);
    NSEvent *comma = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:NSEventModifierFlagCommand timestamp:0 windowNumber:0 context:nil characters:@","
        charactersIgnoringModifiers:@"," isARepeat:NO keyCode:43];
    CHECK([menu performKeyEquivalent:comma]);
    CHECK(([events.queue isEqual:@[@5, @5]]));
    // Losing focus before the next poll cancels the request.
    [events resigned:nil];
    CHECK(([events.queue isEqual:@[@5, @5, @2]]));
    // With the panel in front ⌘, is taken before the menu, so it counts once.
    [events.queue removeAllObjects];
    events.shown = YES;
    BPTestPanel *panel = [BPTestPanel new];
    events.panel = (id)panel;
    CHECK([events filterKey:comma active:YES keyWindow:(id)panel] == nil && [events.queue isEqual:@[@4]]);
}

@interface BPUpdates : NSObject
@property(nonatomic, strong) id controller;
@property(nonatomic, copy) void (^stepAside)(void);
- (void)check:(id)sender;
- (void)probe;
- (void)updater:(id)updater didFindValidUpdate:(id)item;
- (void)updater:(id)updater didFinishUpdateCycleForUpdateCheck:(NSInteger)kind error:(NSError *)error;
- (BOOL)supportsGentleScheduledUpdateReminders;
- (void)standardUserDriverWillFinishUpdateSession;
- (BOOL)standardUserDriverShouldHandleShowingScheduledUpdate:(id)update andInImmediateFocus:(BOOL)focus;
- (void)standardUserDriverWillHandleShowingUpdate:(BOOL)handles forUpdate:(id)update state:(id)state;
@end
extern void BPUpdatesItem(NSMenu *, id);
extern BPUpdates *BPStartUpdates(NSBundle *, void (^)(void));
extern BOOL BPLaunchUpdates(BPUpdates *, NSError **);
extern int32_t BPDaily(BPUpdates *, BOOL, int32_t);

// Stands in for Sparkle's controller and updater. Nothing here goes online.
@interface FakeSparkle : NSObject
@property(nonatomic, strong) NSMutableArray<NSString *> *log;
@property(nonatomic) BOOL canCheckForUpdates, sessionInProgress;
@property(nonatomic) BOOL automaticallyChecksForUpdates;
@property(nonatomic) int changes;
@end
@implementation FakeSparkle
- (void)setAutomaticallyChecksForUpdates:(BOOL)on { _automaticallyChecksForUpdates = on; self.changes++; }
- (id)updater { return self; }
- (BOOL)startUpdater:(NSError **)error {
    [self.log addObject:self.automaticallyChecksForUpdates ? @"start on" : @"start off"];
    return YES;
}
- (void)checkForUpdates:(id)sender { [self.log addObject:@"dialog"]; }
- (void)checkForUpdateInformation { [self.log addObject:@"probe"]; }
@end

static void checkUpdatesItem(void) {
    FakeSparkle *sparkle = [FakeSparkle new];
    sparkle.log = [NSMutableArray array];
    sparkle.canCheckForUpdates = YES;
    BPPanelEvents *events = [BPPanelEvents new];
    events.queue = [NSMutableArray array];
    BPTestPanel *panel = [BPTestPanel new];
    events.panel = (id)panel;
    events.shown = YES;
    BPUpdates *updates = [BPUpdates new];
    updates.controller = sparkle;
    updates.stepAside = ^{ [sparkle.log addObject:@"hide"]; [events resigned:nil]; };
    NSMenu *bar = [NSMenu new], *menu = [[NSMenu alloc] initWithTitle:@"BloodPad"];
    BPUpdatesItem(nil, updates);
    BPUpdatesItem(bar, updates);
    CHECK(bar.numberOfItems == 0);
    [menu addItemWithTitle:@"Quit BloodPad" action:@selector(terminate:) keyEquivalent:@"q"];
    [bar addItem:[NSMenuItem new]];
    bar.itemArray[0].submenu = menu;
    BPLanguages = @[@"en-US"];
    BPSettingsItem(bar, events);
    // Without Sparkle there is no dead menu item.
    BPUpdatesItem(bar, nil);
    CHECK(menu.numberOfItems == 3);
    BPUpdatesItem(bar, updates);
    NSMenuItem *item = menu.itemArray[1];
    CHECK([item.title isEqual:@"Check for Updates…"] && item.target == updates && !item.keyEquivalent.length);
    CHECK([menu.itemArray[0].title isEqual:@"Settings…"] && menu.itemArray[2].isSeparatorItem);
    BPLanguages = @[@"de-DE"];
    BPSettingsItem(bar, events);
    BPUpdatesItem(bar, updates);
    CHECK(menu.numberOfItems == 4 && menu.itemArray[1] == item);
    CHECK([item.title isEqual:@"Nach Updates suchen…"]);
    BPLanguages = nil;
    // The panel is gone before the dialog opens.
    [menu update];
    CHECK(item.enabled);
    [menu performActionForItemAtIndex:1];
    CHECK(([sparkle.log isEqual:@[@"hide", @"dialog"]]));
    CHECK(!events.shown && panel.hides == 1 && [events.queue isEqual:@[@2]]);
    sparkle.canCheckForUpdates = NO;
    [menu update];
    CHECK(!item.enabled);

    // A daily find never opens a dialog or hides the panel. It waits, and the settings name it.
    [sparkle.log removeAllObjects];
    CHECK([updates supportsGentleScheduledUpdateReminders]);
    CHECK(![updates standardUserDriverShouldHandleShowingScheduledUpdate:nil andInImmediateFocus:NO]);
    CHECK(![updates standardUserDriverShouldHandleShowingScheduledUpdate:nil andInImmediateFocus:YES]);
    NSDictionary *daily = @{@"displayVersionString":@"9.2.0"};
    sparkle.sessionInProgress = YES;
    [updates standardUserDriverWillHandleShowingUpdate:NO forUpdate:daily state:@{@"userInitiated":@NO}];
    [updates probe];
    BPData *waiting = bp_checked();
    CHECK(waiting && [readText(waiting, 0, 0) isEqual:@"stable"] && [readText(waiting, 0, 1) isEqual:@"9.2.0"]);
    bp_release(waiting);
    CHECK(sparkle.log.count == 0);
    [updates check:nil];
    CHECK(([sparkle.log isEqual:@[@"hide", @"dialog"]]));
    [updates standardUserDriverWillFinishUpdateSession];
    sparkle.sessionInProgress = NO;
    // The panel may be back when the answer to an own request arrives.
    [updates standardUserDriverWillHandleShowingUpdate:YES forUpdate:daily state:@{@"userInitiated":@YES}];
    CHECK(([sparkle.log isEqual:@[@"hide", @"dialog", @"hide"]]));

    // The settings ask without a dialog and get exactly one answer.
    [sparkle.log removeAllObjects];
    NSError *none = [NSError errorWithDomain:@"SUSparkleErrorDomain" code:1001 userInfo:nil];
    NSError *offline = [NSError errorWithDomain:@"SUSparkleErrorDomain" code:2001 userInfo:nil];
    for (int round = 0; round < 3; round++) {
        [updates probe];
        CHECK(!bp_checked());
        if (round == 0) [updates updater:nil didFindValidUpdate:@{@"displayVersionString":@"9.1.0"}];
        [updates updater:nil didFinishUpdateCycleForUpdateCheck:0 error:nil];
        CHECK(!bp_checked());
        [updates updater:nil didFinishUpdateCycleForUpdateCheck:2 error:round == 0 ? nil : round == 1 ? none : offline];
        BPData *answer = bp_checked();
        CHECK(answer && !bp_checked());
        CHECK([readText(answer, 0, 0) isEqual:round == 2 ? @"offline" : @"stable"]);
        if (round == 0) CHECK([readText(answer, 0, 1) isEqual:@"9.1.0"]);
        bp_release(answer);
    }
    CHECK(([sparkle.log isEqual:@[@"probe", @"probe", @"probe"]]));
    // Sparkle ignores a probe while it is busy. Do not wait for an answer then.
    sparkle.sessionInProgress = YES;
    [updates probe];
    BPData *busy = bp_checked();
    CHECK(busy && sparkle.log.count == 3 && [readText(busy, 0, 0) isEqual:@"timeout"]);
    bp_release(busy);
    // No feed in this bundle, so nothing is loaded.
    CHECK(!BPStartUpdates(NSBundle.mainBundle, nil));
}

// The switch in the settings is the only truth for Sparkle's daily check.
static void checkDailySwitch(void) {
    FakeSparkle *sparkle = [FakeSparkle new];
    sparkle.automaticallyChecksForUpdates = YES; // SUEnableAutomaticChecks
    sparkle.changes = 0;
    BPUpdates *updates = [BPUpdates new];
    updates.controller = sparkle;
    // Known before Sparkle has started, then applied.
    CHECK(BPDaily(nil, YES, 0) == 1);
    CHECK(BPDaily(updates, NO, -1) == 1 && !sparkle.automaticallyChecksForUpdates && sparkle.changes == 1);
    CHECK(BPDaily(updates, NO, 0) == 1 && sparkle.changes == 1);
    CHECK(BPDaily(updates, NO, 1) == 3 && sparkle.automaticallyChecksForUpdates && sparkle.changes == 2);
    CHECK(BPDaily(updates, NO, 1) == 3 && sparkle.changes == 2);
    CHECK(BPDaily(updates, NO, 0) == 1 && !sparkle.automaticallyChecksForUpdates && sparkle.changes == 3);
    // Without Sparkle BloodPad keeps its own daily check.
    CHECK(bp_daily(1) == 2 && bp_daily(-1) == 2 && bp_daily(0) == 0);
}

// Sparkle may go online right after its start, so it must know the stored switch by then.
static void checkDailyBeforeStart(void) {
    for (int daily = 0; daily <= 1; daily++) {
        FakeSparkle *sparkle = [FakeSparkle new];
        sparkle.log = [NSMutableArray array];
        sparkle.automaticallyChecksForUpdates = !daily;
        BPUpdates *updates = [BPUpdates new];
        updates.controller = sparkle;
        bp_daily(daily);
        CHECK(BPLaunchUpdates(updates, NULL));
        CHECK([sparkle.log isEqual:@[daily ? @"start on" : @"start off"]]);
    }
    bp_daily(0);
}

// The Info.plist that bundle.sh writes, and the feed it points to.
static void checkUpdateFiles(void) {
    NSString *script = [NSString stringWithContentsOfFile:@"bundle.sh" encoding:NSUTF8StringEncoding error:NULL];
    NSRange from = [script rangeOfString:@"<?xml"], to = [script rangeOfString:@"\nPLIST\n"];
    CHECK(script && from.length && to.length && from.location < to.location);
    NSString *text = [script substringWithRange:NSMakeRange(from.location, to.location - from.location)];
    text = [text stringByReplacingOccurrencesOfString:@"$version" withString:@"7.8.9"];
    CHECK([text rangeOfString:@"$"].location == NSNotFound);
    NSDictionary *info = [NSPropertyListSerialization propertyListWithData:[text dataUsingEncoding:NSUTF8StringEncoding]
        options:0 format:NULL error:NULL];
    CHECK([info[@"SUFeedURL"] isEqual:@"https://enrzh.github.io/BloodPad/appcast.xml"]);
    CHECK([info[@"SUEnableAutomaticChecks"] isEqual:@YES]);
    CHECK([info[@"SUAllowsAutomaticUpdates"] isEqual:@NO] && [info[@"SUAutomaticallyUpdate"] isEqual:@NO]);
    CHECK([[NSData alloc] initWithBase64EncodedString:info[@"SUPublicEDKey"] options:0].length == 32);
    // Sparkle compares CFBundleVersion with sparkle:version.
    CHECK([info[@"CFBundleVersion"] isEqual:@"7.8.9"] && [info[@"CFBundleShortVersionString"] isEqual:@"7.8.9"]);

    NSData *data = [NSData dataWithContentsOfFile:@"docs/appcast.xml"];
    NSXMLDocument *feed = data ? [[NSXMLDocument alloc] initWithData:data options:0 error:NULL] : nil;
    CHECK(feed && [feed.rootElement.name isEqual:@"rss"]);
    NSArray<NSXMLElement *> *items = (id)[feed nodesForXPath:@"/rss/channel/item" error:NULL];
    CHECK(items.count > 0);
    for (NSXMLElement *item in items) {
        CHECK([item elementsForName:@"enclosure"].count == 1);
        NSXMLElement *file = [item elementsForName:@"enclosure"][0];
        NSString *version = [file attributeForName:@"sparkle:version"].stringValue;
        CHECK(version.length && [[file attributeForName:@"sparkle:shortVersionString"].stringValue isEqual:version]);
        NSString *url = [NSString stringWithFormat:
            @"https://github.com/enrzh/BloodPad/releases/download/v%@/BloodPad-%@-macOS.dmg", version, version];
        CHECK([[file attributeForName:@"url"].stringValue isEqual:url]);
        CHECK([file attributeForName:@"length"].stringValue.longLongValue > 0);
        CHECK([[file attributeForName:@"type"].stringValue isEqual:@"application/octet-stream"]);
        NSString *signature = [file attributeForName:@"sparkle:edSignature"].stringValue;
        CHECK(signature && [[NSData alloc] initWithBase64EncodedString:signature options:0].length == 64);
    }
}

extern int BPSpotlightState(NSDictionary *);
extern NSDictionary *BPSpotlightEdit(NSDictionary *, BOOL);
extern int32_t BPSpotlightChange(NSString *, int32_t, BOOL (^)(void));
extern BOOL BPRunHelper(NSString *, NSArray<NSString *> *, double);

static NSDictionary *shortcut(BOOL on, int code, NSUInteger flags) {
    return @{@"enabled": @(on), @"value": @{@"type": @"standard", @"parameters": @[@65535, @(code), @(flags)]}};
}

// Only invented dictionaries and files. The real shortcuts are out of reach for a test binary.
static void checkSpotlight(void) {
    NSUInteger cmd = NSEventModifierFlagCommand, alt = NSEventModifierFlagOption;
    CHECK(![NSBundle.mainBundle.bundleIdentifier isEqual:@"local.bloodpad.launcher"]);
    CHECK(bp_spotlight(-1, NULL, 0) == -1);

    CHECK(BPSpotlightState(nil) == 1 && BPSpotlightState(@{}) == 1);
    CHECK(BPSpotlightState(@{@"64": @{@"enabled": @YES}}) == 1 && BPSpotlightState(@{@"64": @{@"enabled": @NO}}) == 0);
    CHECK(BPSpotlightState(@{@"64": shortcut(YES, 49, cmd)}) == 1);
    CHECK(BPSpotlightState(@{@"64": shortcut(NO, 49, cmd)}) == 0);
    CHECK(BPSpotlightState(@{@"64": shortcut(YES, 49, alt)}) == 0);
    CHECK(BPSpotlightState(@{@"64": shortcut(YES, 49, cmd | alt)}) == 0);
    CHECK(BPSpotlightState(@{@"64": shortcut(YES, 11, cmd)}) == 0);
    CHECK(BPSpotlightState((id)@[]) == -1 && BPSpotlightState(@{@"64": @"x"}) == -1);
    CHECK(BPSpotlightState(@{@"64": @{@"enabled": @YES, @"value": @{@"parameters": @[@1]}}}) == -1);

    // The switch of entry 64 changes and nothing else, unknown fields included.
    NSMutableDictionary *spotlight = [shortcut(YES, 49, cmd) mutableCopy];
    spotlight[@"future"] = @"keep";
    NSDictionary *keys = @{@"64": spotlight, @"65": shortcut(YES, 49, cmd | alt), @"60": shortcut(NO, 49, 0), @"odd": @7};
    NSDictionary *off = BPSpotlightEdit(keys, NO);
    CHECK(BPSpotlightState(off) == 0 && ![off isEqual:keys] && [BPSpotlightEdit(off, YES) isEqual:keys]);
    CHECK([off[@"64"][@"value"] isEqual:spotlight[@"value"]] && [off[@"64"][@"future"] isEqual:@"keep"]);
    for (NSString *key in @[@"65", @"60", @"odd"]) CHECK([off[key] isEqual:keys[key]]);
    CHECK(off.count == keys.count);
    CHECK([BPSpotlightEdit(nil, NO)[@"64"][@"value"][@"parameters"] isEqual:(@[@32, @49, @(cmd)])]);

    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    CHECK([fm createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:nil error:NULL]);
    NSString *file = [dir stringByAppendingPathComponent:@"keys.plist"];
    NSDictionary *all = @{@"AppleSymbolicHotKeys": keys, @"other": @"keep"};
    CHECK([all writeToFile:file atomically:YES]);
    CHECK(bp_spotlight(-1, PATH(file)) == 1 && [[NSDictionary dictionaryWithContentsOfFile:file] isEqual:all]);
    CHECK(bp_spotlight(0, PATH(file)) == 0 && bp_spotlight(-1, PATH(file)) == 0);
    CHECK(([[NSDictionary dictionaryWithContentsOfFile:file] isEqual:@{@"AppleSymbolicHotKeys": off, @"other": @"keep"}]));
    // Already so: the file is not written again.
    struct stat before, after;
    CHECK(!stat(file.fileSystemRepresentation, &before));
    CHECK(bp_spotlight(0, PATH(file)) == 0 && !stat(file.fileSystemRepresentation, &after) && before.st_ino == after.st_ino);
    CHECK(bp_spotlight(1, PATH(file)) == 1 && [[NSDictionary dictionaryWithContentsOfFile:file] isEqual:all]);
    CHECK(!stat(file.fileSystemRepresentation, &before));
    CHECK(bp_spotlight(1, PATH(file)) == 1 && !stat(file.fileSystemRepresentation, &after) && before.st_ino == after.st_ino);

    // A missing file is the default of macOS, a broken one stays as it is.
    NSString *fresh = [dir stringByAppendingPathComponent:@"fresh.plist"];
    CHECK(bp_spotlight(-1, PATH(fresh)) == 1 && ![fm fileExistsAtPath:fresh]);
    CHECK(bp_spotlight(0, PATH(fresh)) == 0 && bp_spotlight(1, PATH(fresh)) == 1);
    CHECK([@"broken" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    CHECK(bp_spotlight(0, PATH(file)) == -1 && bp_spotlight(1, PATH(file)) == -1);
    CHECK([[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:NULL] isEqual:@"broken"]);
    // An entry with a switch of the wrong kind is off, not a crash.
    NSDictionary *odd = @{@"AppleSymbolicHotKeys": @{@"64": @{@"enabled": [NSData data]}}};
    CHECK([odd writeToFile:file atomically:YES]);
    CHECK(bp_spotlight(0, PATH(file)) == 0 && bp_spotlight(1, PATH(file)) == 1 && bp_spotlight(-1, PATH(file)) == 1);
    // macOS blocks the change.
    NSString *nowhere = [dir stringByAppendingPathComponent:@"missing/keys.plist"];
    CHECK(bp_spotlight(0, PATH(nowhere)) == -1);
    CHECK(bp_spotlight(0, PATH(@"relative.plist")) == -1);

    // The helper may be missing, fail or hang.
    CHECK(!BPRunHelper([dir stringByAppendingPathComponent:@"none"], @[], 1));
    CHECK(BPRunHelper(@"/usr/bin/true", @[], 5) && !BPRunHelper(@"/usr/bin/false", @[], 5));
    CHECK(!BPRunHelper(@"/bin/sleep", @[@"1"], 0.05));
    CHECK([fm removeItemAtPath:dir error:NULL]);
}

// Spotlight gets back only ⌘Space, and only a successful activation counts.
static void checkSpotlightReturn(void) {
    NSUInteger cmd = NSEventModifierFlagCommand, alt = NSEventModifierFlagOption;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"plist"]];
    __block int runs = 0;
    __block BOOL works = NO;
    BOOL (^activate)(void) = ^BOOL { runs++; return works; };
    NSDictionary *(^stored)(void) = ^{ return [NSDictionary dictionaryWithContentsOfFile:file][@"AppleSymbolicHotKeys"][@"64"]; };
    void (^store)(NSDictionary *) = ^(NSDictionary *entry) {
        CHECK([@{@"AppleSymbolicHotKeys": @{@"64": entry}} writeToFile:file atomically:YES]);
    };

    // Written but not activated: the return stays open until the helper has succeeded.
    store(shortcut(NO, 49, cmd));
    CHECK(BPSpotlightChange(file, 1, activate) == -1 && runs == 1 && [stored() isEqual:shortcut(YES, 49, cmd)]);
    CHECK(BPSpotlightChange(file, 1, activate) == -1 && runs == 2);
    works = YES;
    CHECK(BPSpotlightChange(file, 1, activate) == 1 && runs == 3 && [stored() isEqual:shortcut(YES, 49, cmd)]);
    // Reading and switching off what is already off start no helper.
    CHECK(BPSpotlightChange(file, -1, activate) == 1 && runs == 3);
    CHECK(BPSpotlightChange(file, 0, activate) == 0 && runs == 4);
    CHECK(BPSpotlightChange(file, 0, activate) == 0 && runs == 4);

    // Other keys chosen in the meantime, on or off, belong to the user.
    NSMutableDictionary *button = [shortcut(NO, 49, cmd) mutableCopy];
    button[@"value"] = @{@"type": @"button", @"parameters": @[@32, @49, @(cmd)]};
    for (NSDictionary *entry in @[shortcut(NO, 49, alt), shortcut(YES, 49, alt), shortcut(NO, 11, cmd), button]) {
        store(entry);
        CHECK(BPSpotlightChange(file, 1, activate) == 0 && [stored() isEqual:entry] && runs == 4);
    }
    // Close to ⌘Space, but not it: ⌘Fn-Space, no type, another character.
    NSArray *close = @[@{@"type": @"standard", @"parameters": @[@32, @49, @9437184]},
        @{@"parameters": @[@32, @49, @1048576]}, @{@"type": @"standard", @"parameters": @[@97, @49, @1048576]}];
    for (NSDictionary *value in close) {
        CHECK(BPSpotlightState(@{@"64": @{@"enabled": @YES, @"value": value}}) == 0);
        for (NSNumber *on in @[@NO, @YES]) {
            NSDictionary *entry = @{@"enabled": on, @"value": value};
            store(entry);
            for (int change = 0; change <= 1; change++)
                CHECK(BPSpotlightChange(file, change, activate) == 0 && [stored() isEqual:entry] && runs == 4);
        }
    }
    // macOS writes 32 or 65535 as the character of the same ⌘Space.
    store(@{@"enabled": @NO, @"value": @{@"type": @"standard", @"parameters": @[@32, @49, @(cmd)]}});
    CHECK(BPSpotlightChange(file, 1, activate) == 1 && runs == 5 && [stored()[@"enabled"] boolValue]);
    CHECK([fm removeItemAtPath:file error:NULL]);
}

int main(void) {
    @autoreleasepool {
        checkSymbols();
        checkAppIcons();
        checkMenu();
        checkMoves();
        checkLanguage();
        checkCompositionEscape();
        checkReopenAcrossFocusLoss();
        checkDigest();
        checkDockIcon();
        checkHiddenPanel();
        checkReopenWakes();
        checkSettingsItem();
        checkUpdatesItem();
        checkDailySwitch();
        checkDailyBeforeStart();
        checkUpdateFiles();
        checkSpotlight();
        checkSpotlightReturn();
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
        // A menu bar app is an app like any other. The launcher leaves out only the ones of macOS itself.
        fixture(root, @"Agent.app", @{@"LSUIElement":@YES, @"CFBundleIdentifier":@"test.agent"});
        fixture(root, @"Helper.app", @{@"LSUIElement":@YES, @"LSBackgroundOnly":@YES});
        fixture(root, @"Background.app", @{@"LSBackgroundOnly":@"1"});
        fixture(root, @"Plugin.app", @{@"CFBundlePackageType":@"BNDL"});
        fixture(root, @"Bad.app", @{@"CFBundleExecutable":@42});
        NSString *broken = fixture(root, @"Broken.app", @{});
        CHECK([fm removeItemAtPath:[broken stringByAppendingPathComponent:@"Contents/MacOS/stub"] error:NULL]);
        fixture(broken, @"Child.app", @{});
        CHECK([fm createSymbolicLinkAtPath:[root stringByAppendingPathComponent:@"Link.app"]
                      withDestinationPath:app error:NULL]);
        BPData *scan = bp_scan(PATH(root));
        CHECK(scan && bp_count(scan) == 4);
        NSMutableSet *names = [NSMutableSet set];
        for (uint64_t i = 0; i < 4; i++) {
            NSString *name = readText(scan, i, BP_NAME);
            [names addObject:name];
            CHECK([readText(scan, i, BP_ID) isEqual:[name isEqual:@"Fallback"] ? @"" : [name isEqual:@"Agent"] ? @"test.agent" : @"test.one"]);
            if ([name isEqual:@"Café"]) {
                NSString *actual = readText(scan, i, BP_PATH);
                checkPath(actual, app);
            }
            uint8_t guard = 99;
            CHECK(bp_read(scan, i, BP_NAME, &guard, 1) > 1 && guard == 99);
        }
        CHECK(([names isEqual:[NSSet setWithArray:@[@"Café", @"Copy Name", @"Fallback", @"Agent"]]]));
        CHECK(!bp_read(scan, 4, BP_NAME, NULL, 0) && !bp_read(scan, 0, BP_PNG, NULL, 0));
        bp_release(scan);
        BPData *job = bp_begin(PATH(root));
        CHECK(job);
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
        while (!bp_ready(job) && deadline.timeIntervalSinceNow > 0) [NSThread sleepForTimeInterval:0.01];
        CHECK(bp_ready(job));
        BPData *result = bp_result(job);
        bp_release(job);
        CHECK(result && bp_count(result) == 4);
        bp_release(result);
        checkIndexRefresh(root);
        checkMenuBarApps(root);
        checkSearchKeys(root);
        checkTileSizes(app);
        checkPreparedTiles(root);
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

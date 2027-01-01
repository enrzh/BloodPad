#import "BloodPad.h"
#import <AppKit/AppKit.h>
#include <string.h>

static NSString *absolutePath(const uint8_t *bytes, size_t length) {
    if (!bytes || !length || bytes[0] != '/' || memchr(bytes, 0, length)) return nil;
    return [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
}

static NSString *textValue(id value) {
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static BOOL flag(id value) {
    return [value respondsToSelector:@selector(boolValue)] && [value boolValue];
}

static NSDictionary *application(NSString *path) {
    if (!path || ![path.pathExtension.lowercaseString isEqual:@"app"]) return nil;
    NSString *contents = [path stringByAppendingPathComponent:@"Contents"];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfURL:
        [NSURL fileURLWithPath:[contents stringByAppendingPathComponent:@"Info.plist"]] error:NULL];
    if (![info[@"CFBundlePackageType"] isEqual:@"APPL"] ||
        flag(info[@"LSUIElement"]) || flag(info[@"LSBackgroundOnly"])) return nil;
    NSString *exe = textValue(info[@"CFBundleExecutable"]);
    if (!exe || ![exe.lastPathComponent isEqual:exe]) return nil;
    NSString *file = [[contents stringByAppendingPathComponent:@"MacOS"] stringByAppendingPathComponent:exe];
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL directory = NO;
    if (![fm fileExistsAtPath:file isDirectory:&directory] || directory || ![fm isExecutableFileAtPath:file])
        return nil;
    return info;
}

static BPData *snapshot(NSArray *rows) {
    return (BPData *)CFBridgingRetain(rows);
}

void bp_release(BPData *data) {
    if (data) CFRelease((CFTypeRef)data);
}

uint64_t bp_count(const BPData *scan) {
    return [(__bridge NSArray *)scan count];
}

uint64_t bp_read(const BPData *scan, uint64_t index, uint32_t field, uint8_t *out, size_t capacity) {
    @autoreleasepool {
        NSArray *rows = (__bridge NSArray *)scan;
        if (index >= rows.count) return 0;
        NSDictionary *row = rows[index];
        NSData *bytes = row[@(field)];
        if (out && bytes.length && capacity >= bytes.length) memcpy(out, bytes.bytes, bytes.length);
        return bytes.length;
    }
}

static NSString *bundleName(NSDictionary *info) {
    return textValue(info[@"CFBundleDisplayName"]) ?: textValue(info[@"CFBundleName"]);
}

// Resolve the target's resources independently of the launcher's development language.
static NSString *localizedName(NSURL *url, NSArray<NSString *> *languages) {
    NSURL *resources = [url URLByAppendingPathComponent:@"Contents/Resources" isDirectory:YES];
    NSBundle *bundle = [NSBundle bundleWithURL:url];
    NSArray *available = bundle.localizations;
    NSMutableSet *tried = [NSMutableSet set];
    for (NSString *language in languages) {
        NSString *base = [language componentsSeparatedByString:@"-"].firstObject;
        NSArray *choices = available.count ? [NSBundle preferredLocalizationsFromArray:available
                                                      forPreferences:@[language]] : @[];
        for (NSString *loc in @[language, base, choices.firstObject ?: @""]) {
            if (!loc.length || ![loc.lastPathComponent isEqual:loc]) continue;
            NSString *code = [NSLocale canonicalLanguageIdentifierFromString:loc];
            if (![loc isEqual:language] && ![loc isEqual:base] &&
                ![[code componentsSeparatedByString:@"-"].firstObject isEqual:base]) continue;
            if ([tried containsObject:loc]) continue;
            [tried addObject:loc];
            NSURL *dir = [resources URLByAppendingPathComponent:[loc stringByAppendingPathExtension:@"lproj"]];
            NSData *data = [NSData dataWithContentsOfURL:[dir URLByAppendingPathComponent:@"InfoPlist.strings"]];
            if (!data) continue;
            id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
            if (![plist isKindOfClass:NSDictionary.class]) continue;
            NSString *name = bundleName(plist);
            if (name) return name;
        }
    }
    return nil;
}

NSString *BPDisplayName(NSURL *url, NSDictionary *info, NSArray *languages, NSString *finder) {
    NSString *stem = url.lastPathComponent.stringByDeletingPathExtension.precomposedStringWithCanonicalMapping;
    if ([finder.pathExtension.lowercaseString isEqual:@"app"]) finder = finder.stringByDeletingPathExtension;
    finder = finder.precomposedStringWithCanonicalMapping;
    if (finder.length && ![finder isEqual:stem] && ![finder isEqual:bundleName(info)]) return finder;
    return localizedName(url, languages) ?: bundleName(info) ?: stem;
}

BPData *bp_scan(const uint8_t *root, size_t length) {
    @autoreleasepool {
        NSString *path = absolutePath(root, length);
        NSFileManager *fm = NSFileManager.defaultManager;
        BOOL directory = NO;
        if (!path || ![fm fileExistsAtPath:path isDirectory:&directory] || !directory ||
            ![fm isReadableFileAtPath:path] || [path.pathExtension.lowercaseString isEqual:@"app"]) return NULL;
        NSURL *base = [NSURL fileURLWithPath:path isDirectory:YES];
        __block BOOL failed = NO;
        NSDirectoryEnumerator<NSURL *> *files = [fm enumeratorAtURL:base
            includingPropertiesForKeys:@[NSURLIsDirectoryKey, NSURLIsSymbolicLinkKey]
            options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsPackageDescendants |
                    NSDirectoryEnumerationProducesRelativePathURLs
            errorHandler:^BOOL(NSURL *url, NSError *error) {
                failed = [url isEqual:base];
                return !failed;
            }];
        if (!files) return NULL;
        NSMutableArray *rows = [NSMutableArray array];
        for (NSURL *url in files) @autoreleasepool {
            if (![url.pathExtension.lowercaseString isEqual:@"app"]) continue;
            [files skipDescendants];
            NSDictionary *attrs = [url resourceValuesForKeys:@[NSURLIsDirectoryKey, NSURLIsSymbolicLinkKey] error:NULL];
            if (![attrs[NSURLIsDirectoryKey] boolValue] || [attrs[NSURLIsSymbolicLinkKey] boolValue]) continue;
            // Keep the caller's root spelling (e.g. /var vs /private/var).
            // Filesystem URLs may return decomposed characters such as U + diaeresis.
            NSString *raw = [path stringByAppendingPathComponent:url.relativePath];
            NSString *appPath = [path stringByAppendingPathComponent:
                url.relativePath.precomposedStringWithCanonicalMapping];
            if (![appPath isEqual:raw] && ![fm fileExistsAtPath:appPath]) appPath = raw;
            NSDictionary *info = application(appPath);
            if (!info) continue;
            NSString *identifier = textValue(info[@"CFBundleIdentifier"]) ?: @"";
            // Finder can report a filename or short name for ordinary bundles.
            // System apps can instead have a translated name supplied by macOS.
            BOOL systemApp = [appPath hasPrefix:@"/System/Applications/"] ||
                             [identifier hasPrefix:@"com.apple."];
            NSString *finder = systemApp ? [fm displayNameAtPath:appPath] : nil;
            NSString *name = BPDisplayName(url, info, NSLocale.preferredLanguages, finder);
            NSString *english = localizedName(url, @[@"en"]) ?: bundleName(info) ?: @"";
            [rows addObject:@{
                @(BP_ENGLISH): [english dataUsingEncoding:NSUTF8StringEncoding],
                @(BP_ID): [identifier dataUsingEncoding:NSUTF8StringEncoding],
                @(BP_PATH): [appPath dataUsingEncoding:NSUTF8StringEncoding],
                @(BP_NAME): [name dataUsingEncoding:NSUTF8StringEncoding]
            }];
        }
        return failed ? NULL : snapshot(rows);
    }
}

BPData *bp_icon(const uint8_t *bytes, size_t length) {
    @autoreleasepool {
        NSString *path = absolutePath(bytes, length);
        if (!NSThread.isMainThread || !application(path)) return NULL;
        NSImage *image = [NSWorkspace.sharedWorkspace iconForFile:path];
        NSRect rect = NSMakeRect(0, 0, 128, 128);
        CGImageRef cg = [image CGImageForProposedRect:&rect context:nil hints:nil];
        if (!cg) return NULL;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cg];
        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        return png.length ? snapshot(@[@{@(BP_PNG):png}]) : NULL;
    }
}

int32_t BPRequest(NSString *path, id workspace, BPCompletion done, void *context) {
    if (!NSThread.isMainThread || !done || !application(path)) return 0;
    NSWorkspaceOpenConfiguration *config = NSWorkspaceOpenConfiguration.configuration;
    config.activates = YES;
    config.createsNewApplicationInstance = NO;
    // fileURLWithPath goes through the decomposed filesystem representation.
    // Encode the supplied Unicode path directly, including literal %, # and ?.
    NSURLComponents *parts = [NSURLComponents new];
    parts.scheme = @"file";
    parts.host = @"";
    parts.path = [path stringByAppendingString:@"/"];
    NSURL *url = parts.URL;
    if (!url) return 0;
    [workspace openApplicationAtURL:url
                     configuration:config completionHandler:^(NSRunningApplication *app, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (app && !error) done(context, 1, NULL);
            else done(context, 0, (error.localizedDescription ?: @"Launch failed").UTF8String);
        });
    }];
    return 1;
}

int32_t bp_open(const uint8_t *path, size_t length, BPCompletion done, void *context) {
    @autoreleasepool {
        NSString *file = absolutePath(path, length);
        if (!file || !done || !NSThread.isMainThread) return 0;
        return BPRequest(file, NSWorkspace.sharedWorkspace, done, context);
    }
}

@interface BPScanTask : NSObject
@property(atomic, strong) NSArray *rows;
@property(atomic) BOOL ready;
@end
@implementation BPScanTask
@end

BPData *bp_begin(const uint8_t *root, size_t length) {
    @autoreleasepool {
        BOOL optional = root && length == strlen("~/Applications") && !memcmp(root, "~/Applications", length);
        NSString *path = optional ? [@"~/Applications" stringByExpandingTildeInPath] : absolutePath(root, length);
        if (!path) return NULL;
        BPScanTask *task = [BPScanTask new];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            @autoreleasepool {
                if (optional && ![NSFileManager.defaultManager fileExistsAtPath:path]) task.rows = @[];
                else {
                    NSData *bytes = [path dataUsingEncoding:NSUTF8StringEncoding];
                    task.rows = CFBridgingRelease(bp_scan(bytes.bytes, bytes.length));
                }
                task.ready = YES;
            }
        });
        return (BPData *)CFBridgingRetain(task);
    }
}

int32_t bp_ready(const BPData *task) {
    return [(__bridge BPScanTask *)task ready];
}

BPData *bp_result(const BPData *task) {
    @autoreleasepool {
        NSArray *rows = [(__bridge BPScanTask *)task rows];
        return rows ? snapshot(rows) : NULL;
    }
}

static int32_t imagePixels(NSImage *icon, uint8_t *out, size_t capacity) {
    @autoreleasepool {
        if (!NSThread.isMainThread || !out || capacity < 128*128*4) return 0;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
            pixelsWide:128 pixelsHigh:128 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
            isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bitmapFormat:0
            bytesPerRow:512 bitsPerPixel:32];
        NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
        if (!ctx || !icon) return 0;
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = ctx;
        [icon drawInRect:NSMakeRect(0,0,128,128) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
        [NSGraphicsContext restoreGraphicsState];
        NSBitmapImageRep *rgb = [rep bitmapImageRepByConvertingToColorSpace:NSColorSpace.sRGBColorSpace
            renderingIntent:NSColorRenderingIntentDefault];
        if (!rgb || rgb.bitsPerPixel != 32 || rgb.isPlanar || rgb.bitmapFormat != 0) return 0;
        for (int y = 0; y < 128; y++) {
            const uint8_t *src = rgb.bitmapData + y * rgb.bytesPerRow;
            for (int x = 0; x < 128; x++, src += 4, out += 4) {
                unsigned a = src[3];
                for (int c = 0; c < 3; c++) out[c] = a ? MIN(255u, (src[c]*255u + a/2)/a) : 0;
                out[3] = a;
            }
        }
        return 1;
    }
}

int32_t bp_pixels(const uint8_t *path, size_t length, uint8_t *out, size_t capacity) {
    @autoreleasepool {
        NSString *file = absolutePath(path, length);
        if (!NSThread.isMainThread || !application(file)) return 0;
        return imagePixels([NSWorkspace.sharedWorkspace iconForFile:file], out, capacity);
    }
}

static int32_t launchState = -1;
// Only the current request may publish a result to the main-thread poller.
static uintptr_t launchGeneration;
void bp_detach(void) {
    launchGeneration++;
    launchState = -1;
}

static void launched(void *context, int32_t success, const char *error) {
    if ((uintptr_t)context != launchGeneration) return;
    launchState = success ? 1 : -1;
}

int32_t BPStart(NSString *file, id workspace) {
    if (!NSThread.isMainThread || !launchState) return 0;
    launchState = BPRequest(file, workspace, launched, (void *)++launchGeneration) ? 0 : -1;
    return launchState == 0;
}

int32_t bp_launch(const uint8_t *path, size_t length) {
    @autoreleasepool {
        NSString *file = absolutePath(path, length);
        if (!file || !NSThread.isMainThread) return 0;
        return BPStart(file, NSWorkspace.sharedWorkspace);
    }
}

int32_t bp_launch_state(void) { return launchState; }

// Settings are an atomic property list of UTF-8 triples. Only Blood assigns
// meaning to the records. Empty location selects the application support file.
static NSURL *settingsURL(const uint8_t *location, size_t length) {
    if (length) {
        NSString *path = absolutePath(location, length);
        return path ? [NSURL fileURLWithPath:path] : nil;
    }
    NSURL *base = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                     inDomains:NSUserDomainMask].firstObject;
    return [base URLByAppendingPathComponent:@"BloodPad/settings.plist"];
}

BPData *bp_records(void) { return snapshot([NSMutableArray array]); }

void bp_add(BPData *records, const uint8_t *a, size_t na, const uint8_t *b, size_t nb,
            const uint8_t *c, size_t nc) {
    @autoreleasepool {
        [(__bridge NSMutableArray *)records addObject:@{
            @0:[NSData dataWithBytes:a length:na], @1:[NSData dataWithBytes:b length:nb],
            @2:[NSData dataWithBytes:c length:nc]}];
    }
}

int32_t bp_save(const BPData *records, const uint8_t *location, size_t length) {
    @autoreleasepool {
        NSURL *url = settingsURL(location, length);
        if (!url || !bp_count(records)) return 0;
        NSMutableArray *list = [NSMutableArray array];
        for (NSDictionary *row in (__bridge NSArray *)records) [list addObject:@[row[@0], row[@1], row[@2]]];
        NSData *bytes = [NSPropertyListSerialization dataWithPropertyList:list
            format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        if (![NSFileManager.defaultManager createDirectoryAtURL:url.URLByDeletingLastPathComponent
            withIntermediateDirectories:YES attributes:nil error:NULL]) return 0;
        return [bytes writeToURL:url options:NSDataWritingAtomic error:NULL];
    }
}

BPData *bp_load(const uint8_t *location, size_t length) {
    @autoreleasepool {
        NSURL *url = settingsURL(location, length);
        if (!url) return NULL;
        NSError *error = nil;
        NSData *bytes = [NSData dataWithContentsOfURL:url options:0 error:&error];
        if (!bytes) return [error.domain isEqual:NSCocoaErrorDomain] &&
            error.code == NSFileReadNoSuchFileError ? bp_records() : NULL;
        id list = [NSPropertyListSerialization propertyListWithData:bytes options:0 format:NULL error:NULL];
        if (![list isKindOfClass:NSArray.class] || ![list count]) return NULL;
        NSMutableArray *rows = [NSMutableArray array];
        for (NSArray *row in list) {
            if (![row isKindOfClass:NSArray.class] || row.count != 3) return NULL;
            for (NSData *item in row) {
                if (![item isKindOfClass:NSData.class] ||
                    ![[NSString alloc] initWithData:item encoding:NSUTF8StringEncoding]) return NULL;
            }
            [rows addObject:@{@0:row[0], @1:row[1], @2:row[2]}];
        }
        return snapshot(rows);
    }
}

// Bit 0 selects the colour (ruby, classic), bit 1 the finish (glossy, solid).
NSString *BPIconName(uint32_t style) {
    NSArray *names = @[@"ruby", @"classic", @"ruby-solid", @"classic-solid"];
    return style < names.count ? names[style] : nil;
}

static NSImage *appIcon(uint32_t style) {
    NSString *name = BPIconName(style);
    if (!name) return nil;
    NSString *file = [NSBundle.mainBundle pathForResource:name ofType:@"png"];
    if (!file) file = [NSString stringWithFormat:@"Assets/%@.png", name];
    return [[NSImage alloc] initWithContentsOfFile:file];
}

int32_t bp_badge(uint32_t style) {
    @autoreleasepool {
        NSImage *image = appIcon(style);
        if (!image) return 0;
        NSApp.applicationIconImage = image;
        return 1;
    }
}

int32_t bp_badge_pixels(uint32_t style, uint8_t *out, size_t capacity) {
    @autoreleasepool { return imagePixels(appIcon(style), out, capacity); }
}

int32_t bp_front(void) {
    @autoreleasepool {
        NSRunningApplication *app = NSWorkspace.sharedWorkspace.frontmostApplication;
        return app.processIdentifier == NSProcessInfo.processInfo.processIdentifier ? 0 : app.processIdentifier;
    }
}

uint64_t bp_ticks(void) { return clock_gettime_nsec_np(CLOCK_MONOTONIC); }

void bp_measurement(uint64_t ns) {
    @autoreleasepool {
        NSString *report = [NSString stringWithFormat:@"500 apps, 100 queries, p95 = %llu ns\n",
            (unsigned long long)ns];
        [report writeToFile:@".blood/build/search.txt" atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    }
}

BPData *bp_info(void) {
    @autoreleasepool {
        NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0.0";
        NSString *stamp = [NSDateFormatter localizedStringFromDate:NSDate.date dateStyle:NSDateFormatterMediumStyle
                                                       timeStyle:NSDateFormatterShortStyle];
        NSString *reduced = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? @"1" : @"0";
        return snapshot(@[@{@5:[reduced dataUsingEncoding:NSUTF8StringEncoding],
                            @0:[version dataUsingEncoding:NSUTF8StringEncoding],
                            @1:[stamp dataUsingEncoding:NSUTF8StringEncoding],
                            @2:[[@(bp_seconds()) stringValue] dataUsingEncoding:NSUTF8StringEncoding]}]);
    }
}

uint64_t bp_seconds(void) { return (uint64_t)time(NULL); }

// No URL is compiled in. A future release can supply a verified HTTPS endpoint
// in the signed bundle. Do not follow redirects or transmit cookies/credentials.
static NSURL *releaseURL(NSString *value) {
    if (!textValue(value)) return nil;
    NSURL *url = [NSURL URLWithString:value];
    return [url.scheme.lowercaseString isEqual:@"https"] && url.host.length &&
        !url.user && !url.password ? url : nil;
}

static NSURL *sourceURL(void) {
    return releaseURL([NSBundle.mainBundle objectForInfoDictionaryKey:@"BloodPadReleaseSource"]);
}

@interface BPFeed : NSObject <NSURLSessionTaskDelegate>
@end
@implementation BPFeed
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil);
}
@end

static BPData *feedResult;
static BOOL fetching;
static NSURL *releasePage;
static BPData *feedRow(NSString *state, NSString *tag, NSString *notes) {
    BPData *data = bp_records();
    bp_add(data, (const uint8_t *)state.UTF8String, strlen(state.UTF8String),
        (const uint8_t *)tag.UTF8String, strlen(tag.UTF8String),
        (const uint8_t *)notes.UTF8String, strlen(notes.UTF8String));
    return data;
}

BPData *bp_decode(const uint8_t *bytes, size_t count) {
    @autoreleasepool {
        releasePage = nil;
        id json = count && count <= 1048576 ? [NSJSONSerialization JSONObjectWithData:
            [NSData dataWithBytes:bytes length:count] options:0 error:NULL] : nil;
        if (![json isKindOfClass:NSDictionary.class] ||
            ![json[@"draft"] isKindOfClass:NSNumber.class] ||
            ![json[@"prerelease"] isKindOfClass:NSNumber.class]) return feedRow(@"invalid", @"", @"");
        if ([json[@"draft"] boolValue] || [json[@"prerelease"] boolValue])
            return feedRow(@"preview", @"", @"");
        NSString *tag = textValue(json[@"tag_name"]);
        NSURL *url = releaseURL(json[@"html_url"]);
        if (!tag || !url || ![url.host.lowercaseString isEqual:sourceURL().host.lowercaseString])
            return feedRow(@"invalid", @"", @"");
        releasePage = url;
        NSString *notes = textValue(json[@"body"]) ?: @"";
        if (notes.length > 140) notes = [notes substringWithRange:
            [notes rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, 140)]];
        return feedRow(@"stable", tag, notes);
    }
}

void bp_check(void) {
    @autoreleasepool {
        if (fetching || feedResult) return;
        releasePage = nil;
        NSURL *url = sourceURL();
        if (!url) { feedResult = feedRow(@"missing", @"", @""); return; }
        fetching = YES;
        NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        cfg.HTTPShouldSetCookies = NO;
        cfg.HTTPCookieStorage = nil;
        cfg.URLCredentialStorage = nil;
        cfg.timeoutIntervalForResource = 12;
        NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg delegate:[BPFeed new]
            delegateQueue:NSOperationQueue.mainQueue];
        [[session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (error) feedResult = feedRow(error.code == NSURLErrorTimedOut ? @"timeout" : @"offline", @"", @"");
            else if ([(NSHTTPURLResponse *)response statusCode] != 200) feedResult = feedRow(@"invalid", @"", @"");
            else feedResult = bp_decode(data.bytes, data.length);
            fetching = NO;
        }] resume];
        [session finishTasksAndInvalidate];
    }
}

BPData *bp_checked(void) {
    BPData *out = feedResult;
    feedResult = NULL;
    return out;
}

int32_t bp_release_page(void) {
    return releasePage && [NSWorkspace.sharedWorkspace openURL:releasePage];
}
// Keep in sync with load_symbols. Render the template only once, without
// a view or a window. Alignment insets vary between SF Symbols releases.
int32_t bp_symbol(uint32_t index, uint8_t *out, size_t capacity) {
    @autoreleasepool {
        NSArray *names = @[@"magnifyingglass", @"arrow.clockwise", @"gearshape",
            @"xmark", @"chevron.left", @"app.dashed", @"slider.horizontal.3",
            @"eye.slash", @"info.circle", @"checkmark"];
        if (!NSThread.isMainThread || index >= names.count || !out || capacity < 64*64*4) return 0;
        NSImage *image = nil;
        if (@available(macOS 11.0, *)) {
            image = [NSImage imageWithSystemSymbolName:names[index] accessibilityDescription:nil];
            if (!image) {
                NSArray *alternates = @[@"magnifyingglass.circle", @"arrow.counterclockwise", @"gear",
                    @"xmark.circle", @"arrow.left", @"square.grid.2x2", @"paintbrush",
                    @"eye", @"questionmark.circle", @"checkmark.circle"];
                image = [NSImage imageWithSystemSymbolName:alternates[index] accessibilityDescription:nil];
            }
            NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration
                configurationWithPointSize:48 weight:NSFontWeightMedium];
            image = [image imageWithSymbolConfiguration:config] ?: image;
        }
        CGFloat extent = MAX(image.size.width, image.size.height);
        if (!extent) return 0;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
            pixelsWide:64 pixelsHigh:64 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
            isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bitmapFormat:0
            bytesPerRow:256 bitsPerPixel:32];
        NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
        if (!ctx) return 0;
        CGFloat w = image.size.width * 60 / extent, h = image.size.height * 60 / extent;
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = ctx;
        NSRectFillUsingOperation(NSMakeRect(0,0,64,64), NSCompositingOperationClear);
        [image drawInRect:NSMakeRect(32-w/2,32-h/2,w,h) fromRect:NSZeroRect
                operation:NSCompositingOperationSourceOver fraction:1];
        [NSGraphicsContext restoreGraphicsState];

        int l = 64, r = -1, t = 64, b = -1;
        const uint8_t *src = rep.bitmapData;
        for (int y = 0; y < 64; y++) for (int x = 0; x < 64; x++) {
            if (src[(y*64+x)*4+3] < 32) continue;
            l = MIN(l,x); r = MAX(r,x); t = MIN(t,y); b = MAX(b,y);
        }
        if (r < l) return 0;
        int dx = (63-l-r)/2, dy = (63-t-b)/2;
        for (int y = 0; y < 64; y++) for (int x = 0; x < 64; x++, out += 4) {
            int u = x-dx, v = y-dy;
            out[0] = out[1] = out[2] = 255;
            out[3] = u >= 0 && u < 64 && v >= 0 && v < 64 ? src[(v*64+u)*4+3] : 0;
        }
        return 1;
    }
}

// Main thread only. Keep ordered edges, including multiple reopens in one poll.
// A reopen Apple event is delivered even when the app is already active.
@interface BPPanelEvents : NSObject
@property(nonatomic, weak) NSWindow *panel;
@property(nonatomic, strong) NSMutableArray<NSNumber *> *queue;
@property(nonatomic, strong) id monitor;
@property(nonatomic) pid_t previous;
@property(nonatomic) BOOL shown;
@end

int BPPanelKey(BOOL shown, BOOL active, BOOL own, NSUInteger code, NSUInteger flags) {
    if (!shown || !active || !own) return 0;
    if (code == 53) return 3;
    NSUInteger mask = NSEventModifierFlagCommand | NSEventModifierFlagControl |
        NSEventModifierFlagOption | NSEventModifierFlagShift;
    return code == 43 && (flags & mask) == NSEventModifierFlagCommand ? 4 : 0;
}

@implementation BPPanelEvents
- (NSEvent *)filterKey:(NSEvent *)event active:(BOOL)active keyWindow:(NSWindow *)keyWindow {
    NSWindow *panel = self.panel;
    int key = BPPanelKey(self.shown, active,
        panel && panel.isVisible && keyWindow == panel && (!event.window || event.window == panel),
        event.keyCode, event.modifierFlags);
    if (!key) return event;
    if (key == 3) {
        // Let the focused text client handle Escape during IME composition.
        id responder = panel.firstResponder;
        if ([responder respondsToSelector:@selector(hasMarkedText)] && [responder hasMarkedText])
            return event;
    }
    if (!event.isARepeat) [self.queue addObject:@(key)];
    return nil;
}
- (void)reopen:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    [self.queue addObject:@1];
}
- (void)resigned:(NSNotification *)note {
    if (!self.shown) {
        // A reopen can still be waiting for the next Blood poll.
        if (self.queue.lastObject.intValue == 1) [self.queue addObject:@2];
        return;
    }
    self.shown = NO;
    [self.queue addObject:@2];
    [self.panel orderOut:nil];
}
- (void)activated:(NSNotification *)note {
    NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
    if (!app || app.processIdentifier == NSProcessInfo.processInfo.processIdentifier) return;
    self.previous = app.processIdentifier;
    // Workspace can report the same switch after the next reopen was queued.
    if (self.shown && app.active && !NSApp.active) [self resigned:note];
}
@end

@interface BPMenuTarget : NSObject
@property(nonatomic) NSInteger choice;
@end
@implementation BPMenuTarget
- (void)pick:(NSMenuItem *)item { self.choice = item.tag; }
@end

NSMenu *BPTileMenu(id target, BOOL canHide) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    menu.autoenablesItems = NO;
    NSMenuItem *open = [menu addItemWithTitle:@"Öffnen" action:@selector(pick:) keyEquivalent:@""];
    open.tag = 1;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *hide = [menu addItemWithTitle:@"Aus BloodPad ausblenden" action:@selector(pick:) keyEquivalent:@""];
    hide.tag = 2;
    hide.enabled = canHide;
    open.target = hide.target = target;
    return menu;
}

static BPPanelEvents *events;
// The menu owns the keyboard while it tracks. Escape must close only the menu.
static BOOL menuOpen;
int32_t bp_menu(int32_t canHide) {
    if (!NSThread.isMainThread || !NSApp.active) return 0;
    @autoreleasepool {
        BPMenuTarget *target = [BPMenuTarget new];
        NSMenu *menu = BPTileMenu(target, canHide != 0);
        menu.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        menuOpen = YES;
        [menu popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil];
        menuOpen = NO;
        // Focus may have moved on while the menu was open.
        return NSApp.active ? (int32_t)target.choice : 0;
    }
}

void bp_panel(int32_t state) {
    if (state < 0) {
        if (!events) return;
        [NSEvent removeMonitor:events.monitor];
        [NSNotificationCenter.defaultCenter removeObserver:events];
        [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:events];
        [NSAppleEventManager.sharedAppleEventManager removeEventHandlerForEventClass:'aevt' andEventID:'rapp'];
        events = nil;
        return;
    }
    if (!events) {
        events = [BPPanelEvents new];
        events.queue = [NSMutableArray array];
        [NSNotificationCenter.defaultCenter addObserver:events selector:@selector(resigned:)
            name:NSApplicationDidResignActiveNotification object:NSApp];
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:events selector:@selector(activated:)
            name:NSWorkspaceDidActivateApplicationNotification object:nil];
        [NSAppleEventManager.sharedAppleEventManager setEventHandler:events
            andSelector:@selector(reopen:reply:) forEventClass:'aevt' andEventID:'rapp'];
        events.monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
            handler:^NSEvent *(NSEvent *event) {
                return menuOpen ? event : [events filterKey:event active:NSApp.active keyWindow:NSApp.keyWindow];
            }];
    }
    events.shown = state != 0;
    if (state) {
        events.panel = NSApp.keyWindow ?: NSApp.orderedWindows.firstObject ?: events.panel;
        if (events.panel && !events.panel.isKeyWindow) [events.panel makeKeyAndOrderFront:nil];
    }
}
int32_t bp_event(void) {
    NSNumber *first = events.queue.firstObject;
    if (first) [events.queue removeObjectAtIndex:0];
    return first.intValue;
}
int32_t bp_previous(void) { return events.previous; }
int32_t bp_active(void) { return NSApp.active; }

void bp_colors(uint8_t *out, size_t capacity) {
    if (capacity < 12) return;
    @autoreleasepool {
        NSAppearance *dark = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        [dark performAsCurrentDrawingAppearance:^{
            NSArray *colors = @[NSColor.windowBackgroundColor, NSColor.underPageBackgroundColor,
                NSColor.controlAccentColor, NSColor.labelColor];
            for (NSUInteger i = 0; i < colors.count; ++i) {
                NSColor *rgb = [colors[i] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
                out[3*i] = rgb.redComponent * 255;
                out[3*i+1] = rgb.greenComponent * 255;
                out[3*i+2] = rgb.blueComponent * 255;
            }
        }];
    }
}

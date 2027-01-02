#import "BloodPad.h"
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <malloc/malloc.h>
#include <string.h>
#include <sys/stat.h>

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

// Menu bar apps (LSUIElement) such as Hex or Tailscale count as apps, like in Launchpad. macOS marks its own
// helpers the same way, those stay out. Background programs never have anything to open.
BOOL BPListed(NSDictionary *info, NSString *path) {
    return [info[@"CFBundlePackageType"] isEqual:@"APPL"] && !flag(info[@"LSBackgroundOnly"]) &&
        !(flag(info[@"LSUIElement"]) && [path hasPrefix:@"/System/"]);
}

static NSDictionary *application(NSString *path) {
    if (!path || ![path.pathExtension.lowercaseString isEqual:@"app"]) return nil;
    NSString *contents = [path stringByAppendingPathComponent:@"Contents"];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfURL:
        [NSURL fileURLWithPath:[contents stringByAppendingPathComponent:@"Info.plist"]] error:NULL];
    if (!BPListed(info, path)) return nil;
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

static BOOL isHan(UTF32Char c) {
    return (c >= 0x3400 && c <= 0x4dbf) || (c >= 0x4e00 && c <= 0x9fff) || (c >= 0xf900 && c <= 0xfaff) ||
           (c >= 0x20000 && c <= 0x3ffff);
}

static NSUInteger countCJK(NSString *text, BOOL hanOnly) {
    NSUInteger count = 0;
    for (NSUInteger i = 0; i < text.length; i++) {
        UTF32Char c = [text characterAtIndex:i];
        if (CFStringIsSurrogateHighCharacter((UniChar)c) && i + 1 < text.length &&
            CFStringIsSurrogateLowCharacter([text characterAtIndex:i + 1]))
            c = CFStringGetLongCharacterForSurrogatePair((UniChar)c, [text characterAtIndex:++i]);
        // Kana and Hangul as well.
        if (isHan(c) || (!hanOnly && ((c >= 0x3040 && c <= 0x30ff) || (c >= 0xac00 && c <= 0xd7a3)))) count++;
    }
    return count;
}

static NSArray<NSString *> *asciiWords(NSString *text) {
    NSMutableArray *words = [NSMutableArray array];
    NSCharacterSet *letters = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789"];
    for (NSString *word in [text.lowercaseString componentsSeparatedByCharactersInSet:letters.invertedSet])
        if (word.length) [words addObject:word];
    return words;
}

// Lowercase Latin words without tone marks, one per Chinese character.
static NSArray<NSString *> *latinWords(NSString *text) {
    NSMutableString *latin = [text mutableCopy];
    CFStringTransform((__bridge CFMutableStringRef)latin, NULL, kCFStringTransformToLatin, false);
    CFStringTransform((__bridge CFMutableStringRef)latin, NULL, kCFStringTransformStripCombiningMarks, false);
    CFStringTransform((__bridge CFMutableStringRef)latin, NULL, kCFStringTransformStripDiacritics, false);
    return asciiWords(latin);
}

// The transform reads characters one by one ("yin le"). The tokenizer knows whole words ("yinyue"), and writes
// u with diaeresis as v, like Chinese keyboards. Its words are split again where the syllables are certain.
static NSArray<NSString *> *wordReading(NSString *text) {
    static NSRegularExpression *syllable;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        syllable = [NSRegularExpression regularExpressionWithPattern:
            @"(?:zh|ch|sh|[bpmfdtnlgkhjqxrzcsyw])?(?:iao|uai|ai|ei|ao|ou|ia|ie|io|iu|ua|uo|ui|ue|ve|[aeiouv])(?:ng(?![aeiouv])|n(?![aeiouv])|r(?![aeiouv]))?"
            options:0 error:NULL];
    });
    NSMutableArray *words = [NSMutableArray array];
    CFLocaleRef locale = CFLocaleCreate(NULL, CFSTR("zh-Hans"));
    CFStringTokenizerRef tokens = CFStringTokenizerCreate(NULL, (__bridge CFStringRef)text,
        CFRangeMake(0, (CFIndex)text.length), kCFStringTokenizerUnitWordBoundary, locale);
    while (tokens && CFStringTokenizerAdvanceToNextToken(tokens) != kCFStringTokenizerTokenNone) {
        CFRange range = CFStringTokenizerGetCurrentTokenRange(tokens);
        NSString *token = [text substringWithRange:NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length)];
        NSString *latin = countCJK(token, NO) ? textValue(CFBridgingRelease(
            CFStringTokenizerCopyCurrentTokenAttribute(tokens, kCFStringTokenizerAttributeLatinTranscription))) : nil;
        NSArray<NSString *> *read = latinWords(latin ?: token);
        NSUInteger han = countCJK(token, YES);
        if (latin && read.count == 1 && han > 1) {
            NSString *word = read[0];
            NSMutableArray *parts = [NSMutableArray array];
            NSUInteger length = 0;
            for (NSTextCheckingResult *hit in [syllable matchesInString:word options:0 range:NSMakeRange(0, word.length)]) {
                [parts addObject:[word substringWithRange:hit.range]];
                length += hit.range.length;
            }
            if (parts.count == han && length == word.length) read = parts;
        }
        [words addObjectsFromArray:read];
    }
    if (tokens) CFRelease(tokens);
    if (locale) CFRelease(locale);
    return words;
}

// What else finds a name: every line is one key and starts with a newline. A Chinese, Japanese or Korean name
// gives itself without spaces, and its Latin reading from each syllable on, in full and as initials.
// Other names give nothing, they are searched as they are.
NSString *BPSearchKeys(NSArray<NSString *> *names) {
    NSMutableOrderedSet<NSString *> *keys = [NSMutableOrderedSet orderedSet];
    for (NSString *raw in names) {
        NSString *name = raw.length > 256 ? [raw substringWithRange:[raw rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, 256)]] : raw;
        if (!countCJK(name, NO)) continue;
        name = name.precomposedStringWithCanonicalMapping;
        [keys addObject:[[name componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
            componentsJoinedByString:@""]];
        NSSet *written = [NSSet setWithArray:asciiWords(name)];
        for (NSArray<NSString *> *reading in @[latinWords(name), wordReading(name)]) {
            NSArray<NSString *> *words = [reading subarrayWithRange:NSMakeRange(0, MIN(reading.count, 32u))];
            NSMutableArray *initials = [NSMutableArray array];
            // "QQ" stays whole: qqyy.
            for (NSString *word in words) [initials addObject:[written containsObject:word] ? word : [word substringToIndex:1]];
            for (NSUInteger i = 0; i < words.count; i++) {
                NSRange rest = NSMakeRange(i, words.count - i);
                [keys addObject:[[words subarrayWithRange:rest] componentsJoinedByString:@""]];
                [keys addObject:[[initials subarrayWithRange:rest] componentsJoinedByString:@""]];
            }
        }
    }
    return keys.count ? [@"\n" stringByAppendingString:[keys.array componentsJoinedByString:@"\n"]] : @"";
}

uint64_t bp_keys(const uint8_t *name, size_t length, uint8_t *out, size_t capacity) {
    @autoreleasepool {
        if (!name || !length) return 0;
        NSString *text = [[NSString alloc] initWithBytes:name length:length encoding:NSUTF8StringEncoding];
        NSData *bytes = text ? [BPSearchKeys(@[text]) dataUsingEncoding:NSUTF8StringEncoding] : nil;
        if (out && bytes.length && capacity >= bytes.length) memcpy(out, bytes.bytes, bytes.length);
        return bytes.length;
    }
}

@interface BPScanLock : NSObject
@end
@implementation BPScanLock
@end

// Parsed bundles by path, each with the identity of what was read. A later scan
// only lists folders and stats bundles, and parses what is new or changed.
// Scans of several roots run at the same time.
static id scanLock(void) { return BPScanLock.class; }
static NSMutableDictionary<NSString *, NSArray *> *parsedApps;
static NSArray *parsedLanguages;
static uint64_t parseCount, forgotten;
uint64_t BPParseCount(void) { @synchronized (scanLock()) { return parseCount; } }
uint64_t BPParsedApps(void) { @synchronized (scanLock()) { return parsedApps.count; } }

static NSString *bundleStamp(NSString *path) {
    NSMutableString *stamp = [NSMutableString string];
    for (NSString *part in @[@"", @"Contents", @"Contents/Info.plist", @"Contents/MacOS", @"Contents/Resources"]) {
        struct stat st;
        if (stat([path stringByAppendingPathComponent:part].fileSystemRepresentation, &st)) { [stamp appendString:@"-;"]; continue; }
        [stamp appendFormat:@"%llu.%ld.%ld.%lld;", (unsigned long long)st.st_ino,
            st.st_mtimespec.tv_sec, st.st_mtimespec.tv_nsec, (long long)st.st_size];
    }
    return stamp;
}

// A row of a scan, or NSNull for a bundle the launcher does not show.
static id parsedApp(NSURL *url, NSString *appPath) {
    NSString *stamp = bundleStamp(appPath);
    uint64_t round;
    NSArray *languages = NSLocale.preferredLanguages;
    @synchronized (scanLock()) {
        if (![parsedLanguages isEqual:languages]) { parsedApps = [NSMutableDictionary dictionary]; parsedLanguages = languages; }
        NSArray *known = parsedApps[appPath];
        // The program can lose its permission without any of these dates changing.
        if ([known[0] isEqual:stamp] && !access([known[2] fileSystemRepresentation], X_OK)) return known[1];
        parseCount++;
        round = forgotten;
    }
    id row = NSNull.null;
    NSDictionary *info = application(appPath);
    if (info) {
        NSString *identifier = textValue(info[@"CFBundleIdentifier"]) ?: @"";
        // Finder can report a filename or short name for ordinary bundles.
        // System apps can instead have a translated name supplied by macOS.
        BOOL systemApp = [appPath hasPrefix:@"/System/Applications/"] ||
                         [identifier hasPrefix:@"com.apple."];
        NSString *finder = systemApp ? [NSFileManager.defaultManager displayNameAtPath:appPath] : nil;
        NSString *name = BPDisplayName(url, info, languages, finder);
        NSString *english = localizedName(url, @[@"en"]) ?: bundleName(info) ?: @"";
        // The Chinese names count in every interface language: WeChat is also 微信.
        NSMutableArray *names = [NSMutableArray arrayWithObjects:name, url.lastPathComponent.stringByDeletingPathExtension, nil];
        if (bundleName(info)) [names addObject:bundleName(info)];
        for (NSString *language in @[@"zh-Hans", @"zh-Hant"]) {
            NSString *chinese = localizedName(url, @[language]);
            if (chinese) [names addObject:chinese];
        }
        row = @{
            @(BP_KEYS): [BPSearchKeys(names) dataUsingEncoding:NSUTF8StringEncoding],
            @(BP_ENGLISH): [english dataUsingEncoding:NSUTF8StringEncoding],
            @(BP_ID): [identifier dataUsingEncoding:NSUTF8StringEncoding],
            @(BP_PATH): [appPath dataUsingEncoding:NSUTF8StringEncoding],
            @(BP_NAME): [name dataUsingEncoding:NSUTF8StringEncoding],
            @(BP_STAMP): [stamp dataUsingEncoding:NSUTF8StringEncoding]
        };
    }
    @synchronized (scanLock()) {
        // Bundles the launcher does not show are cheap to read and can become valid any time.
        // What was read before a requested refresh must not come back after it.
        if (round != forgotten) return row;
        if (info) parsedApps[appPath] = @[stamp, row,
            [appPath stringByAppendingFormat:@"/Contents/MacOS/%@", info[@"CFBundleExecutable"]]];
        else [parsedApps removeObjectForKey:appPath];
    }
    return row;
}

// A requested refresh reads everything again, including names inside unchanged bundles.
void bp_forget(void) { @synchronized (scanLock()) { [parsedApps removeAllObjects]; forgotten++; } }

// Forget bundles below a completely read root that are gone.
static void forgetMissing(NSString *root, NSSet *seen) {
    NSString *prefix = [root hasSuffix:@"/"] ? root : [root stringByAppendingString:@"/"];
    @synchronized (scanLock()) {
        for (NSString *path in parsedApps.allKeys)
            if ([path hasPrefix:prefix] && ![seen containsObject:path]) [parsedApps removeObjectForKey:path];
    }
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
        NSMutableArray<NSURL *> *urls = [NSMutableArray array];
        NSMutableArray<NSString *> *paths = [NSMutableArray array];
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
            [urls addObject:url];
            [paths addObject:appPath];
        }
        // Reading the bundles takes most of the time. All cores share it.
        NSMutableArray *rows = [NSMutableArray array];
        if (!failed) {
            NSMutableArray *found = [NSMutableArray array];
            for (NSUInteger i = 0; i < urls.count; i++) [found addObject:NSNull.null];
            dispatch_apply(urls.count, DISPATCH_APPLY_AUTO, ^(size_t i) {
                @autoreleasepool {
                    id row = parsedApp(urls[i], paths[i]);
                    @synchronized (found) { found[i] = row; }
                }
            });
            for (id row in found) if (row != NSNull.null) [rows addObject:row];
            forgetMissing(path, [NSSet setWithArray:paths]);
        }
        return failed ? NULL : snapshot(rows);
    }
}

// Order-independent fingerprint of a snapshot. Equal values mean that nothing a
// launcher shows has changed. 0 only for NULL.
uint64_t bp_digest(const BPData *scan) {
    if (!scan) return 0;
    @autoreleasepool {
        uint64_t sum = 1;
        for (NSDictionary *row in (__bridge NSArray *)scan) {
            uint64_t hash = 14695981039346656037ull;
            for (uint32_t field = 0; field <= BP_STAMP; field++) {
                NSData *bytes = row[@(field)];
                const uint8_t *p = bytes.bytes;
                for (NSUInteger i = 0; i < bytes.length; i++) hash = (hash ^ p[i]) * 1099511628211ull;
                hash = (hash ^ 0xff) * 1099511628211ull;
            }
            sum += hash;
        }
        return sum ?: 1;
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

// Draws into exactly side x side pixels. AppKit picks the closest representation,
// so no larger bitmap stays behind. Any thread, as long as no other one uses the same image.
static int32_t imagePixels(NSImage *icon, int side, uint8_t *out, size_t capacity) {
    @autoreleasepool {
        if (!out || capacity < (size_t)side*side*4) return 0;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
            pixelsWide:side pixelsHigh:side bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
            isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bitmapFormat:0
            bytesPerRow:side*4 bitsPerPixel:32];
        NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
        if (!ctx || !icon) return 0;
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = ctx;
        ctx.imageInterpolation = NSImageInterpolationHigh;
        [icon drawInRect:NSMakeRect(0,0,side,side) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
        [NSGraphicsContext restoreGraphicsState];
        NSBitmapImageRep *rgb = [rep bitmapImageRepByConvertingToColorSpace:NSColorSpace.sRGBColorSpace
            renderingIntent:NSColorRenderingIntentDefault];
        if (!rgb || rgb.bitsPerPixel != 32 || rgb.isPlanar || rgb.bitmapFormat != 0) return 0;
        for (int y = 0; y < side; y++) {
            const uint8_t *src = rgb.bitmapData + y * rgb.bytesPerRow;
            for (int x = 0; x < side; x++, src += 4, out += 4) {
                unsigned a = src[3];
                for (int c = 0; c < 3; c++) out[c] = a ? MIN(255u, (src[c]*255u + a/2)/a) : 0;
                out[3] = a;
            }
        }
        return 1;
    }
}

// Pictures drawn ahead, until bp_tile hands them out.
static NSMutableDictionary<NSString *, NSData *> *preparedTiles;
static NSString *tileKey(NSString *file, uint32_t side) { return [NSString stringWithFormat:@"%u %@", side, file]; }

// Draws many pictures at once on all cores. AppKit gives out the images here on the main thread,
// and every one is drawn by a single thread only.
uint64_t bp_tiles(const BPData *wanted) {
    if (!NSThread.isMainThread || !wanted) return 0;
    @autoreleasepool {
        NSMutableArray<NSString *> *keys = [NSMutableArray array], *files = [NSMutableArray array];
        NSMutableArray *icons = [NSMutableArray array], *tiles = [NSMutableArray array];
        for (NSDictionary *row in (__bridge NSArray *)wanted) {
            NSData *bytes = row[@0];
            NSString *file = absolutePath(bytes.bytes, bytes.length);
            uint32_t side = (uint32_t)[[NSString alloc] initWithData:row[@1] encoding:NSUTF8StringEncoding].intValue;
            if (side < 16 || side > 512 || !file) continue;
            NSImage *icon = [NSWorkspace.sharedWorkspace iconForFile:file];
            NSString *key = tileKey(file, side);
            if (!icon || [keys containsObject:key]) continue;
            [keys addObject:key];
            [files addObject:file];
            // The same app in two sizes must not share one image between two threads.
            [icons addObject:[icon copy]];
            [tiles addObject:[NSMutableData dataWithLength:(NSUInteger)side*side*4]];
        }
        int32_t *done = calloc(keys.count + 1, sizeof *done);
        if (!done) return 0;
        dispatch_apply(keys.count, DISPATCH_APPLY_AUTO, ^(size_t i) {
            NSMutableData *tile = tiles[i];
            @autoreleasepool { if (!application(files[i])) return; }
            done[i] = imagePixels(icons[i], (int)sqrt(tile.length / 4.0), tile.mutableBytes, tile.length);
        });
        // What nobody took from the last call is no longer wanted.
        preparedTiles = [NSMutableDictionary dictionary];
        for (NSUInteger i = 0; i < keys.count; i++) if (done[i]) preparedTiles[keys[i]] = tiles[i];
        free(done);
        return preparedTiles.count;
    }
}

int32_t bp_tile(const uint8_t *path, size_t length, uint32_t side, uint8_t *out, size_t capacity) {
    @autoreleasepool {
        NSString *file = absolutePath(path, length);
        if (side < 16 || side > 512 || !NSThread.isMainThread || !file) return 0;
        NSString *key = tileKey(file, side);
        NSData *ready = preparedTiles[key];
        if (ready && out && capacity >= ready.length) {
            memcpy(out, ready.bytes, ready.length);
            [preparedTiles removeObjectForKey:key];
            return 1;
        }
        if (!application(file)) return 0;
        return imagePixels([NSWorkspace.sharedWorkspace iconForFile:file], (int)side, out, capacity);
    }
}

int32_t bp_pixels(const uint8_t *path, size_t length, uint8_t *out, size_t capacity) {
    return bp_tile(path, length, 128, out, capacity);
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

// Spotlight's own shortcut. Without an entry macOS uses ⌘Space, switched on.
static NSString *const symbolicKeys = @"AppleSymbolicHotKeys";

// 1 the shortcut is ⌘Space, switched on or not, 0 it has other keys, -1 not understood.
static int spotlightBinding(NSDictionary *keys) {
    if (keys && ![keys isKindOfClass:NSDictionary.class]) return -1;
    NSDictionary *entry = keys[@"64"];
    if (!entry) return 1;
    if (![entry isKindOfClass:NSDictionary.class]) return -1;
    // Without a value macOS uses its default, ⌘Space.
    NSDictionary *value = entry[@"value"];
    if (!value) return 1;
    if (![value isKindOfClass:NSDictionary.class]) return -1;
    // Mouse buttons are stored under another type.
    NSString *type = value[@"type"];
    if (type && ![type isEqual:@"standard"]) return 0;
    // Character, key code, modifiers. macOS stores 32 or 65535 as the character of the same ⌘Space.
    NSArray *parts = value[@"parameters"];
    if (![parts isKindOfClass:NSArray.class] || parts.count < 3) return -1;
    for (NSUInteger i = 0; i < 3; i++) if (![parts[i] isKindOfClass:NSNumber.class]) return -1;
    NSInteger character = [parts[0] integerValue];
    NSUInteger mask = NSEventModifierFlagCommand | NSEventModifierFlagControl |
        NSEventModifierFlagOption | NSEventModifierFlagShift | NSEventModifierFlagFunction;
    return type && (character == 32 || character == 65535) && [parts[1] integerValue] == 49 &&
        ([parts[2] unsignedIntegerValue] & mask) == NSEventModifierFlagCommand;
}

static BOOL spotlightOn(NSDictionary *keys) {
    id enabled = [keys[@"64"] objectForKey:@"enabled"];
    return !enabled || flag(enabled);
}

// 1 Spotlight has ⌘Space, 0 it is off or on other keys, -1 not understood.
int BPSpotlightState(NSDictionary *keys) {
    int binding = spotlightBinding(keys);
    return binding == 1 ? spotlightOn(keys) : binding;
}

// Changes nothing but the switch of entry 64.
NSDictionary *BPSpotlightEdit(NSDictionary *keys, BOOL on) {
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:keys ?: @{}];
    NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithDictionary:all[@"64"] ?:
        @{@"value": @{@"type": @"standard", @"parameters": @[@32, @49, @(NSEventModifierFlagCommand)]}}];
    entry[@"enabled"] = @(on);
    all[@"64"] = entry;
    return all;
}

// Makes macOS read the shortcuts again. Otherwise it does so at the next login.
BOOL BPRunHelper(NSString *tool, NSArray<NSString *> *arguments, double seconds) {
    if (![NSFileManager.defaultManager isExecutableFileAtPath:tool]) return NO;
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:tool];
    task.arguments = arguments;
    task.standardOutput = task.standardError = NSFileHandle.fileHandleWithNullDevice;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    task.terminationHandler = ^(NSTask *ended) { dispatch_semaphore_signal(done); };
    if (![task launchAndReturnError:NULL]) return NO;
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)))) return NO;
    return task.terminationReason == NSTaskTerminationReasonExit && task.terminationStatus == 0;
}

static id readKeys(NSString *file, BOOL *readable) {
    *readable = YES;
    if (!file) {
        CFStringRef domain = CFSTR("com.apple.symbolichotkeys");
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        return CFBridgingRelease(CFPreferencesCopyValue((__bridge CFStringRef)symbolicKeys, domain,
            kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    }
    if (![NSFileManager.defaultManager fileExistsAtPath:file]) return nil;
    NSDictionary *all = [NSDictionary dictionaryWithContentsOfURL:[NSURL fileURLWithPath:file] error:NULL];
    *readable = all != nil;
    return all[symbolicKeys];
}

static BOOL writeKeys(NSString *file, NSDictionary *keys) {
    if (!file) {
        CFStringRef domain = CFSTR("com.apple.symbolichotkeys");
        CFPreferencesSetValue((__bridge CFStringRef)symbolicKeys, (__bridge CFDictionaryRef)keys, domain,
            kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        return CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    }
    NSURL *url = [NSURL fileURLWithPath:file];
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:
        [NSDictionary dictionaryWithContentsOfURL:url error:NULL] ?: @{}];
    all[symbolicKeys] = keys;
    return [all writeToURL:url error:NULL];
}

// A nil file is the real setting. Tests pass a file and their own activation.
int32_t BPSpotlightChange(NSString *file, int32_t change, BOOL (^activate)(void)) {
    @autoreleasepool {
        BOOL readable;
        NSDictionary *keys = readKeys(file, &readable);
        int state = readable ? BPSpotlightState(keys) : -1;
        if (state < 0 || change < 0 || (change == 0 && state == 0)) return state;
        // Other keys were chosen in the meantime. They belong to the user, on or off.
        if (change && spotlightBinding(keys) != 1) return 0;
        if (change == 0 || state == 0) {
            NSDictionary *wanted = BPSpotlightEdit(keys, change != 0);
            if (!writeKeys(file, wanted)) return -1;
            // A managed setting can win over what was written.
            if (![readKeys(file, &readable)[@"64"] isEqual:wanted[@"64"]]) return -1;
        }
        // Also if ⌘Space was already stored as on: an earlier activation may have failed.
        if (!activate()) return -1;
        return change != 0;
    }
}

int32_t bp_spotlight(int32_t change, const uint8_t *location, size_t length) {
    @autoreleasepool {
        NSString *file = length ? absolutePath(location, length) : nil;
        // Tests and bare binaries never get at the real shortcuts.
        if (!file && (length || ![NSBundle.mainBundle.bundleIdentifier isEqual:@"local.bloodpad.launcher"])) return -1;
        return BPSpotlightChange(file, change, ^BOOL {
            return file || BPRunHelper(
                @"/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings", @[@"-u"], 3);
        });
    }
}

int32_t bp_keyboard_settings(void) {
    @autoreleasepool {
        return [NSWorkspace.sharedWorkspace openURL:
            [NSURL URLWithString:@"x-apple.systempreferences:com.apple.Keyboard-Settings.extension"]];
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

// The Dock draws at most 128 points. Keep 256 pixels, not the 1024 pixel original.
NSImage *BPDockIcon(uint32_t style) {
    enum { side = 256 };
    NSImage *full = appIcon(style);
    NSMutableData *rgba = [NSMutableData dataWithLength:side*side*4];
    if (!full || !imagePixels(full, side, rgba.mutableBytes, rgba.length)) return nil;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:side pixelsHigh:side bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
        isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bitmapFormat:NSBitmapFormatAlphaNonpremultiplied
        bytesPerRow:side*4 bitsPerPixel:32];
    memcpy(rep.bitmapData, rgba.bytes, rgba.length);
    rep = [rep bitmapImageRepByRetaggingWithColorSpace:NSColorSpace.sRGBColorSpace] ?: rep;
    NSImage *small = [[NSImage alloc] initWithSize:NSMakeSize(128, 128)];
    rep.size = small.size;
    [small addRepresentation:rep];
    return small;
}

int32_t bp_badge(uint32_t style) {
    if (!NSThread.isMainThread) return 0;
    @autoreleasepool {
        NSImage *image = BPDockIcon(style);
        if (!image) return 0;
        NSApp.applicationIconImage = image;
        return 1;
    }
}

int32_t bp_badge_pixels(uint32_t style, uint8_t *out, size_t capacity) {
    if (!NSThread.isMainThread) return 0;
    @autoreleasepool { return imagePixels(appIcon(style), 128, out, capacity); }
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
        NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.1.0";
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

// Sparkle 2 comes with the app bundle and is loaded at run time, so tests and bare binaries
// build and run without it. Only the few public calls used here are declared.
@protocol BPSparkleUpdater <NSObject>
- (BOOL)startUpdater:(NSError **)error;
- (void)checkForUpdateInformation;
@property(nonatomic, readonly) BOOL canCheckForUpdates;
@property(nonatomic, readonly) BOOL sessionInProgress;
@property(nonatomic) BOOL automaticallyChecksForUpdates;
@end
@protocol BPSparkleController <NSObject>
- (instancetype)initWithStartingUpdater:(BOOL)start updaterDelegate:(id)delegate userDriverDelegate:(id)driver;
- (void)checkForUpdates:(id)sender;
@property(nonatomic, readonly) id<BPSparkleUpdater> updater;
@end

// Main thread only. Delegate of Sparkle and target of the menu item.
@interface BPUpdates : NSObject <NSMenuItemValidation>
@property(nonatomic, strong) id<BPSparkleController> controller;
// Hides the panel. It floats above normal windows and would cover the update dialog.
@property(nonatomic, copy) void (^stepAside)(void);
@property(nonatomic, copy) NSString *found;
// Found by the daily check and not shown yet.
@property(nonatomic, copy) NSString *waiting;
@end
@implementation BPUpdates
// Sparkle stores every assignment and restarts its schedule, so assign only real changes.
- (void)follow:(BOOL)daily {
    if (self.controller.updater.automaticallyChecksForUpdates == daily) return;
    self.controller.updater.automaticallyChecksForUpdates = daily;
}
- (void)check:(id)sender {
    if (self.stepAside) self.stepAside();
    [self.controller checkForUpdates:sender];
}
- (BOOL)validateMenuItem:(NSMenuItem *)item { return self.controller.updater.canCheckForUpdates; }
// For the settings: looks for a version without showing a dialog.
- (void)probe {
    if (self.waiting) { feedResult = feedRow(@"stable", self.waiting, @""); return; }
    if (self.controller.updater.sessionInProgress) { feedResult = feedRow(@"timeout", @"", @""); return; }
    self.found = nil;
    fetching = YES;
    [self.controller.updater checkForUpdateInformation];
}
- (void)updater:(id)updater didFindValidUpdate:(id)item { self.found = textValue([item valueForKey:@"displayVersionString"]); }
- (void)updater:(id)updater didFinishUpdateCycleForUpdateCheck:(NSInteger)kind error:(NSError *)error {
    if (kind != 2 || !fetching) return; // SPUUpdateCheckUpdateInformation
    fetching = NO;
    NSString *own = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"0";
    // SUNoUpdateError 1001 is the normal answer without a newer version.
    if (self.found || !error || error.code == 1001) feedResult = feedRow(@"stable", self.found ?: own, @"");
    else feedResult = feedRow(@"offline", @"", @"");
}
// BloodPad is active only while its panel is up. Sparkle would open the dialog behind it and take
// the keyboard, so a daily find only marks the Dock icon and waits for check:.
- (BOOL)supportsGentleScheduledUpdateReminders { return YES; }
- (BOOL)standardUserDriverShouldHandleShowingScheduledUpdate:(id)update andInImmediateFocus:(BOOL)focus { return NO; }
- (void)standardUserDriverWillHandleShowingUpdate:(BOOL)handles forUpdate:(id)update state:(id)state {
    if (handles) { if (self.stepAside) self.stepAside(); return; }
    self.waiting = textValue([update valueForKey:@"displayVersionString"]);
    NSApp.dockTile.badgeLabel = @"1";
}
- (void)standardUserDriverDidReceiveUserAttentionForUpdate:(id)update { NSApp.dockTile.badgeLabel = nil; }
- (void)standardUserDriverWillFinishUpdateSession {
    self.waiting = nil;
    NSApp.dockTile.badgeLabel = nil;
}
@end

// nil without a feed or framework in the bundle, or if Sparkle refuses the configuration.
static BOOL dailyWanted, updatesTried;
// The switch goes first, so a switched off check never goes online.
BOOL BPLaunchUpdates(BPUpdates *made, NSError **error) {
    [made follow:dailyWanted];
    return [made.controller.updater startUpdater:error];
}

BPUpdates *BPStartUpdates(NSBundle *bundle, void (^stepAside)(void)) {
    if (!releaseURL([bundle objectForInfoDictionaryKey:@"SUFeedURL"])) return nil;
    NSBundle *framework = [NSBundle bundleWithPath:
        [bundle.privateFrameworksPath stringByAppendingPathComponent:@"Sparkle.framework"]];
    NSError *error = nil;
    if (!framework || ![framework loadAndReturnError:&error]) {
        NSLog(@"BloodPad: no Sparkle: %@", error.localizedDescription ?: @"not in the bundle");
        return nil;
    }
    BPUpdates *made = [BPUpdates new];
    made.stepAside = stepAside;
    made.controller = [(id<BPSparkleController>)[NSClassFromString(@"SPUStandardUpdaterController") alloc]
        initWithStartingUpdater:NO updaterDelegate:made userDriverDelegate:made];
    if (!made.controller || !BPLaunchUpdates(made, &error)) {
        NSLog(@"BloodPad: Sparkle did not start: %@", error.localizedDescription);
        return nil;
    }
    return made;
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

static BPUpdates *updates;
int32_t BPDaily(BPUpdates *target, BOOL starting, int32_t daily) {
    if (daily >= 0) dailyWanted = daily != 0;
    [target follow:dailyWanted];
    return (target || starting ? 1 : 0) | (dailyWanted ? 2 : 0);
}
int32_t bp_daily(int32_t daily) {
    @autoreleasepool {
        BOOL starting = !updatesTried && [NSBundle.mainBundle objectForInfoDictionaryKey:@"SUFeedURL"];
        return BPDaily(updates, starting, daily);
    }
}
void bp_check(void) {
    @autoreleasepool {
        if (fetching || feedResult) return;
        releasePage = nil;
        if (updates) { [updates probe]; return; }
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
    if (updates) { [updates check:nil]; return 1; }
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
- (void)request:(int)signal {
    [self.queue addObject:@(signal)];
    // The event loop may be in the middle of a long idle wait. End it now.
    NSEvent *wake = [NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0];
    if (wake) [NSApp postEvent:wake atStart:NO];
}
- (void)reopen:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply { [self request:1]; }
// Settings… in the app menu. Also works while BloodPad is active without its panel.
- (void)showSettings:(id)sender { [self request:5]; }
- (void)resigned:(NSNotification *)note {
    if (!self.shown) {
        // A reopen can still be waiting for the next Blood poll.
        int last = self.queue.lastObject.intValue;
        if (last == 1 || last == 5) [self.queue addObject:@2];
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

// German only if it is the first choice, English for everyone else.
BOOL BPEnglish(NSArray<NSString *> *languages) {
    NSString *first = [languages.firstObject stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
    return ![[first componentsSeparatedByString:@"-"].firstObject.lowercaseString isEqual:@"de"];
}

// Tests set the languages here, nil follows macOS.
NSArray<NSString *> *BPLanguages;
static NSString *say(NSString *english, NSString *german) {
    return BPEnglish(BPLanguages ?: NSLocale.preferredLanguages) ? english : german;
}

int32_t bp_english(const uint8_t *preferred, size_t length) {
    @autoreleasepool {
        if (!length) return BPEnglish(BPLanguages ?: NSLocale.preferredLanguages);
        NSString *tag = [[NSString alloc] initWithBytes:preferred length:length encoding:NSUTF8StringEncoding];
        return BPEnglish(tag ? @[tag] : @[]);
    }
}

@interface BPMenuTarget : NSObject
@property(nonatomic) NSInteger choice;
@end
@implementation BPMenuTarget
- (void)pick:(NSMenuItem *)item { self.choice = item.tag; }
@end

NSMenu *BPTileMenu(id target, BOOL canHide) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    menu.autoenablesItems = NO;
    NSMenuItem *open = [menu addItemWithTitle:say(@"Open", @"Öffnen") action:@selector(pick:) keyEquivalent:@""];
    open.tag = 1;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *hide = [menu addItemWithTitle:say(@"Hide from BloodPad", @"Aus BloodPad ausblenden") action:@selector(pick:) keyEquivalent:@""];
    hide.tag = 2;
    hide.enabled = canHide;
    open.target = hide.target = target;
    return menu;
}

static NSString *rowText(NSDictionary *row, NSNumber *field) {
    return [[NSString alloc] initWithData:row[field] encoding:NSUTF8StringEncoding] ?: @"";
}

// "Move to folder" between open and hide. Tag 100 + n stands for row n.
void BPAddMoves(NSMenu *menu, id target, NSArray *rows) {
    if (!rows.count) return;
    NSMenu *places = [[NSMenu alloc] initWithTitle:@""], *partners = [[NSMenu alloc] initWithTitle:@""];
    places.autoenablesItems = partners.autoenablesItems = NO;
    [rows enumerateObjectsUsingBlock:^(NSDictionary *row, NSUInteger index, BOOL *stop) {
        NSMenu *list = [rowText(row, @1) isEqual:@"folder"] ? places : partners;
        NSMenuItem *item = [list addItemWithTitle:rowText(row, @0) action:@selector(pick:) keyEquivalent:@""];
        item.tag = 100 + (NSInteger)index;
        item.target = target;
    }];
    if (partners.numberOfItems) {
        if (places.numberOfItems) [places addItem:NSMenuItem.separatorItem];
        [places addItemWithTitle:say(@"New Folder with", @"Neuer Ordner mit") action:NULL keyEquivalent:@""].submenu = partners;
    }
    NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:say(@"Move to Folder", @"In Ordner verschieben") action:NULL keyEquivalent:@""];
    entry.submenu = places;
    [menu insertItem:entry atIndex:2];
    [menu insertItem:NSMenuItem.separatorItem atIndex:3];
}

static NSArray *menuMoves;
void bp_menu_moves(const BPData *rows) { menuMoves = [(__bridge NSArray *)rows copy]; }

static BPPanelEvents *events;
// The menu owns the keyboard while it tracks. Escape must close only the menu.
static BOOL menuOpen;
int32_t bp_menu(int32_t canHide) {
    NSArray *moves = menuMoves;
    menuMoves = nil;
    if (!NSThread.isMainThread || !NSApp.active) return 0;
    @autoreleasepool {
        BPMenuTarget *target = [BPMenuTarget new];
        NSMenu *menu = BPTileMenu(target, canHide != 0);
        BPAddMoves(menu, target, moves);
        menu.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        menuOpen = YES;
        [menu popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil];
        menuOpen = NO;
        // Focus may have moved on while the menu was open.
        return NSApp.active ? (int32_t)target.choice : 0;
    }
}

// The host builds the app menu without settings. Put them first, once, in the current language.
void BPSettingsItem(NSMenu *bar, id target) {
    NSMenu *menu = bar.numberOfItems ? bar.itemArray[0].submenu : nil;
    if (!menu) return;
    NSInteger index = [menu indexOfItemWithTarget:target andAction:@selector(showSettings:)];
    if (index < 0) {
        index = 0;
        [menu insertItemWithTitle:@"" action:@selector(showSettings:) keyEquivalent:@"," atIndex:0].target = target;
        [menu insertItem:NSMenuItem.separatorItem atIndex:1];
    }
    menu.itemArray[index].title = say(@"Settings…", @"Einstellungen…");
}

// Right below Settings…, once, in the current language. Call after BPSettingsItem.
void BPUpdatesItem(NSMenu *bar, id target) {
    NSMenu *menu = bar.numberOfItems ? bar.itemArray[0].submenu : nil;
    if (!menu || !target) return;
    NSInteger index = [menu indexOfItemWithTarget:target andAction:@selector(check:)];
    if (index < 0) {
        index = MIN(1, menu.numberOfItems);
        [menu insertItemWithTitle:@"" action:@selector(check:) keyEquivalent:@"" atIndex:index].target = target;
    }
    menu.itemArray[index].title = say(@"Check for Updates…", @"Nach Updates suchen…");
}

// Layers join the layer tree only with the first display, views are there at once.
static void metalLayers(NSView *view, void (^use)(CAMetalLayer *)) {
    if ([view.layer isKindOfClass:CAMetalLayer.class]) use((CAMetalLayer *)view.layer);
    for (NSView *child in view.subviews) metalLayers(child, use);
}

// The launcher's own window. During start the key window can be missing or belong to
// an input method, so look for the one that draws with Metal.
NSWindow *BPPanelWindow(NSArray<NSWindow *> *windows) {
    for (NSWindow *window in windows) {
        __block BOOL found = NO;
        metalLayers(window.contentView, ^(CAMetalLayer *layer) { found = YES; });
        if (found) return window;
    }
    return nil;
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
    if (state) BPSettingsItem(NSApp.mainMenu, events);
    if (state) BPUpdatesItem(NSApp.mainMenu, updates);
    static dispatch_once_t once;
    // After the first panel, so loading Sparkle does not delay it.
    if (state) dispatch_once(&once, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            updates = BPStartUpdates(NSBundle.mainBundle, ^{ [events resigned:nil]; });
            updatesTried = YES;
            BPUpdatesItem(NSApp.mainMenu, updates);
        });
    });
    if (state) {
        events.panel = BPPanelWindow(NSApp.windows) ?: NSApp.keyWindow ?: NSApp.orderedWindows.firstObject ?: events.panel;
        if (events.panel && !events.panel.isKeyWindow) [events.panel makeKeyAndOrderFront:nil];
    }
}
// Opacity of the whole panel. An almost invisible panel lets clicks through,
// for example while an app is still starting.
void BPFade(NSWindow *panel, float alpha) {
    CGFloat value = alpha >= 1 ? 1 : alpha > 0 ? alpha : 0;
    if (panel.alphaValue != value) panel.alphaValue = value;
    BOOL through = value < 0.05;
    if (panel.ignoresMouseEvents != through) panel.ignoresMouseEvents = through;
}
void bp_fade(float alpha) { BPFade(events.panel, alpha); }

// A hidden window keeps its full-screen drawables. Shrinking the layer to the
// smallest valid size makes Core Animation drop them, growing it brings them back.
int BPSurfaces(NSView *root, BOOL shown) {
    __block int changed = 0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    metalLayers(root, ^(CAMetalLayer *layer) {
        CGSize full = CGSizeMake(MAX(1, round(layer.bounds.size.width * layer.contentsScale)),
                                 MAX(1, round(layer.bounds.size.height * layer.contentsScale)));
        BOOL small = layer.drawableSize.width <= 1 && layer.drawableSize.height <= 1;
        if (shown == small) { layer.drawableSize = shown ? full : CGSizeMake(1, 1); changed++; }
    });
    [CATransaction commit];
    return changed;
}

void bp_surfaces(int32_t shown) {
    @autoreleasepool {
        if (!NSThread.isMainThread || !events.panel) return;
        BPSurfaces(events.panel.contentView, shown != 0);
        if (!shown) malloc_zone_pressure_relief(NULL, 0);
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

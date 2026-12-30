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
            NSDictionary *local = [NSBundle bundleWithURL:url].localizedInfoDictionary;
            NSString *name = textValue(local[@"CFBundleDisplayName"]) ?: textValue(info[@"CFBundleDisplayName"])
                ?: textValue(local[@"CFBundleName"]) ?: textValue(info[@"CFBundleName"])
                ?: url.lastPathComponent.stringByDeletingPathExtension;
            NSString *identifier = textValue(info[@"CFBundleIdentifier"]) ?: @"";
            [rows addObject:@{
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
        return BPRequest(absolutePath(path, length), NSWorkspace.sharedWorkspace, done, context);
    }
}

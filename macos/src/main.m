// ZIPio (macOS)
//
// Creates a ZIP archive protected with the traditional ZipCrypto cipher (see
// src/zipwriter.c), the only password protection that Windows Explorer can open
// without extra software. Started from the Finder Quick Action ("ZIPio.workflow") as
//
//     SecureZip --zip FILE...
//
// or by itself (file chooser) / by dropping items onto the app icon.
//
// Archive layout rules are identical to the Windows build:
//   one item  -> "<name without extension>.zip"
//   many      -> "Archív.zip"
// created next to the first item; existing files are never overwritten.

#import <Cocoa/Cocoa.h>

#include "zipwriter.h"
#include <fcntl.h>
#include <locale.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#ifndef APP_VERSION
#define APP_VERSION "dev"
#endif

// MARK: - Archive creation

@interface ZipEntry : NSObject
@property(copy) NSString *path;   // path on disk
@property(copy) NSString *name;   // NFC name inside the archive ('/' separated)
@property BOOL isDir;
@property mode_t mode;
@property off_t size;
@property time_t mtime;
@end
@implementation ZipEntry
@end

static NSString *PasswordProblem(NSString *pw) {
    if (pw.length == 0) return @"Zadajte heslo.";
    NSRegularExpression *nonAscii = [NSRegularExpression regularExpressionWithPattern:@"[^ -~]" options:0 error:nil];
    if ([nonAscii firstMatchInString:pw options:0 range:NSMakeRange(0, pw.length)])
        return @"Použite heslo bez diakritiky a emoji.";
    return nil;
}

// Names Windows cannot store: reserved characters, trailing space/dot, device names.
static BOOL NameIsWindowsSafe(NSString *component) {
    static NSRegularExpression *bad;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bad = [NSRegularExpression regularExpressionWithPattern:
                   @"[<>:\"\\\\|?*\\x00-\\x1f]|[ .]$|(?i)^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\\.|$)"
                                                        options:0
                                                          error:nil];
    });
    return [bad firstMatchInString:component options:0 range:NSMakeRange(0, component.length)] == nil;
}

static NSString *Errno(void) { return [NSString stringWithUTF8String:strerror(errno)]; }

static BOOL Collect(NSString *path, NSString *name, NSMutableArray<ZipEntry *> *out,
                    NSMutableSet<NSString *> *seen, NSString **error) {
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) != 0) {
        *error = [@"Nedá sa čítať " stringByAppendingString:path];
        return NO;
    }
    NSString *nfc = name.precomposedStringWithCanonicalMapping;
    if (!NameIsWindowsSafe(nfc.lastPathComponent)) {
        *error = [@"Windows nepodporuje tento názov. Premenujte položku " stringByAppendingString:path];
        return NO;
    }
    if ([seen containsObject:nfc.lowercaseString]) {
        *error = [@"Vo Windowse by sa opakoval názov " stringByAppendingString:nfc];
        return NO;
    }
    [seen addObject:nfc.lowercaseString];

    ZipEntry *e = [ZipEntry new];
    e.path = path;
    e.mtime = st.st_mtimespec.tv_sec;
    if (S_ISDIR(st.st_mode)) {
        e.isDir = YES;
        e.name = [nfc stringByAppendingString:@"/"];
        e.mode = 0755;
        [out addObject:e];
        NSError *err = nil;
        NSArray *children = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:&err];
        if (!children) {
            *error = [@"Nedá sa čítať " stringByAppendingString:path];
            return NO;
        }
        for (NSString *child in [children sortedArrayUsingSelector:@selector(compare:)]) {
            if ([child isEqualToString:@".DS_Store"]) continue;
            if (!Collect([path stringByAppendingPathComponent:child],
                         [name stringByAppendingFormat:@"/%@", child], out, seen, error))
                return NO;
        }
    } else if (S_ISREG(st.st_mode)) {
        e.name = nfc;
        e.mode = st.st_mode & 0777;
        e.size = st.st_size;
        [out addObject:e];
    } else {
        *error = [@"Nepodporovaný odkaz alebo špeciálny súbor " stringByAppendingString:path];
        return NO;
    }
    return YES;
}

static NSString *ZipErrorText(zw_status st, NSString *path) {
    switch (st) {
        case ZW_ERR_OPEN_SOURCE: return [@"Nedá sa čítať " stringByAppendingString:path];
        case ZW_ERR_CHANGED: return [@"Chyba čítania alebo zmena súboru " stringByAppendingString:path];
        case ZW_ERR_TOO_BIG: return [@"Súbor je príliš veľký pre tento typ ZIP " stringByAppendingString:path];
        case ZW_ERR_WRITE: return @"Zápis zlyhal. Skontrolujte voľné miesto.";
        default: return @"Chyba pri zápise ZIP súboru.";
    }
}

static NSString *ArchiveBaseName(NSArray<NSString *> *items) {
    if (items.count == 1) {
        NSString *b = items[0].lastPathComponent.stringByDeletingPathExtension;
        while (b.length && ([b hasSuffix:@" "] || [b hasSuffix:@"."])) b = [b substringToIndex:b.length - 1];
        if (b.length) return b;
    }
    return @"Archív";
}

// Returns the archive path, or nil with a user-facing message in *error.
static NSString *CreateZip(NSArray<NSString *> *items, NSString *password, NSString **error) {
    NSMutableArray<ZipEntry *> *entries = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *item in items) {
        if ([item isEqualToString:@"/"]) {
            *error = @"Vyberte priečinok namiesto celého disku.";
            return nil;
        }
        if (!Collect(item, item.lastPathComponent, entries, seen, error)) return nil;
    }
    NSUInteger files = 0;
    for (ZipEntry *e in entries) if (!e.isDir) files++;
    if (files == 0) {
        *error = @"Výber neobsahuje súbory na zašifrovanie.";
        return nil;
    }

    NSString *dir = items[0].stringByDeletingLastPathComponent;
    char tmpl[PATH_MAX];
    snprintf(tmpl, sizeof tmpl, "%s/.zip-XXXXXX.tmp", dir.fileSystemRepresentation);
    int fd = mkstemps(tmpl, 4);
    if (fd < 0) {
        *error = [@"V priečinku sa nedá vytvoriť ZIP. " stringByAppendingString:Errno()];
        return nil;
    }
    struct stat tmpSt;
    fstat(fd, &tmpSt);

    zipwriter *zw = zw_create(fd);  // takes ownership of fd
    if (!zw) {
        close(fd);
        unlink(tmpl);
        *error = @"Nepodarilo sa uložiť archív.";
        return nil;
    }
    BOOL ok = YES;
    for (NSUInteger i = 0; ok && i < entries.count; i++) {
        ZipEntry *e = entries[i];
        struct stat cur;
        if (lstat(e.path.fileSystemRepresentation, &cur) == 0 && cur.st_dev == tmpSt.st_dev && cur.st_ino == tmpSt.st_ino)
            continue;  // never pack the archive being written

        zw_status st = e.isDir ? zw_add_dir(zw, e.name.UTF8String, e.mtime, e.mode)
                               : zw_add_file(zw, e.name.UTF8String, e.path.fileSystemRepresentation, e.size,
                                             e.mtime, e.mode, password.UTF8String);
        if (st != ZW_OK) {
            *error = ZipErrorText(st, e.path);
            ok = NO;
        }
    }
    if (ok) {
        zw_status st = zw_finish(zw);
        if (st != ZW_OK) {
            *error = ZipErrorText(st, @"");
            ok = NO;
        }
    } else {
        zw_abort(zw);
    }
    if (!ok) {
        unlink(tmpl);
        return nil;
    }
    chmod(tmpl, 0644);

    // Publish under a free name without ever replacing an existing file.
    NSString *base = ArchiveBaseName(items);
    for (int n = 1;; n++) {
        NSString *name = n == 1 ? [base stringByAppendingString:@".zip"] : [NSString stringWithFormat:@"%@ %d.zip", base, n];
        NSString *final = [dir stringByAppendingPathComponent:name];
        if (renamex_np(tmpl, final.fileSystemRepresentation, RENAME_EXCL) == 0) return final;
        if (errno != EEXIST) {
            *error = [@"ZIP sa nepodarilo uložiť. " stringByAppendingString:Errno()];
            unlink(tmpl);
            return nil;
        }
    }
}

// MARK: - Self-installation

static NSString *const kAppFolderName = @"ZIPio.app";
static NSString *const kWorkflowName = @"ZIPio.workflow";

// Copies the app and its Finder Quick Action into the user's account
// (<home>/Applications and <home>/Library/Services). Existing copies are replaced.
static BOOL InstallInto(NSString *home, NSString *appPath, NSString *workflowPath, NSString **error) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *appsDir = [home stringByAppendingPathComponent:@"Applications"];
    NSString *servicesDir = [home stringByAppendingPathComponent:@"Library/Services"];
    NSArray *jobs = @[ @[ appPath, [appsDir stringByAppendingPathComponent:kAppFolderName], appsDir ],
                       @[ workflowPath, [servicesDir stringByAppendingPathComponent:kWorkflowName], servicesDir ] ];
    for (NSArray *job in jobs) {
        NSError *err = nil;
        if (![fm fileExistsAtPath:job[0]]) {
            *error = [@"Chýba súčasť inštalácie: " stringByAppendingString:[job[0] lastPathComponent]];
            return NO;
        }
        if (![fm createDirectoryAtPath:job[2] withIntermediateDirectories:YES attributes:nil error:&err]) {
            *error = err.localizedDescription;
            return NO;
        }
        // Copy next to the target first, then swap, so a failure never leaves a half-installed item.
        NSString *staging = [job[1] stringByAppendingString:@".new"];
        [fm removeItemAtPath:staging error:nil];
        if (![fm copyItemAtPath:job[0] toPath:staging error:&err]) {
            *error = err.localizedDescription;
            return NO;
        }
        [fm removeItemAtPath:job[1] error:nil];
        if (![fm moveItemAtPath:staging toPath:job[1] error:&err]) {
            *error = err.localizedDescription;
            return NO;
        }
    }
    return YES;
}

static BOOL RunTool(NSString *path, NSArray *args) {
    NSTask *t = [NSTask new];
    t.executableURL = [NSURL fileURLWithPath:path];
    t.arguments = args;
    t.standardOutput = NSFileHandle.fileHandleWithNullDevice;
    t.standardError = NSFileHandle.fileHandleWithNullDevice;
    if (![t launchAndReturnError:nil]) return NO;
    [t waitUntilExit];
    return t.terminationStatus == 0;
}

static BOOL IsInstalledCopy(void) {
    NSString *mine = NSBundle.mainBundle.bundlePath.stringByResolvingSymlinksInPath;
    NSString *target = [[NSHomeDirectory() stringByAppendingPathComponent:@"Applications"] stringByAppendingPathComponent:kAppFolderName];
    return [mine isEqualToString:target.stringByResolvingSymlinksInPath];
}

// MARK: - UI

@interface AppDelegate : NSObject <NSApplicationDelegate>
@property BOOL started;
@property(strong) NSWindow *progressWindow;
@end

@implementation AppDelegate

static NSArray<NSString *> *ZipArgs(void) {
    NSArray *args = NSProcessInfo.processInfo.arguments;
    NSUInteger i = [args indexOfObject:@"--zip"];
    if (i == NSNotFound) return nil;
    return [args subarrayWithRange:NSMakeRange(i + 1, args.count - i - 1)];
}

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    NSArray *zipArgs = ZipArgs();
    if (zipArgs) {
        [self startWithItems:zipArgs];
    } else {
        // Give application:openFiles: (drag & drop on the icon) a chance first.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self.started) return;
            if (IsInstalledCopy()) [self chooseItems]; else [self offerInstall];
        });
    }
}

- (void)application:(NSApplication *)app openFiles:(NSArray<NSString *> *)files {
    if (ZipArgs() == nil) [self startWithItems:files];  // with --zip the arguments are authoritative
    [app replyToOpenOrPrint:NSApplicationDelegateReplySuccess];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app { return NO; }

- (void)offerInstall {
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Nainštalovať ZIPio?";
    alert.informativeText = @"Aplikácia sa nainštaluje len pre váš účet, bez hesla správcu. Vo Finderi pribudne akcia ZIPio v ponuke pravého tlačidla.";
    [alert addButtonWithTitle:@"Nainštalovať"];
    [alert addButtonWithTitle:@"Zrušiť"];
    if ([alert runModal] != NSAlertFirstButtonReturn) {
        [NSApp terminate:nil];
        return;
    }
    NSString *error = nil;
    NSString *workflow = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:kWorkflowName];
    BOOL ok = InstallInto(NSHomeDirectory(), NSBundle.mainBundle.bundlePath, workflow, &error);
    NSAlert *result = [NSAlert new];
    if (ok) {
        NSString *installed = [[NSHomeDirectory() stringByAppendingPathComponent:@"Applications"] stringByAppendingPathComponent:kAppFolderName];
        NSString *lsregister = @"/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister";
        RunTool(lsregister, @[ @"-f", installed ]);
        RunTool(@"/System/Library/CoreServices/pbs", @[ @"-update" ]);
        result.messageText = @"Hotovo.";
        result.informativeText = @"Vo Finderi vyberte položky, kliknite pravým tlačidlom a zvoľte Rýchle akcie alebo Služby → ZIPio.\nAk sa akcia hneď nezobrazí, odhláste sa a znova prihláste.";
    } else {
        result.alertStyle = NSAlertStyleWarning;
        result.messageText = @"Inštalácia zlyhala";
        result.informativeText = error ?: @"";
    }
    [result runModal];
    [NSApp terminate:nil];
}

- (void)chooseItems {
    [NSApp activateIgnoringOtherApps:YES];
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseFiles = YES;
    panel.canChooseDirectories = YES;
    panel.allowsMultipleSelection = YES;
    panel.prompt = @"Vybrať";
    if ([panel runModal] != NSModalResponseOK || panel.URLs.count == 0) {
        [NSApp terminate:nil];
        return;
    }
    NSMutableArray *paths = [NSMutableArray array];
    for (NSURL *u in panel.URLs) [paths addObject:u.path];
    [self startWithItems:paths];
}

- (void)startWithItems:(NSArray<NSString *> *)rawItems {
    if (self.started) return;
    self.started = YES;
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *p in rawItems) {
        if (p.length == 0) continue;
        NSString *abs = [p hasPrefix:@"/"] ? p : [NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:p];
        while (abs.length > 1 && [abs hasSuffix:@"/"]) abs = [abs substringToIndex:abs.length - 1];
        [items addObject:abs];
    }
    dispatch_async(dispatch_get_main_queue(), ^{ [self runWithItems:items]; });
}

- (void)runWithItems:(NSArray<NSString *> *)items {
    if (items.count == 0) {
        [NSApp terminate:nil];
        return;
    }
    [NSApp activateIgnoringOtherApps:YES];
    NSString *password = [self askPasswordForCount:items.count];
    if (!password) {
        [NSApp terminate:nil];
        return;
    }
    [self showProgress];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = nil;
        NSString *path = CreateZip(items, password, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.progressWindow orderOut:nil];
            [self finishWithPath:path error:error];
        });
    });
}

- (NSString *)askPasswordForCount:(NSUInteger)count {
    NSString *problem = nil;
    for (;;) {
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Vytvoriť ZIPio";
        alert.informativeText = [NSString stringWithFormat:@"Počet položiek %lu\nPoužite heslo bez diakritiky a emoji.", (unsigned long)count];
        [alert addButtonWithTitle:@"Vytvoriť ZIP"];
        [alert addButtonWithTitle:@"Zrušiť"];

        NSView *box = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 82)];
        NSSecureTextField *f1 = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 58, 300, 24)];
        NSSecureTextField *f2 = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 28, 300, 24)];
        f1.placeholderString = @"Heslo bez diakritiky";
        f2.placeholderString = @"Zopakujte heslo";
        NSTextField *msg = [NSTextField labelWithString:problem ?: @""];
        msg.frame = NSMakeRect(0, 0, 300, 20);
        msg.textColor = NSColor.systemRedColor;
        [box addSubview:f1];
        [box addSubview:f2];
        [box addSubview:msg];
        f1.nextKeyView = f2;
        f2.nextKeyView = f1;
        alert.accessoryView = box;
        alert.window.initialFirstResponder = f1;

        if ([alert runModal] != NSAlertFirstButtonReturn) return nil;
        NSString *p1 = f1.stringValue, *p2 = f2.stringValue;
        if (p1.length == 0 || p2.length == 0) { problem = @"Zadajte heslo."; continue; }
        if (![p1 isEqualToString:p2]) { problem = @"Heslá sa nezhodujú. Skúste znova."; continue; }
        problem = PasswordProblem(p1);
        if (!problem) return p1;
    }
}

- (void)showProgress {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 320, 96)
                                              styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    w.title = @"Vytváram ZIP";
    w.releasedWhenClosed = NO;
    NSTextField *label = [NSTextField labelWithString:@"Čakajte, prosím"];
    label.frame = NSMakeRect(60, 38, 240, 20);
    NSProgressIndicator *spin = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(20, 36, 24, 24)];
    spin.style = NSProgressIndicatorStyleSpinning;
    spin.indeterminate = YES;
    [w.contentView addSubview:label];
    [w.contentView addSubview:spin];
    [spin startAnimation:nil];
    [w center];
    [w makeKeyAndOrderFront:nil];
    self.progressWindow = w;
}

- (void)finishWithPath:(NSString *)path error:(NSString *)error {
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert = [NSAlert new];
    if (path) {
        alert.messageText = @"ZIP bol vytvorený.";
        alert.informativeText = [NSString stringWithFormat:
            @"%@\nVo Windows zvoľte Extrahovať všetko.\nZipCrypto poskytuje len slabú ochranu. Názvy súborov sú viditeľné aj bez hesla.", path];
        [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[ [NSURL fileURLWithPath:path] ]];
    } else {
        alert.alertStyle = NSAlertStyleWarning;
        alert.messageText = @"ZIP sa nepodarilo vytvoriť";
        alert.informativeText = error ?: @"";
    }
    [alert runModal];
    [NSApp terminate:nil];
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        AppDelegate *delegate = [AppDelegate new];
        app.delegate = delegate;
        app.activationPolicy = NSApplicationActivationPolicyRegular;
        [app run];
    }
    return 0;
}

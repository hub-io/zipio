// Headless test of the archive code in src/main.m (no UI is started).
//   macos/tests/run.sh
#define main secure_zip_main
#include "../src/main.m"
#undef main

static int failures = 0;
#define CHECK(cond, msg) do { if (!(cond)) { fprintf(stderr, "FAIL: %s\n", msg); failures++; } } while (0)

static void WriteFile(NSString *path, NSData *data) {
    [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent
                            withIntermediateDirectories:YES attributes:nil error:nil];
    [data writeToFile:path atomically:NO];
}

static int Run(NSArray<NSString *> *argv, NSString **out) {
    NSTask *t = [NSTask new];
    t.executableURL = [NSURL fileURLWithPath:argv[0]];
    t.arguments = [argv subarrayWithRange:NSMakeRange(1, argv.count - 1)];
    NSPipe *p = [NSPipe pipe];
    t.standardOutput = p;
    t.standardError = p;
    [t launchAndReturnError:nil];
    NSData *d = [p.fileHandleForReading readDataToEndOfFile];
    [t waitUntilExit];
    if (out) *out = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    return t.terminationStatus;
}

int main(void) {
    @autoreleasepool {
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
        NSMutableData *big = [NSMutableData data];
        for (int i = 0; i < 50000; i++) [big appendData:[@"compressible data " dataUsingEncoding:NSUTF8StringEncoding]];
        NSMutableData *rnd = [NSMutableData dataWithLength:5000];
        arc4random_buf(rnd.mutableBytes, rnd.length);
        NSData *tiny = [@"x" dataUsingEncoding:NSUTF8StringEncoding];
        NSData *dia = [@"diakritika v názve" dataUsingEncoding:NSUTF8StringEncoding];

        NSString *src = [root stringByAppendingPathComponent:@"src"];
        WriteFile([src stringByAppendingPathComponent:@"docs/big.txt"], big);
        WriteFile([src stringByAppendingPathComponent:@"docs/ľščť.txt"], dia);
        WriteFile([src stringByAppendingPathComponent:@"empty.bin"], [NSData data]);
        WriteFile([src stringByAppendingPathComponent:@"rnd.bin"], rnd);
        WriteFile([src stringByAppendingPathComponent:@"tiny.txt"], tiny);
        WriteFile([src stringByAppendingPathComponent:@".DS_Store"], tiny);
        NSString *single = [root stringByAppendingPathComponent:@"single.txt"];
        WriteFile(single, tiny);

        // password rules
        CHECK(PasswordProblem(@"") != nil, "empty password rejected");
        CHECK(PasswordProblem(@"héslo") != nil, "diacritics rejected");
        CHECK(PasswordProblem(@"Abc 123!") == nil, "ascii accepted");

        // multiple items -> Archív.zip
        NSString *err = nil;
        NSString *zip = CreateZip(@[ src, single ], @"Tajne Heslo 1", &err);
        CHECK(zip != nil, err.UTF8String ?: "create");
        CHECK([zip.lastPathComponent isEqualToString:@"Archív.zip"], "name Archív.zip");
        NSString *zip2 = CreateZip(@[ src, single ], @"x", &err);
        CHECK([zip2.lastPathComponent isEqualToString:@"Archív 2.zip"], "no overwrite");

        NSString *out = nil, *extract = [root stringByAppendingPathComponent:@"out"];
        CHECK(Run(@[ @"/usr/bin/unzip", @"-qq", @"-P", @"wrong", zip, @"-d", extract ], &out) != 0, "wrong password must fail");
        [NSFileManager.defaultManager removeItemAtPath:extract error:nil];
        CHECK(Run(@[ @"/usr/bin/unzip", @"-qq", @"-P", @"Tajne Heslo 1", zip, @"-d", extract ], &out) == 0, out.UTF8String);
        NSArray *expect = @[ @[ @"src/docs/big.txt", big ], @[ @"src/docs/ľščť.txt", dia ], @[ @"src/empty.bin", [NSData data] ],
                             @[ @"src/rnd.bin", rnd ], @[ @"src/tiny.txt", tiny ], @[ @"single.txt", tiny ] ];
        for (NSArray *e in expect) {
            NSData *got = [NSData dataWithContentsOfFile:[extract stringByAppendingPathComponent:e[0]]];
            CHECK([got isEqualToData:e[1]], [@"content " stringByAppendingString:e[0]].UTF8String);
        }
        CHECK(![NSFileManager.defaultManager fileExistsAtPath:[extract stringByAppendingPathComponent:@"src/.DS_Store"]], ".DS_Store skipped");

        // single item -> "<name>.zip" (extension dropped)
        NSString *z3 = CreateZip(@[ single ], @"pw", &err);
        CHECK([z3.lastPathComponent isEqualToString:@"single.zip"], "single name");

        // refusals
        NSString *link = [root stringByAppendingPathComponent:@"link"];
        symlink(single.fileSystemRepresentation, link.fileSystemRepresentation);
        CHECK(CreateZip(@[ link ], @"pw", &err) == nil, "symlink refused");
        WriteFile([root stringByAppendingPathComponent:@"bad?.txt"], tiny);
        CHECK(CreateZip(@[ [root stringByAppendingPathComponent:@"bad?.txt"] ], @"pw", &err) == nil, "windows-invalid name refused");
        [NSFileManager.defaultManager createDirectoryAtPath:[root stringByAppendingPathComponent:@"emptydir"] withIntermediateDirectories:YES attributes:nil error:nil];
        CHECK(CreateZip(@[ [root stringByAppendingPathComponent:@"emptydir"] ], @"pw", &err) == nil, "folder without files refused");

        // leftovers
        for (NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:root error:nil])
            CHECK(![f hasSuffix:@".tmp"], "temp file left behind");

        printf("ZIP: %s\n", zip.UTF8String);
        // keep the archive for external inspection
        [NSFileManager.defaultManager copyItemAtPath:zip toPath:@"/tmp/securezip-test.zip" error:nil];
        [NSFileManager.defaultManager removeItemAtPath:root error:nil];
        if (failures == 0) printf("All macOS archive tests passed\n");
    }
    return failures ? 1 : 0;
}

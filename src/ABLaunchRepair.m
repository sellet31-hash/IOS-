#import <Foundation/Foundation.h>
#import <crt_externs.h>
#import <zlib.h>
#import <spawn.h>
#import <sys/sysctl.h>
#import <sys/wait.h>
#import <unistd.h>

extern char **environ;

static NSData *ABGunzipData(NSData *compressed);

static BOOL ABGetMachString(const char *name, char *buffer, size_t size) {
    if (size == 0) {
        return NO;
    }
    size_t length = size;
    return sysctlbyname(name, buffer, &length, NULL, 0) == 0 && length > 0;
}

static BOOL ABNeedsLaunchRepair(void) {
    if (getenv("AB_LAUNCH_REPAIRED") != NULL) {
        return NO;
    }
    NSOperatingSystemVersion version = NSProcessInfo.processInfo.operatingSystemVersion;
    if (version.majorVersion != 15) {
        return NO;
    }
    char machine[64] = {0};
    if (!ABGetMachString("hw.machine", machine, sizeof(machine))) {
        return NO;
    }
    if (strncmp(machine, "iPhone13,", 9) != 0) {
        return NO;
    }
    NSBundle *bundle = NSBundle.mainBundle;
    NSString *bodyPath = [bundle pathForResource:@"AppBackup.body" ofType:@"gz"];
    NSString *execPath = bundle.executablePath;
    if (bodyPath.length == 0 || execPath.length == 0) {
        return NO;
    }
    NSData *compressed = [NSData dataWithContentsOfFile:bodyPath];
    NSData *body = ABGunzipData(compressed);
    NSData *exec = [NSData dataWithContentsOfFile:execPath];
    if (body.length == 0 || exec.length == 0) {
        return NO;
    }
    if ([body isEqualToData:exec]) {
        return NO;
    }
    return YES;
}

static NSData *ABGunzipData(NSData *compressed) {
    if (compressed.length == 0) {
        return nil;
    }
    z_stream stream = {0};
    if (inflateInit2(&stream, 15 + 16) != Z_OK) {
        return nil;
    }
    NSMutableData *output = [NSMutableData dataWithCapacity:compressed.length * 2];
    NSUInteger chunk = 64 * 1024;
    NSMutableData *outputBuffer = [NSMutableData dataWithLength:chunk];
    stream.next_in = (Bytef *)compressed.bytes;
    stream.avail_in = (uInt)compressed.length;
    int code = Z_OK;
    while (code == Z_OK) {
        stream.next_out = outputBuffer.mutableBytes;
        stream.avail_out = (uInt)outputBuffer.length;
        code = inflate(&stream, Z_SYNC_FLUSH);
        if (code != Z_OK && code != Z_STREAM_END) {
            inflateEnd(&stream);
            return nil;
        }
        NSUInteger produced = outputBuffer.length - stream.avail_out;
        if (produced > 0) {
            [output appendBytes:outputBuffer.mutableBytes length:produced];
        }
        if (code == Z_STREAM_END) {
            break;
        }
    }
    inflateEnd(&stream);
    return output.length > 0 ? output : nil;
}

static NSString *ABToolRoot(void) {
    NSFileManager *files = NSFileManager.defaultManager;
    if ([files isExecutableFileAtPath:@"/var/jb/usr/bin/sudo"] && [files isExecutableFileAtPath:@"/var/jb/usr/bin/bash"]) {
        return @"/var/jb/usr/bin";
    }
    if ([files isExecutableFileAtPath:@"/usr/bin/sudo"] && [files isExecutableFileAtPath:@"/bin/bash"]) {
        return @"/usr/bin";
    }
    return nil;
}

static int ABRunCommand(NSArray<NSString *> *argv, NSString *password) {
    if (argv.count == 0) {
        return -1;
    }
    char **cargv = calloc(argv.count + 1, sizeof(char *));
    for (NSUInteger index = 0; index < argv.count; index++) {
        cargv[index] = (char *)argv[index].UTF8String;
    }
    int inputPipe[2] = {-1, -1};
  if (password.length > 0) {
        if (pipe(inputPipe) != 0) {
            free(cargv);
            return -1;
        }
    }
    pid_t pid = 0;
    int spawned = 0;
    if (password.length > 0) {
        posix_spawn_file_actions_t actions;
        posix_spawn_file_actions_init(&actions);
        posix_spawn_file_actions_adddup2(&actions, inputPipe[0], STDIN_FILENO);
        posix_spawn_file_actions_addclose(&actions, inputPipe[0]);
        posix_spawn_file_actions_addclose(&actions, inputPipe[1]);
        spawned = posix_spawn(&pid, cargv[0], &actions, NULL, cargv, environ);
        posix_spawn_file_actions_destroy(&actions);
    } else {
        spawned = posix_spawn(&pid, cargv[0], NULL, NULL, cargv, environ);
    }
    if (password.length > 0) {
        close(inputPipe[0]);
        NSData *secret = [[password stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
        if (secret.length) {
            write(inputPipe[1], secret.bytes, secret.length);
        }
        close(inputPipe[1]);
    }
    free(cargv);
    if (spawned != 0) {
        return -1;
    }
    int status = -1;
    waitpid(pid, &status, 0);
    return status;
}

static NSString *ABRunCommandOutput(NSString *launchPath, NSArray<NSString *> *arguments) {
    int outputPipe[2] = {-1, -1};
    if (pipe(outputPipe) != 0) {
        return @"";
    }
    NSMutableArray<NSString *> *argv = [NSMutableArray arrayWithObject:launchPath];
    if (arguments.count) {
        [argv addObjectsFromArray:arguments];
    }
    char **cargv = calloc(argv.count + 1, sizeof(char *));
    for (NSUInteger index = 0; index < argv.count; index++) {
        cargv[index] = (char *)argv[index].UTF8String;
    }
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, outputPipe[1], STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&actions, outputPipe[1], STDERR_FILENO);
    posix_spawn_file_actions_addclose(&actions, outputPipe[0]);
    posix_spawn_file_actions_addclose(&actions, outputPipe[1]);
    pid_t pid = 0;
    int spawned = posix_spawn(&pid, launchPath.UTF8String, &actions, NULL, cargv, environ);
    posix_spawn_file_actions_destroy(&actions);
    close(outputPipe[1]);
    free(cargv);
    if (spawned != 0) {
        close(outputPipe[0]);
        return @"";
    }
    NSMutableData *output = [NSMutableData data];
    char buffer[512];
    ssize_t nbytes = 0;
    while ((nbytes = read(outputPipe[0], buffer, sizeof(buffer))) > 0) {
        [output appendBytes:buffer length:(NSUInteger)nbytes];
    }
    close(outputPipe[0]);
    int status = 0;
    waitpid(pid, &status, 0);
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        return @"";
    }
    NSString *text = [[NSString alloc] initWithData:output encoding:NSUTF8StringEncoding];
    NSRange range = [text rangeOfString:@"CDHash="];
    if (range.location == NSNotFound) {
        return @"";
    }
    NSString *tail = [text substringFromIndex:range.location + range.length];
    NSCharacterSet *breaks = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSUInteger stop = 0;
    while (stop < tail.length) {
        unichar ch = [tail characterAtIndex:stop];
        if ([breaks characterIsMember:ch]) {
            break;
        }
        stop++;
    }
    return [tail substringToIndex:stop];
}

static NSString *ABCDHashForBinary(NSString *path) {
    NSString *ldid = [@"/var/jb/usr/bin/ldid" stringByResolvingSymlinksInPath];
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:ldid]) {
        ldid = [@"/usr/bin/ldid" stringByResolvingSymlinksInPath];
    }
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:ldid]) {
        return @"";
    }
    return ABRunCommandOutput(ldid, @[ @"-h", path ]);
}

static void ABRepairLaunchSignatureIfNeeded(void) {
    if (!ABNeedsLaunchRepair()) {
        return;
    }
    NSBundle *bundle = NSBundle.mainBundle;
    NSString *bodyPath = [bundle pathForResource:@"AppBackup.body" ofType:@"gz"];
    NSString *execPath = bundle.executablePath;
    NSString *root = ABToolRoot();
    if (bodyPath.length == 0 || execPath.length == 0 || root.length == 0) {
        return;
    }

    NSMutableString *script = [NSMutableString string];
    [script appendFormat:@"set -eu\n"];
    [script appendFormat:@"bodygz=%@\n", bodyPath];
    [script appendFormat:@"execp=%@\n", execPath];
    [script appendFormat:@"gzip=\"/usr/bin/gzip\"\n"];
    [script appendFormat:@"[ -x /var/jb/usr/bin/gzip ] && gzip=/var/jb/usr/bin/gzip\n"];
    [script appendFormat:@"\"$gzip\" -dc \"$bodygz\" > \"$execp\"\n"];
    [script appendFormat:@"chmod 755 \"$execp\"\n"];
    NSString *hash = @"";
    NSData *compressed = [NSData dataWithContentsOfFile:bodyPath];
    NSData *body = ABGunzipData(compressed);
  if (body.length > 0) {
        NSString *tempPath = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
        if ([body writeToFile:tempPath atomically:YES]) {
            hash = ABCDHashForBinary(tempPath);
            [[NSFileManager defaultManager] removeItemAtPath:tempPath error:nil];
        }
    }
    if (hash.length >= 20) {
        [script appendFormat:@"/var/jb/basebin/jbctl trustcache add %@\n", hash];
    }
    NSArray<NSString *> *sudoArgv = @[
        [root stringByAppendingPathComponent:@"sudo"],
        @"-S",
        @"-p",
        @"",
        @"--",
        [root isEqualToString:@"/usr/bin"] ? @"/bin/bash" : [root stringByAppendingPathComponent:@"bash"],
        @"-c",
        script
    ];
    int status = ABRunCommand(sudoArgv, @"alpine");
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        return;
    }
    setenv("AB_LAUNCH_REPAIRED", "1", 1);
    char **argv = *_NSGetArgv();
    execv(execPath.fileSystemRepresentation, argv);
}

__attribute__((constructor(101))) static void ABLaunchRepairEntry(void) {
    @autoreleasepool {
        ABRepairLaunchSignatureIfNeeded();
    }
}
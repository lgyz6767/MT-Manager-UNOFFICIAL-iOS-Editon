#import "MTRemoteServer.h"
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <unistd.h>

static NSString *MTHumanSize(unsigned long long b) {
    if (b >= 1073741824ULL) return [NSString stringWithFormat:@"%.1f G", b / 1073741824.0];
    if (b >= 1048576ULL) return [NSString stringWithFormat:@"%.1f M", b / 1048576.0];
    if (b >= 1024ULL) return [NSString stringWithFormat:@"%.1f K", b / 1024.0];
    return [NSString stringWithFormat:@"%llu B", b];
}

static NSString *MTURLDecode(NSString *s) {
    return [s stringByRemovingPercentEncoding] ?: s;
}

static NSString *MTURLEncode(NSString *s) {
    NSCharacterSet *allowed = [NSCharacterSet URLPathAllowedCharacterSet];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: s;
}

static NSString *MTLocalIPAddress(void) {
    struct ifaddrs *ifa = NULL;
    NSString *ip = nil;
    if (getifaddrs(&ifa) == 0) {
        for (struct ifaddrs *p = ifa; p; p = p->ifa_next) {
            if (!p->ifa_addr || p->ifa_addr->sa_family != AF_INET) continue;
            NSString *name = @(p->ifa_name);
            if (![name isEqualToString:@"en0"] && ![name isEqualToString:@"en1"]) continue;
            char buf[64];
            inet_ntop(AF_INET, &((struct sockaddr_in *)p->ifa_addr)->sin_addr, buf, sizeof buf);
            ip = @(buf);
            if ([name isEqualToString:@"en0"]) break;
        }
        freeifaddrs(ifa);
    }
    return ip ?: @"127.0.0.1";
}

@interface MTRemoteServer ()
@property (nonatomic, assign) int listenFD;
@property (nonatomic, assign) BOOL running;
@property (nonatomic, copy) NSString *localAddress;
@property (nonatomic, strong) dispatch_queue_t queue;
@end

@implementation MTRemoteServer

- (instancetype)init {
    if ((self = [super init])) {
        _port = 2121;
        _user = @"";
        _password = @"";
        _rootPath = @"/var/mobile";
        _localAddress = MTLocalIPAddress();
    }
    return self;
}

- (BOOL)startWithError:(NSString **)error {
    if (_running) return YES;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) { if (error) *error = @"无法创建 socket"; return NO; }
    int yes = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons((uint16_t)_port);
    if (bind(fd, (struct sockaddr *)&addr, sizeof addr) < 0) {
        close(fd);
        if (error) *error = [NSString stringWithFormat:@"端口 %ld 被占用或无权限", (long)_port];
        return NO;
    }
    if (listen(fd, 8) < 0) {
        close(fd);
        if (error) *error = @"listen 失败";
        return NO;
    }
    _listenFD = fd;
    _running = YES;
    _queue = dispatch_queue_create("mt.remote.server", DISPATCH_QUEUE_SERIAL);
    __weak typeof(self) weakSelf = self;
    dispatch_async(_queue, ^{ [weakSelf acceptLoop]; });
    return YES;
}

- (void)stop {
    if (!_running) return;
    _running = NO;
    if (_listenFD > 0) { close(_listenFD); _listenFD = -1; }
}

- (void)acceptLoop {
    while (_running) {
        int c = accept(_listenFD, NULL, NULL);
        if (c < 0) {
            if (!_running) break;
            usleep(100000);
            continue;
        }
        if (_ftpMode) [self handleFTP:c];
        else [self handleHTTP:c];
        close(c);
    }
}

#pragma mark - HTTP

- (NSData *)readHTTPBody:(int)fd header:(NSString *)header {
    NSInteger len = 0;
    for (NSString *line in [header componentsSeparatedByString:@"\r\n"]) {
        if ([[line lowercaseString] hasPrefix:@"content-length:"]) {
            len = [[line substringFromIndex:15] integerValue];
            break;
        }
    }
    if (len <= 0 || len > 64 << 20) return nil;
    NSMutableData *body = [NSMutableData dataWithLength:len];
    uint8_t *p = body.mutableBytes;
    NSInteger got = 0;
    while (got < len) {
        ssize_t n = read(fd, p + got, (size_t)(len - got));
        if (n <= 0) break;
        got += n;
    }
    return body;
}

- (void)sendHTTP:(int)fd code:(NSString *)code type:(NSString *)type body:(NSData *)body {
    NSString *head = [NSString stringWithFormat:
        @"HTTP/1.1 %@\r\nServer: MTFile\r\nContent-Type: %@\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n",
        code, type, (unsigned long)body.length];
    NSMutableData *out = [[head dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [out appendData:body ?: [NSData data]];
    const uint8_t *p = out.bytes;
    size_t left = out.length;
    while (left > 0) {
        ssize_t n = write(fd, p, left);
        if (n <= 0) break;
        p += n; left -= (size_t)n;
    }
}

- (NSString *)htmlForDirectory:(NSString *)dir urlPath:(NSString *)urlPath {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray *items = [[fm contentsOfDirectoryAtPath:dir error:NULL]
                      sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    NSMutableString *h = [NSMutableString stringWithFormat:
        @"<!DOCTYPE html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
        @"<title>MT 管理器 · %@</title><style>body{font-family:-apple-system;background:#1e1e1e;color:#eee;padding:16px}"
        @"a{color:#4da3ff;text-decoration:none}li{display:flex;justify-content:space-between;padding:10px 0;border-bottom:1px solid #333}"
        @"small{color:#888}h2{font-size:16px;color:#aaa}</style></head><body><h2>%@</h2><ul style=\"list-style:none;padding:0\">",
        urlPath, urlPath];
    NSString *parent = [urlPath stringByDeletingLastPathComponent];
    if (urlPath.length > 1) [h appendFormat:@"<li><a href=\"%@\">⬆ 上一级</a></li>", parent.length ? parent : @"/"];
    for (NSString *name in items) {
        if ([name hasPrefix:@"."]) continue;
        NSString *full = [dir stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        [fm fileExistsAtPath:full isDirectory:&isDir];
        NSString *link = [urlPath stringByAppendingPathComponent:name];
        if (isDir) {
            [h appendFormat:@"<li><a href=\"%@/\">%@</a><small>文件夹</small></li>", MTURLEncode(link), name];
        } else {
            unsigned long long sz = [[fm attributesOfItemAtPath:full error:NULL][NSFileSize] unsignedLongLongValue];
            [h appendFormat:@"<li><a href=\"%@\">%@</a><small>%@</small></li>", MTURLEncode(link), name, MTHumanSize(sz)];
        }
    }
    [h appendString:@"</ul><p style=\"color:#666;font-size:12px;margin-top:24px\">MT 管理器 · 局域网文件传输</p></body></html>"];
    return h;
}

- (void)handleHTTP:(int)fd {
    NSMutableData *headBuf = [NSMutableData data];
    char buf[2048];
    while (headBuf.length < 65536) {
        ssize_t n = read(fd, buf, sizeof buf);
        if (n <= 0) break;
        [headBuf appendBytes:buf length:(NSUInteger)n];
        if ([headBuf rangeOfData:[@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, headBuf.length)].location != NSNotFound) break;
    }
    NSString *head = [[NSString alloc] initWithData:headBuf encoding:NSUTF8StringEncoding];
    if (!head.length) return;
    NSArray *lines = [head componentsSeparatedByString:@"\r\n"];
    NSArray *first = [lines.firstObject componentsSeparatedByString:@" "];
    if (first.count < 2) return;
    NSString *method = first[0];
    NSString *rawPath = [first[1] componentsSeparatedByString:@"?"].firstObject;
    NSString *path = MTURLDecode(rawPath);

    NSString *root = self.rootPath.stringByStandardizingPath;
    NSString *full = [root stringByAppendingPathComponent:path].stringByStandardizingPath;
    if (![full hasPrefix:root]) { [self sendHTTP:fd code:@"403 Forbidden" type:@"text/plain" body:[@"403" dataUsingEncoding:NSUTF8StringEncoding]]; return; }

    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isDir = NO;
    BOOL exists = [fm fileExistsAtPath:full isDirectory:&isDir];

    if ([method isEqualToString:@"POST"] && path.length && [path hasSuffix:@"/upload"]) {
        NSData *body = [self readHTTPBody:fd header:head];
        NSString *boundary = nil;
        for (NSString *l in lines) if ([[l lowercaseString] hasPrefix:@"content-type:"] && [l rangeOfString:@"boundary="].location != NSNotFound) {
            NSRange r = [l rangeOfString:@"boundary="];
            boundary = [l substringFromIndex:NSMaxRange(r)];
        }
        NSString *fname = nil;
        NSData *fdata = nil;
        if (body && boundary.length) {
            NSString *sep = [@"--" stringByAppendingString:boundary];
            NSData *sepData = [sep dataUsingEncoding:NSUTF8StringEncoding];
            NSRange r1 = [body rangeOfData:sepData options:0 range:NSMakeRange(0, body.length)];
            if (r1.location != NSNotFound) {
                NSUInteger start = NSMaxRange(r1);
                NSRange r2 = [body rangeOfData:[@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(start, body.length - start)];
                if (r2.location != NSNotFound) {
                    NSData *partHead = [body subdataWithRange:NSMakeRange(start, r2.location - start)];
                    NSString *hs = [[NSString alloc] initWithData:partHead encoding:NSUTF8StringEncoding];
                    NSRange fnr = [hs rangeOfString:@"filename=\""];
                    if (fnr.location != NSNotFound) {
                        NSString *rest = [hs substringFromIndex:NSMaxRange(fnr)];
                        fname = [[rest componentsSeparatedByString:@"\""] firstObject];
                    }
                    NSUInteger dstart = NSMaxRange(r2);
                    NSRange endSep = [body rangeOfData:sepData options:0 range:NSMakeRange(dstart, body.length - dstart)];
                    if (endSep.location != NSNotFound) {
                        NSUInteger dend = endSep.location;
                        while (dend > dstart && (((const uint8_t *)[body subdataWithRange:NSMakeRange(dend - 1, 1)].bytes)[0]) == '\n') dend--;
                        while (dend > dstart && (((const uint8_t *)[body subdataWithRange:NSMakeRange(dend - 1, 1)].bytes)[0]) == '\r') dend--;
                        fdata = [body subdataWithRange:NSMakeRange(dstart, dend - dstart)];
                    }
                }
            }
        }
        if (fname.length && fdata) {
            NSString *target = [NSString stringWithFormat:@"%@/%@", root, fname.lastPathComponent];
            [fdata writeToFile:target atomically:YES];
            [self sendHTTP:fd code:@"303 See Other" type:@"text/html" body:[@"<html><meta charset=utf-8><body>ok</body></html>" dataUsingEncoding:NSUTF8StringEncoding]];
            return;
        }
        [self sendHTTP:fd code:@"400 Bad Request" type:@"text/plain" body:[@"上传失败" dataUsingEncoding:NSUTF8StringEncoding]];
        return;
    }

    if (!exists) {
        [self sendHTTP:fd code:@"404 Not Found" type:@"text/plain" body:[@"404" dataUsingEncoding:NSUTF8StringEncoding]];
        return;
    }
    if (isDir) {
        NSString *url = path.length ? path : @"/";
        NSString *html = [self htmlForDirectory:full urlPath:url];
        [self sendHTTP:fd code:@"200 OK" type:@"text/html; charset=utf-8" body:[html dataUsingEncoding:NSUTF8StringEncoding]];
        return;
    }
    NSData *data = [NSData dataWithContentsOfFile:full options:NSDataReadingMappedIfSafe error:NULL];
    if (!data) { [self sendHTTP:fd code:@"403 Forbidden" type:@"text/plain" body:[@"403" dataUsingEncoding:NSUTF8StringEncoding]]; return; }
    [self sendHTTP:fd code:@"200 OK" type:@"application/octet-stream" body:data];
}

#pragma mark - FTP

- (void)ftpSend:(int)fd text:(NSString *)text {
    NSString *s = [text stringByAppendingString:@"\r\n"];
    write(fd, s.UTF8String, s.length);
}

- (int)openPassiveSocket:(int *)outPort {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = 0;
    bind(fd, (struct sockaddr *)&addr, sizeof addr);
    listen(fd, 1);
    struct sockaddr_in got;
    socklen_t len = sizeof got;
    getsockname(fd, (struct sockaddr *)&got, &len);
    *outPort = ntohs(got.sin_port);
    return fd;
}

- (void)handleFTP:(int)fd {
    NSString *cwd = @"/";
    int dataFD = -1;
    int pasvPort = 0;
    [self ftpSend:fd text:@"220 MT 管理器 FTP 已就绪"];
    while (1) {
        char buf[1024];
        ssize_t n = read(fd, buf, sizeof buf - 1);
        if (n <= 0) break;
        buf[n] = 0;
        NSString *line = [[NSString alloc] initWithBytes:buf length:(NSUInteger)n encoding:NSUTF8StringEncoding] ?: @"";
        line = [line stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
        NSArray *parts = [line componentsSeparatedByString:@" "];
        NSString *cmd = [parts.firstObject uppercaseString];
        NSString *arg = parts.count > 1 ? [line substringFromIndex:cmd.length + 1] : @"";

        if ([cmd isEqualToString:@"USER"]) {
            [self ftpSend:fd text:self.user.length ? @"331 需要密码" : @"230 登录成功"];
        } else if ([cmd isEqualToString:@"PASS"]) {
            if (!self.user.length || [arg isEqualToString:self.password]) [self ftpSend:fd text:@"230 登录成功"];
            else [self ftpSend:fd text:@"530 密码错误"];
        } else if ([cmd isEqualToString:@"SYST"]) {
            [self ftpSend:fd text:@"215 UNIX Type: L8"];
        } else if ([cmd isEqualToString:@"PWD"] || [cmd isEqualToString:@"XPWD"]) {
            [self ftpSend:fd text:[NSString stringWithFormat:@"257 \"%@\"", cwd]];
        } else if ([cmd isEqualToString:@"CWD"]) {
            NSString *np = [cwd stringByAppendingPathComponent:arg].stringByStandardizingPath;
            NSString *full = [[self.rootPath stringByAppendingPathComponent:np] stringByStandardizingPath];
            BOOL isDir = NO;
            if ([NSFileManager.defaultManager fileExistsAtPath:full isDirectory:&isDir] && isDir) { cwd = np; [self ftpSend:fd text:@"250 目录已切换"]; }
            else [self ftpSend:fd text:@"550 目录不存在"];
        } else if ([cmd isEqualToString:@"TYPE"]) {
            [self ftpSend:fd text:@"200 类型已设置"];
        } else if ([cmd isEqualToString:@"PASV"]) {
            if (dataFD > 0) close(dataFD);
            dataFD = [self openPassiveSocket:&pasvPort];
            NSString *ip = self.localAddress;
            NSArray *oct = [ip componentsSeparatedByString:@"."];
            if (oct.count != 4) oct = @[@"127", @"0", @"0", @"1"];
            [self ftpSend:fd text:[NSString stringWithFormat:@"227 Entering Passive Mode (%@,%@,%@,%@,%d,%d)",
                oct[0], oct[1], oct[2], oct[3], pasvPort / 256, pasvPort % 256]];
        } else if ([cmd isEqualToString:@"LIST"] || [cmd isEqualToString:@"NLST"]) {
            [self ftpSend:fd text:@"150 正在传输列表"];
            int d = dataFD > 0 ? accept(dataFD, NULL, NULL) : -1;
            if (d >= 0) {
                NSString *full = [[self.rootPath stringByAppendingPathComponent:cwd] stringByStandardizingPath];
                NSMutableString *out = [NSMutableString string];
                for (NSString *name in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:full error:NULL] sortedArrayUsingSelector:@selector(localizedStandardCompare:)]) {
                    NSDictionary *a = [NSFileManager.defaultManager attributesOfItemAtPath:[full stringByAppendingPathComponent:name] error:NULL];
                    BOOL isDir = [a[NSFileType] isEqualToString:NSFileTypeDirectory];
                    [out appendFormat:@"%@1 root root %8llu Jan 01 00:00 %@\r\n", isDir ? @"d" : @"-",
                        [a[NSFileSize] unsignedLongLongValue], name];
                }
                write(d, out.UTF8String, out.length);
                close(d);
            }
            [self ftpSend:fd text:@"226 传输完成"];
        } else if ([cmd isEqualToString:@"RETR"]) {
            NSString *full = [[self.rootPath stringByAppendingPathComponent:[cwd stringByAppendingPathComponent:arg]] stringByStandardizingPath];
            NSData *data = [NSData dataWithContentsOfFile:full options:NSDataReadingMappedIfSafe error:NULL];
            if (!data) { [self ftpSend:fd text:@"550 文件不存在"]; continue; }
            [self ftpSend:fd text:@"150 正在传输文件"];
            int d = dataFD > 0 ? accept(dataFD, NULL, NULL) : -1;
            if (d >= 0) { write(d, data.bytes, data.length); close(d); }
            [self ftpSend:fd text:@"226 传输完成"];
        } else if ([cmd isEqualToString:@"STOR"]) {
            NSString *full = [[self.rootPath stringByAppendingPathComponent:[cwd stringByAppendingPathComponent:arg]] stringByStandardizingPath];
            [self ftpSend:fd text:@"150 准备接收"];
            int d = dataFD > 0 ? accept(dataFD, NULL, NULL) : -1;
            if (d >= 0) {
                NSMutableData *data = [NSMutableData data];
                char b[8192]; ssize_t n;
                while ((n = read(d, b, sizeof b)) > 0) [data appendBytes:b length:(NSUInteger)n];
                close(d);
                [data writeToFile:full atomically:YES];
            }
            [self ftpSend:fd text:@"226 传输完成"];
        } else if ([cmd isEqualToString:@"DELE"]) {
            NSString *full = [[self.rootPath stringByAppendingPathComponent:[cwd stringByAppendingPathComponent:arg]] stringByStandardizingPath];
            BOOL ok = [NSFileManager.defaultManager removeItemAtPath:full error:NULL];
            [self ftpSend:fd text:(ok ? @"250 已删除" : @"550 删除失败")];
        } else if ([cmd isEqualToString:@"MKD"]) {
            NSString *full = [[self.rootPath stringByAppendingPathComponent:[cwd stringByAppendingPathComponent:arg]] stringByStandardizingPath];
            BOOL ok = [NSFileManager.defaultManager createDirectoryAtPath:full withIntermediateDirectories:YES attributes:nil error:NULL];
            [self ftpSend:fd text:(ok ? @"257 已创建" : @"550 创建失败")];
        } else if ([cmd isEqualToString:@"QUIT"]) {
            [self ftpSend:fd text:@"221 再见"];
            break;
        } else {
            [self ftpSend:fd text:@"502 未实现"];
        }
    }
    if (dataFD > 0) close(dataFD);
}

@end

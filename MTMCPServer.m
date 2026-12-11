#import "MTMCPServer.h"
#import <Foundation/Foundation.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <unistd.h>
#include <string.h>

@interface MTMCPServer ()
@property (nonatomic, assign) int listenFD;
@property (nonatomic, strong) dispatch_source_t acceptSource;
@property (nonatomic, strong) dispatch_queue_t acceptQueue;
@property (nonatomic, assign, readwrite) BOOL running;
@property (nonatomic, assign, readwrite) NSInteger port;
@property (nonatomic, strong) NSMutableSet *connections;
@end

static NSString *MTMCPText(id obj) {
    if (!obj) return @"";
    if ([obj isKindOfClass:[NSString class]]) return obj;
    NSData *d = [NSJSONSerialization dataWithJSONObject:obj options:0 error:nil];
    return d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : [obj description];
}

@implementation MTMCPServer

+ (instancetype)shared {
    static MTMCPServer *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[MTMCPServer alloc] init]; });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        _listenFD = -1;
        _port = 8737;
        _connections = [NSMutableSet set];
        _acceptQueue = dispatch_queue_create("com.lgyz.mtfile.mcp", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

#pragma mark - 启停

- (BOOL)startWithPort:(NSInteger)port error:(NSString **)errorOut {
    if (self.running) [self stop];
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) { if (errorOut) *errorOut = @"socket() 失败"; return NO; }
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons((uint16_t)port);
    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        if (errorOut) *errorOut = [NSString stringWithFormat:@"端口 %ld 被占用或无权限绑定", (long)port];
        close(fd);
        return NO;
    }
    if (listen(fd, 16) != 0) {
        if (errorOut) *errorOut = @"listen() 失败";
        close(fd);
        return NO;
    }
    _listenFD = fd;
    _port = port;
    _running = YES;
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, _acceptQueue);
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(src, ^{
        __strong typeof(weakSelf) self2 = weakSelf;
        if (!self2 || self2.listenFD < 0) return;
        struct sockaddr_in caddr;
        socklen_t clen = sizeof(caddr);
        int cfd = accept(self2.listenFD, (struct sockaddr *)&caddr, &clen);
        if (cfd < 0) return;
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self2 handleConnection:cfd];
        });
    });
    dispatch_resume(src);
    _acceptSource = src;
    return YES;
}

- (void)stop {
    if (_acceptSource) { dispatch_source_cancel(_acceptSource); _acceptSource = nil; }
    if (_listenFD >= 0) { close(_listenFD); _listenFD = -1; }
    _running = NO;
}

#pragma mark - 地址

- (NSString *)localAddress {
    return [NSString stringWithFormat:@"http://127.0.0.1:%ld/mcp", (long)self.port];
}

- (NSString *)lanAddress {
    NSString *ip = nil;
    struct ifaddrs *ifa = NULL;
    if (getifaddrs(&ifa) == 0) {
        for (struct ifaddrs *p = ifa; p; p = p->ifa_next) {
            if (!p->ifa_addr || p->ifa_addr->sa_family != AF_INET) continue;
            if (!(p->ifa_flags & IFF_UP) || (p->ifa_flags & IFF_LOOPBACK)) continue;
            NSString *name = [NSString stringWithUTF8String:p->ifa_name];
            if (![name hasPrefix:@"en"] && ![name hasPrefix:@"pdp_ip"]) continue;
            char buf[INET_ADDRSTRLEN] = {0};
            struct sockaddr_in *sin = (struct sockaddr_in *)p->ifa_addr;
            inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf));
            ip = [NSString stringWithUTF8String:buf];
            if ([name hasPrefix:@"en"]) break;   // Wi-Fi 优先
        }
        freeifaddrs(ifa);
    }
    if (!ip.length) return nil;
    return [NSString stringWithFormat:@"http://%@:%ld/mcp", ip, (long)self.port];
}

#pragma mark - HTTP

- (void)handleConnection:(int)cfd {
    @autoreleasepool {
        struct timeval tv = {5, 0};
        setsockopt(cfd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        NSMutableData *buf = [NSMutableData data];
        char tmp[8192];
        NSInteger headerEnd = -1, contentLen = 0;
        while (1) {
            ssize_t n = recv(cfd, tmp, sizeof(tmp), 0);
            if (n <= 0) break;
            [buf appendBytes:tmp length:(NSUInteger)n];
            if (headerEnd < 0) {
                NSRange r = [buf rangeOfData:[@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding]
                                      options:0 range:NSMakeRange(0, buf.length)];
                if (r.location != NSNotFound) {
                    headerEnd = (NSInteger)(r.location + 4);
                    NSString *head = [[NSString alloc] initWithData:[buf subdataWithRange:NSMakeRange(0, r.location)]
                                                            encoding:NSUTF8StringEncoding];
                    for (NSString *line in [head componentsSeparatedByString:@"\r\n"]) {
                        if ([line.lowercaseString hasPrefix:@"content-length:"]) {
                            contentLen = [[line substringFromIndex:15] integerValue];
                        }
                    }
                }
            }
            if (headerEnd >= 0 && (NSInteger)buf.length >= headerEnd + contentLen) break;
            if (buf.length > 16 * 1024 * 1024) break;
        }
        NSString *head = @"";
        NSData *body = [NSData data];
        if (headerEnd >= 0) {
            head = [[NSString alloc] initWithData:[buf subdataWithRange:NSMakeRange(0, headerEnd - 4)]
                                          encoding:NSUTF8StringEncoding] ?: @"";
            NSInteger bodyStart = headerEnd;
            NSInteger avail = (NSInteger)buf.length - bodyStart;
            NSInteger take = MIN(contentLen, MAX(0, avail));
            if (take > 0) body = [buf subdataWithRange:NSMakeRange((NSUInteger)bodyStart, (NSUInteger)take)];
        }
        NSString *firstLine = [head componentsSeparatedByString:@"\r\n"].firstObject ?: @"";
        NSString *method = firstLine.length ? [firstLine componentsSeparatedByString:@" "].firstObject : @"";
        NSString *path = @"";
        NSArray *parts = [firstLine componentsSeparatedByString:@" "];
        if (parts.count > 1) path = parts[1];

        if ([method isEqualToString:@"GET"]) [self respond:cfd status:200 json:[self infoPage] raw:YES];
        else if ([method isEqualToString:@"DELETE"]) [self respond:cfd status:200 json:@"{}" raw:YES];
        else if ([method isEqualToString:@"OPTIONS"]) [self respond:cfd status:204 json:@"" raw:YES];
        else if ([method isEqualToString:@"POST"]) {
            id req = body.length ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil;
            id resp = [self handleJSONRPC:req];
            if (resp) [self respond:cfd status:200 json:MTMCPText(resp) raw:YES];
            else [self respond:cfd status:202 json:@"" raw:YES];
        } else {
            [self respond:cfd status:405 json:@"{\"error\":\"method not allowed\"}" raw:YES];
        }
        shutdown(cfd, SHUT_RDWR);
        close(cfd);
    }
}

- (void)respond:(int)cfd status:(NSInteger)status json:(NSString *)json raw:(BOOL)raw {
    NSData *payload = [(json ?: @"") dataUsingEncoding:NSUTF8StringEncoding];
    NSString *reason = status == 200 ? @"OK" : (status == 202 ? @"Accepted" : (status == 204 ? @"No Content" : @"Error"));
    NSString *header = [NSString stringWithFormat:
        @"HTTP/1.1 %ld %@\r\nContent-Type: application/json; charset=utf-8\r\n"
         "Content-Length: %lu\r\nConnection: close\r\nAccess-Control-Allow-Origin: *\r\n"
         "Access-Control-Allow-Headers: *\r\nAccess-Control-Allow-Methods: GET,POST,OPTIONS,DELETE\r\n"
         "Mcp-Session-Id: mtfile-session\r\n\r\n",
        (long)status, reason, (unsigned long)payload.length];
    NSData *hd = [header dataUsingEncoding:NSUTF8StringEncoding];
    send(cfd, hd.bytes, hd.length, 0);
    if (payload.length) send(cfd, payload.bytes, payload.length, 0);
}

#pragma mark - JSON-RPC

- (id)handleJSONRPC:(id)req {
    if (![req isKindOfClass:[NSDictionary class]]) return [self rpcError:nil code:-32700 msg:@"Parse error"];
    NSDictionary *d = req;
    id rid = d[@"id"];
    NSString *method = d[@"method"];
    if (![rid isKindOfClass:[NSNumber class]] && ![rid isKindOfClass:[NSString class]]) {
        // 通知（notifications/initialized 等）不返回内容
        return nil;
    }
    if ([method isEqualToString:@"initialize"]) {
        return [self rpcResult:rid result:@{
            @"protocolVersion": @"2024-11-05",
            @"capabilities": @{@"tools": @{@"listChanged": @NO}},
            @"serverInfo": @{@"name": @"MTFile MCP", @"version": @"1.0.0"}
        }];
    }
    if ([method isEqualToString:@"ping"]) return [self rpcResult:rid result:@{}];
    if ([method isEqualToString:@"tools/list"]) {
        NSMutableArray *tools = [NSMutableArray array];
        for (NSDictionary *t in [self toolDefinitions]) {
            [tools addObject:@{@"name": t[@"name"], @"description": t[@"description"], @"inputSchema": t[@"inputSchema"]}];
        }
        return [self rpcResult:rid result:@{@"tools": tools}];
    }
    if ([method isEqualToString:@"tools/call"]) {
        NSDictionary *params = d[@"params"];
        NSString *name = params[@"name"];
        NSDictionary *args = params[@"arguments"] ?: @{};
        if (![args isKindOfClass:[NSDictionary class]]) args = @{};
        NSString *out = [self runTool:name args:args];
        return [self rpcResult:rid result:@{@"content": @[@{@"type": @"text", @"text": out ?: @""}], @"isError": @NO}];
    }
    if ([method isEqualToString:@"resources/list"]) return [self rpcResult:rid result:@{@"resources": @[]}];
    if ([method isEqualToString:@"prompts/list"]) return [self rpcResult:rid result:@{@"prompts": @[]}];
    return [self rpcError:rid code:-32601 msg:[NSString stringWithFormat:@"Method not found: %@", method]];
}

- (id)rpcResult:(id)rid result:(id)result {
    return @{@"jsonrpc": @"2.0", @"id": rid ?: [NSNull null], @"result": result ?: @{}};
}

- (id)rpcError:(id)rid code:(NSInteger)code msg:(NSString *)msg {
    return @{@"jsonrpc": @"2.0", @"id": rid ?: [NSNull null],
             @"error": @{@"code": @(code), @"message": msg ?: @"error"}};
}

#pragma mark - 工具

- (NSArray *)toolDefinitions {
    NSDictionary *pathProp = @{@"type": @"string", @"description": @"绝对路径"};
    return @[
        @{@"name": @"fs_list", @"description": @"列出目录内容（名称、类型、大小、修改时间）",
          @"inputSchema": @{@"type": @"object", @"properties": @{@"path": pathProp}, @"required": @[@"path"]}},
        @{@"name": @"fs_read", @"description": @"读取文本文件内容",
          @"inputSchema": @{@"type": @"object", @"properties": @{@"path": pathProp,
              @"max_bytes": @{@"type": @"integer", @"description": @"最多读取字节数，默认 262144"}}, @"required": @[@"path"]}},
        @{@"name": @"fs_write", @"description": @"写入或覆盖文本文件（自动创建父目录）",
          @"inputSchema": @{@"type": @"object", @"properties": @{@"path": pathProp,
              @"content": @{@"type": @"string", @"description": @"文件内容"},
              @"append": @{@"type": @"boolean", @"description": @"为 true 时追加"}}, @"required": @[@"path", @"content"]}},
        @{@"name": @"fs_mkdir", @"description": @"创建目录（可递归）",
          @"inputSchema": @{@"type": @"object", @"properties": @{@"path": pathProp}, @"required": @[@"path"]}},
        @{@"name": @"fs_delete", @"description": @"删除文件或目录",
          @"inputSchema": @{@"type": @"object", @"properties": @{@"path": pathProp,
              @"recursive": @{@"type": @"boolean", @"description": @"删除目录时是否递归"}}, @"required": @[@"path"]}},
        @{@"name": @"fs_move", @"description": @"移动或重命名路径",
          @"inputSchema": @{@"type": @"object", @"properties": @{@"from": pathProp, @"to": pathProp}, @"required": @[@"from", @"to"]}},
        @{@"name": @"fs_stat", @"description": @"查看路径属性（是否存在、类型、大小、权限、修改时间）",
          @"inputSchema": @{@"type": @"object", @"properties": @{@"path": pathProp}, @"required": @[@"path"]}},
        @{@"name": @"fs_search", @"description": @"按文件名关键字递归搜索",
          @"inputSchema": @{@"type": @"object", @"properties": @{@"path": pathProp,
              @"query": @{@"type": @"string", @"description": @"文件名包含的关键字（不区分大小写）"},
              @"limit": @{@"type": @"integer", @"description": @"默认 100"}}, @"required": @[@"path", @"query"]}},
    ];
}

- (NSString *)runTool:(NSString *)name args:(NSDictionary *)a {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *path = a[@"path"];
    if ([name isEqualToString:@"fs_list"]) {
        NSError *err = nil;
        NSArray *names = [fm contentsOfDirectoryAtPath:path error:&err];
        if (!names) return [NSString stringWithFormat:@"错误：%@", err.localizedDescription];
        NSMutableString *out = [NSMutableString stringWithFormat:@"%@ （%lu 项）\n", path, (unsigned long)names.count];
        for (NSString *n in names) {
            NSString *p = [path stringByAppendingPathComponent:n];
            NSDictionary *at = [fm attributesOfItemAtPath:p error:nil];
            BOOL dir = [at[NSFileType] isEqualToString:NSFileTypeDirectory];
            [out appendFormat:@"%@\t%@\t%lld\t%@\n", dir ? @"[目录]" : @"[文件]", n,
                [at[NSFileSize] longLongValue], at[NSFileModificationDate] ?: @"-"];
        }
        return out;
    }
    if ([name isEqualToString:@"fs_read"]) {
        NSInteger maxBytes = a[@"max_bytes"] ? [a[@"max_bytes"] integerValue] : 262144;
        NSData *d = [NSData dataWithContentsOfFile:path];
        if (!d) return [NSString stringWithFormat:@"错误：读不到 %@", path];
        NSData *cut = d.length > (NSUInteger)maxBytes ? [d subdataWithRange:NSMakeRange(0, (NSUInteger)maxBytes)] : d;
        NSString *s = [[NSString alloc] initWithData:cut encoding:NSUTF8StringEncoding];
        if (!s) return [NSString stringWithFormat:@"二进制文件，%lu 字节（base64 前 4096 字节）：\n%@",
                        (unsigned long)d.length, [[d subdataWithRange:NSMakeRange(0, MIN(d.length, 4096))] base64EncodedStringWithOptions:0]];
        if (d.length > (NSUInteger)maxBytes) s = [s stringByAppendingFormat:@"\n…（已截断，共 %lu 字节）", (unsigned long)d.length];
        return s;
    }
    if ([name isEqualToString:@"fs_write"]) {
        NSString *content = a[@"content"] ?: @"";
        NSString *dir = [path stringByDeletingLastPathComponent];
        if (dir.length) [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        BOOL append = a[@"append"] ? [a[@"append"] boolValue] : NO;
        NSError *err = nil;
        BOOL ok;
        NSData *d = [content dataUsingEncoding:NSUTF8StringEncoding];
        if (append) {
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
            if (!fh) { [d writeToFile:path atomically:YES]; ok = YES; }
            else { [fh seekToEndOfFile]; [fh writeData:d]; [fh closeFile]; ok = YES; }
        } else {
            ok = [d writeToFile:path atomically:YES];
        }
        return ok ? [NSString stringWithFormat:@"已写入 %@（%lu 字节）", path, (unsigned long)d.length]
                  : [NSString stringWithFormat:@"错误：写入失败 %@", err.localizedDescription ?: @""];
    }
    if ([name isEqualToString:@"fs_mkdir"]) {
        NSError *err = nil;
        BOOL ok = [fm createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:&err];
        return ok ? [NSString stringWithFormat:@"已创建 %@", path] : [NSString stringWithFormat:@"错误：%@", err.localizedDescription];
    }
    if ([name isEqualToString:@"fs_delete"]) {
        BOOL rec = a[@"recursive"] ? [a[@"recursive"] boolValue] : NO;
        NSError *err = nil;
        BOOL ok;
        NSDictionary *at = [fm attributesOfItemAtPath:path error:nil];
        if ([at[NSFileType] isEqualToString:NSFileTypeDirectory] && !rec) {
            ok = [fm removeItemAtPath:path error:&err];
            if (!ok) return [NSString stringWithFormat:@"目录非空；设置 recursive=true 才能递归删除。%@", err.localizedDescription ?: @""];
        } else {
            ok = [fm removeItemAtPath:path error:&err];
        }
        return ok ? [NSString stringWithFormat:@"已删除 %@", path] : [NSString stringWithFormat:@"错误：%@", err.localizedDescription];
    }
    if ([name isEqualToString:@"fs_move"]) {
        NSString *to = a[@"to"];
        NSError *err = nil;
        if ([fm moveItemAtPath:path toPath:to error:&err]) return [NSString stringWithFormat:@"已移动 %@ → %@", path, to];
        return [NSString stringWithFormat:@"错误：%@", err.localizedDescription];
    }
    if ([name isEqualToString:@"fs_stat"]) {
        NSDictionary *at = [fm attributesOfItemAtPath:path error:nil];
        if (!at) return [NSString stringWithFormat:@"不存在：%@", path];
        return [NSString stringWithFormat:@"路径：%@\n类型：%@\n大小：%lld\n权限：%o\n属主：%@:%@\n修改：%@",
                path, at[NSFileType], [at[NSFileSize] longLongValue],
                (unsigned int)[at[NSFilePosixPermissions] longValue], at[NSFileOwnerAccountName], at[NSFileGroupOwnerAccountName], at[NSFileModificationDate]];
    }
    if ([name isEqualToString:@"fs_search"]) {
        NSString *q = a[@"query"] ?: @"";
        NSInteger limit = a[@"limit"] ? [a[@"limit"] integerValue] : 100;
        NSMutableArray *hits = [NSMutableArray array];
        NSDirectoryEnumerator *en = [fm enumeratorAtPath:path];
        for (NSString *rel in en) {
            if ([rel.lastPathComponent.lowercaseString containsString:q.lowercaseString]) {
                [hits addObject:[path stringByAppendingPathComponent:rel]];
                if ((NSInteger)hits.count >= limit) break;
            }
        }
        return [NSString stringWithFormat:@"共 %lu 条：\n%@", (unsigned long)hits.count, [hits componentsJoinedByString:@"\n"]];
    }
    return [NSString stringWithFormat:@"未知工具：%@", name];
}

- (NSString *)infoPage {
    return [NSString stringWithFormat:@"{\"name\":\"MTFile MCP\",\"status\":\"running\",\"port\":%ld,\"endpoint\":\"%@\"}",
            (long)self.port, [self localAddress]];
}

@end

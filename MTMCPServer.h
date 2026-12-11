#import <Foundation/Foundation.h>

// 轻量 MCP（Model Context Protocol）HTTP 服务端：
// 对外暴露 JSON-RPC 2.0 接口 + 一组文件操作工具，供 Claude Desktop / Cursor 等 AI 工具连接。
@interface MTMCPServer : NSObject

+ (instancetype)shared;

@property (nonatomic, assign, readonly) BOOL running;
@property (nonatomic, assign, readonly) NSInteger port;

- (BOOL)startWithPort:(NSInteger)port error:(NSString **)errorOut;
- (void)stop;

- (NSString *)localAddress;   // http://127.0.0.1:PORT/mcp
- (NSString *)lanAddress;     // http://<局域网IP>:PORT/mcp（未联网返回 nil）

@end

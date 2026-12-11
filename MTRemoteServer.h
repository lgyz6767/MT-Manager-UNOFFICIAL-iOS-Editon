#import <Foundation/Foundation.h>

@interface MTRemoteServer : NSObject
@property (nonatomic, copy) NSString *rootPath;
@property (nonatomic, assign) NSInteger port;
@property (nonatomic, copy) NSString *user;
@property (nonatomic, copy) NSString *password;
@property (nonatomic, assign) BOOL ftpMode;      // YES = FTP, NO = HTTP
@property (nonatomic, readonly) BOOL running;
@property (nonatomic, readonly) NSString *localAddress;   // 形如 192.168.1.5
- (BOOL)startWithError:(NSString **)error;
- (void)stop;
@end

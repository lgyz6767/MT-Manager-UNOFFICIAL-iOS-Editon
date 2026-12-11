#import <Foundation/Foundation.h>

// 跨进程联网：先在本进程用 NSURLSession 试，失败后交给独立进程（内置 mtnethelper / 系统 curl / wget）
// 越狱版 App 自身签名受限时，子进程用自己的权限联网，把结果通过管道回传。
NSData *MTNetFetchData(NSURL *url, NSTimeInterval timeout, NSString **errDesc);

// 诊断：DNS + 直连 443（绕过 CFNetwork），用于定位“所有源都断网”
NSString *MTNetDiagnose(NSString *host);

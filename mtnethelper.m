// 跨进程联网 helper：以独立进程身份联网，把响应体写到 stdout，错误写到 stderr。
// 用法：mtnethelper <url>
#import <Foundation/Foundation.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) { fprintf(stderr, "usage: mtnethelper <url>\n"); return 2; }
        NSString *us = [NSString stringWithUTF8String:argv[1]];
        NSURL *url = [NSURL URLWithString:us];
        if (!url) { fprintf(stderr, "bad url\n"); return 2; }

        __block NSData *data = nil;
        __block NSError *err = nil;
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        NSURLRequest *req = [NSURLRequest requestWithURL:url
                                            cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                        timeoutInterval:20];
        [[[NSURLSession sharedSession] dataTaskWithRequest:req
            completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
                data = d; err = e;
                dispatch_semaphore_signal(sem);
            }] resume];
        if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 22 * NSEC_PER_SEC)) != 0) {
            fprintf(stderr, "timeout\n");
            return 1;
        }
        if (data.length) {
            fwrite(data.bytes, 1, data.length, stdout);
            fflush(stdout);
            return 0;
        }
        fprintf(stderr, "%s\n", (err.localizedDescription ?: @"empty response").UTF8String);
        return 1;
    }
}

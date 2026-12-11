#import "MTFileItem.h"
#import "MTFileStore.h"

@implementation MTFileItem

+ (instancetype)itemWithPath:(NSString *)path {
    MTFileItem *item = [[MTFileItem alloc] init];
    item.path = path;
    item.name = path.lastPathComponent;
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    item.isDirectory = [MTFileStore isDirectoryAtPath:path];
    item.size = attrs.fileSize ?: 0;
    item.modDate = attrs.fileModificationDate;
    item.type = [MTFileStore typeForPath:path isDirectory:item.isDirectory];
    NSString *ft = attrs[NSFileType];
    if ([ft isEqualToString:NSFileTypeSymbolicLink]) {
        item.isSymlink = YES;
        NSString *t = [[NSFileManager defaultManager] destinationOfSymbolicLinkAtPath:path error:NULL];
        item.symlinkTarget = t;
    }
    return item;
}

+ (instancetype)virtualItemWithName:(NSString *)name path:(NSString *)path isDirectory:(BOOL)isDir size:(long long)size {
    MTFileItem *it = [[MTFileItem alloc] init];
    it.path = path;
    it.name = name;
    it.isDirectory = isDir;
    it.size = size;
    it.virtualItem = YES;
    it.type = isDir ? MTFileTypeFolder : [MTFileStore typeForPath:name isDirectory:NO];
    return it;
}

- (NSString *)sizeString {
    if (self.isDirectory) return @"";
    return [MTFileStore stringWithFileSize:self.size];
}

- (NSString *)dateString {
    static NSDateFormatter *fmt = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fmt = [[NSDateFormatter alloc] init];
        fmt.dateFormat = @"yy-MM-dd HH:mm";
    });
    return self.modDate ? [fmt stringFromDate:self.modDate] : @"";
}

- (NSString *)typeName {
    switch (self.type) {
        case MTFileTypeFolder:     return @"文件夹";
        case MTFileTypeText:       return @"文本";
        case MTFileTypePlist:      return @"Plist";
        case MTFileTypeImage:      return @"图片";
        case MTFileTypeAudio:      return @"音频";
        case MTFileTypeVideo:      return @"视频";
        case MTFileTypeArchive:    return @"压缩包";
        case MTFileTypeExecutable: return @"可执行";
        default:                   return @"文件";
    }
}

@end

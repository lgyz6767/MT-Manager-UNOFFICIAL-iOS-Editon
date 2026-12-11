#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, MTFileType) {
    MTFileTypeFolder,
    MTFileTypeText,
    MTFileTypePlist,
    MTFileTypeImage,
    MTFileTypeAudio,
    MTFileTypeVideo,
    MTFileTypeArchive,
    MTFileTypeExecutable,
    MTFileTypeOther,
};

@interface MTFileItem : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) BOOL isDirectory;
@property (nonatomic, assign) long long size;
@property (nonatomic, strong) NSDate *modDate;
@property (nonatomic, assign) MTFileType type;
@property (nonatomic, assign) BOOL selected;
@property (nonatomic, assign) BOOL virtualItem;
@property (nonatomic, copy) NSString *appFolder;
@property (nonatomic, strong) UIImage *appIcon;
@property (nonatomic, assign) BOOL cloudOnly;      // iCloud 未下载（.name.ext.icloud 占位）
@property (nonatomic, assign) BOOL isSymlink;      // 符号链接（快捷方式）
@property (nonatomic, copy) NSString *symlinkTarget;   // 应用文件夹右下角的 App 图标   // “我的 iPhone”里挂载的应用 Documents（值为 bundle id）   // 压缩包内虚拟条目（不可移动/删除）

+ (instancetype)itemWithPath:(NSString *)path;
+ (instancetype)virtualItemWithName:(NSString *)name path:(NSString *)path isDirectory:(BOOL)isDir size:(long long)size;
- (NSString *)sizeString;
- (NSString *)dateString;
- (NSString *)typeName;
@end

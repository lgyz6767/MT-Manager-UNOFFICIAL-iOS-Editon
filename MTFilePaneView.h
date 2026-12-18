#import <UIKit/UIKit.h>
#import "MTFileItem.h"

@class MTFilePaneView;

@protocol MTFilePaneViewDelegate <NSObject>
- (void)pane:(MTFilePaneView *)pane didOpenDirectory:(NSString *)path;
- (void)pane:(MTFilePaneView *)pane didOpenItem:(MTFileItem *)item;
- (void)pane:(MTFilePaneView *)pane didPreviewItem:(MTFileItem *)item;
- (void)pane:(MTFilePaneView *)pane requestRenameItem:(MTFileItem *)item;
- (void)pane:(MTFilePaneView *)pane requestDeleteItems:(NSArray<MTFileItem *> *)items;
- (void)pane:(MTFilePaneView *)pane requestCopyItems:(NSArray<MTFileItem *> *)items toOtherPane:(BOOL)toOther;
- (void)pane:(MTFilePaneView *)pane requestMoveItems:(NSArray<MTFileItem *> *)items toOtherPane:(BOOL)toOther;
- (void)pane:(MTFilePaneView *)pane requestNewFolderInDirectory:(NSString *)dir;
- (void)pane:(MTFilePaneView *)pane requestGotoPath:(NSString *)dir;
- (void)pane:(MTFilePaneView *)pane requestSearchInDirectory:(NSString *)dir;
- (void)pane:(MTFilePaneView *)pane requestSortInDirectory:(NSString *)dir;
- (void)pane:(MTFilePaneView *)pane requestShowProperties:(MTFileItem *)item;
- (void)paneDidRequestPrimary:(MTFilePaneView *)pane;
- (UIViewController *)topVC;   // 用于弹窗的顶层控制器
- (void)paneDidRequestSync:(MTFilePaneView *)pane;
- (void)paneDidChangeMultiSelect:(MTFilePaneView *)pane;
- (void)paneDidRequestSwap:(MTFilePaneView *)pane;
- (void)paneDidNavigate:(MTFilePaneView *)pane;
- (void)pane:(MTFilePaneView *)pane fallbackZipToTemp:(NSString *)zipPath;
// 压缩包内条目导出：把选中的虚拟条目解压到另一窗口当前目录（只读包内的“复制”）
- (void)pane:(MTFilePaneView *)pane editVirtualItem:(MTFileItem *)item;
- (void)pane:(MTFilePaneView *)pane extractVirtualItems:(NSArray<MTFileItem *> *)items toOtherPane:(BOOL)toOther;
// 解压到指定目录；preserveInnerPath=YES 时按包内相对路径建子目录（「解压到当前目录/解压到…」用）
- (void)pane:(MTFilePaneView *)pane extractVirtualItems:(NSArray<MTFileItem *> *)items fromZip:(NSString *)zip toDir:(NSString *)dir preserveInnerPath:(BOOL)preserve;
@end

@interface MTFilePaneView : UIView <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, weak) id<MTFilePaneViewDelegate> delegate;
@property (nonatomic, copy) NSString *currentDirectory;
@property (nonatomic, readonly) UITableView *tableView;
@property (nonatomic, strong) NSArray<MTFileItem *> *items;
@property (nonatomic, assign) BOOL multiSelectMode;
@property (nonatomic, assign) BOOL enterAnimated;   // 本次 reloadData 是否播放进入动画
@property (nonatomic, assign) BOOL mtZipFellBack;
@property (nonatomic, assign) BOOL isPrimary;
@property (nonatomic, assign) BOOL isLeftPane;   // 左栏=从我这往右复制用 ->，右栏用 <-
@property (nonatomic, copy) NSString *displayPathOverride;   // 嵌套压缩包时顶栏显示用的“外层.zip/内层.zip”
@property (nonatomic, copy) NSString *pendingDisplayPath;
@property (nonatomic, copy) NSString *peerDirectory;   // 另一栏当前目录（判「同目录不能移动」）
@property (nonatomic, copy) NSString *mtZipReturnPath;   // 退出压缩包时回到这里
@property (nonatomic, copy) NSString *mtZipTempPath;     // 兜底解压出的临时目录
@property (nonatomic, copy) NSString *mtLastListError;   // 最近一次读目录失败的原因（EPERM 之类），供顶栏显示

- (void)reloadData;
- (void)gotoPathString:(NSString *)path;
- (void)cacheZipEntries:(NSString *)zipPath entries:(NSArray *)entries;
+ (UIImage *)ipaAppIcon:(NSString *)ipaPath;
+ (NSString *)zipPathOfVirtual:(NSString *)virtualPath;
+ (NSString *)zipInnerOfVirtual:(NSString *)virtualPath;
- (NSArray<MTFileItem *> *)selectedItems;
- (MTFileItem *)focusedItem;
- (UIMenu *)buildContextMenuForItem:(MTFileItem *)item;
- (void)showAndroidMenu:(MTFileItem *)item;
- (void)compressItems:(NSArray<MTFileItem *> *)items;
- (void)setSearchQuery:(NSString *)query;
- (void)setSearchQuery:(NSString *)query recursive:(BOOL)recursive;   // recursive=NO 只搜当前文件夹
- (BOOL)hasActiveSearch;      // 搜索中（三点菜单搜索）
- (NSString *)activeSearchQuery;   // 当前搜索关键词（递归搜索状态用）
- (NSUInteger)visibleItemCount;    // 当前列表可见条目数（搜索结果数）
- (void)exitSearch;           // 退出搜索（返回上一级/上级按钮触发）
- (void)setSortByName:(BOOL)byName;   // YES=按名称, NO=按大小
@property (nonatomic, readonly) BOOL sortDesc;              // 当前生效的「倒序」
- (void)setSortDesc:(BOOL)v;                                // 写入当前作用域并刷新
- (BOOL)sortScopeFolder;                                    // 排序是否仅作用于当前文件夹
- (void)setSortScopeFolder:(BOOL)v;                         // 切换作用域并立即套用
- (void)selectAll;
- (void)invertSelection;
- (void)selectSameType;
- (void)setFilterText:(NSString *)text;
- (NSString *)filterText;
@property (nonatomic, assign) NSInteger filterType;
@property (nonatomic, assign) BOOL hiddenFilesVisible;   // 0=全部 1=仅文件夹 2=仅文件
@property (nonatomic, assign) NSInteger sortMode;      // 0=名称 1=大小 2=修改时间 3=类型
- (void)toggleHiddenFiles;
- (void)clearSelection;
- (void)exitMultiSelect;
- (void)showBatchMenu;                // 多选批量菜单
- (void)showItemMenu:(MTFileItem *)item; // 普通长按菜单 / 批量菜单
- (void)pushHistory;
- (void)goBack;
- (void)goForward;
- (void)goUp;
- (BOOL)canGoUp;
- (void)gotoPath:(NSString *)path;
- (void)refresh;
- (void)markNewFileAndReload:(NSString *)path;   // 压缩完成后：刷新并让该文件名变绿
- (void)markNewFilesAndReload:(NSArray<NSString *> *)paths;   // 解压到当前目录：多个文件名变绿 + 动画刷新
- (void)clearNewFileMarks;
- (void)showPaneMenu;
- (void)applyTheme;
- (NSDictionary *)stats;

@end

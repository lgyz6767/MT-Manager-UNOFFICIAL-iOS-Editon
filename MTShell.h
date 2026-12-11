#import <Foundation/Foundation.h>

// 执行外部命令并捕获输出（stdout+stderr 合并），不阻塞主线程调用方
NSDictionary *MTShellRun(NSArray<NSString *> *argv, NSString *cwd, NSTimeInterval timeout);

// 是否可用 root 提权助手（存在且 setuid 位已设）
BOOL MTRootHelperAvailable(void);
NSString *MTRootHelperPath(void);

// 找设备上真实存在的 shell（rootless 没有 /bin/sh，之前直接写死导致 ENOENT）
NSString *MTSystemShellPath(void);
// 在常见 jailbreak 前缀里找可执行文件（dpkg、7z 等）
NSString *MTSystemToolPath(NSString *name);
// 以 root 执行 argv（不经 shell，绕开 /bin/sh 缺失）
NSDictionary *MTShellRunArgvAsRoot(NSArray<NSString *> *argv, NSString *cwd, NSTimeInterval timeout);

// 依次尝试：setuid 助手 → sudo -n → 普通权限，返回第一个成功的结果
NSDictionary *MTShellRunPrivileged(NSArray<NSString *> *argv, NSString *cwd, NSTimeInterval timeout);
// 用 root 助手跑一次 id -u，返回实际 euid 文本（"0" 表示真的拿到 root，其他值表示没提权成功）
NSString *MTRootHelperProbe(void);
// 以 root 跑一条 shell 命令（内部先 /bin/sh -c），返回 output/status
NSDictionary *MTShellRunAsRoot(NSString *command, NSString *cwd, NSTimeInterval timeout);
// deb 安装专用：root 助手 + shell（实测唯一稳定的一条），失败才退回 sudo / 普通权限
NSDictionary *MTShellInstallDeb(NSString *debPath, BOOL forceDeps, NSTimeInterval timeout);

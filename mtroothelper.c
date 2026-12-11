// Root 提权助手：以 setuid-root 安装（deb postinst chmod 4755）。
// 两种用法：
//   mtroothelper <绝对路径命令> [args...]       → setuid(0) 后 exec（终端/dpkg 用）
//   mtroothelper -fs <op> [args...]             → root 身份做文件操作（文件管理器用）
//     -fs id
//     -fs read <path>                           → 二进制写 stdout
//     -fs write <path>                          → 从 stdin 读入内容，原子替换
//     -fs delete <path> | -fs mkdir <path>
//     -fs rename <from> <to> | -fs copy <from> <to>
//     -fs chmod <path> <octal> | -fs chown <path> <uid:gid>
//     -fs list <path> | -fs stat <path>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/types.h>
#include <errno.h>
#include "mtfsops.h"

static void emit(const char *out, size_t len) {
    if (!out) return;
    fwrite(out, 1, len, stdout);
    fflush(stdout);
}

int main(int argc, char **argv) {
    // euid 为 0 时把 ruid/euid/suid 全部落成 0（dpkg 用 getuid() 判权限）
    if (setgid(0) != 0 && geteuid() != 0) fprintf(stderr, "mtroothelper: setgid 失败 (%d)\n", errno);
    if (setuid(0) != 0 && geteuid() != 0) {
        fprintf(stderr, "mtroothelper: 无法提权 uid=%d euid=%d (%d)\n", getuid(), geteuid(), errno);
        return 3;
    }
    if (getuid() != 0) {
        fprintf(stderr, "mtroothelper: 真实 uid 仍为 %d，没有 setuid 位\n", getuid());
        return 3;
    }
    setenv("HOME", "/var/mobile", 1);
    setenv("PATH", "/var/jb/usr/bin:/var/jb/bin:/var/jb/usr/sbin:/var/jb/sbin:/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin", 1);

    if (argc >= 3 && !strcmp(argv[1], "-fs")) {
        const char *op = argv[2];
        char *out = NULL, *err = NULL; size_t len = 0;
        int rc = -1;
        if (!strcmp(op, "id")) {
            rc = mtfs_id(&out, &len, &err);
        } else if (!strcmp(op, "read") && argc >= 4) {
            rc = mtfs_read(argv[3], &out, &len, &err);
        } else if (!strcmp(op, "write") && argc >= 4) {
            char *buf = NULL; size_t n = 0;
            size_t cap = 1 << 20;
            buf = malloc(cap);
            if (!buf) return 4;
            ssize_t r;
            while ((r = read(0, buf + n, cap - n)) > 0) {
                n += (size_t)r;
                if (n == cap) { cap *= 2; char *nb = realloc(buf, cap); if (!nb) { free(buf); return 4; } buf = nb; }
            }
            rc = mtfs_write(argv[3], buf, n, &err);
            free(buf);
        } else if (!strcmp(op, "delete") && argc >= 4) {
            rc = mtfs_delete(argv[3], &err);
        } else if (!strcmp(op, "mkdir") && argc >= 4) {
            rc = mtfs_mkdir(argv[3], &err);
        } else if (!strcmp(op, "rename") && argc >= 5) {
            rc = mtfs_rename(argv[3], argv[4], &err);
        } else if (!strcmp(op, "copy") && argc >= 5) {
            rc = mtfs_copy(argv[3], argv[4], &err);
        } else if (!strcmp(op, "chmod") && argc >= 5) {
            rc = mtfs_chmod(argv[3], (int)strtol(argv[4], NULL, 8), &err);
        } else if (!strcmp(op, "chown") && argc >= 5) {
            int uid = 0, gid = 0; sscanf(argv[4], "%d:%d", &uid, &gid);
            rc = mtfs_chown(argv[3], uid, gid, &err);
        } else if (!strcmp(op, "list") && argc >= 4) {
            rc = mtfs_list(argv[3], &out, &len, &err);
        } else if (!strcmp(op, "stat") && argc >= 4) {
            rc = mtfs_stat(argv[3], &out, &len, &err);
        } else {
            fprintf(stderr, "mtroothelper: 未知操作 %s\n", op);
            return 2;
        }
        if (rc != 0) {
            fprintf(stderr, "%s\n", err ?: "操作失败");
            return 1;
        }
        if (out) emit(out, len);
        return 0;
    }
    if (argc < 2) { fprintf(stderr, "usage: mtroothelper <cmd> [args...]\n"); return 2; }
    execv(argv[1], &argv[1]);
    fprintf(stderr, "mtroothelper: exec 失败 %s (%d)\n", argv[1], errno);
    return 127;
}

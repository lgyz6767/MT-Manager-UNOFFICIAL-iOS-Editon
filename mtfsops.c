// 文件系统特权操作（以 root 身份执行）。mtroothelper(-fs) 与 mtrootd 共用。
#define _GNU_SOURCE
#include "mtfsops.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <fcntl.h>
#include <dirent.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <limits.h>

static void seterr(char **err, const char *fmt, const char *path, int e) {
    char buf[PATH_MAX + 160];
    snprintf(buf, sizeof(buf), fmt, path ? path : "", e ? strerror(e) : "");
    if (err) *err = strdup(buf);
}

static int read_fd_all(int fd, char **out, size_t *len) {
    size_t cap = 1 << 20, n = 0;
    char *b = malloc(cap);
    if (!b) return -1;
    for (;;) {
        if (n == cap) { cap *= 2; char *nb = realloc(b, cap); if (!nb) { free(b); return -1; } b = nb; }
        ssize_t r = read(fd, b + n, cap - n);
        if (r < 0) { if (errno == EINTR) continue; free(b); return -1; }
        if (r == 0) break;
        n += (size_t)r;
    }
    *out = b; *len = n;
    return 0;
}

int mtfs_id(char **out, size_t *len, char **err) {
    char b[64];
    snprintf(b, sizeof(b), "%d:%d\n", (int)getuid(), (int)geteuid());
    *out = strdup(b); *len = strlen(b);
    (void)err; return 0;
}

int mtfs_read(const char *path, char **out, size_t *len, char **err) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) { seterr(err, "打开失败 %s (%s)", path, errno); return -1; }
    if (read_fd_all(fd, out, len) != 0) { seterr(err, "读取失败 %s (%s)", path, errno); close(fd); return -1; }
    close(fd);
    return 0;
}

// 递归设置属主：新建的文件/目录跟随父目录属主，避免 root:wheel 的文件出现在 /var/mobile
static void inherit_owner(const char *path, const struct stat *parent) {
    if (parent) chown(path, parent->st_uid, parent->st_gid);
    else chown(path, 501, 501);
}

int mtfs_write(const char *path, const void *data, size_t len, char **err) {
    struct stat st;
    int existed = (stat(path, &st) == 0);
    mode_t mode = existed ? (st.st_mode & 07777) : 0644;
    char dir[PATH_MAX]; snprintf(dir, sizeof(dir), "%s", path);
    char *slash = strrchr(dir, '/');
    struct stat pst; int have_parent = 0;
    if (slash) {
        if (slash == dir) slash[1] = 0; else *slash = 0;
        have_parent = (stat(dir, &pst) == 0);
    }
    // 同目录临时文件 + rename，避免写一半损坏原文件
    char tmp[PATH_MAX + 32];
    snprintf(tmp, sizeof(tmp), "%s.mtwrite.%d", path, (int)getpid());
    int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, mode);
    if (fd < 0) { seterr(err, "写入失败 %s (%s)", path, errno); return -1; }
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(fd, (const char *)data + off, len - off);
        if (w < 0) { if (errno == EINTR) continue; seterr(err, "写入失败 %s (%s)", path, errno); close(fd); unlink(tmp); return -1; }
        off += (size_t)w;
    }
    fchmod(fd, mode);
    if (existed) fchown(fd, st.st_uid, st.st_gid);
    else inherit_owner(tmp, have_parent ? &pst : NULL);
    fsync(fd);
    close(fd);
    if (rename(tmp, path) != 0) { seterr(err, "替换失败 %s (%s)", path, errno); unlink(tmp); return -1; }
    return 0;
}

static int rm_rf(const char *path) {
    struct stat st;
    if (lstat(path, &st) != 0) return errno == ENOENT ? 0 : -1;
    if (!S_ISDIR(st.st_mode)) return unlink(path);
    DIR *d = opendir(path);
    if (!d) return unlink(path);
    char *names[4096]; int n = 0;
    struct dirent *de;
    while ((de = readdir(d)) && n < 4096) {
        if (!strcmp(de->d_name, ".") || !strcmp(de->d_name, "..")) continue;
        names[n] = strdup(de->d_name); n++;
    }
    closedir(d);
    int rc = 0;
    for (int i = 0; i < n; i++) {
        char full[PATH_MAX];
        snprintf(full, sizeof(full), "%s/%s", path, names[i]);
        if (rm_rf(full) != 0) rc = -1;
        free(names[i]);
    }
    if (rmdir(path) != 0) rc = -1;
    return rc;
}

int mtfs_delete(const char *path, char **err) {
    if (rm_rf(path) != 0) { seterr(err, "删除失败 %s (%s)", path, errno); return -1; }
    return 0;
}

int mtfs_mkdir(const char *path, char **err) {
    char tmp[PATH_MAX]; snprintf(tmp, sizeof(tmp), "%s", path);
    for (char *p = tmp + 1; *p; p++) {
        if (*p != '/') continue;
        *p = 0;
        if (mkdir(tmp, 0755) != 0 && errno != EEXIST) { seterr(err, "创建目录失败 %s (%s)", tmp, errno); return -1; }
        *p = '/';
    }
    struct stat pst; int have = 0;
    char parent[PATH_MAX]; snprintf(parent, sizeof(parent), "%s", path);
    char *s = strrchr(parent, '/');
    if (s && s != parent) { *s = 0; have = (stat(parent, &pst) == 0); }
    if (mkdir(path, 0755) != 0 && errno != EEXIST) { seterr(err, "创建目录失败 %s (%s)", path, errno); return -1; }
    if (chown(path, have ? pst.st_uid : 501, have ? pst.st_gid : 501) != 0) { /* 忽略 */ }
    return 0;
}

int mtfs_rename(const char *a, const char *b, char **err) {
    if (rename(a, b) != 0) {
        if (err) {
            char buf[PATH_MAX * 2 + 128];
            snprintf(buf, sizeof(buf), "重命名失败 %s → %s (%s)", a, b, strerror(errno));
            *err = strdup(buf);
        }
        return -1;
    }
    return 0;
}

static int copy_rf(const char *src, const char *dst) {
    struct stat st;
    if (lstat(src, &st) != 0) return -1;
    if (S_ISLNK(st.st_mode)) {
        char tgt[PATH_MAX]; ssize_t r = readlink(src, tgt, sizeof(tgt) - 1);
        if (r < 0) return -1;
        tgt[r] = 0;
        if (symlink(tgt, dst) != 0) return -1;
        return 0;
    }
    if (S_ISDIR(st.st_mode)) {
        if (mkdir(dst, st.st_mode & 07777) != 0 && errno != EEXIST) return -1;
        DIR *d = opendir(src);
        if (!d) return -1;
        struct dirent *de; int rc = 0;
        while ((de = readdir(d))) {
            if (!strcmp(de->d_name, ".") || !strcmp(de->d_name, "..")) continue;
            char a[PATH_MAX], b[PATH_MAX];
            snprintf(a, sizeof(a), "%s/%s", src, de->d_name);
            snprintf(b, sizeof(b), "%s/%s", dst, de->d_name);
            if (copy_rf(a, b) != 0) rc = -1;
        }
        closedir(d);
        chown(dst, st.st_uid, st.st_gid);
        chmod(dst, st.st_mode & 07777);
        return rc;
    }
    int in = open(src, O_RDONLY);
    if (in < 0) return -1;
    int out = open(dst, O_WRONLY | O_CREAT | O_TRUNC, st.st_mode & 07777);
    if (out < 0) { close(in); return -1; }
    char buf[65536]; ssize_t r; int rc = 0;
    while ((r = read(in, buf, sizeof(buf))) > 0) {
        ssize_t off = 0;
        while (off < r) { ssize_t w = write(out, buf + off, (size_t)(r - off)); if (w < 0) { rc = -1; break; } off += w; }
        if (rc) break;
    }
    close(in); close(out);
    chown(dst, st.st_uid, st.st_gid);
    chmod(dst, st.st_mode & 07777);
    return rc;
}

int mtfs_copy(const char *a, const char *b, char **err) {
    if (copy_rf(a, b) != 0) {
        if (err) {
            char buf[PATH_MAX * 2 + 128];
            snprintf(buf, sizeof(buf), "复制失败 %s → %s (%s)", a, b, strerror(errno));
            *err = strdup(buf);
        }
        return -1;
    }
    return 0;
}

int mtfs_chmod(const char *path, int mode, char **err) {
    if (chmod(path, (mode_t)mode) != 0) { seterr(err, "改权限失败 %s (%s)", path, errno); return -1; }
    return 0;
}

int mtfs_chown(const char *path, int uid, int gid, char **err) {
    if (chown(path, (uid_t)uid, (gid_t)gid) != 0) { seterr(err, "改属主失败 %s (%s)", path, errno); return -1; }
    return 0;
}

int mtfs_list(const char *path, char **out, size_t *len, char **err) {
    DIR *d = opendir(path);
    if (!d) { seterr(err, "读目录失败 %s (%s)", path, errno); return -1; }
    size_t cap = 4096, n = 0;
    char *b = malloc(cap);
    if (!b) { closedir(d); return -1; }
    struct dirent *de;
    while ((de = readdir(d))) {
        if (!strcmp(de->d_name, ".") || !strcmp(de->d_name, "..")) continue;
        size_t l = strlen(de->d_name);
        if (n + l + 2 > cap) { cap *= 2; char *nb = realloc(b, cap); if (!nb) { free(b); closedir(d); return -1; } b = nb; }
        memcpy(b + n, de->d_name, l); n += l; b[n++] = '\n';
    }
    closedir(d);
    *out = b; *len = n;
    return 0;
}

int mtfs_stat(const char *path, char **out, size_t *len, char **err) {
    struct stat st;
    if (lstat(path, &st) != 0) { seterr(err, "stat 失败 %s (%s)", path, errno); return -1; }
    char b[256];
    snprintf(b, sizeof(b), "%d %o %d %d %lld %ld\n",
             S_ISDIR(st.st_mode) ? 1 : 0, st.st_mode & 07777, st.st_uid, st.st_gid,
             (long long)st.st_size, (long)st.st_mtime);
    *out = strdup(b); *len = strlen(b);
    return 0;
}

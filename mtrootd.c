// mtrootd — 以 root 身份常驻的文件操作服务（launchd 启动）。
// 协议（每连接一条请求，制表符分隔，字段 base64）：
//   请求:  op \t b64(path) [\t b64(arg)] [\t LEN]  \n  [LEN 字节原始数据]
//   成功:  ok \t b64(payload) \n
//   失败:  err \t b64(message) \n
// 支持 op: id read write delete mkdir rename copy chmod chown list stat
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/wait.h>
#include "mtfsops.h"

#define MAX_PAYLOAD (64u * 1024 * 1024)

static const char *b64enc(const unsigned char *in, size_t len, size_t *outlen) {
    static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    size_t n = (len + 2) / 3 * 4;
    char *o = malloc(n + 1);
    if (!o) return NULL;
    size_t i = 0, j = 0;
    while (i + 3 <= len) {
        unsigned a = in[i], b = in[i + 1], c = in[i + 2];
        i += 3;
        o[j++] = tbl[a >> 2];
        o[j++] = tbl[((a & 3) << 4) | (b >> 4)];
        o[j++] = tbl[((b & 15) << 2) | (c >> 6)];
        o[j++] = tbl[c & 63];
    }
    size_t rem = len - i;
    if (rem == 1) {
        unsigned a = in[i];
        o[j++] = tbl[a >> 2];
        o[j++] = tbl[(a & 3) << 4];
        o[j++] = '=';
        o[j++] = '=';
    } else if (rem == 2) {
        unsigned a = in[i], b = in[i + 1];
        o[j++] = tbl[a >> 2];
        o[j++] = tbl[((a & 3) << 4) | (b >> 4)];
        o[j++] = tbl[(b & 15) << 2];
        o[j++] = '=';
    }
    o[j] = 0;
    *outlen = j;
    return o;
}

static char *b64dec(const char *s, size_t *outlen) {
    size_t n = strlen(s);
    if (n % 4) return NULL;
    char *o = malloc(n / 4 * 3 + 1);
    if (!o) return NULL;
    size_t j = 0;
    for (size_t i = 0; i < n; i += 4) {
        unsigned v = 0;
        for (int k = 0; k < 4; k++) {
            char c = s[i + k];
            unsigned d;
            if (c >= 'A' && c <= 'Z') d = (unsigned)(c - 'A');
            else if (c >= 'a' && c <= 'z') d = (unsigned)(c - 'a' + 26);
            else if (c >= '0' && c <= '9') d = (unsigned)(c - '0' + 52);
            else if (c == '+') d = 62;
            else if (c == '/') d = 63;
            else if (c == '=') d = 0;
            else { free(o); return NULL; }
            v = (v << 6) | d;
        }
        int pad = (s[i + 2] == '=') ? 2 : ((s[i + 3] == '=') ? 1 : 0);
        o[j++] = (char)((v >> 16) & 0xff);
        if (pad < 2) o[j++] = (char)((v >> 8) & 0xff);
        if (pad < 1) o[j++] = (char)(v & 0xff);
    }
    o[j] = 0;
    *outlen = j;
    return o;
}

static void write_all(int fd, const char *s, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(fd, s + off, len - off);
        if (w <= 0) { if (w < 0 && errno == EINTR) continue; return; }
        off += (size_t)w;
    }
}

static void respond(int fd, const char *status, const char *payload, size_t len) {
    size_t bl = 0;
    const char *b = b64enc((const unsigned char *)payload, len, &bl);
    char head[64];
    snprintf(head, sizeof(head), "%s\t", status);
    char tail[2] = "\n";
    write_all(fd, head, strlen(head));
    if (b) write_all(fd, b, bl);
    write_all(fd, tail, 1);
    free((void *)b);
}

static void handle(int fd) {
    char line[8192];
    size_t n = 0;
    while (n < sizeof(line) - 1) {
        char c;
        ssize_t r = read(fd, &c, 1);
        if (r <= 0) return;
        if (c == '\n') break;
        line[n++] = c;
    }
    line[n] = 0;
    if (!n) return;
    char *save = NULL;
    char *op = strtok_r(line, "\t", &save);
    char *pb64 = strtok_r(NULL, "\t", &save);
    char *ab64 = strtok_r(NULL, "\t", &save);
    char *lenf = strtok_r(NULL, "\t", &save);
    if (!op) return;
    char *path = NULL, *arg = NULL;
    size_t plen = 0, alen = 0;
    if (pb64 && strcmp(pb64, "-")) { path = b64dec(pb64, &plen); }
    if (ab64 && strcmp(ab64, "-")) { arg = b64dec(ab64, &alen); }

    // 读取 write 的原始 payload
    char *data = NULL; size_t dlen = 0;
    if (!strcmp(op, "write") && lenf) {
        long long want = atoll(lenf);
        if (want < 0 || (size_t)want > MAX_PAYLOAD) { respond(fd, "err", "payload 过大", 10); free(path); free(arg); return; }
        data = malloc((size_t)want + 1);
        if (!data) { respond(fd, "err", "内存不足", 3); free(path); free(arg); return; }
        size_t got = 0;
        while (got < (size_t)want) {
            ssize_t r = read(fd, data + got, (size_t)want - got);
            if (r <= 0) break;
            got += (size_t)r;
        }
        if (got != (size_t)want) { respond(fd, "err", "数据不完整", 4); free(data); free(path); free(arg); return; }
        dlen = got;
    }

    char *out = NULL, *err = NULL; size_t olen = 0;
    int rc = -1;
    if (!strcmp(op, "id")) rc = mtfs_id(&out, &olen, &err);
    else if (!strcmp(op, "read") && path) rc = mtfs_read(path, &out, &olen, &err);
    else if (!strcmp(op, "write") && path) rc = mtfs_write(path, data, dlen, &err);
    else if (!strcmp(op, "delete") && path) rc = mtfs_delete(path, &err);
    else if (!strcmp(op, "mkdir") && path) rc = mtfs_mkdir(path, &err);
    else if (!strcmp(op, "rename") && path && arg) rc = mtfs_rename(path, arg, &err);
    else if (!strcmp(op, "copy") && path && arg) rc = mtfs_copy(path, arg, &err);
    else if (!strcmp(op, "chmod") && path && arg) rc = mtfs_chmod(path, (int)strtol(arg, NULL, 8), &err);
    else if (!strcmp(op, "chown") && path && arg) {
        int uid = 0, gid = 0; sscanf(arg, "%d:%d", &uid, &gid);
        rc = mtfs_chown(path, uid, gid, &err);
    }
    else if (!strcmp(op, "list") && path) rc = mtfs_list(path, &out, &olen, &err);
    else if (!strcmp(op, "stat") && path) rc = mtfs_stat(path, &out, &olen, &err);
    else { respond(fd, "err", "不支持的请求", 7); free(path); free(arg); free(data); return; }

    if (rc == 0) respond(fd, "ok", out ?: "", olen);
    else respond(fd, "err", err ?: "操作失败", err ? strlen(err) : 4);
    free(out); free(err); free(data); free(path); free(arg);
}

int main(void) {
    signal(SIGCHLD, SIG_IGN);
    signal(SIGPIPE, SIG_IGN);
    setuid(0); setgid(0);
    const char *envsock = getenv("MTROOTD_SOCKET");
    const char *paths[] = {envsock, "/var/jb/var/run/mtrootd.sock", "/var/run/mtrootd.sock", NULL};
    int srv = -1; char used[128] = {0};
    for (int i = 0; paths[i]; i++) {
        if (envsock && i == 0) { /* 自测：不建系统目录 */ }
        else if (i <= 1 && !envsock) { mkdir("/var/jb/var/run", 0755); }
        else if (!envsock) { mkdir("/var/run", 0755); }
        unlink(paths[i]);
        srv = socket(AF_UNIX, SOCK_STREAM, 0);
        if (srv < 0) continue;
        struct sockaddr_un a; memset(&a, 0, sizeof(a));
        a.sun_family = AF_UNIX;
        snprintf(a.sun_path, sizeof(a.sun_path), "%s", paths[i]);
        if (bind(srv, (struct sockaddr *)&a, sizeof(a)) == 0 && listen(srv, 16) == 0) {
            chmod(paths[i], 0666);
            snprintf(used, sizeof(used), "%s", paths[i]);
            break;
        }
        close(srv); srv = -1;
    }
    if (srv < 0) return 1;
    for (;;) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) { if (errno == EINTR) continue; sleep(1); continue; }
        pid_t pid = fork();
        if (pid == 0) {
            close(srv);
            handle(c);
            close(c);
            _exit(0);
        }
        close(c);
    }
    return 0;
}

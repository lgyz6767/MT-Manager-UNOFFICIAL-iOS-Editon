#ifndef MTFSOPS_H
#define MTFSOPS_H
#include <stddef.h>
int mtfs_id(char **out, size_t *len, char **err);
int mtfs_read(const char *path, char **out, size_t *len, char **err);
int mtfs_write(const char *path, const void *data, size_t len, char **err);
int mtfs_delete(const char *path, char **err);
int mtfs_mkdir(const char *path, char **err);
int mtfs_rename(const char *a, const char *b, char **err);
int mtfs_copy(const char *a, const char *b, char **err);
int mtfs_chmod(const char *path, int mode, char **err);
int mtfs_chown(const char *path, int uid, int gid, char **err);
int mtfs_list(const char *path, char **out, size_t *len, char **err);
int mtfs_stat(const char *path, char **out, size_t *len, char **err);
#endif

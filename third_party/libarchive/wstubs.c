#include <errno.h>
#include "archive.h"
#include "archive_entry.h"
#include "archive_private.h"
void __archive_write_entry_filetype_unsupported(struct archive *a, struct archive_entry *entry, const char *format) {
    archive_set_error(a, EINVAL, "Filetype not supported by %s", format);
}
int archive_write_add_filter_xz(struct archive *a) { (void)a; return ARCHIVE_FATAL; }

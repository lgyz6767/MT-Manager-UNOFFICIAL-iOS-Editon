#include <stdio.h>
#include <archive.h>
#include <archive_entry.h>
int main(int argc, char **argv) {
  struct archive *a = archive_read_new();
  archive_read_support_filter_all(a);
  archive_read_support_format_all(a);
  int r = archive_read_open_filename(a, argv[1], 10240);
  if (r != ARCHIVE_OK) { printf("OPEN_FAIL %s\n", archive_error_string(a)); return 2; }
  struct archive_entry *e; int n=0, bad=0; long long total=0;
  while ((r = archive_read_next_header(a, &e)) == ARCHIVE_OK) {
    if (archive_entry_filetype(e) == AE_IFDIR) { archive_read_data_skip(a); continue; }
    n++;
    size_t sz=0; const void *buf=NULL; off_t off=0; int rr;
    long long bytes=0;
    while ((rr = archive_read_data_block(a, &buf, &sz, &off)) == ARCHIVE_OK) { bytes += (long long)sz; total += (long long)sz; }
    if (rr != ARCHIVE_EOF) { printf("DATA_FAIL %s : %s\n", archive_entry_pathname(e), archive_error_string(a)); bad++; }
  }
  printf("files=%d bad=%d bytes=%lld end=%d\n", n, bad, total, r);
  archive_read_free(a);
  return bad ? 3 : 0;
}

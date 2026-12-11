#include <stdio.h>
#include <archive.h>
#include <archive_entry.h>
int main(int argc, char **argv) {
  printf("A\n"); fflush(stdout);
  struct archive *a = archive_read_new();
  printf("B new=%p\n", (void*)a); fflush(stdout);
  printf("C f=%d\n", archive_read_support_filter_all(a)); fflush(stdout);
  printf("D fmt=%d\n", archive_read_support_format_all(a)); fflush(stdout);
  int r = archive_read_open_filename(a, argv[1], 10240);
  printf("E open=%d %s\n", r, archive_error_string(a)); fflush(stdout);
  struct archive_entry *e; int n=0;
  while ((r = archive_read_next_header(a, &e)) == ARCHIVE_OK) {
    printf("  entry[%d] %s\n", n++, archive_entry_pathname(e)); fflush(stdout);
    archive_read_data_skip(a);
  }
  printf("END r=%d %s\n", r, archive_error_string(a));
  return 0;
}

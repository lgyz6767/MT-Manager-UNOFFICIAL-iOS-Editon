#!/bin/sh
# 用主机 cc 编译 libarchive 读取端 + 指定测试程序，验证格式支持
# 用法: ./build_host.sh <测试程序的.c> <输出>
DIR=$(cd "$(dirname "$0")" && pwd)
CFG=${CFG:-$DIR}
CC=${CC:-cc}
TEST=${1:-$DIR/la_test.c}
OUT=${2:-/tmp/la}
FILES="archive_acl archive_blake2sp_ref archive_blake2s_ref archive_check_magic archive_cmdline archive_cryptor archive_digest archive_entry archive_entry_copy_stat archive_entry_link_resolver archive_entry_sparse archive_entry_stat archive_entry_strmode archive_entry_xattr archive_getdate archive_hmac archive_options archive_pack_dev archive_pathmatch archive_ppmd7 archive_ppmd8 archive_random archive_rb archive_read archive_read_add_passphrase archive_read_append_filter archive_read_open_fd archive_read_open_file archive_read_open_filename archive_read_open_memory archive_read_set_format archive_read_set_options archive_read_support_filter_all archive_read_support_filter_by_code archive_read_support_filter_bzip2 archive_read_support_filter_compress archive_read_support_filter_grzip archive_read_support_filter_gzip archive_read_support_filter_lrzip archive_read_support_filter_lz4 archive_read_support_filter_lzop archive_read_support_filter_none archive_read_support_filter_program archive_read_support_filter_rpm archive_read_support_filter_uu archive_read_support_filter_xz archive_read_support_filter_zstd archive_read_support_format_7zip archive_read_support_format_all archive_read_support_format_ar archive_read_support_format_by_code archive_read_support_format_cab archive_read_support_format_cpio archive_read_support_format_empty archive_read_support_format_iso9660 archive_read_support_format_lha archive_read_support_format_mtree archive_read_support_format_rar archive_read_support_format_rar5 archive_read_support_format_raw archive_read_support_format_tar archive_read_support_format_warc archive_read_support_format_xar archive_read_support_format_zip archive_string archive_string_sprintf archive_util archive_version_details archive_virtual filter_fork_posix xxhash"
SRC=""
for f in $FILES; do SRC="$SRC $DIR/$f.c"; done
$CC -O2 -w -I"$DIR" -I"$CFG" -DHAVE_CONFIG_H -o "$OUT" "$TEST" $SRC -llzma -lbz2 -lz

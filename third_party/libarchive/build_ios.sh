#!/bin/sh
# 交叉编译 libarchive 读取端到 iOS arm64（Theos 工具链 + iPhoneOS SDK）
# 产物: third_party/libarchive/obj/*.o
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
CC=${CC:-/home/user/theos/toolchain/linux/iphone/bin/clang}
SDK=${SDK:-/home/user/theos/sdks/iPhoneOS15.6.sdk}
TARGET_ARCH=${TARGET_ARCH:-arm64-apple-ios15.0}
OBJ=${OBJ:-"$DIR/obj"}
mkdir -p "$OBJ"
FILES="archive_acl archive_blake2sp_ref archive_blake2s_ref archive_check_magic archive_cmdline archive_cryptor archive_digest archive_entry archive_entry_copy_stat archive_entry_link_resolver archive_entry_sparse archive_entry_stat archive_entry_strmode archive_entry_xattr archive_getdate archive_hmac archive_options archive_pack_dev archive_pathmatch archive_ppmd7 archive_ppmd8 archive_random archive_rb archive_read archive_read_add_passphrase archive_read_append_filter archive_read_open_fd archive_read_open_file archive_read_open_filename archive_read_open_memory archive_read_set_format archive_read_set_options archive_read_support_filter_all archive_read_support_filter_by_code archive_read_support_filter_bzip2 archive_read_support_filter_compress archive_read_support_filter_grzip archive_read_support_filter_gzip archive_read_support_filter_lrzip archive_read_support_filter_lz4 archive_read_support_filter_lzop archive_read_support_filter_none archive_read_support_filter_program archive_read_support_filter_rpm archive_read_support_filter_uu archive_read_support_filter_xz archive_read_support_filter_zstd archive_read_support_format_7zip archive_read_support_format_all archive_read_support_format_ar archive_read_support_format_by_code archive_read_support_format_cab archive_read_support_format_cpio archive_read_support_format_empty archive_read_support_format_iso9660 archive_read_support_format_lha archive_read_support_format_mtree archive_read_support_format_rar archive_read_support_format_rar5 archive_read_support_format_raw archive_read_support_format_tar archive_read_support_format_warc archive_read_support_format_xar archive_read_support_format_zip archive_string archive_string_sprintf archive_util archive_version_details archive_virtual filter_fork_posix xxhash"
for f in $FILES; do
  $CC -target "$TARGET_ARCH" -isysroot "$SDK" -I"$DIR" -I"$DIR/../lzma_include" -DHAVE_CONFIG_H -O2 -w \
      -c "$DIR/$f.c" -o "$OBJ/$f.o"
done
echo "BUILD_OK $(ls "$OBJ"/*.o | wc -l) objs"

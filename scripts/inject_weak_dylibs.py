#!/usr/bin/env python3
"""给 armv7 可执行文件补 LC_LOAD_WEAK_DYLIB。

ld64 对 -weak_library 的语义是“用到才加载”，而 32 位切片是靠
-undefined dynamic_lookup 链接的，没有任何符号引用，于是框架全被丢掉。
这里在链接后把弱加载命令直接写回 Mach-O 头部的空白区。

用法: inject_weak_dylibs.py <可执行文件> <install_name...>
"""
import struct
import sys

LC_SEGMENT = 0x1
LC_LOAD_WEAK_DYLIB = 0x80000018


def sections_start(b, off, ncmds):
    """返回第一个 section 的文件偏移，用作可写入空白区的上界。"""
    o = off + 28
    first = None
    for _ in range(ncmds):
        cmd, size = struct.unpack_from('<II', b, o)
        if cmd == LC_SEGMENT:
            nsects = struct.unpack_from('<I', b, o + 48)[0]
            so = o + 56
            for _ in range(nsects):
                # section: sectname[16] segname[16] addr size offset ...
                s_off = struct.unpack_from('<I', b, so + 40)[0]
                if s_off and (first is None or s_off < first):
                    first = s_off
                so += 68
        o += size
    return first


def main():
    path = sys.argv[1]
    names = sys.argv[2:]
    b = bytearray(open(path, 'rb').read())
    magic = struct.unpack_from('<I', b, 0)[0]
    assert magic == 0xfeedface, '只处理 32 位 Mach-O'
    ncmds, sizeofcmds = struct.unpack_from('<II', b, 16)

    # 已经存在的加载命令（含 ld64 自己保留的弱加载）不重复添加
    have = set()
    o = 28
    for _ in range(ncmds):
        cmd, sz = struct.unpack_from('<II', b, o)
        if cmd in (0xc, 0x80000018):
            no = struct.unpack_from('<I', b, o + 8)[0]
            have.add(b[o + no:b.index(b'\0', o + no)].decode())
        o += sz
    names = [n for n in names if n not in have]
    if not names:
        print('   弱加载命令已齐全')
        return

    limit = sections_start(b, 0, ncmds) or len(b)
    end = 28 + sizeofcmds
    need = 0
    blobs = []
    for name in names:
        raw = name.encode() + b'\0'
        cmdsize = (24 + len(raw) + 3) // 4 * 4
        blob = struct.pack('<IIIIII', LC_LOAD_WEAK_DYLIB, cmdsize, 24, 2, 0x10000, 0x10000)
        blob += raw + b'\0' * (cmdsize - 24 - len(raw))
        blobs.append(blob)
        need += cmdsize

    if end + need > limit:
        raise SystemExit('头部空白不足：需要 %d，可用 %d' % (need, limit - end))

    data = b''.join(blobs)
    b[end:end + len(data)] = data
    struct.pack_into('<II', b, 16, ncmds + len(names), sizeofcmds + need)
    open(path, 'wb').write(bytes(b))
    print('   +%d 个弱加载命令' % len(names))


if __name__ == '__main__':
    main()
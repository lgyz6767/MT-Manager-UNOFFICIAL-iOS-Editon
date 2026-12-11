#!/usr/bin/env python3
"""为 32 位链接生成“空壳 dylib”。

iOS 15 之后的 SDK 只带 arm64 桩，lld 也不支持 armv7 的 thumb 重定位。armv7 链接因此改成：
自建 ld64 + 一批只带 LC_ID_DYLIB 的空 dylib，真实符号全部交给 dyld 在运行时按名字绑定
（链接时用 -undefined dynamic_lookup）。

用法: mkstub_dylib.py <输出目录> <ld64 路径> <临时 .o> <install_name...>
"""
import os
import subprocess
import sys


def make_stub(ld, obj, out, install_name, extra_inputs):
    cmd = [ld, '-arch', 'armv7', '-dylib', '-install_name', install_name,
           '-o', out, obj] + extra_inputs
    subprocess.check_call(cmd)


def main():
    outdir, ld, obj = sys.argv[1], sys.argv[2], sys.argv[3]
    names = sys.argv[4:]
    os.makedirs(outdir, exist_ok=True)

    # 造一个合法底座：ld64 在没有链接任何 dylib 时会拒绝建 dylib，
    # 只有 install_name 为 libobjc-trampolines 才能豁免（源码里的 grandfather 分支）。
    base = os.path.join(outdir, '_base.dylib')
    make_stub(ld, obj, base, '/usr/lib/libobjc-trampolines.dylib', [])

    for name in names:
        dst = os.path.join(outdir, os.path.basename(name))
        # 有了底座输入，dylibs.size() > 0，install_name 可以随便写
        make_stub(ld, obj, dst, name, [base])
        print('  stub', dst, '->', name)

    os.remove(base)


if __name__ == '__main__':
    main()
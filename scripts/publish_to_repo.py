#!/usr/bin/env python3
"""把编好的 deb 发布到个人源（平铺式 Cydia/Sileo 源，deb 与 Packages 同目录）。

    ./scripts/publish_to_repo.py <repo_dir> <a.deb> [b.deb ...]

做的事：
  1. 读 deb 的 control，按 `包名_版本_架构.deb` 重命名并拷进源目录；
  2. 在已有的 Packages 里替换同包名+同架构+同版本的条目，其余条目原样保留；
  3. 重新生成 Packages.gz / Packages.bz2 / Release（带校验和与日期）；
  4. 同步生成 cn 镜像源：Packages 里 Filename 换成镜像前缀的绝对地址，
     只放索引不放 deb（deb 仍然从主源仓库取）。

只依赖 dpkg-deb 和 Python 标准库。
"""

import argparse
import bz2
import gzip
import hashlib
import os
import shutil
import subprocess
import sys
import time

CTRL_FIELDS = ["Package", "Version", "Architecture", "Maintainer", "Depends"]


def read_control(deb):
    out = subprocess.check_output(
        ["dpkg-deb", "-f", deb] + CTRL_FIELDS, text=True, errors="replace")
    fields = {}
    for line in out.splitlines():
        if ":" in line:
            k, v = line.split(":", 1)
            fields[k.strip()] = v.strip()
    for f in CTRL_FIELDS:
        if not fields.get(f):
            sys.exit("deb 缺字段 %s: %s" % (f, deb))
    return fields


def read_multi(deb, field):
    """取多行字段（如 Description 全文）。"""
    out = subprocess.check_output(["dpkg-deb", "-f", deb, field], text=True, errors="replace")
    value = out.split(":", 1)[1] if ":" in out else out
    return value.strip("\n")


def hashes(path):
    h = {"MD5sum": hashlib.md5(), "SHA1": hashlib.sha1(), "SHA256": hashlib.sha256()}
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            for v in h.values():
                v.update(chunk)
    return {k: v.hexdigest() for k, v in h.items()}


def display_name(pkg, arch):
    if pkg == "com.lgyz.mtfile":
        return "mt 管理器（roothide）" if arch == "iphoneos-arm64e" else "mt 管理器"
    return pkg


def entry_for(deb, dest_name, size, digests):
    c = read_control(deb)
    lines = [
        "Package: " + c["Package"],
        "Version: " + c["Version"],
        "Architecture: " + c["Architecture"],
        "Maintainer: " + c["Maintainer"],
        "Depends: " + c["Depends"],
        "Filename: ./" + dest_name,
        "Size: %d" % size,
        "MD5sum: " + digests["MD5sum"],
        "SHA1: " + digests["SHA1"],
        "SHA256: " + digests["SHA256"],
        "Section: 自研",
        "Priority: optional",
        "Description: " + read_multi(deb, "Description"),
        "Author: lgyz",
        "Name: " + display_name(c["Package"], c["Architecture"]),
    ]
    return lines


def parse_packages(path):
    """按空行切块，返回 [ [行...], ... ]。"""
    if not os.path.exists(path):
        return []
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        raw = f.read()
    blocks = []
    for block in raw.split("\n\n"):
        lines = [l for l in block.splitlines() if l.strip()]
        if lines:
            blocks.append(lines)
    return blocks


def block_key(lines):
    pkg = arch = ver = None
    for l in lines:
        if l.startswith("Package:"):
            pkg = l.split(":", 1)[1].strip()
        elif l.startswith("Architecture:"):
            arch = l.split(":", 1)[1].strip()
        elif l.startswith("Version:"):
            ver = l.split(":", 1)[1].strip()
    return (pkg, arch, ver)


# 2026-12-12 实测（github.akams.cn 全部 86 个节点，3.5MB deb 全量下载）：
# gh-proxy.com / cdn.akaere.online ~1.5MB/s，ghfast.top 仅 ~43KB/s。
DEFAULT_MIRROR = ("https://gh-proxy.com/"
                  "https://raw.githubusercontent.com/lgyz6767/lgyz6767.github.io/main/repo")


def write_cn_mirror(repo_dir, pkg_entries, mirror_prefix):
    """cn 镜像：索引指向镜像前缀，deb 本身不复制。"""
    cn_dir = os.path.join(repo_dir, "cn")
    os.makedirs(cn_dir, exist_ok=True)
    icon = os.path.join(repo_dir, "CydiaIcon.png")
    if os.path.exists(icon) and not os.path.exists(os.path.join(cn_dir, "CydiaIcon.png")):
        shutil.copyfile(icon, os.path.join(cn_dir, "CydiaIcon.png"))

    lines = []
    for block in pkg_entries:
        for l in block:
            if l.startswith("Filename:"):
                name = l.split(":", 1)[1].strip()
                if name.startswith("./"):
                    name = name[2:]
                l = "Filename: %s/%s" % (mirror_prefix.rstrip("/"), name)
            lines.append(l)
        lines.append("")

    path = os.path.join(cn_dir, "Packages")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines).rstrip("\n") + "\n")

    data = open(path, "rb").read()
    with gzip.GzipFile(os.path.join(cn_dir, "Packages.gz"), "wb", mtime=0) as g:
        g.write(data)
    with bz2.BZ2File(os.path.join(cn_dir, "Packages.bz2"), "wb") as b:
        b.write(data)

    write_release(cn_dir, ["Packages", "Packages.gz", "Packages.bz2"])
    print("已更新 cn 镜像索引（%d 个包，指向 %s）" % (len(pkg_entries), mirror_prefix))


def write_release(repo_dir, filenames):
    path = os.path.join(repo_dir, "Release")
    head = []
    if os.path.exists(path):
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.rstrip().endswith(":") or line.startswith(" "):
                    break
                if line.startswith("Date:"):
                    continue
                head.append(line.rstrip("\n"))

    sums = {}
    for algo, func in (("MD5Sum", hashlib.md5), ("SHA1", hashlib.sha1),
                       ("SHA256", hashlib.sha256), ("SHA512", hashlib.sha512)):
        rows = []
        for name in filenames:
            h = func()
            with open(os.path.join(repo_dir, name), "rb") as f:
                for chunk in iter(lambda: f.read(1 << 20), b""):
                    h.update(chunk)
            rows.append((h.hexdigest(), name,
                         os.path.getsize(os.path.join(repo_dir, name))))
        sums[algo] = rows

    out = list(head)
    out.append("Date: " + time.strftime("%a, %d %b %Y %H:%M:%S +0000", time.gmtime()))
    for algo in ("MD5Sum", "SHA1", "SHA256", "SHA512"):
        out.append(algo + ":")
        for digest, name, size in sums[algo]:
            out.append(" %s %16d %s" % (digest, size, name))
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")


def main():
    ap = argparse.ArgumentParser(description="把 deb 发布到平铺式源，并同步 cn 镜像索引")
    ap.add_argument("repo_dir")
    ap.add_argument("debs", nargs="+")
    ap.add_argument("--mirror-prefix", default=DEFAULT_MIRROR,
                    help="cn 镜像里 deb 的地址前缀")
    ap.add_argument("--no-cn", action="store_true", help="不生成 cn 镜像索引")
    args = ap.parse_args()
    repo_dir = args.repo_dir
    debs = args.debs
    if not os.path.isdir(repo_dir):
        sys.exit("源目录不存在: " + repo_dir)

    pkg_path = os.path.join(repo_dir, "Packages")
    blocks = parse_packages(pkg_path)

    replaced = []
    for deb in debs:
        c = read_control(deb)
        dest_name = "%s_%s_%s.deb" % (c["Package"], c["Version"], c["Architecture"])
        dest = os.path.join(repo_dir, dest_name)
        if os.path.abspath(deb) != os.path.abspath(dest):
            shutil.copyfile(deb, dest)
        digests = hashes(dest)
        new_lines = entry_for(dest, dest_name, os.path.getsize(dest), digests)
        key = (c["Package"], c["Architecture"], c["Version"])
        for i, b in enumerate(blocks):
            if block_key(b) == key:
                blocks[i] = new_lines
                break
        else:
            blocks.append(new_lines)
        replaced.append(dest_name)
        print("==> %s (%d KB)" % (dest_name, os.path.getsize(dest) // 1024))

    with open(pkg_path, "w", encoding="utf-8") as f:
        f.write("\n\n".join("\n".join(b) for b in blocks) + "\n")

    data = open(pkg_path, "rb").read()
    with gzip.GzipFile(os.path.join(repo_dir, "Packages.gz"), "wb", mtime=0) as g:
        g.write(data)
    with bz2.BZ2File(os.path.join(repo_dir, "Packages.bz2"), "wb") as b:
        b.write(data)

    write_release(repo_dir, ["Packages", "Packages.gz", "Packages.bz2"])
    print("已更新 Packages / Packages.gz / Packages.bz2 / Release")

    if not args.no_cn:
        write_cn_mirror(repo_dir, blocks, args.mirror_prefix)


if __name__ == "__main__":
    main()
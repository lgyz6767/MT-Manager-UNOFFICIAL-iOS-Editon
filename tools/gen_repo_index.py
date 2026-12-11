#!/usr/bin/env python3
"""
为平铺的 Cydia/Sileo 源目录重建索引：
  <repo_dir>/*.deb  →  Packages / Packages.gz / Packages.bz2 / Release

与本仓库 lgyz6767.github.io/repo/ 布局一致：deb 与 Packages 同目录（平铺），
Filename 字段写 "./<deb 文件名>"。

用法:
    python3 gen_repo_index.py <repo_dir>

依赖: dpkg-deb（读 control）；gzip/bz2 由 Python 标准库完成。
"""
import bz2
import gzip
import hashlib
import os
import subprocess
import sys
import time

# 条目字段输出顺序（其余 control 字段按原顺序追加在后）
FIELD_ORDER = [
    "Package", "Version", "Architecture", "Maintainer", "Installed-Size",
    "Depends", "Conflicts", "Replaces", "Provides",
    "Filename", "Size", "MD5sum", "SHA1", "SHA256",
    "Section", "Priority", "Homepage", "Description", "Author", "Name",
]


def read_control(deb_path):
    out = subprocess.run(["dpkg-deb", "-f", deb_path],
                         capture_output=True, text=True)
    if out.returncode != 0:
        return {}
    fields, cur = {}, None
    for raw in out.stdout.splitlines():
        if not raw:
            continue
        if raw[0] in (" ", "\t"):
            if cur:
                fields[cur] += "\n" + raw.strip()
            continue
        if ":" in raw:
            k, _, v = raw.partition(":")
            cur = k.strip()
            fields[cur] = v.strip()
    return fields


def digest(data):
    return (hashlib.md5(data).hexdigest(),
            hashlib.sha1(data).hexdigest(),
            hashlib.sha256(data).hexdigest())


def main():
    repo_dir = sys.argv[1] if len(sys.argv) > 1 else "."
    if not os.path.isdir(repo_dir):
        sys.exit(f"[error] repo dir not found: {repo_dir}")

    debs = sorted(f for f in os.listdir(repo_dir) if f.endswith(".deb"))
    if not debs:
        sys.exit("[error] no .deb files found")

    blocks = []
    for fn in debs:
        path = os.path.join(repo_dir, fn)
        data = open(path, "rb").read()
        md5, sha1, sha256 = digest(data)
        ctrl = read_control(path)
        ctrl["Filename"] = f"./{fn}"
        ctrl["Size"] = str(len(data))
        ctrl["MD5sum"] = md5
        ctrl["SHA1"] = sha1
        ctrl["SHA256"] = sha256

        ordered = [k for k in FIELD_ORDER if k in ctrl]
        extra = [k for k in ctrl if k not in FIELD_ORDER]
        lines = [f"{k}: {ctrl[k]}" for k in ordered + extra]
        blocks.append("\n".join(lines) + "\n")

    packages = "\n".join(blocks)

    pkgs_path = os.path.join(repo_dir, "Packages")
    gz_path = os.path.join(repo_dir, "Packages.gz")
    bz2_path = os.path.join(repo_dir, "Packages.bz2")

    with open(pkgs_path, "w") as f:
        f.write(packages)
    with gzip.open(gz_path, "wt") as f:
        f.write(packages)
    with bz2.open(bz2_path, "wt") as f:
        f.write(packages)

    # Release：对 Packages / Packages.gz / Packages.bz2 写 MD5/SHA1/Size
    rel_files = ["Packages", "Packages.gz", "Packages.bz2"]
    md5_lines, sha1_lines = [], []
    for rf in rel_files:
        rp = os.path.join(repo_dir, rf)
        if not os.path.exists(rp):
            continue
        d = open(rp, "rb").read()
        m, s, _ = digest(d)
        size = len(d)
        md5_lines.append(f" {m} {size:16d} {rf}")
        sha1_lines.append(f" {s} {size:16d} {rf}")

    date = time.strftime("%a, %d %b %Y %H:%M:%S +0000", time.gmtime())
    release = (
        "Origin: lgyz源\n"
        "Label: lgyz源\n"
        "Suite: stable\n"
        "Version: 1.0\n"
        "Codename: ios\n"
        "Architectures: iphoneos-arm iphoneos-arm64 iphoneos-arm64e\n"
        "Components: main\n"
        "Description: 自研&搬运插件源\n"
        f"Date: {date}\n"
        "MD5Sum:\n" + "\n".join(md5_lines) + "\n"
        "SHA1:\n" + "\n".join(sha1_lines) + "\n"
    )
    with open(os.path.join(repo_dir, "Release"), "w") as f:
        f.write(release)

    print(f"[ok] {len(debs)} deb(s) -> Packages / Packages.gz / Packages.bz2 / Release")


if __name__ == "__main__":
    main()

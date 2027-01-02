#!/usr/bin/env python3
"""更新个人源站点上的 version.json 与 repo/changelog.json。

    ./scripts/update_version_json.py <站点根目录> --version 1.2.0-36 [--notes "..."]

version 形如 1.2.0-36，build 号按 App 里的换算规则计算：major*100000 + minor*1000 + patch*100 + 序号。
更新内容优先取仓库根的 release-notes.json，没有该版本时用 --notes，再没有就留空。
两个文件都保留历史版本，只把新版本插到最前面。
"""

import argparse
import datetime
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def build_number(version):
    if "-" not in version:
        sys.exit("版本号缺 -序号: " + version)
    head, seq = version.rsplit("-", 1)
    parts = (head.split(".") + ["0", "0", "0"])[:3]
    try:
        major, minor, patch = (int(p) for p in parts)
        n = int(seq)
    except ValueError:
        sys.exit("版本号格式不对: " + version)
    return major * 100000 + minor * 1000 + patch * 100 + n


def load_json(path, default):
    if not os.path.exists(path):
        return default
    with open(path, "r", encoding="utf-8") as f:
        try:
            return json.load(f)
        except json.JSONDecodeError:
            return default


def notes_for(version):
    path = os.path.join(ROOT, "release-notes.json")
    data = load_json(path, {})
    if isinstance(data, dict):
        v = data.get(version)
        if isinstance(v, str):
            return v
    return ""


def save(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("site_root")
    ap.add_argument("--version", required=True)
    ap.add_argument("--notes", default="")
    ap.add_argument("--package", default="com.lgyz.mtfile")
    args = ap.parse_args()

    version = args.version.strip()
    build = build_number(version)
    notes = args.notes or notes_for(version)
    date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")

    vpath = os.path.join(args.site_root, "version.json")
    data = load_json(vpath, {})
    versions = [v for v in data.get("versions", []) if isinstance(v, dict)]

    entry = {"build": build, "version": version, "date": date, "notes": notes}
    versions = [v for v in versions if str(v.get("version")) != version]
    versions.insert(0, entry)
    versions.sort(key=lambda v: int(v.get("build") or 0), reverse=True)

    data["latest"] = build
    data["latestVersion"] = version
    data.setdefault("package", args.package)
    data["versions"] = versions
    save(vpath, data)
    print("==> version.json: %s (build %d)" % (version, build))

    # App 的「更新内容」优先读 repo/changelog.json，格式与 version.json 一致
    cpath = os.path.join(args.site_root, "repo", "changelog.json")
    changelog = load_json(cpath, {})
    changelog["latest"] = build
    changelog["latestVersion"] = version
    changelog["versions"] = versions
    save(cpath, changelog)
    print("==> repo/changelog.json: %d 条记录" % len(versions))


if __name__ == "__main__":
    main()
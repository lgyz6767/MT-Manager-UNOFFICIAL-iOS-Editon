#!/usr/bin/env python3
"""生成 AndroidBack 设置图标：绿色安卓机器人（Material 风格 #3DDC84）"""
from PIL import Image, ImageDraw
import os

GREEN = (61, 220, 132, 255)      # Android green
DARK  = (26, 26, 26, 255)        # eyes/mouth

def draw_robot(size, path):
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    u = size / 120.0
    # 天线
    d.rounded_rectangle([48*u, 18*u, 54*u, 34*u], radius=3*u, fill=GREEN)
    d.rounded_rectangle([66*u, 18*u, 72*u, 34*u], radius=3*u, fill=GREEN)
    # 头（半圆 + 圆角底）
    d.pieslice([30*u, 26*u, 90*u, 66*u], 180, 360, fill=GREEN)
    d.rounded_rectangle([30*u, 42*u, 90*u, 62*u], radius=10*u, fill=GREEN)
    # 眼睛
    d.ellipse([44*u, 42*u, 52*u, 50*u], fill=DARK)
    d.ellipse([68*u, 42*u, 76*u, 50*u], fill=DARK)
    # 身体
    d.rounded_rectangle([34*u, 66*u, 86*u, 104*u], radius=8*u, fill=GREEN)
    # 手臂
    d.rounded_rectangle([22*u, 70*u, 32*u, 96*u], radius=5*u, fill=GREEN)
    d.rounded_rectangle([88*u, 70*u, 98*u, 96*u], radius=5*u, fill=GREEN)
    # 腿
    d.rounded_rectangle([42*u, 104*u, 54*u, 116*u], radius=5*u, fill=GREEN)
    d.rounded_rectangle([66*u, 104*u, 78*u, 116*u], radius=5*u, fill=GREEN)
    im.save(path, "PNG")
    print("saved", path)

out = "/home/user/Doubao/chats/38449083589643010/AndroidBack/AndroidBackPrefs/Resources"
draw_robot(60, os.path.join(out, "icon.png"))
draw_robot(120, os.path.join(out, "icon@2x.png"))

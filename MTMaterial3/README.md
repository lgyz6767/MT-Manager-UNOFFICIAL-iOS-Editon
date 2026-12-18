# MTMaterial3

把 UISwitch / UISlider / UIAlertController / 分享式菜单换成安卓 Material 3 外观的全局越狱插件。

- 波纹：按压点起涟漪 + 12% state layer（Material 官方参数）
- 开关：自绘 M3 轨道/滑钮，隐藏原生 UISwitch 子视图（兼容开关美化类插件）
- 弹窗：直角贴边卡片、横排右对齐按钮、filled 输入框、长列表内部滚动
- 配置域：`com.lgyz.mtm3`，键 `enabled`（默认开启）

编译：

```bash
export THEOS=/path/to/theos
make package FINALPACKAGE=1
```

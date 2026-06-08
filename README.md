# MottoPing

MottoPing 是一个 macOS 菜单栏应用，会按设定间隔在主屏幕右上角静默显示用户自定义格言。

## 构建

```bash
./scripts/build_app.sh
```

构建产物位于：

```text
.build/MottoPing.app
```

## 运行

```bash
open .build/MottoPing.app
```

首次运行时如果没有格言，会自动打开设置窗口。也可以点击菜单栏图标，或按 `Option + M` 打开设置。

## 已实现功能

- 菜单栏常驻入口。
- 添加、编辑、删除格言。
- 启用或临时禁用单条格言。
- 设置某条格言持续显示，取消后恢复随机不重复轮播。
- 导入和导出格言列表，支持 JSON 和纯文本。
- 开启或关闭提醒。
- 修改提醒间隔和弹窗显示时长。
- 弹窗固定显示在主屏幕右上角，静默显示，可自动消失或手动关闭。
- 本地保存格言和设置。
- 支持登录后自动启动开关。
- 支持 `Option + M` 全局快捷键打开设置。

## 本地数据

用户数据保存在：

```text
~/Library/Application Support/MottoPing/data.json
```

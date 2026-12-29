# MottoPing Apple 平台工程

本目录包含 iPhone App、Widget Extension、支持局域网手动同步的 Mac App 与 XcodeGen 工程描述。

## 环境要求

- 完整版 Xcode（不是仅 Command Line Tools）
- XcodeGen
- Apple Developer Program 团队
- 已创建的 App Group：`group.com.mottoping.shared`

## 生成工程

```bash
cd Mobile
xcodegen generate
open MottoPingMobile.xcodeproj
```

在 Xcode 中为 `MottoPingiOS`、`MottoPingWidgets` 与 `MottoPingMac` 选择同一个开发团队，并确认 iOS App 与组件 Target 使用相同的 App Group。局域网同步不需要服务器或 CloudKit，但首次使用会请求“本地网络”权限。

## 当前结构

- `App/`：iPhone App、SwiftData、今日页、格言库、提醒计划和通知设置。
- `Shared/`：App 与 Widget 共享的快照和“下一句” App Intent。
- `Widgets/`：主屏幕大号组件和锁屏矩形组件。
- `Mac/`：Mac 与 iPhone 的加密局域网手动同步。
- `Config/`：Info.plist 与 entitlements。
- `../Sources/MottoPingCore/`：可由 Mac/iPhone 共用的选择与提醒排程算法。

## 已知平台约束

- 本地通知采用有限滚动排程；长期高频且每次换内容无法只靠一个重复通知实现。
- WidgetKit 的刷新时间由系统决定；“下一句”交互会主动请求刷新。
- 锁屏和顶部横幅开关只能在系统通知设置中修改，App 仅展示状态并深链到设置页。
- 主屏幕大号组件使用壁纸截图裁切实现伪透明；更换壁纸或移动组件后需要重新校准。
- Mac 与 iPhone 同时打开 App、连接同一局域网后，由用户选择设备并发起双向同步。

import AppIntents
import WidgetKit

struct NextMottoIntent: AppIntent {
    static var title: LocalizedStringResource = "下一句"
    static var description = IntentDescription("在 MottoPing 小组件中显示下一条格言。")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        WidgetSnapshotStore.advance()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct PreviousMottoIntent: AppIntent {
    static var title: LocalizedStringResource = "上一句"
    static var description = IntentDescription("在 MottoPing 小组件中返回上一条看过的格言。")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        WidgetSnapshotStore.retreat()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct PreviousTextPageIntent: AppIntent {
    static var title: LocalizedStringResource = "上一页"
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        WidgetSnapshotStore.changeTextPage(by: -1)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct NextTextPageIntent: AppIntent {
    static var title: LocalizedStringResource = "下一页"
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        WidgetSnapshotStore.changeTextPage(by: 1)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

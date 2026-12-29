import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct MottoWidgetEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot
}

struct MottoTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> MottoWidgetEntry {
        MottoWidgetEntry(date: Date(), snapshot: WidgetSnapshot(
            mottos: [WidgetMotto(id: UUID(), text: "先完成，再完美。", createdAt: Date())],
            currentMottoID: nil,
            selectionMode: "randomCycle",
            pinnedMottoID: nil,
            shownMottoIDs: [],
            updatedAt: Date()
        ))
    }

    func getSnapshot(in context: Context, completion: @escaping (MottoWidgetEntry) -> Void) {
        completion(MottoWidgetEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MottoWidgetEntry>) -> Void) {
        let snapshot = WidgetSnapshotStore.load()
        let entry = MottoWidgetEntry(date: Date(), snapshot: snapshot)
        let nextRefresh = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date().addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

struct MottoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MottoWidgetEntry

    var body: some View {
        switch family {
        case .systemLarge:
            largeView
        case .accessoryRectangular:
            lockScreenView
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var largeView: some View {
        if let motto = entry.snapshot.currentMotto {
            let pages = WidgetTextPaginator.pages(for: motto.text)
            let pageIndex = min(max(entry.snapshot.currentTextPage ?? 0, 0), pages.count - 1)
            let visibleText = pages[pageIndex]
            VStack(spacing: 12) {
                Link(destination: URL(string: "mottoping://motto/\(motto.id.uuidString)")!) {
                    Text(visibleText)
                        .font(.system(size: pages.count > 1 ? 20 : fontSize(for: visibleText.count), weight: .medium, design: .rounded))
                        .foregroundStyle(.white)
                        .lineSpacing(pages.count > 1 ? 4 : lineSpacing(for: visibleText.count))
                        .lineLimit(pages.count > 1 ? 11 : lineLimit(for: visibleText.count))
                        .minimumScaleFactor(0.72)
                        .allowsTightening(true)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .shadow(color: .black.opacity(0.24), radius: 1.5, y: 1)
                }
                Rectangle()
                    .fill(.white.opacity(0.18))
                    .frame(height: 0.5)
                HStack {
                    if entry.snapshot.selectionMode != "pinned" {
                        Button(intent: PreviousMottoIntent()) {
                            Text("上一句")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(entry.snapshot.canGoBack ? 0.86 : 0.42))
                        }
                        .buttonStyle(.plain)
                        .disabled(!entry.snapshot.canGoBack)
                        Spacer()
                        if pages.count > 1 {
                            Button(intent: PreviousTextPageIntent()) {
                                Text("上一页")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.white.opacity(pageIndex > 0 ? 0.82 : 0.38))
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Text("\(pageIndex + 1)/\(pages.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.66))
                            Spacer()
                            Button(intent: NextTextPageIntent()) {
                                Text("下一页")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.white.opacity(pageIndex + 1 < pages.count ? 0.82 : 0.38))
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        Button(intent: NextMottoIntent()) {
                            Text("下一句")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.86))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .widgetAccentable()
        } else {
            Link(destination: URL(string: "mottoping://library")!) {
                Text("打开 MottoPing 添加第一条格言")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            }
        }
    }

    @ViewBuilder
    private var lockScreenView: some View {
        if let motto = entry.snapshot.currentMotto {
            Link(destination: URL(string: "mottoping://motto/\(motto.id.uuidString)")!) {
                Text(motto.text)
                    .font(.headline)
                    .lineLimit(3)
                    .minimumScaleFactor(0.85)
            }
        } else {
            Text("添加第一条格言").font(.headline)
        }
    }

    private func fontSize(for count: Int) -> CGFloat {
        switch count {
        case 0...40: 30
        case 41...80: 24
        case 81...120: 20
        case 121...220: 17
        default: 15
        }
    }

    private func lineSpacing(for count: Int) -> CGFloat { count > 120 ? 2 : count > 80 ? 4 : 7 }
    private func lineLimit(for count: Int) -> Int { count > 220 ? 15 : count > 120 ? 13 : 11 }
}

private struct LargeWidgetBackground: View {
    private let image: UIImage? = WidgetBackgroundStore.loadData().flatMap(UIImage.init(data:))

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [.black.opacity(0.52), .black.opacity(0.28)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .clipped()
    }
}

struct MottoPingLargeWidget: Widget {
    let kind = "MottoPingLargeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MottoTimelineProvider()) { entry in
            MottoWidgetView(entry: entry)
                .containerBackground(for: .widget) { LargeWidgetBackground() }
        }
        .configurationDisplayName("今日格言 · 大号")
        .description("用壁纸裁切图实现低调的伪透明大号组件。")
        .supportedFamilies([.systemLarge])
        .containerBackgroundRemovable(false)
        .contentMarginsDisabled()
    }
}

struct MottoPingLockScreenWidget: Widget {
    let kind = "MottoPingLockScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MottoTimelineProvider()) { entry in
            MottoWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("锁屏格言")
        .description("在锁屏上显示自己的格言。")
        .supportedFamilies([.accessoryRectangular])
        .containerBackgroundRemovable(true)
        .contentMarginsDisabled()
    }
}

@main
struct MottoPingWidgetBundle: WidgetBundle {
    var body: some Widget {
        MottoPingLargeWidget()
        MottoPingLockScreenWidget()
    }
}

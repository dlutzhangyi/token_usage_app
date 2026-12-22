import WidgetKit
import SwiftUI

@main
struct DeepSeekUsageWidgetBundle: WidgetBundle {
    var body: some Widget {
        DeepSeekUsageWidget()
    }
}

struct DeepSeekEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    let isPlaceholder: Bool
}

struct DeepSeekProvider: TimelineProvider {
    func placeholder(in context: Context) -> DeepSeekEntry {
        DeepSeekEntry(date: Date(), snapshot: .sample, isPlaceholder: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (DeepSeekEntry) -> Void) {
        if context.isPreview || context.family == .accessoryRectangular {
            completion(DeepSeekEntry(date: Date(), snapshot: SharedStore.loadWidgetSnapshot() ?? .sample, isPlaceholder: context.isPreview))
        } else {
            completion(DeepSeekEntry(date: Date(), snapshot: SharedStore.loadWidgetSnapshot(), isPlaceholder: false))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DeepSeekEntry>) -> Void) {
        let now = Date()
        let entry = DeepSeekEntry(date: now, snapshot: SharedStore.loadWidgetSnapshot(), isPlaceholder: false)
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct DeepSeekUsageWidget: Widget {
    let kind = "DeepSeekUsageWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DeepSeekProvider()) { entry in
            DeepSeekWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("DeepSeek 用量")
        .description("查看 DeepSeek 余额、今日消费和本月 Token 用量。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

// MARK: - Entry view

struct DeepSeekWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DeepSeekEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallView
            case .accessoryRectangular:
                accessoryView
            default:
                mediumView
            }
        }
        .widgetURL(URL(string: "deepseekusage://overview"))
    }

    private var snapshot: WidgetSnapshot? { entry.snapshot }

    private var brand: some View {
        HStack(spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(red: 77 / 255, green: 107 / 255, blue: 254 / 255))
                    .frame(width: 17, height: 17)
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
            }
            Text("DeepSeek")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var updatedText: String {
        guard let date = snapshot?.updatedAt else { return "打开 App 刷新" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return "\(formatter.string(from: date)) 更新"
    }

    // MARK: Medium

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                brand
                Spacer()
                Text(updatedText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }

            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(balanceText)
                        .font(.system(size: 30, weight: .bold))
                        .tracking(-0.6)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(snapshot == nil ? "请打开 DeepSeek 用量 App 获取数据" : "今日 \(Format.currency(snapshot?.todayCost ?? 0)) · 本月 \(Format.compactTokens(snapshot?.monthTokens ?? 0))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                barsView(height: 36)
                    .frame(width: 100)
            }
            .padding(.top, 8)

            Spacer(minLength: 0)

            if let snapshot, snapshot.balance != nil {
                Text("总余额 · 充值 \(Format.currency(snapshot.toppedUp ?? 0)) · 赠送 \(Format.currency(snapshot.granted ?? 0))")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .monospacedDigit()
            } else {
                Text("数据仅保存在本机 · 直连 DeepSeek")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .containerBackground(for: .widget) {
            Color(.systemBackground)
        }
    }

    // MARK: Small

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
            Spacer(minLength: 0)
            Text(balanceText)
                .font(.system(size: 24, weight: .bold))
                .tracking(-0.5)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            Text(snapshot == nil ? "打开 App 刷新" : "今日 \(Format.currency(snapshot?.todayCost ?? 0))")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.top, 3)
                .lineLimit(1)
            barsView(height: 24)
                .padding(.top, 8)
        }
        .padding(14)
        .containerBackground(for: .widget) {
            Color(.systemBackground)
        }
    }

    // MARK: Lock screen

    private var accessoryView: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("DEEPSEEK 余额")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .widgetAccentable()
            Text(balanceText)
                .font(.system(size: 19, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(snapshot == nil ? "打开 App 刷新" : "今日 \(Format.currency(snapshot?.todayCost ?? 0)) · 本月 \(Format.compactTokens(snapshot?.monthTokens ?? 0))")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
            Color.clear
        }
    }

    // MARK: Helpers

    private var balanceText: String {
        guard let balance = snapshot?.balance else { return "¥ —" }
        return Format.currency(balance)
    }

    @ViewBuilder
    private func barsView(height: CGFloat) -> some View {
        let bars = snapshot?.bars ?? []
        if bars.isEmpty {
            EmptyView()
        } else {
            let maxValue = max(bars.max() ?? 0, 1)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(bars.enumerated()), id: \.offset) { index, value in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(index == bars.count - 1 ? Color(red: 77 / 255, green: 107 / 255, blue: 254 / 255) : Color(red: 77 / 255, green: 107 / 255, blue: 254 / 255).opacity(0.22))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(3, height * CGFloat(max(0, value / maxValue))))
                }
            }
            .frame(height: height, alignment: .bottom)
        }
    }
}

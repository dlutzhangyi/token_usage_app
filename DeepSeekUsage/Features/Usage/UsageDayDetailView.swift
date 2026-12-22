import SwiftUI

struct DayDetailSelection: Identifiable {
    let day: DailyUsage
    /// Daily-bucket rows from the list query, used for model/key breakdowns
    /// even when hourly buckets are not available for the date.
    let buckets: [UsageBucket]
    var id: Date { day.date }
}

@MainActor
struct UsageDayDetailView: View {
    let selection: DayDetailSelection
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var day: DailyUsage { selection.day }

    private var dayKey: String {
        DateKeyGenerator.calendarKey(for: day.date, timeZone: .current).key
    }

    private var fallbackBuckets: [UsageBucket] {
        selection.buckets.filter { $0.dateKey == dayKey }
    }

    private var useHourly: Bool {
        model.dayDetailKey == dayKey && !model.dayDetailBuckets.isEmpty
    }

    private var activeBuckets: [UsageBucket] {
        useHourly ? model.dayDetailBuckets : fallbackBuckets
    }

    private var hourlyRows: [HourlyRow] {
        guard useHourly else { return [] }
        var map: [Int: HourlyRow] = [:]
        for bucket in activeBuckets {
            var row = map[bucket.hour] ?? HourlyRow(hour: bucket.hour)
            row.cacheHitTokens += bucket.cacheHitTokens
            row.cacheMissTokens += bucket.cacheMissTokens
            row.outputTokens += bucket.outputTokens
            row.requests += bucket.requests
            row.cost += bucket.cost
            map[bucket.hour] = row
        }
        return map.values
            .filter { $0.totalTokens > 0 || $0.requests > 0 || $0.cost > 0 }
            .sorted { $0.hour > $1.hour }
    }

    private var dayStats: UsageStats {
        let dayStart = Calendar.current.startOfDay(for: day.date)
        return UsageStats.aggregate(
            buckets: activeBuckets,
            start: dayStart,
            end: dayStart.addingTimeInterval(86_399),
            timeZone: .current
        )
    }

    private var modelGroups: [UsageGroup] { dayStats.models }
    private var keyGroups: [UsageGroup] { dayStats.keys }

    private var daysAgo: Int {
        let calendar = Calendar.current
        return calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: day.date),
            to: calendar.startOfDay(for: Date())
        ).day ?? 0
    }

    private var detailError: String? {
        model.dayDetailKey == dayKey ? model.dayDetailError : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    summaryCard
                    hourlySection

                    if !modelGroups.isEmpty {
                        SectionLabel("按模型")
                            .padding(.top, 6)
                        Card {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(modelGroups) { group in
                                    groupRow(group)
                                }
                            }
                        }
                    }

                    if !keyGroups.isEmpty {
                        SectionLabel("按 API Key")
                            .padding(.top, 6)
                        Card {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(keyGroups) { group in
                                    groupRow(group)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .pageBackground()
            .navigationTitle("\(Format.shortDate(day.date)) 明细")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task(id: dayKey) {
                await model.loadHourlyDetail(for: day)
            }
        }
    }

    // MARK: - Sections

    private var hourlySection: some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionLabel("分时明细")

            if model.dayDetailKey != dayKey || model.dayDetailLoading {
                Card {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在加载分时数据…")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
            } else if let detailError {
                ErrorBanner(message: "分时数据加载失败：\(detailError)")
            } else if useHourly && !hourlyRows.isEmpty {
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(hourlyRows.enumerated()), id: \.element.id) { index, row in
                            hourRow(row)
                            if index < hourlyRows.count - 1 {
                                Divider().padding(.leading, 14)
                            }
                        }
                    }
                }
            } else {
                Card {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "clock")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 1)
                        Text(hourlyHint)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private var hourlyHint: String {
        if daysAgo > 1 || model.dayDetailUnavailable {
            return "平台仅保留最近两天的分时数据，历史日期展示当日汇总以及按模型、按 API Key 的明细。"
        }
        return "当天暂无分时用量数据。"
    }

    private var summaryCard: some View {
        Card(padding: 14) {
            HStack(spacing: 0) {
                summaryColumn("总 Token", Format.compactTokens(day.totalTokens))
                divider
                summaryColumn("费用", Format.currency(day.cost))
                divider
                summaryColumn("请求", Format.integer(day.requests))
            }
        }
    }

    private func summaryColumn(_ label: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color(.separator).opacity(0.35))
            .frame(width: 0.5, height: 28)
    }

    private func hourRow(_ row: HourlyRow) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(Format.hourLabel(row.hour))
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text("输入 \(Format.compactTokens(row.cacheHitTokens + row.cacheMissTokens)) · 输出 \(Format.compactTokens(row.outputTokens))")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text("\(Format.integer(row.requests)) 次请求")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 4)
            Text(Format.currency(row.cost, digits: row.cost > 0 && row.cost < 0.01 ? 4 : 2))
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func groupRow(_ group: UsageGroup) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(group.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(Format.currency(group.cost))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
            }
            HStack {
                Text("Token \(Format.compactTokens(group.tokens))")
                Text("·")
                Text("\(Format.integer(group.requests)) 次请求")
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
    }
}

private struct HourlyRow: Identifiable {
    let hour: Int
    var cacheHitTokens: Int = 0
    var cacheMissTokens: Int = 0
    var outputTokens: Int = 0
    var requests: Int = 0
    var cost: Double = 0

    var id: Int { hour }
    var totalTokens: Int { cacheHitTokens + cacheMissTokens + outputTokens }
}

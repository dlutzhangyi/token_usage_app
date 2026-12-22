import SwiftUI

struct DayDetailSelection: Identifiable {
    let day: DailyUsage
    let buckets: [UsageBucket]
    var id: Date { day.date }
}

struct UsageDayDetailView: View {
    let selection: DayDetailSelection
    @Environment(\.dismiss) private var dismiss

    private var day: DailyUsage { selection.day }

    private var dayKey: String {
        DateKeyGenerator.calendarKey(for: day.date, timeZone: .current).key
    }

    private var dayBuckets: [UsageBucket] {
        selection.buckets.filter { $0.dateKey == dayKey }
    }

    private var hourlyRows: [HourlyRow] {
        var map: [Int: HourlyRow] = [:]
        for bucket in dayBuckets {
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

    private var modelGroups: [UsageGroup] {
        dayStats.models
    }

    private var keyGroups: [UsageGroup] {
        dayStats.keys
    }

    private var dayStats: UsageStats {
        let dayStart = Calendar.current.startOfDay(for: day.date)
        return UsageStats.aggregate(
            buckets: dayBuckets,
            start: dayStart,
            end: dayStart.addingTimeInterval(86_399),
            timeZone: .current
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    summaryCard

                    if hourlyRows.isEmpty {
                        EmptyStateView(icon: "clock", title: "当天没有分时用量数据")
                            .background(Color.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    } else {
                        SectionLabel("分时明细")
                            .padding(.top, 6)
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
                    }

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
        }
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

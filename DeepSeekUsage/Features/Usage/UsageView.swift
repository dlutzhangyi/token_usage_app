import SwiftUI

@MainActor
struct UsageView: View {
    enum RangeTab: Hashable {
        case d7, d14, d30, month
    }

    enum GroupBy: Hashable {
        case model, key
    }

    @Environment(AppModel.self) private var model

    @State private var rangeTab: RangeTab = .d30
    @State private var selection: UsageSelection = .lastDays(30)
    @State private var selectedMonth: Date = Date()
    @State private var groupBy: GroupBy = .model
    @State private var selectedDate: Date?
    @State private var detailSelection: DayDetailSelection?

    private var stats: UsageStats? { model.usageStats[selection.cacheKey] }
    private var isLoading: Bool { model.usageLoading.contains(selection.cacheKey) }
    private var errorText: String? { model.usageErrors[selection.cacheKey] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                PageHeader("用量") {
                    if isLoading && stats != nil {
                        ProgressView().frame(width: 34, height: 34)
                    } else {
                        CircleIconButton(systemName: "arrow.clockwise") {
                            Task { await model.loadUsage(selection, force: true) }
                        }
                    }
                }
                .padding(.bottom, 2)

                SegmentedTabs(items: [
                    SegmentItem(title: "7天", value: RangeTab.d7),
                    SegmentItem(title: "14天", value: RangeTab.d14),
                    SegmentItem(title: "30天", value: RangeTab.d30),
                    SegmentItem(title: "按月", value: RangeTab.month)
                ], selection: $rangeTab)

                if rangeTab == .month {
                    monthPicker
                }

                if let errorText {
                    ErrorBanner(message: errorText) {
                        Task { await model.loadUsage(selection, force: true) }
                    }
                }

                if let stats {
                    summaryCard(stats)
                    tokenChartCard(stats)
                    feeChartCard(stats)

                    SegmentedTabs(items: [
                        SegmentItem(title: "按模型", value: GroupBy.model),
                        SegmentItem(title: "按 API Key", value: GroupBy.key)
                    ], selection: $groupBy)
                    .padding(.top, 2)

                    groupCard(stats)

                    if let day = selectedDaily(stats) {
                        detailHintCard(day)
                    }
                } else if errorText == nil {
                    LoadingCard("正在加载用量数据…")
                        .padding(.top, 4)
                    placeholderCards
                } else {
                    EmptyStateView(
                        icon: "chart.bar.xaxis",
                        title: "暂时无法获取用量",
                        subtitle: "下拉或点击重试"
                    )
                    .background(Color.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .pageBackground()
        .refreshable {
            await model.loadUsage(selection, force: true)
        }
        .task(id: selection.cacheKey) {
            if selectedDate == nil {
                selectedDate = model.usageStats[selection.cacheKey]?.daily.last?.date
            }
            await model.loadUsage(selection)
            if selectedDate == nil {
                selectedDate = model.usageStats[selection.cacheKey]?.daily.last?.date
            }
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "detail"), detailSelection == nil,
               let stats = model.usageStats[selection.cacheKey], let day = stats.daily.last {
                detailSelection = DayDetailSelection(day: day, buckets: stats.buckets)
            }
            #endif
        }
        .onChange(of: rangeTab) { _, newValue in
            selectedDate = nil
            switch newValue {
            case .d7: selection = .lastDays(7)
            case .d14: selection = .lastDays(14)
            case .d30: selection = .lastDays(30)
            case .month: selection = monthSelection(for: selectedMonth)
            }
        }
        .sheet(item: $detailSelection) { item in
            UsageDayDetailView(selection: item)
        }
    }

    // MARK: - Month picker

    private var monthOptions: [Date] {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month], from: Date())
        guard let currentMonth = calendar.date(from: components) else { return [] }
        return (0..<12).compactMap { calendar.date(byAdding: .month, value: -$0, to: currentMonth) }
    }

    private var monthPicker: some View {
        HStack {
            Text("选择月份")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Spacer()
            Menu {
                ForEach(monthOptions, id: \.self) { month in
                    Button {
                        selectedMonth = month
                        selectedDate = nil
                        selection = monthSelection(for: month)
                    } label: {
                        Text(Format.monthTitle(month))
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(Format.monthTitle(selectedMonth))
                        .font(.system(size: 13.5, weight: .semibold))
                        .monospacedDigit()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(Color.brandBlue)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.brandBlueSoft)
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 4)
    }

    private func monthSelection(for date: Date) -> UsageSelection {
        let components = Calendar.current.dateComponents([.year, .month], from: date)
        return .month(year: components.year ?? 2026, month: components.month ?? 1)
    }

    // MARK: - Cards

    private func summaryCard(_ stats: UsageStats) -> some View {
        Card(padding: 14) {
            HStack(spacing: 0) {
                summaryColumn(label: "总 Token", value: Format.compactTokens(stats.totals.tokens))
                summaryDivider
                summaryColumn(label: "费用", value: Format.currency(stats.totals.cost))
                summaryDivider
                summaryColumn(label: "请求", value: Format.integer(stats.totals.requests))
            }
        }
    }

    private func summaryColumn(label: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 19, weight: .bold))
                .tracking(-0.3)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private var summaryDivider: some View {
        Rectangle()
            .fill(Color(.separator).opacity(0.35))
            .frame(width: 0.5, height: 30)
    }

    private func tokenChartCard(_ stats: UsageStats) -> some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("每日 Token")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text(Format.rangeLabel(stats.daily))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                if stats.totals.tokens == 0 {
                    Text("所选时间范围内暂无用量")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 34)
                } else {
                    TokenStackedChart(daily: stats.daily, selectedDate: selectedDate) { day in
                        selectedDate = day.date
                    }
                    .padding(.top, 14)

                    HStack(spacing: 14) {
                        legendItem("缓存命中", color: .brandBlue)
                        legendItem("缓存未命中", color: .chartLightBlue)
                        legendItem("输出", color: .chartCyan)
                    }
                    .padding(.top, 10)
                }
            }
        }
    }

    private func legendItem(_ title: String, color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color)
                .frame(width: 8, height: 8)
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func feeChartCard(_ stats: UsageStats) -> some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("每日费用")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    if let selected = selectedDaily(stats) {
                        Text("\(Format.shortDate(selected.date)) \(Format.currency(selected.cost))")
                            .font(.system(size: 12.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.brandBlue)
                    } else {
                        Text("合计 \(Format.currency(stats.totals.cost))")
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                FeeBarsChart(daily: stats.daily, selectedDate: selectedDate) { day in
                    selectedDate = day.date
                }
                .padding(.top, 12)
            }
        }
    }

    private func groupCard(_ stats: UsageStats) -> some View {
        let groups = groupBy == .model ? stats.models : stats.keys
        return Card {
            if groups.isEmpty {
                Text("暂无分组数据")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            } else {
                VStack(alignment: .leading, spacing: 13) {
                    ForEach(Array(groups.prefix(8).enumerated()), id: \.element.id) { index, group in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(group.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text("\(Format.percent(group.share)) · \(Format.currency(group.cost))")
                                    .font(.system(size: 12))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.brandBlue.opacity(0.10))
                                    Capsule()
                                        .fill(index == 0 ? Color.brandBlue : Color.brandBlue.opacity(0.55))
                                        .frame(width: max(group.share > 0 ? 6 : 0, geo.size.width * CGFloat(min(max(group.share, 0), 1))))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                }
            }
        }
    }

    private func detailHintCard(_ day: DailyUsage) -> some View {
        Button {
            openDetail(day)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Format.shortDate(day.date)) 用量明细")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("Token \(Format.compactTokens(day.totalTokens)) · 请求 \(Format.integer(day.requests))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                Text("查看 ›")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.brandBlue)
            }
            .padding(14)
            .background(Color.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func selectedDaily(_ stats: UsageStats) -> DailyUsage? {
        if let selectedDate {
            return stats.daily.first { Calendar.current.isDate($0.date, inSameDayAs: selectedDate) }
        }
        return stats.daily.last
    }

    private func openDetail(_ day: DailyUsage) {
        guard let stats else { return }
        detailSelection = DayDetailSelection(day: day, buckets: stats.buckets)
    }

    private var placeholderCards: some View {
        VStack(spacing: 10) {
            Card(padding: 14) { Color.clear.frame(height: 30) }
            Card(padding: 16) { Color.clear.frame(height: 130) }
            Card(padding: 16) { Color.clear.frame(height: 56) }
        }
        .opacity(0.55)
    }
}

// MARK: - Token stacked chart

struct TokenStackedChart: View {
    let daily: [DailyUsage]
    let selectedDate: Date?
    let onSelect: (DailyUsage) -> Void

    var body: some View {
        let maxTokens = max(daily.map(\.totalTokens).max() ?? 0, 1)
        let count = daily.count
        let spacing: CGFloat = count > 16 ? 4 : (count > 10 ? 7 : 11)

        VStack(spacing: 0) {
            ZStack {
                VStack(spacing: 0) {
                    Rectangle().fill(Color(.separator).opacity(0.35)).frame(height: 0.5)
                    Spacer()
                    Rectangle().fill(Color(.separator).opacity(0.25)).frame(height: 0.5)
                    Spacer()
                    Rectangle().fill(Color(.separator).opacity(0.35)).frame(height: 0.5)
                }

                HStack(alignment: .bottom, spacing: spacing) {
                    ForEach(daily) { day in
                        Button {
                            onSelect(day)
                        } label: {
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                StackedBar(day: day, maxTokens: maxTokens)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 106)

            GeometryReader { geo in
                let width = geo.size.width
                let columnWidth = width / CGFloat(max(count, 1))
                ZStack(alignment: .topLeading) {
                    ForEach(Array(daily.enumerated()), id: \.element.id) { index, day in
                        let selected = isSelected(day)
                        let shouldShow = count <= 10 || selected || index == 0 || index == count - 1 || index % 5 == 0
                        if shouldShow {
                            Text("\(Calendar.current.component(.day, from: day.date))")
                                .font(.system(size: 10.5, weight: selected ? .bold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(selected ? Color.brandBlue : Color.secondary)
                                .lineLimit(1)
                                .fixedSize()
                                .position(x: columnWidth * (CGFloat(index) + 0.5), y: 8)
                        }
                    }
                }
            }
            .frame(height: 18)
            .padding(.top, 5)
        }
    }

    private func isSelected(_ day: DailyUsage) -> Bool {
        guard let selectedDate else { return false }
        return Calendar.current.isDate(day.date, inSameDayAs: selectedDate)
    }
}

struct StackedBar: View {
    let day: DailyUsage
    let maxTokens: Int

    var body: some View {
        let total = day.totalTokens
        let height = maxTokens > 0 ? 100 * CGFloat(total) / CGFloat(maxTokens) : 0
        VStack(spacing: 0) {
            if total > 0 {
                segment(tokens: day.outputTokens, total: total, height: height, color: .chartCyan)
                segment(tokens: day.cacheMissTokens, total: total, height: height, color: .chartLightBlue)
                segment(tokens: day.cacheHitTokens, total: total, height: height, color: .brandBlue)
            } else {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.secondary.opacity(0.18))
                    .frame(height: 3)
            }
        }
        .frame(maxWidth: 26)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: 5, style: .continuous))
    }

    @ViewBuilder
    private func segment(tokens: Int, total: Int, height: CGFloat, color: Color) -> some View {
        if tokens > 0 {
            Rectangle()
                .fill(color)
                .frame(height: max(1, height * CGFloat(tokens) / CGFloat(max(1, total))))
        }
    }
}

// MARK: - Fee bars chart

struct FeeBarsChart: View {
    let daily: [DailyUsage]
    let selectedDate: Date?
    let onSelect: (DailyUsage) -> Void

    var body: some View {
        let maxCost = max(daily.map(\.cost).max() ?? 0, 0.0001)
        let count = daily.count
        let spacing: CGFloat = count > 16 ? 4 : (count > 10 ? 7 : 11)

        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(daily) { day in
                let selected = isSelected(day)
                Button {
                    onSelect(day)
                } label: {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(selected ? Color.brandBlue : Color.brandBlue.opacity(0.22))
                            .frame(height: max(day.cost > 0 ? 3 : 0, 46 * CGFloat(day.cost / maxCost)))
                            .frame(maxWidth: 26)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 56)
    }

    private func isSelected(_ day: DailyUsage) -> Bool {
        guard let selectedDate else { return false }
        return Calendar.current.isDate(day.date, inSameDayAs: selectedDate)
    }
}

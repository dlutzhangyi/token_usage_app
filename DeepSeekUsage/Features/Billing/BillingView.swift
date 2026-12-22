import SwiftUI

@MainActor
struct BillingView: View {
    enum Filter: Hashable, CaseIterable {
        case all, recharge, gift

        var title: String {
            switch self {
            case .all: return "全部"
            case .recharge: return "充值"
            case .gift: return "赠送"
            }
        }
    }

    @Environment(AppModel.self) private var model
    @State private var filter: Filter = .all

    private var filteredRecords: [BillingRecord] {
        model.invoices.filter { record in
            switch filter {
            case .all: return true
            case .recharge: return record.kind == .recharge
            case .gift: return record.kind == .gift
            }
        }
    }

    private var groupedRecords: [(month: Date, records: [BillingRecord])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filteredRecords) { record -> Date in
            let components = calendar.dateComponents([.year, .month], from: record.date)
            return calendar.date(from: components) ?? calendar.startOfDay(for: record.date)
        }
        return grouped
            .map { (month: $0.key, records: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.month > $1.month }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                PageHeader("账单")
                    .padding(.bottom, 2)

                if let message = model.errorMessage {
                    ErrorBanner(message: message) {
                        Task { await model.refreshAll() }
                    }
                }

                summaryRow
                filterChips

                if model.invoices.isEmpty {
                    if model.summary == nil && model.errorMessage == nil {
                        LoadingCard("正在加载账单…")
                            .padding(.top, 4)
                    } else {
                        EmptyStateView(
                            icon: "doc.text",
                            title: "暂无账单记录",
                            subtitle: filter == .all ? "充值或赠送记录会显示在这里" : "当前筛选条件下没有记录"
                        )
                        .background(Color.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .padding(.top, 4)
                    }
                } else if groupedRecords.isEmpty {
                    EmptyStateView(icon: "doc.text", title: "没有符合条件的记录")
                        .background(Color.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .padding(.top, 4)
                } else {
                    ForEach(groupedRecords, id: \.month) { group in
                        VStack(alignment: .leading, spacing: 7) {
                            SectionLabel(Format.monthTitle(group.month))
                                .padding(.top, 6)
                            Card(padding: 0) {
                                VStack(spacing: 0) {
                                    ForEach(Array(group.records.enumerated()), id: \.element.id) { index, record in
                                        recordRow(record)
                                        if index < group.records.count - 1 {
                                            Divider().padding(.leading, 56)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .pageBackground()
        .refreshable {
            await model.refreshAll()
        }
    }

    private var summaryRow: some View {
        HStack(spacing: 12) {
            summaryCard(label: "本月支出", value: model.summary == nil ? "—" : Format.currency(model.monthCost))
            summaryCard(label: "本月充值", value: model.summary == nil ? "—" : Format.currency(model.monthRecharge))
        }
    }

    private func summaryCard(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 23, weight: .bold))
                .tracking(-0.4)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var filterChips: some View {
        HStack(spacing: 8) {
            ForEach(Filter.allCases, id: \.self) { item in
                let isOn = filter == item
                Button {
                    filter = item
                } label: {
                    Text(item.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isOn ? Color.pageBackground : Color.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(isOn ? Color.primary : Color.segmentedBackground)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.top, 4)
    }

    private func recordRow(_ record: BillingRecord) -> some View {
        let isRecharge = record.kind == .recharge
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(isRecharge ? Color.positiveGreen.opacity(0.14) : Color.warmOrange.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: isRecharge ? "arrow.down" : "star.fill")
                    .font(.system(size: isRecharge ? 14 : 12, weight: .bold))
                    .foregroundStyle(isRecharge ? Color.positiveGreen : Color.warmOrange)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(record.title)
                    .font(.system(size: 14.5, weight: .semibold))
                Text(record.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.signedCurrency(record.amount))
                    .font(.system(size: 15, weight: .bold))
                    .monospacedDigit()
                Text(Format.monthDayTime(record.date))
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

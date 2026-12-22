import SwiftUI

@MainActor
struct OverviewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                PageHeader("总览") {
                    if model.isLoadingOverview && model.summary != nil {
                        ProgressView()
                            .frame(width: 34, height: 34)
                    } else {
                        CircleIconButton(systemName: "arrow.clockwise") {
                            Task { await model.refreshAll() }
                        }
                    }
                }
                .padding(.bottom, 4)

                if let message = model.errorMessage {
                    ErrorBanner(message: message) {
                        Task { await model.refreshAll() }
                    }
                    .padding(.bottom, 4)
                }

                if let summary = model.summary {
                    balanceCard(summary)
                    metricRow
                    monthCard
                    sevenDayCostCard
                } else if model.errorMessage == nil {
                    LoadingCard()
                        .padding(.top, 6)
                    placeholderCards
                } else {
                    EmptyStateView(
                        icon: "wifi.exclamationmark",
                        title: "暂时无法获取数据",
                        subtitle: "请检查网络后重试"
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
            await model.refreshAll()
        }
    }

    // MARK: Balance hero

    private func balanceCard(_ summary: BalanceSummary) -> some View {
        ZStack(alignment: .leading) {
            LinearGradient(
                colors: [Color.brandBlue, Color.brandBlueMid, Color.brandBlueLight],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(Color.white.opacity(0.14))
                .frame(width: 190, height: 190)
                .offset(x: 235, y: -105)
            Circle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 120, height: 120)
                .offset(x: 255, y: 70)

            VStack(alignment: .leading, spacing: 0) {
                Text("总余额")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("¥")
                        .font(.system(size: 22, weight: .semibold))
                    Text(Format.amount(summary.total))
                        .font(.system(size: 40, weight: .bold))
                        .tracking(-0.8)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundStyle(.white)
                .padding(.top, 4)

                HStack(spacing: 8) {
                    heroChip("充值 \(Format.currency(summary.toppedUp))")
                    heroChip("赠送 \(Format.currency(summary.granted))")
                }
                .padding(.top, 10)

                HStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color(red: 125 / 255, green: 1, blue: 176 / 255))
                            .frame(width: 6, height: 6)
                            .overlay(
                                Circle()
                                    .stroke(Color(red: 125 / 255, green: 1, blue: 176 / 255).opacity(0.22), lineWidth: 3)
                            )
                        Text("账户可用")
                    }
                    Spacer()
                    if let updated = model.lastUpdated {
                        Text("\(Format.updatedTime(updated)) 更新")
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.82))
                .padding(.top, 14)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color.brandBlue.opacity(0.35), radius: 18, y: 10)
    }

    private func heroChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.18))
            .overlay(
                Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1)
            )
            .clipShape(Capsule())
    }

    // MARK: Today metrics

    private var metricRow: some View {
        HStack(spacing: 10) {
            metricCard(
                label: "今日消费",
                value: Format.currency(model.todayUsage?.cost ?? 0),
                sub: model.todayChangeText ?? "暂无对比",
                subHighlighted: model.todayChangeText != nil
            )
            metricCard(
                label: "今日 Token",
                value: Format.compactTokens(model.todayUsage?.totalTokens ?? 0),
                sub: "\(Format.integer(model.todayUsage?.requests ?? 0)) 次请求",
                subHighlighted: false
            )
        }
    }

    private func metricCard(label: String, value: String, sub: String, subHighlighted: Bool) -> some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(label)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 23, weight: .bold))
                    .tracking(-0.4)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 4)
                Text(sub)
                    .font(.system(size: 11.5, weight: subHighlighted ? .semibold : .regular))
                    .foregroundStyle(subHighlighted ? Color.alertOrange : Color.secondary.opacity(0.85))
                    .padding(.top, 4)
                    .lineLimit(1)
            }
        }
    }

    // MARK: Month card

    private var monthCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("本月用量")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button {
                        model.selectedTab = .usage
                    } label: {
                        Text("查看 ›")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.brandBlue)
                    }
                    .buttonStyle(.plain)
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Format.compactTokens(model.monthTokens))
                        .font(.system(size: 26, weight: .bold))
                        .tracking(-0.4)
                        .monospacedDigit()
                    Text("tokens")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 3)

                Text("费用 \(Text(Format.currency(model.monthCost)).fontWeight(.semibold).foregroundStyle(.primary))")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)

                MiniBarsView(values: model.lastFifteenDays.map { Double($0.totalTokens) }, height: 56, spacing: 5)
                    .padding(.top, 13)
            }
        }
    }

    // MARK: Seven day cost

    private var sevenDayCostCard: some View {
        let days = model.lastSevenDays
        let total = days.reduce(0) { $0 + $1.cost }
        let maxCost = max(days.map(\.cost).max() ?? 0, 0.0001)

        return Card {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("最近 7 天费用")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text(Format.currency(total))
                        .font(.system(size: 13, weight: .bold))
                        .monospacedDigit()
                }

                if days.allSatisfy({ $0.totalTokens == 0 && $0.cost == 0 }) {
                    Text("暂无用量数据")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26)
                } else {
                    HStack(alignment: .bottom, spacing: 9) {
                        ForEach(days) { day in
                            let isToday = Calendar.current.isDateInToday(day.date)
                            let ratio = max(0, day.cost / maxCost)
                            VStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(isToday ? Color.brandBlue : Color.brandBlue.opacity(0.22))
                                    .frame(height: max(3, 62 * CGFloat(ratio)))
                                Text("\(Calendar.current.component(.day, from: day.date))")
                                    .font(.system(size: 10, weight: isToday ? .bold : .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(isToday ? Color.brandBlue : Color.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.top, 14)
                }
            }
        }
    }

    private var placeholderCards: some View {
        VStack(spacing: 10) {
            Card { Color.clear.frame(height: 40) }
            HStack(spacing: 10) {
                Card { Color.clear.frame(height: 34) }
                Card { Color.clear.frame(height: 34) }
            }
        }
        .opacity(0.55)
    }
}

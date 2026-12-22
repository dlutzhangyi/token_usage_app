import SwiftUI

// MARK: - Card

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: () -> Content

    init(padding: CGFloat = 16, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct SectionLabel: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
    }
}

// MARK: - Page header

struct PageHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.5)
            Spacer()
            trailing()
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.title = title
        self.trailing = { EmptyView() }
    }
}

struct CircleIconButton: View {
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.brandBlue)
                .frame(width: 34, height: 34)
                .background(Color.brandBlueSoft)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("刷新")
    }
}

// MARK: - Segmented tabs

struct SegmentItem<Value: Hashable>: Identifiable {
    let title: String
    let value: Value
    var id: String { title }
}

struct SegmentedTabs<Value: Hashable>: View {
    let items: [SegmentItem<Value>]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let isOn = selection == item.value
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        selection = item.value
                    }
                } label: {
                    Text(item.title)
                        .font(.system(size: 13, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.cardBackground)
                                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.segmentedBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Buttons & banners

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.brandBlue.opacity(configuration.isPressed ? 0.85 : 1))
            )
            .shadow(color: Color.brandBlue.opacity(0.35), radius: 14, y: 8)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
    }
}

struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.warmOrange)
                .font(.system(size: 14))
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let retry {
                Button("重试", action: retry)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.brandBlue)
            }
        }
        .padding(12)
        .background(Color.warmOrange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct InfoBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(Color.brandBlue)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.brandBlue.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
    }
}

// MARK: - Loading

struct LoadingCard: View {
    let text: String

    init(_ text: String = "正在获取数据…") { self.text = text }

    var body: some View {
        Card {
            HStack(spacing: 10) {
                ProgressView()
                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }
}

// MARK: - App logo

struct AppLogoView: View {
    var size: CGFloat = 92

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.36, green: 0.46, blue: 1.0),
                            Color(red: 0.24, green: 0.35, blue: 0.94)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                ZStack(alignment: .bottomLeading) {
                    Path { path in
                        path.move(to: CGPoint(x: w * 0.2, y: h * 0.36))
                        path.addQuadCurve(
                            to: CGPoint(x: w * 0.78, y: h * 0.25),
                            control: CGPoint(x: w * 0.5, y: h * 0.12)
                        )
                    }
                    .stroke(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: w * 0.055, lineCap: .round))

                    HStack(alignment: .bottom, spacing: w * 0.055) {
                        Capsule().fill(Color.white.opacity(0.82)).frame(width: w * 0.125, height: h * 0.24)
                        Capsule().fill(Color.white).frame(width: w * 0.125, height: h * 0.38)
                        Capsule().fill(Color.white.opacity(0.92)).frame(width: w * 0.125, height: h * 0.52)
                    }
                    .padding(.leading, w * 0.23)
                    .padding(.bottom, h * 0.19)
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Color.brandBlue.opacity(0.35), radius: 18, y: 10)
    }
}

// MARK: - Small charts

struct MiniBarsView: View {
    let values: [Double]
    var height: CGFloat = 56
    var spacing: CGFloat = 5
    var highlightedLast: Bool = true

    var body: some View {
        let maxValue = max(values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                let ratio = max(0, value / maxValue)
                let isHot = highlightedLast && index == values.count - 1
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isHot ? Color.brandBlue : Color.brandBlue.opacity(0.22))
                    .frame(maxWidth: .infinity)
                    .frame(height: max(4, height * CGFloat(ratio)))
            }
        }
        .frame(height: height, alignment: .bottom)
    }
}

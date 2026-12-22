import SwiftUI

extension Color {
    static let brandBlue = Color(red: 77 / 255, green: 107 / 255, blue: 254 / 255)
    static let brandBlueMid = Color(red: 99 / 255, green: 126 / 255, blue: 255 / 255)
    static let brandBlueLight = Color(red: 126 / 255, green: 151 / 255, blue: 255 / 255)
    static let brandBlueSoft = Color(red: 231 / 255, green: 236 / 255, blue: 255 / 255)

    static let chartLightBlue = Color(red: 168 / 255, green: 184 / 255, blue: 255 / 255)
    static let chartCyan = Color(red: 34 / 255, green: 199 / 255, blue: 199 / 255)

    static let positiveGreen = Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255)
    static let warmOrange = Color(red: 255 / 255, green: 149 / 255, blue: 0)
    static let alertOrange = Color(red: 255 / 255, green: 107 / 255, blue: 74 / 255)

    static let pageBackground = Color(.systemGroupedBackground)
    static let cardBackground = Color(.secondarySystemGroupedBackground)
    static let segmentedBackground = Color(.tertiarySystemFill)
}

extension View {
    func pageBackground() -> some View {
        background(Color.pageBackground.ignoresSafeArea())
    }
}

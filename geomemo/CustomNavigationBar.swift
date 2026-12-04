import SwiftUI
import SwiftData
import MapKit
import CoreLocation
import CloudKit

// 上部のナビゲーションバー。ContentView.swift から分離。

// MARK: - Custom Navigation Bar
struct CustomNavigationBar: View {
    let memoCount: Int
    @Binding var showSettings: Bool
    @Binding var isSearching: Bool
    @Binding var showWatchDashboard: Bool

    var body: some View {
        // 狭い幅（iPhone SE・折りたたみ端末のカバー画面）や大きな文字サイズでも、ロゴを「GEOME…」と
        // 切らずに収まる並びを選ぶ: すべて → 地図アイコンを省く → ロゴ・バッジを標準の文字サイズで
        // 頭打ち。件数バッジと 3 つのボタンは常に出す。最後の候補だけは縮小で必ず収める。
        ViewThatFits(in: .horizontal) {
            barContent(showsLogoIcon: true, maxTextSize: .xxxLarge)
            barContent(showsLogoIcon: false, maxTextSize: .xxxLarge)
            barContent(showsLogoIcon: false, maxTextSize: .large)
            barContent(showsLogoIcon: false, maxTextSize: .large, allowsLogoShrink: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Brand.background)
        .overlay(
            Rectangle()
                .fill(Brand.border)
                .frame(height: 1),
            alignment: .bottom
        )
    }

    @ViewBuilder
    private func barContent(showsLogoIcon: Bool, maxTextSize: DynamicTypeSize, allowsLogoShrink: Bool = false) -> some View {
        HStack(spacing: 0) {
            if showsLogoIcon {
                // Logo Icon
                ScaledIcon("ph-map-trifold-fill", size: 24, relativeTo: .title2, maxScale: 1.4)
                    .foregroundColor(Brand.blue)
                    .padding(.trailing, 8)
                    .accessibilityHidden(true)
            }

            // Logo Text（ブランドのワードマークなので、大きな文字サイズでは頭打ちにする）
            Text(verbatim: "GEOMEMO")
                .font(.title2.weight(.heavy))
                .foregroundColor(Brand.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(allowsLogoShrink ? 0.6 : 1)
                .fixedSize(horizontal: !allowsLogoShrink, vertical: false)
                .dynamicTypeSize(...maxTextSize)

            Spacer(minLength: 8)

            // Memo Count Badge (only show if count > 0)
            if memoCount > 0 {
                Text(String(format: "%02d", memoCount))
                    .font(.caption.weight(.semibold).monospaced())
                    .foregroundColor(Brand.primaryText)
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: memoCount)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .frame(minWidth: 40, minHeight: 28)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Brand.border, lineWidth: 1.5)
                    )
                    .dynamicTypeSize(...maxTextSize)
                    .padding(.trailing, 4)
                    .accessibilityLabel("\(memoCount) memos")
                    .accessibilityIdentifier("nav.memoCount")
            }

            // Watch Dashboard Button
            Button(action: { showWatchDashboard = true }) {
                Image(systemName: "eye")
                    .font(.body.weight(.medium))
                    .foregroundColor(Brand.primaryText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityLabel(String(localized: "見守り"))
            .accessibilityIdentifier("nav.watchDashboard")

            // Search Button
            Button(action: { withAnimation(.easeInOut(duration: 0.25)) { isSearching.toggle() } }) {
                ScaledIcon("ph-magnifying-glass-bold", size: 20, maxScale: 1.4)
                    .foregroundColor(Brand.primaryText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(String(localized: "Search"))
            .accessibilityIdentifier("nav.search")

            // Settings Button
            Button(action: { showSettings = true }) {
                ScaledIcon("ph-gear-six-bold", size: 20, maxScale: 1.4)
                    .foregroundColor(Brand.primaryText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(String(localized: "Settings"))
            .accessibilityIdentifier("nav.settings")
        }
    }
}

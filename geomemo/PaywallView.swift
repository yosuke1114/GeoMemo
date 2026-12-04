import SwiftUI
import StoreKit

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = StoreKitManager.shared

    /// 値段は強調表示なので大きいが Dynamic Type にも追従させる。
    @ScaledMetric(relativeTo: .largeTitle) private var priceSize: CGFloat = 36
    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize: CGFloat = 48

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {

                    // MARK: Hero
                    VStack(spacing: 12) {
                        Image("ph-map-pin-fill")
                            .resizable()
                            .frame(width: heroIconSize, height: heroIconSize)
                            .foregroundStyle(Brand.blue)
                            .padding(.top, 40)
                            .accessibilityHidden(true)

                        Text("GEOMEMO PRO")
                            .font(.title.weight(.heavy))
                            .foregroundStyle(Brand.primaryText)
                            .accessibilityIdentifier("paywall.title")

                        Text(String(localized: "Unlock unlimited memos"))
                            .font(.body)
                            .foregroundStyle(Brand.secondaryText)
                    }
                    .padding(.bottom, 40)

                    // MARK: Feature List
                    VStack(spacing: 0) {
                        featureRow(
                            icon: "ph-infinity",
                            title: String(localized: "Unlimited Memos"),
                            subtitle: String(localized: "Free plan is limited to \(GeoMemoLimits.freeMemoLimit) memos")
                        )
                        Divider()
                            .background(Brand.primaryText.opacity(0.08))
                            .padding(.horizontal, 20)

                        featureRow(
                            icon: "ph-map-trifold",
                            title: String(localized: "Route Trigger"),
                            subtitle: String(localized: "Notify when passing waypoints in order")
                        )
                        Divider()
                            .background(Brand.primaryText.opacity(0.08))
                            .padding(.horizontal, 20)

                        featureRow(
                            icon: "ph-check-square",
                            title: String(localized: "List / Checklist Mode"),
                            subtitle: String(localized: "Manage shopping lists and tasks by location")
                        )
                        Divider()
                            .background(Brand.primaryText.opacity(0.08))
                            .padding(.horizontal, 20)

                        featureRow(
                            icon: "ph-map-pin-fill",
                            title: String(localized: "Pass-Through (Dynamic Island)"),
                            subtitle: String(localized: "See distance in Dynamic Island when nearby")
                        )
                        Divider()
                            .background(Brand.primaryText.opacity(0.08))
                            .padding(.horizontal, 20)

                        featureRow(
                            icon: "ph-map-pin-fill",
                            systemImage: "person.wave.2",
                            title: String(localized: "依頼と見守り"),
                            subtitle: String(localized: "メモを友達に送り、相手が場所に着くと通知が届きます")
                        )
                    }
                    .background(Brand.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 20)

                    // MARK: Price & Purchase
                    VStack(spacing: 12) {
                        if let product = store.proProduct {
                            Text(product.displayPrice)
                                .font(.system(size: priceSize, weight: .heavy, design: .monospaced))
                                .foregroundStyle(Brand.primaryText)

                            Text(String(localized: "One-time purchase · No subscription"))
                                .font(.footnote)
                                .foregroundStyle(Brand.tertiaryText)
                        } else if store.isLoadingProducts {
                            ProgressView()
                                .tint(Brand.blue)
                        } else {
                            Text(String(localized: "Product unavailable"))
                                .font(.body.weight(.medium))
                                .foregroundStyle(Brand.secondaryText)
                                .accessibilityIdentifier("paywall.unavailable")
                            Button(action: {
                                Task { await store.loadProducts() }
                            }) {
                                Text(String(localized: "Retry"))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Brand.blue)
                            }
                            .accessibilityIdentifier("paywall.retry")
                        }
                    }
                    .padding(.top, 36)
                    .padding(.bottom, 24)

                    // MARK: Error
                    if let error = store.purchaseError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(Color(hex: "E5484D"))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 12)
                    }

                    // MARK: Purchase Button
                    Button(action: {
                        HapticManager.impact(.medium)
                        Task { await store.purchase() }
                    }) {
                        ZStack {
                            if store.purchaseInProgress {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Text(String(localized: "Upgrade to Pro"))
                                    .font(.body.weight(.bold))
                                    .foregroundStyle(Brand.onAccent)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 56)
                        .padding(.vertical, 6)
                        .background(Brand.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(store.purchaseInProgress || store.proProduct == nil)
                    .accessibilityIdentifier("paywall.purchase")
                    .padding(.horizontal, 20)

                    // MARK: Restore
                    Button(action: {
                        Task { await store.restore() }
                    }) {
                        Text(String(localized: "Restore Purchase"))
                            .font(.subheadline)
                            .foregroundStyle(Brand.secondaryText)
                            .underline()
                    }
                    .accessibilityIdentifier("paywall.restore")
                    .padding(.top, 16)
                    .disabled(store.purchaseInProgress)

                    // MARK: Legal
                    Text(String(localized: "Payment is charged to your Apple ID account. The purchase is non-refundable."))
                        .font(.caption2)
                        .foregroundStyle(Brand.tertiaryText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.top, 24)
                        .padding(.bottom, 40)
                }
            }
            .background(Brand.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: { dismiss() }) {
                        Image("ph-x-bold")
                            .resizable()
                            .frame(width: 18, height: 18)
                            .foregroundStyle(Brand.primaryText)
                    }
                    .accessibilityLabel(String(localized: "Close"))
                    .accessibilityIdentifier("paywall.close")
                }
            }
            .onChange(of: store.isPro) { _, isPro in
                if isPro { dismiss() }
            }
        }
    }

    private func featureRow(icon: String, systemImage: String? = nil, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Group {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 18))
                } else {
                    Image(icon)
                        .resizable()
                }
            }
            .frame(width: 22, height: 22)
            .foregroundStyle(Brand.blue)
            .padding(.top, 1)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.primaryText)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Brand.secondaryText)
            }

            Spacer()

            Image(systemName: "checkmark")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Brand.blue)
                .padding(.top, 2)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}

#Preview {
    PaywallView()
}

//
//  SettingsView.swift
//  geomemo
//
//  Created by 黒滝洋輔 on 2026/03/29.
//

import SwiftUI
import SwiftData
import CoreLocation
import Combine
import UserNotifications
import UniformTypeIdentifiers
// Phosphor icons loaded from local Assets.xcassets

// MARK: - Exporter helper

enum GeoMemoExporter {
    static func makeTempFile(memos: [GeoMemo]) throws -> URL {
        let backupMemos = memos.map { BackupMemo(from: $0) }
        let file = GeoMemoBackupFile(memos: backupMemos)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(file)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(filename())
        try data.write(to: url)
        return url
    }

    static func filename(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return "geomemo_backup_\(formatter.string(from: date)).json"
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var memos: [GeoMemo]
    @Query private var sharedMemos: [SharedMemo]
    // LocationManager 全体は監視しない（位置・方位の更新のたびに設定画面が描き直されるため）。
    private let locationManager = LocationManager.shared
    @ObservedObject private var notificationManager = NotificationManager.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var diagnosticsIssueCount = 0
    @State private var diagnosticsLocationAuthorization: CLAuthorizationStatus = LocationManager.shared.authorizationStatus
    @State private var diagnosticsPrecise = LocationManager.shared.isPreciseLocation

    @AppStorage("appearanceMode") private var appearanceMode: String = AppearanceMode.system.rawValue
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("notifyOnEntry") private var notifyOnEntry = true
    @AppStorage("notifyOnExit") private var notifyOnExit = true
    @AppStorage("defaultRadius") private var defaultRadius: Double = 100
    @AppStorage("mapStyle") private var mapStyleRaw: String = GeoMapStyle.mono.rawValue

    @Environment(CloudSyncMonitor.self) private var syncMonitor
    @ObservedObject private var store = StoreKitManager.shared
    @State private var showPaywall = false
    @State private var isRestoring = false
    @State private var restoreMessage: String?
    @State private var showRestoreAlert = false

    /// 公開済みのプライバシーポリシー (docs/privacy.html を GitHub Pages で公開したもの)。
    private static let privacyPolicyURL = URL(string: "https://yosuke1114.github.io/GeoMemo/privacy.html")!

    @State private var locationStatus: String = String(localized: "Checking...")
    @State private var notificationStatus: String = String(localized: "Checking...")
    @State private var showRadiusPicker = false

    // Export / Import
    @State private var exportURL: URL?
    @State private var showImporter = false
    @State private var importAlertMessage: String?
    @State private var showImportAlert = false
    @State private var exportError: String?
    @State private var showExportError = false

    private var iCloudEnabled: Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }

    var body: some View {
        List {
            // MARK: - NOTIFICATIONS
            Section {
                Toggle("Notifications", isOn: $notificationsEnabled)
                    .tint(Brand.blue)
                Toggle("Notify on arrival", isOn: $notifyOnEntry)
                    .tint(Brand.blue)
                Toggle("Notify on departure", isOn: $notifyOnExit)
                    .tint(Brand.blue)
            } header: {
                Text("NOTIFICATIONS")
            }

            // MARK: - APPEARANCE
            Section {
                ForEach(AppearanceMode.allCases, id: \.self) { mode in
                    Button {
                        HapticManager.selection()
                        appearanceMode = mode.rawValue
                    } label: {
                        HStack {
                            Text(mode.displayName)
                                .foregroundColor(Brand.primaryText)
                            Spacer()
                            if appearanceMode == mode.rawValue {
                                ScaledIcon("ph-check-bold", size: 14)
                                    .foregroundColor(Brand.blue)
                            }
                        }
                    }
                    .accessibilityIdentifier("settings.appearance.\(mode.rawValue)")
                }
            } header: {
                Text("APPEARANCE")
            }

            // MARK: - MAP STYLE
            Section {
                ForEach(GeoMapStyle.allCases, id: \.self) { style in
                    Button {
                        HapticManager.selection()
                        mapStyleRaw = style.rawValue
                    } label: {
                        HStack {
                            Text(style.displayName)
                                .foregroundColor(Brand.primaryText)
                            Spacer()
                            if mapStyleRaw == style.rawValue {
                                ScaledIcon("ph-check-bold", size: 14)
                                    .foregroundColor(Brand.blue)
                            }
                        }
                    }
                    .accessibilityIdentifier("settings.mapStyle.\(style.rawValue)")
                }
            } header: {
                Text("MAP STYLE")
            }

            // MARK: - DEFAULTS
            Section {
                Button {
                    showRadiusPicker = true
                } label: {
                    LabeledContent {
                        rowTrailing(text: radiusLabel)
                    } label: {
                        Text("Default Radius")
                            .foregroundColor(Brand.primaryText)
                    }
                }
                .accessibilityIdentifier("settings.defaultRadius")
            } header: {
                Text("DEFAULTS")
            }

            // MARK: - PERMISSIONS
            Section {
                NavigationLink {
                    NotificationCheckView()
                } label: {
                    LabeledContent {
                        Text(DiagnosticText.entryValue(issueCount: diagnosticsIssueCount))
                            .foregroundColor(Brand.secondaryText)
                            .multilineTextAlignment(.trailing)
                    } label: {
                        Text("Notification Check")
                            .foregroundColor(Brand.primaryText)
                    }
                }
                .accessibilityIdentifier("settings.notificationCheck")

                Button {
                    openSettings()
                } label: {
                    LabeledContent {
                        rowTrailing(text: locationStatus)
                    } label: {
                        Text("Location")
                            .foregroundColor(Brand.primaryText)
                    }
                }

                Button {
                    openSettings()
                } label: {
                    LabeledContent {
                        rowTrailing(text: notificationStatus)
                    } label: {
                        Text("Notifications")
                            .foregroundColor(Brand.primaryText)
                    }
                }
            } header: {
                Text("PERMISSIONS")
            } footer: {
                Text("If alerts aren't arriving, check the cause here.")
            }

            // MARK: - DATA
            Section {
                // Export
                if let url = exportURL {
                    ShareLink(item: url) {
                        LabeledContent {
                            rowTrailing(text: "\(memos.count) memos")
                        } label: {
                            Text("Export backup")
                                .foregroundColor(Brand.primaryText)
                        }
                    }
                } else {
                    Button {
                        do {
                            exportURL = try GeoMemoExporter.makeTempFile(memos: memos)
                        } catch {
                            exportError = error.localizedDescription
                            showExportError = true
                        }
                    } label: {
                        LabeledContent {
                            rowTrailing(text: "\(memos.count) memos")
                        } label: {
                            Text("Export backup")
                                .foregroundColor(Brand.primaryText)
                        }
                    }
                }

                // Import
                Button {
                    showImporter = true
                } label: {
                    LabeledContent {
                        Image("ph-caret-right-bold")
                            .resizable()
                            .frame(width: 12, height: 12)
                            .foregroundColor(Brand.secondaryText)
                            .accessibilityHidden(true)
                    } label: {
                        Text("Import backup")
                            .foregroundColor(Brand.primaryText)
                    }
                }
            } header: {
                Text("DATA")
            } footer: {
                if iCloudEnabled {
                    Text("Use Export to share a snapshot or migrate to a non-iCloud device.")
                } else {
                    Text("iCloud sync is OFF. Export a backup to transfer data when switching devices.")
                        .foregroundColor(Brand.warning)
                }
            }

            // MARK: - FRIENDS
            Section {
                NavigationLink(destination: FriendManagementView()) {
                    HStack(spacing: 14) {
                        Image(systemName: "person.2.fill")
                            .font(.body)
                            .foregroundStyle(Brand.blue)
                            .frame(minWidth: 24)
                            .accessibilityHidden(true)
                        Text(String(localized: "フレンド管理"))
                            .foregroundColor(Brand.primaryText)
                    }
                }
            } header: {
                Text("FRIENDS")
            } footer: {
                Text(String(localized: "メモの共有・依頼・見守りに使うフレンドを管理します。"))
            }

            // MARK: - iCLOUD
            Section {
                LabeledContent {
                    if iCloudEnabled {
                        iCloudStatusBadge
                    } else {
                        Text("Disabled")
                            .foregroundColor(Brand.warning)
                    }
                } label: {
                    Text("iCloud Sync")
                        .foregroundColor(Brand.primaryText)
                }

                if iCloudEnabled, let last = syncMonitor.lastSyncDate {
                    LabeledContent {
                        Text(last, style: .relative)
                            .foregroundColor(Brand.secondaryText)
                    } label: {
                        Text("Last synced")
                            .foregroundColor(Brand.primaryText)
                    }
                }

                if case .failed(let msg) = syncMonitor.state {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(Brand.warning)
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(Brand.warning)
                    }
                }
            } header: {
                Text("iCLOUD")
            } footer: {
                if iCloudEnabled {
                    Text("Memos sync automatically across all devices signed in to the same Apple ID.")
                } else {
                    Text("Sign in to iCloud in iOS Settings to enable automatic sync.")
                        .foregroundColor(Brand.warning)
                }
            }

            // MARK: - GEOMEMO PRO
            Section {
                LabeledContent {
                    Text(store.isPro
                         ? String(localized: "有効")
                         : String(localized: "無料プラン"))
                        .foregroundColor(Brand.secondaryText)
                } label: {
                    Text(String(localized: "ステータス"))
                        .foregroundColor(Brand.primaryText)
                }

                if !store.isPro {
                    Button {
                        showPaywall = true
                    } label: {
                        HStack {
                            Text(String(localized: "Upgrade to Pro"))
                                .foregroundColor(Brand.blue)
                            Spacer()
                            Image("ph-caret-right-bold")
                                .resizable()
                                .frame(width: 12, height: 12)
                                .foregroundColor(Brand.secondaryText)
                                .accessibilityHidden(true)
                        }
                    }
                }

                Button {
                    isRestoring = true
                    Task {
                        await store.restore()
                        isRestoring = false
                        if store.purchaseError != nil {
                            restoreMessage = String(localized: "復元できませんでした。通信状況を確認して、もう一度お試しください。")
                        } else if store.isPro {
                            restoreMessage = String(localized: "購入情報を復元しました。")
                        } else {
                            restoreMessage = String(localized: "復元できる購入が見つかりませんでした。")
                        }
                        showRestoreAlert = true
                    }
                } label: {
                    Text(String(localized: "Restore Purchase"))
                        .foregroundColor(Brand.primaryText)
                }
                .disabled(isRestoring || store.purchaseInProgress)
            } header: {
                Text("GEOMEMO PRO")
            }

            // MARK: - ABOUT
            Section {
                LabeledContent {
                    Text(appVersion)
                        .foregroundColor(Brand.secondaryText)
                } label: {
                    Text("Version")
                        .foregroundColor(Brand.primaryText)
                }
                .accessibilityIdentifier("settings.version")

                NavigationLink {
                    LicenseView()
                } label: {
                    Text("Licenses")
                        .foregroundColor(Brand.primaryText)
                }

                Link(destination: Self.privacyPolicyURL) {
                    HStack {
                        Text(String(localized: "プライバシーポリシー"))
                            .foregroundColor(Brand.primaryText)
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                            .font(.footnote)
                            .foregroundColor(Brand.secondaryText)
                            .accessibilityHidden(true)
                    }
                }
            } header: {
                Text("ABOUT")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Brand.tertiaryBackground)
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .navigationTitle("SETTINGS")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    dismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image("ph-caret-left-bold")
                            .resizable()
                            .frame(width: 16, height: 16)
                            .accessibilityHidden(true)
                        Text("Back")
                            .font(.body)
                    }
                    .foregroundColor(Brand.blue)
                }
                .accessibilityIdentifier("settings.back")
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showRadiusPicker) {
            RadiusPickerSheet(selectedRadius: $defaultRadius)
                .presentationDetents([.height(320)])
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .failure(let error):
                importAlertMessage = error.localizedDescription
                showImportAlert = true
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    guard url.startAccessingSecurityScopedResource() else { return }
                    defer { url.stopAccessingSecurityScopedResource() }
                    let data = try Data(contentsOf: url)
                    let importResult = try GeoMemoImporter.importData(from: data, into: modelContext)
                    importAlertMessage = String(
                        format: String(localized: "Import complete: %d added, %d skipped (already existed)."),
                        importResult.added,
                        importResult.skipped
                    )
                    showImportAlert = true
                } catch {
                    importAlertMessage = error.localizedDescription
                    showImportAlert = true
                }
            }
        }
        .alert("Import", isPresented: $showImportAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importAlertMessage ?? "")
        }
        .alert("Restore Purchase", isPresented: $showRestoreAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(restoreMessage ?? "")
        }
        .alert("Export failed", isPresented: $showExportError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportError ?? "")
        }
        .task {
            await updatePermissionStatuses()
        }
        .onAppear { refreshDiagnostics() }
        .onReceive(locationManager.$authorizationStatus.removeDuplicates().receive(on: DispatchQueue.main)) { status in
            diagnosticsLocationAuthorization = status
            refreshDiagnostics()
        }
        .onReceive(locationManager.$isPreciseLocation.removeDuplicates().receive(on: DispatchQueue.main)) { precise in
            diagnosticsPrecise = precise
            refreshDiagnostics()
        }
        .onChange(of: notificationManager.authorizationStatus) { _, _ in refreshDiagnostics() }
        .onChange(of: notificationManager.presentation) { _, _ in refreshDiagnostics() }
        .onChange(of: notificationsEnabled) { _, _ in refreshDiagnostics() }
        .onChange(of: sharedMemos.count) { _, _ in refreshDiagnostics() }
        .onChange(of: memos.count) { _, _ in refreshDiagnostics() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await updatePermissionStatuses() } }
        }
        // memos が変化したら export ファイルキャッシュを破棄してステイル共有を防ぐ。
        .onChange(of: memos) { _, _ in
            exportURL = nil
        }
    }

    // MARK: - Computed Properties

    /// 設定行右側の "値 + 右向き chevron" を一貫したスタイルで描画する。
    /// LabeledContent の trailing スロットに置けば AX サイズ時は自動で縦に折り返す。
    private func rowTrailing(text: String) -> some View {
        HStack(spacing: 6) {
            Text(text)
                .foregroundColor(Brand.secondaryText)
                .multilineTextAlignment(.trailing)
            Image("ph-caret-right-bold")
                .resizable()
                .frame(width: 12, height: 12)
                .foregroundColor(Brand.secondaryText)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var iCloudStatusBadge: some View {
        switch syncMonitor.state {
        case .syncing:
            HStack(spacing: 4) {
                ProgressView()
                    .scaleEffect(0.7)
                Text("Syncing…")
                    .foregroundColor(Brand.secondaryText)
            }
        case .failed:
            Label("Sync error", systemImage: "exclamationmark.icloud")
                .foregroundColor(Brand.warning)
                .font(.caption)
        case .idle:
            Label("Enabled", systemImage: "checkmark.icloud.fill")
                .foregroundColor(.green)
                .font(.caption)
        }
    }

    private var radiusLabel: String {
        switch defaultRadius {
        case 50: return "50M"
        case 100: return "100M"
        case 500: return "500M"
        case 1000: return "1KM"
        default: return "\(Int(defaultRadius))M"
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    // MARK: - Actions

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    /// 入口の右側に出す「要確認 n 件」。材料が変わったときだけ計算する。
    private func refreshDiagnostics() {
        let input = DiagnosticInput.current(
            locationAuthorization: diagnosticsLocationAuthorization, isPreciseLocation: diagnosticsPrecise,
            notificationManager: notificationManager,
            inAppNotificationsEnabled: notificationsEnabled, snapshot: NotificationCheckView.SystemSnapshot.read(),
            memos: memos, sharedMemos: sharedMemos)
        diagnosticsIssueCount = NotificationDiagnostics.issueCount(NotificationDiagnostics.evaluate(input))
    }

    private func updatePermissionStatuses() async {
        notificationManager.checkAuthorizationStatus()
        refreshDiagnostics()
        // Location
        let locStatus = CLLocationManager().authorizationStatus
        let locText: String
        switch locStatus {
        case .authorizedAlways: locText = String(localized: "Always")
        case .authorizedWhenInUse: locText = String(localized: "While Using")
        case .denied: locText = String(localized: "Denied")
        case .restricted: locText = String(localized: "Restricted")
        case .notDetermined: locText = String(localized: "Not Set")
        @unknown default: locText = String(localized: "Unknown")
        }
        locationStatus = locText

        // Notification
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let notifText: String
        switch settings.authorizationStatus {
        case .authorized: notifText = String(localized: "Authorized")
        case .denied: notifText = String(localized: "Denied")
        case .provisional: notifText = String(localized: "Provisional")
        case .notDetermined: notifText = String(localized: "Not Set")
        case .ephemeral: notifText = String(localized: "Ephemeral")
        @unknown default: notifText = String(localized: "Unknown")
        }
        notificationStatus = notifText
    }
}

// MARK: - Radius Picker Sheet

private struct RadiusPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedRadius: Double

    private let options: [(label: String, value: Double)] = [
        ("50M", 50),
        ("100M", 100),
        ("500M", 500),
        ("1KM", 1000),
    ]

    var body: some View {
        NavigationStack {
            List {
                ForEach(options, id: \.value) { option in
                    Button {
                        selectedRadius = option.value
                        dismiss()
                    } label: {
                        HStack {
                            Text(option.label)
                                .foregroundColor(Brand.primaryText)
                            Spacer()
                            if selectedRadius == option.value {
                                ScaledIcon("ph-check-bold", size: 14)
                                    .foregroundColor(Brand.blue)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Brand.tertiaryBackground)
            .navigationTitle("Default Radius")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(Brand.blue)
                }
            }
        }
    }
}

// MARK: - License View

struct LicenseView: View {
    var body: some View {
        List {
            Section {
                Text("This app uses the following open source resources.")
                    .font(.subheadline)
                    .foregroundColor(Brand.secondaryText)
            }

            // アイコン（Assets.xcassets の ph-*）
            Section {
                Text(verbatim: Self.phosphorLicense)
                    .font(.caption.monospaced())
                    .foregroundColor(Brand.secondaryText)
                    .textSelection(.enabled)
            } header: {
                Text(verbatim: "Phosphor Icons")
            } footer: {
                Text(verbatim: "https://phosphoricons.com")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Brand.tertiaryBackground)
        .navigationTitle("Licenses")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Phosphor Icons（@phosphor-icons/core）の LICENSE の全文。法的な文面なので翻訳しない。
    nonisolated static let phosphorLicense = """
    MIT License

    Copyright (c) 2023 Phosphor Icons

    Permission is hereby granted, free of charge, to any person obtaining a copy \
    of this software and associated documentation files (the "Software"), to deal \
    in the Software without restriction, including without limitation the rights \
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell \
    copies of the Software, and to permit persons to whom the Software is \
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all \
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR \
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, \
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER \
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, \
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE \
    SOFTWARE.
    """
}

// Brand colors and Color(hex:) are defined in Theme.swift

// MARK: - Preview

#Preview {
    NavigationStack {
        SettingsView()
    }
}

import Foundation
import CoreData
import CloudKit
import os

// MARK: - CloudSyncMonitor

/// iCloud (CloudKit) の同期状態を監視する Observable クラス
/// SwiftData は内部で NSPersistentCloudKitContainer を使用しているため
/// eventChangedNotification を通じてイベントを受け取れる
@Observable
final class CloudSyncMonitor {

    private nonisolated static let logger = Logger(subsystem: "com.yokuro.geomemo", category: "sync")

    // MARK: - State

    enum SyncState: Equatable {
        case idle
        case syncing
        case failed(String)
    }

    private(set) var state: SyncState = .idle
    private(set) var lastSyncDate: Date?

    // MARK: - Init

    // deinit（非隔離）から解除するため。書き込みは init のみ
    nonisolated(unsafe) private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let event = notification.userInfo?[
                NSPersistentCloudKitContainer.eventNotificationUserInfoKey
            ] as? NSPersistentCloudKitContainer.Event else { return }
            self?.handle(event: event)
        }
        #if DEBUG
        if UITestConfig.simulatesSyncError {
            handle(failure: UITestConfig.simulatedSyncError)
        }
        #endif
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: - Event Handling

    /// 画面には分かりやすい文言だけを出し、システムの英語のエラー文（CKAccountStatusNoAccount など）は
    /// ログにだけ残す。
    private func handle(failure error: Error) {
        Self.logger.error("CloudKit sync failed: \(String(describing: error), privacy: .public)")
        state = .failed(SyncFailure(error: error).message)
    }

    private func handle(event: NSPersistentCloudKitContainer.Event) {
        if event.endDate == nil {
            // 同期中
            state = .syncing
        } else if let error = event.error {
            handle(failure: error)
        } else {
            state = .idle
            lastSyncDate = event.endDate
        }
    }
}

// MARK: - SyncFailure

/// 同期の失敗を、利用者に見せる文言の種類に分けたもの。
nonisolated enum SyncFailure: Equatable {
    case notSignedIn
    case network
    case quotaExceeded
    case accountUnavailable
    case other

    init(error: Error) {
        self = Self.classify(error as NSError)
    }

    private static func classify(_ error: NSError) -> SyncFailure {
        if error.domain == CKError.errorDomain, let code = CKError.Code(rawValue: error.code) {
            switch code {
            case .notAuthenticated:
                return .notSignedIn
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
                return .network
            case .quotaExceeded:
                return .quotaExceeded
            case .accountTemporarilyUnavailable, .managedAccountRestricted, .permissionFailure:
                return .accountUnavailable
            case .partialFailure:
                // 項目ごとのエラーのうち、分かるものがあればそれを使う
                if let items = error.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: Error] {
                    for item in items.values {
                        let kind = classify(item as NSError)
                        if kind != .other { return kind }
                    }
                }
            default:
                break
            }
        }
        if error.domain == NSURLErrorDomain {
            return .network
        }
        // NSPersistentCloudKitContainer は CloudKit のエラーを下位のエラーとして包んで渡すことがある
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            let kind = classify(underlying)
            if kind != .other { return kind }
        }
        // コードが取れない形で届いたときの保険（例: "... (CKAccountStatusNoAccount)"）
        let description = error.localizedDescription
        if description.contains("CKAccountStatusNoAccount") || description.contains("iCloud account") {
            return .notSignedIn
        }
        return .other
    }

    /// 設定画面に出す、ローカライズ済みの文言。
    var message: String {
        switch self {
        case .notSignedIn:
            return String(localized: "Not signed in to iCloud. Sign in from iOS Settings to sync your memos.")
        case .network:
            return String(localized: "Couldn't sync because the network is unavailable. Sync will resume automatically.")
        case .quotaExceeded:
            return String(localized: "Your iCloud storage is full, so memos can't be synced.")
        case .accountUnavailable:
            return String(localized: "iCloud is temporarily unavailable. Check your iCloud account in iOS Settings.")
        case .other:
            return String(localized: "Couldn't sync with iCloud. Please try again later.")
        }
    }
}

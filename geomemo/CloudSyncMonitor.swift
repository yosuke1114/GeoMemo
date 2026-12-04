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
        // domain と code だけを公開し、説明文・userInfo（レコード名などを含みうる）は private にする
        let nsError = error as NSError
        Self.logger.error("CloudKit sync failed: domain=\(nsError.domain, privacy: .public) code=\(nsError.code, privacy: .public) detail=\(String(describing: error), privacy: .private)")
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
    case updateRequired
    case other

    init(error: Error) {
        self = Self.classify(error as NSError)
    }

    /// 複数の原因が同時に届いたとき（partialFailure）に、どれを見せるかの優先度。大きいほど優先。
    /// 利用者が自分で直せる・直さないと続かないものを先に出す:
    /// 容量不足 > サインイン > アカウントの制限 > アプリの更新 > ネットワーク（待てば戻る） > その他
    var priority: Int {
        switch self {
        case .quotaExceeded: return 5
        case .notSignedIn: return 4
        case .accountUnavailable: return 3
        case .updateRequired: return 2
        case .network: return 1
        case .other: return 0
        }
    }

    private static func classify(_ error: NSError) -> SyncFailure {
        if error.domain == CKError.errorDomain, let code = CKError.Code(rawValue: error.code) {
            switch code {
            case .notAuthenticated:
                return .notSignedIn
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy,
                 .serverResponseLost:
                return .network
            case .quotaExceeded:
                return .quotaExceeded
            case .accountTemporarilyUnavailable, .managedAccountRestricted:
                return .accountUnavailable
            case .incompatibleVersion:
                return .updateRequired
            case .partialFailure:
                // 項目ごとのエラーから、辞書の順に左右されないよう優先度のいちばん高いものを選ぶ
                if let items = error.userInfo[CKPartialErrorsByItemIDKey] as? [AnyHashable: Error],
                   let kind = items.values.map({ classify($0 as NSError) }).max(by: { $0.priority < $1.priority }),
                   kind != .other {
                    return kind
                }
            default:
                // permissionFailure などは利用者が設定で直せるものではないので「その他」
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
        // コードが取れない形で届いたときの保険。英語の説明文ではなく、CloudKit のアカウント状態の
        // 識別子（CKAccountStatusNoAccount）が入っているかで見る（説明文の言語・言い回しに左右されない）
        if Self.mentionsNoAccountStatus(error) {
            return .notSignedIn
        }
        return .other
    }

    private static let noAccountStatusIdentifier = "CKAccountStatusNoAccount"

    private static func mentionsNoAccountStatus(_ error: NSError) -> Bool {
        let texts = [
            error.userInfo[NSLocalizedDescriptionKey] as? String,
            error.userInfo[NSDebugDescriptionErrorKey] as? String,
            error.userInfo[NSLocalizedFailureReasonErrorKey] as? String,
        ]
        return texts.contains { $0?.contains(noAccountStatusIdentifier) == true }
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
        case .updateRequired:
            return String(localized: "Update GeoMemo to the latest version to sync your memos.")
        case .other:
            return String(localized: "Couldn't sync with iCloud. Please try again later.")
        }
    }
}

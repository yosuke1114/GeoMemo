import Testing
import Foundation
import CloudKit
@testable import geomemo

// MARK: - 同期の失敗の文言

@Suite("SyncFailure")
struct SyncFailureTests {
    @Test("iCloud にサインインしていない（CKError.notAuthenticated）")
    func notAuthenticated() {
        let error = NSError(
            domain: CKError.errorDomain,
            code: CKError.Code.notAuthenticated.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "Unable to initialize without an iCloud account (CKAccountStatusNoAccount)"]
        )
        #expect(SyncFailure(error: error) == .notSignedIn)
    }

    @Test("下位のエラーに包まれた CloudKit のエラーも見分ける")
    func wrappedUnderlying() {
        let underlying = NSError(domain: CKError.errorDomain, code: CKError.Code.networkUnavailable.rawValue)
        let error = NSError(domain: NSCocoaErrorDomain, code: 134400, userInfo: [NSUnderlyingErrorKey: underlying])
        #expect(SyncFailure(error: error) == .network)
    }

    @Test("コードが取れなくても、アカウントなしの説明文ならサインインしていない扱い")
    func descriptionFallback() {
        let error = NSError(
            domain: NSCocoaErrorDomain,
            code: 134400,
            userInfo: [NSLocalizedDescriptionKey: "Unable to initialize without an iCloud account (CKAccountStatusNoAccount)"]
        )
        #expect(SyncFailure(error: error) == .notSignedIn)
    }

    @Test("項目ごとのエラーから容量不足を拾う")
    func partialFailure() {
        let item = NSError(domain: CKError.errorDomain, code: CKError.Code.quotaExceeded.rawValue)
        let error = NSError(
            domain: CKError.errorDomain,
            code: CKError.Code.partialFailure.rawValue,
            userInfo: [CKPartialErrorsByItemIDKey: [CKRecord.ID(recordName: "a"): item]]
        )
        #expect(SyncFailure(error: error) == .quotaExceeded)
    }

    @Test("ネットワークのエラー・不明なエラー")
    func networkAndOther() {
        #expect(SyncFailure(error: URLError(.notConnectedToInternet)) == .network)
        #expect(SyncFailure(error: NSError(domain: "x", code: 1)) == .other)
    }

    @Test("画面の文言にシステムのエラー文を含めない")
    func messageHidesSystemText() {
        for kind in [SyncFailure.notSignedIn, .network, .quotaExceeded, .accountUnavailable, .updateRequired, .other] {
            #expect(!kind.message.isEmpty)
            #expect(!kind.message.contains("CKAccountStatus"))
        }
    }

    // MARK: - レビューの指摘への対応

    private func ckError(_ code: CKError.Code, userInfo: [String: Any] = [:]) -> NSError {
        NSError(domain: CKError.errorDomain, code: code.rawValue, userInfo: userInfo)
    }

    private func partial(_ codes: [CKError.Code]) -> NSError {
        var items: [CKRecord.ID: Error] = [:]
        for (index, code) in codes.enumerated() {
            items[CKRecord.ID(recordName: "r\(index)")] = ckError(code)
        }
        return ckError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: items])
    }

    @Test("permissionFailure はアカウントの問題ではなく「その他」")
    func permissionFailureIsOther() {
        #expect(SyncFailure(error: ckError(.permissionFailure)) == .other)
    }

    @Test("incompatibleVersion は「アプリを更新」")
    func incompatibleVersionNeedsUpdate() {
        #expect(SyncFailure(error: ckError(.incompatibleVersion)) == .updateRequired)
    }

    @Test("serverResponseLost はネットワーク")
    func serverResponseLostIsNetwork() {
        #expect(SyncFailure(error: ckError(.serverResponseLost)) == .network)
    }

    @Test("partialFailure は辞書の順に関係なく優先度の高いものを選ぶ",
          arguments: [
            [CKError.Code.networkFailure, .quotaExceeded, .managedAccountRestricted],
            [.managedAccountRestricted, .networkFailure, .quotaExceeded],
            [.quotaExceeded, .managedAccountRestricted, .networkFailure],
          ])
    func partialFailurePriority(codes: [CKError.Code]) {
        // 項目を増やして辞書の並びを変えても、いつも容量不足になる
        for extra in 0..<8 {
            let padded = codes + Array(repeating: CKError.Code.permissionFailure, count: extra)
            #expect(SyncFailure(error: partial(padded)) == .quotaExceeded)
        }
    }

    @Test("partialFailure の優先度: サインイン > アカウント > 更新 > ネットワーク > その他")
    func partialFailurePriorityOrder() {
        #expect(SyncFailure(error: partial([.networkFailure, .notAuthenticated, .managedAccountRestricted])) == .notSignedIn)
        #expect(SyncFailure(error: partial([.networkFailure, .managedAccountRestricted, .incompatibleVersion])) == .accountUnavailable)
        #expect(SyncFailure(error: partial([.networkFailure, .incompatibleVersion])) == .updateRequired)
        #expect(SyncFailure(error: partial([.permissionFailure, .zoneBusy])) == .network)
        #expect(SyncFailure(error: partial([.permissionFailure])) == .other)
        #expect(SyncFailure.quotaExceeded.priority > SyncFailure.notSignedIn.priority)
        #expect(SyncFailure.notSignedIn.priority > SyncFailure.accountUnavailable.priority)
        #expect(SyncFailure.accountUnavailable.priority > SyncFailure.updateRequired.priority)
        #expect(SyncFailure.updateRequired.priority > SyncFailure.network.priority)
        #expect(SyncFailure.network.priority > SyncFailure.other.priority)
    }

    @Test("説明文の英語の言い回しでは判定しない（識別子 CKAccountStatusNoAccount だけを見る）")
    func noEnglishPhraseMatching() {
        let phraseOnly = NSError(domain: NSCocoaErrorDomain, code: 134400,
                                 userInfo: [NSLocalizedDescriptionKey: "Something about your iCloud account"])
        #expect(SyncFailure(error: phraseOnly) == .other)

        let debugIdentifier = NSError(domain: NSCocoaErrorDomain, code: 134400,
                                      userInfo: [NSDebugDescriptionErrorKey: "status: CKAccountStatusNoAccount"])
        #expect(SyncFailure(error: debugIdentifier) == .notSignedIn)
    }

    @Test("新しい文言・閉じるボタンのラベルは文字列カタログに日本語訳がある", arguments: [
        ("Close", "閉じる"),
        ("Update GeoMemo to the latest version to sync your memos.", "メモを同期するには、GeoMemo を最新のバージョンに更新してください。"),
        ("This app uses the following open source resources.", "このアプリは、次のオープンソースの素材を使っています。"),
        ("Not signed in to iCloud. Sign in from iOS Settings to sync your memos.", "iCloud にサインインしていません。メモを同期するには、iOS の設定でサインインしてください。"),
    ])
    func japaneseTranslations(key: String, expected: String) throws {
        let path = try #require(Bundle.main.path(forResource: "ja", ofType: "lproj"))
        let ja = try #require(Bundle(path: path))
        #expect(ja.localizedString(forKey: key, value: nil, table: nil) == expected)
    }
}

// MARK: - ライセンス

@Suite("LicenseView")
struct LicenseViewTests {
    @Test("Phosphor Icons の MIT ライセンスを載せている")
    func phosphorLicense() {
        let text = LicenseView.phosphorLicense
        #expect(text.hasPrefix("MIT License"))
        #expect(text.contains("Copyright (c) 2023 Phosphor Icons"))
        #expect(text.contains("The above copyright notice and this permission notice shall be included"))
        // 行末の継続（\）で段落が 1 行につながっている
        #expect(text.contains("obtaining a copy of this software"))
    }
}

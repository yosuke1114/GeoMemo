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
        for kind in [SyncFailure.notSignedIn, .network, .quotaExceeded, .accountUnavailable, .other] {
            #expect(!kind.message.isEmpty)
            #expect(!kind.message.contains("CKAccountStatus"))
        }
    }
}

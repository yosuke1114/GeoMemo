#if DEBUG
import Foundation
import SwiftUI
import UIKit

/// E2E テスト（Maestro / XCUITest）用の起動モード。**DEBUG ビルドにしか入らない**ので、
/// リリースの動作には影響しない。
///
/// どの項目も、起動引数 `-UITesting` があるときだけ効く（`-UITesting` 自体は従来どおり
/// インメモリのストア・スプラッシュなし・評価の依頼なしにする）。
///
/// | 起動引数 | 効果 |
/// |---|---|
/// | `-uiTestLocation <緯度>,<経度>` | 現在地をこの座標に固定し、位置情報を「常に許可・正確」として扱う（許可ダイアログは出ない） |
/// | `-uiTestNotificationsAuthorized` | 通知を許可済みとして扱う（許可ダイアログは出ない） |
/// | `-uiTestOffline` | CloudKit・StoreKit の製品取得・APNs 登録・逆ジオコーディング・Live Activity を行わない |
/// | `-uiTestDisableAnimations` | 画面遷移などのアニメーションを止める |
/// | `-uiTestSyncError` | 起動時に「iCloud にサインインしていない」同期エラーを受けたことにする（設定画面の表示の確認用） |
///
/// 既存の `-hasCompletedOnboarding YES`（オンボーディングを飛ばす）、`-seedDemoData`（デモのメモ 5 件）、
/// `-noProOverride`（Free として動かす）と組み合わせて使う。Maestro からの渡し方は `.maestro/subflows/launch.yaml`。
nonisolated enum UITestConfig {
    private static let arguments = CommandLine.arguments

    static let isActive = arguments.contains("-UITesting")

    private static func flag(_ name: String) -> Bool {
        isActive && arguments.contains(name)
    }

    private static func value(after name: String) -> String? {
        guard isActive, let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// 固定する現在地（`-uiTestLocation 35.6984,139.7731`）。指定が無い・読めないときは nil。
    static let stubbedCoordinate: (latitude: Double, longitude: Double)? = parseCoordinate(value(after: "-uiTestLocation"))

    static let stubsNotificationAuthorization = flag("-uiTestNotificationsAuthorized")
    static let isOffline = flag("-uiTestOffline")
    static let disablesAnimations = flag("-uiTestDisableAnimations")
    static let simulatesSyncError = flag("-uiTestSyncError")

    /// `-uiTestSyncError` で流す、CloudKit がアカウントなしのときに返すのと同じ形のエラー。
    static var simulatedSyncError: NSError {
        NSError(
            domain: "CKErrorDomain",
            code: 9, // CKError.Code.notAuthenticated
            userInfo: [NSLocalizedDescriptionKey: "Unable to initialize without an iCloud account (CKAccountStatusNoAccount)"]
        )
    }

    /// オフラインのときに、逆ジオコーディングの代わりに入れる場所の名前。
    static let stubbedPlaceName = "E2E Place"

    static func parseCoordinate(_ text: String?) -> (latitude: Double, longitude: Double)? {
        guard let text else { return nil }
        let parts = text.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2, let latitude = parts[0], let longitude = parts[1],
              (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        return (latitude, longitude)
    }

    /// `View.uiTestAnimationPolicy()` が使う。どのスレッドから呼ばれてもよい。
    static func stripAnimations(_ transaction: inout Transaction) {
        transaction.disablesAnimations = true
        transaction.animation = nil
    }

    /// UIKit のアニメーション（シート・画面遷移）を止める。アプリの生成時に 1 回だけ呼ぶ。
    @MainActor static func applyAnimationPolicy() {
        guard disablesAnimations else { return }
        UIView.setAnimationsEnabled(false)
    }
}

extension View {
    /// SwiftUI のアニメーションを止める（`-uiTestDisableAnimations` のときだけ。それ以外は何も足さない）。
    @ViewBuilder
    func uiTestAnimationPolicy() -> some View {
        if UITestConfig.disablesAnimations {
            // SwiftUI は transaction のクロージャを描画スレッドから呼ぶことがある。メインアクターに隔離された
            // クロージャを渡すと Swift 6 の実行時チェックで落ちるので、隔離のない関数を渡す。
            transaction(UITestConfig.stripAnimations)
        } else {
            self
        }
    }
}
#endif

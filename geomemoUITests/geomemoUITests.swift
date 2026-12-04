//
//  geomemoUITests.swift
//  geomemoUITests
//
//  Created by 黒滝洋輔 on 2026/03/26.
//

import XCTest

/// 画面をたどる確認（起動・リスト・追加・編集・削除・検索・設定・Paywall の表示）は Maestro に移した
/// （`.maestro/`、実行は `scripts/e2e.sh`）。ここには Maestro では見られないものだけを残す:
/// - アクセシビリティの値（スライダーの値・「詳細」の要約）を読む確認
/// - StoreKit 構成ファイル（Xcode の scheme で指定）が要る、価格の表示・購入ボタンの確認
final class geomemoUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // スプラッシュ・権限チェックをバイパスし、オンボーディング済み状態でメイン画面を表示
        app.launchArguments = [
            "-UITesting",
            "-hasCompletedOnboarding", "YES"
        ]
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 編集画面: 設定済みの詳細は要約で見え、開いて即保存しても範囲は変わらない

    @MainActor
    func testEditEditorShowsSummaryAndKeepsRadius() throws {
        app.terminate()
        app.launchArguments = ["-UITesting", "-hasCompletedOnboarding", "YES", "-seedDemoData"]
        app.launch()

        let listButton = app.buttons["listViewButton"]
        XCTAssertTrue(listButton.waitForExistence(timeout: 8))
        listButton.tap()
        // 範囲 200m・曜日・メモ・タグつきのデモメモ
        let row = app.staticTexts["ゴミ出し — 燃えるゴミ"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()

        func openEditor() {
            let edit = app.buttons.matching(
                NSPredicate(format: "label == 'EDIT' OR label == '編集'")).firstMatch
            XCTAssertTrue(edit.waitForExistence(timeout: 8))
            edit.tap()
        }
        openEditor()

        let toggle = app.buttons["editorDetailsToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        // 閉じていても、設定済みの項目 (曜日 2) が要約に出る
        let summary = (toggle.value as? String) ?? ""
        XCTAssertTrue(summary.contains("曜日（2）") || summary.contains("Days (2)"), "要約: \(summary)")
        let slider = app.sliders["radiusSlider"]
        XCTAssertTrue(slider.exists)
        XCTAssertTrue(((slider.value as? String) ?? "").contains("200"))

        // 触らずに保存
        let save = app.buttons.matching(
            NSPredicate(format: "label == 'UPDATE' OR label == '更新'")).firstMatch
        XCTAssertTrue(save.exists)
        save.tap()

        // 開き直しても 200m のまま
        openEditor()
        XCTAssertTrue(app.sliders["radiusSlider"].waitForExistence(timeout: 8))
        XCTAssertTrue(((app.sliders["radiusSlider"].value as? String) ?? "").contains("200"))
    }

    // MARK: - Paywall: 製品価格がProgressViewでなく表示される

    @MainActor
    func testPaywallShowsPriceAfterProductLoad() throws {
        app.terminate()
        app.launchArguments = [
            "-UITesting",
            // DEBUG ビルドの Pro 自動解放を無効化して Free 状態で検証する
            "-noProOverride",
            "-hasCompletedOnboarding", "YES",
            "-seedDemoData"
        ]
        app.launch()

        let addButton = app.buttons.matching(
            NSPredicate(format: "label == 'メモ追加' OR label CONTAINS 'ADD'")
        ).firstMatch
        XCTAssertTrue(addButton.waitForExistence(timeout: 5))
        addButton.tap()

        // Paywallが表示されるまで待つ
        let paywallTitle = app.staticTexts["GEOMEMO PRO"]
        XCTAssertTrue(paywallTitle.waitForExistence(timeout: 5))

        // 製品価格が表示される（ProgressViewが消える）
        // StoreKit設定ファイルで¥500が設定されているので価格テキストが出るはず
        let priceText = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '¥' OR label CONTAINS '$' OR label CONTAINS 'One-time'")
        ).firstMatch
        XCTAssertTrue(priceText.waitForExistence(timeout: 8), "製品価格が表示されるべき（ProgressViewが解消されるべき）")
    }

    // MARK: - Paywall: 購入ボタンが製品ロード後に有効になる

    @MainActor
    func testPaywallPurchaseButtonEnabledAfterProductLoad() throws {
        app.terminate()
        app.launchArguments = [
            "-UITesting",
            // DEBUG ビルドの Pro 自動解放を無効化して Free 状態で検証する
            "-noProOverride",
            "-hasCompletedOnboarding", "YES",
            "-seedDemoData"
        ]
        app.launch()

        let addButton = app.buttons.matching(
            NSPredicate(format: "label == 'メモ追加' OR label CONTAINS 'ADD'")
        ).firstMatch
        XCTAssertTrue(addButton.waitForExistence(timeout: 5))
        addButton.tap()

        let paywallTitle = app.staticTexts["GEOMEMO PRO"]
        XCTAssertTrue(paywallTitle.waitForExistence(timeout: 5))

        // 購入ボタンが表示されて有効になる
        let upgradeButton = app.buttons.matching(
            NSPredicate(format: "label == 'Upgrade to Pro' OR label == 'Proへアップグレード'")
        ).firstMatch
        XCTAssertTrue(upgradeButton.waitForExistence(timeout: 8), "購入ボタンが表示されるべき")

        // 製品ロード後にボタンが有効
        let isEnabled = upgradeButton.waitForExistence(timeout: 8) && upgradeButton.isEnabled
        XCTAssertTrue(isEnabled, "製品ロード後に購入ボタンが有効になるべき")
    }
}

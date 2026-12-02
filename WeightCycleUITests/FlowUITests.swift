import XCTest

final class FlowUITests: XCTestCase {
    private let app = XCUIApplication()
    private let timeout: TimeInterval = 15

    override func setUp() {
        continueAfterFailure = false
        executionTimeAllowance = 900
    }

    private func launch(_ options: [String] = [], lang: String = "en", code: String? = nil,
                        reset: Bool = true, reviewDay: String? = nil) {
        if app.state != .notRunning { app.terminate() }
        let region = ["zh-Hans": "zh_CN", "zh-Hant": "zh_TW", "ja": "ja_JP"][lang] ?? "en_US"
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(\(lang))", "-AppleLocale", region] +
            (options.contains("-show-first-paywall") ? [] : ["-skip-first-paywall"]) +
            (reset ? ["-reset"] : []) + options
        app.launchEnvironment = [:]
        if let code { app.launchEnvironment["WC_TEST_CODE"] = code }
        if let reviewDay { app.launchEnvironment["WC_TEST_REVIEW_USE_DAY"] = reviewDay }
        app.launch()
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons.matching(identifier: id).firstMatch
        reveal(button, id, scroll: !id.hasPrefix("notice."), file: file, line: line)
        XCTAssertTrue(button.wait(for: \.isEnabled, toEqual: true, timeout: timeout),
                      "\(id) is disabled", file: file, line: line)
        button.tap()
    }

    private func reveal(_ element: XCUIElement, _ name: String, scroll: Bool = true,
                        file: StaticString = #filePath, line: UInt = #line) {
        if !element.exists { _ = element.waitForExistence(timeout: timeout) }
        if scroll && !element.isHittable {
            let page = app.scrollViews.firstMatch
            for _ in 0..<4 {
                guard !element.isHittable, page.isHittable else { break }
                if element.exists && !element.frame.isEmpty && element.frame.midY < page.frame.midY {
                    page.swipeDown()
                } else {
                    page.swipeUp()
                }
            }
        }
        XCTAssertTrue(element.exists, "\(name) did not appear", file: file, line: line)
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: timeout),
                      "\(name) is not visible or hittable", file: file, line: line)
    }

    private func back(file: StaticString = #filePath, line: UInt = #line) {
        let button = app.navigationBars.buttons.firstMatch
        reveal(button, "Back button", scroll: false, file: file, line: line)
        button.tap()
    }

    private func enterWeight(_ value: String, atEnd: Bool = false,
                             file: StaticString = #filePath, line: UInt = #line) {
        let field = app.textFields["weight.input"]
        reveal(field, "weight.input", file: file, line: line)
        if atEnd {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        } else {
            field.tap()
        }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout),
                      "Weight input keyboard did not appear", file: file, line: line)
        field.typeText(value)
    }

    private func tapChart(x: CGFloat = 0.88, file: StaticString = #filePath, line: UInt = #line) {
        let chart = app.descendants(matching: .any).matching(identifier: "home.chart").firstMatch
        reveal(chart, "home.chart", file: file, line: line)
        chart.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.45)).tap()
        XCTAssertTrue(app.buttons["day.log"].waitForExistence(timeout: timeout), file: file, line: line)
    }

    private func waitForNotice(_ message: String, file: StaticString = #filePath, line: UInt = #line) {
        let notice = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@",
                                                          "notice.message", message)).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: timeout), "Expected notice: \(message)", file: file, line: line)
    }

    func testFreshSaveValidationUndoAndPersistence() {
        launch()
        tap("home.log")
        enterWeight("0")
        tap("weight.save")
        XCTAssertTrue(app.staticTexts["weight.error"].waitForExistence(timeout: timeout))
        XCTAssertEqual(app.textFields["weight.input"].value as? String, "0")
        enterWeight(XCUIKeyboardKey.delete.rawValue + "64.2", atEnd: true)
        tap("weight.save")
        XCTAssertTrue(app.staticTexts["notice.message"].waitForExistence(timeout: timeout))
        tap("notice.undo")
        XCTAssertTrue(app.staticTexts["No weigh-ins yet"].waitForExistence(timeout: timeout))
        tap("home.log")
        enterWeight("65")
        tap("weight.save")
        XCTAssertTrue(app.buttons["home.log"].waitForExistence(timeout: timeout))
        launch(reset: false)
        let latest = app.descendants(matching: .any).matching(identifier: "home.latestValue").firstMatch
        XCTAssertTrue(latest.waitForExistence(timeout: timeout))
        XCTAssertTrue(latest.label.contains("65"))
    }

    func testPeriodsRangeAndHistoricalDay() {
        launch(["-demo"])
        tap("home.period")
        XCTAssertTrue(app.buttons["Period ended today"].waitForExistence(timeout: timeout))
        tap("home.period")
        XCTAssertTrue(app.buttons["Period started today"].waitForExistence(timeout: timeout))
        tap("notice.undo")
        XCTAssertTrue(app.buttons["Period ended today"].waitForExistence(timeout: timeout))
        tap("home.period")
        tap("chart.unlock")
        tap("Use once")
        tap("range.week")
        tapChart()
        XCTAssertTrue(app.staticTexts["Weigh-in details"].exists)
        back()
        back()
        tap("home.dates")
        XCTAssertTrue(app.buttons["period.save"].waitForExistence(timeout: timeout))
    }

    func testHealthIndependentResults() {
        launch(["-demo", "-pro"])
        tap("home.health")
        tap("health.continue")
        XCTAssertTrue(app.staticTexts["health.result.weight"].waitForExistence(timeout: timeout))
        XCTAssertEqual(app.staticTexts["health.result.weight"].label, "12 records read")
        XCTAssertTrue(app.staticTexts["health.result.period"].waitForExistence(timeout: timeout))
        XCTAssertEqual(app.staticTexts["health.result.period"].label, "No records read yet")
    }

    func testMarkPastDateFromDayDetailAndUndo() {
        launch(["-pro"])
        tapChart()
        tap("day.mark")
        XCTAssertTrue(app.buttons["Mark period end"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["day.periodEdit"].exists)
        tap("notice.undo")
        XCTAssertTrue(app.buttons["Mark period start"].waitForExistence(timeout: timeout))
    }

    func testShareAndPresetUndo() {
        let preset = #"{"unit":"lb","range":"week","average":false,"appearance":"system"}"#
        let encoded = Data(preset.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        launch(["-demo", "-pro"], code: "WC1:\(encoded)\n")
        tap("home.share")
        tap("share.image")
        XCTAssertTrue(app.staticTexts["share.requested"].waitForExistence(timeout: timeout))
        back()
        tap("home.settings")
        tap("settings.preset")
        tap("preset.apply")
        waitForNotice("Settings applied")
        tap("notice.undo")
        waitForNotice("Undone")
        tap("notice.dismiss")
        XCTAssertTrue(app.staticTexts["notice.message"].waitForNonExistence(timeout: timeout))
    }

    func testProCSVExportOpensSystemSaveDirectly() {
        launch(["-demo", "-pro"])
        tap("home.settings")
        let export = app.buttons["settings.exportCSV"]
        reveal(export, "CSV export")
        let fields = app.staticTexts["settings.csvFields"]
        XCTAssertTrue(fields.exists)
        XCTAssertTrue(fields.label.contains("UTC time"))
        XCTAssertGreaterThanOrEqual(fields.frame.minY, export.frame.maxY - 1)
        export.tap()
        let save = app.buttons["Save"].firstMatch
        reveal(save, "System Save", scroll: false)
        save.tap()
        waitForNotice("CSV exported")
    }

    func testProShareShowsDatePickersBeforeAnyExpansion() {
        launch(["-demo", "-pro"])
        tap("home.share")
        for id in ["share.start", "share.end"] {
            let picker = app.descendants(matching: .any).matching(identifier: id).firstMatch
            reveal(picker, id, scroll: false)
        }
        XCTAssertFalse(app.buttons["share.range"].exists)
        tap("share.style")
        tap("share.image")
        XCTAssertTrue(app.staticTexts["share.requested"].waitForExistence(timeout: timeout))
    }

    func testFeedbackRowInFourLanguages() {
        for (language, title) in [("en", "Send Feedback"), ("zh-Hans", "意见反馈"),
                                   ("zh-Hant", "意見回饋"), ("ja", "ご意見・ご要望")] {
            launch(["-pro"], lang: language)
            tap("home.settings")
            if language == "ja" { XCTAssertTrue(app.staticTexts["Settings"].exists) }
            let row = app.descendants(matching: .any).matching(identifier: "settings.feedback").firstMatch
            reveal(row, "Feedback link")
            XCTAssertEqual(row.label, title)
            let email = app.staticTexts["settings.feedbackEmail"]
            reveal(email, "Feedback email")
            XCTAssertEqual(email.label, "2522855586@qq.com")
        }
    }

    func testReviewSeparatesBackfillFromLocalUseAndWaitsForIdle() {
        let requested = app.staticTexts["review.requested"]
        launch(["-demo", "-pro"], reviewDay: "2026-11-24")
        let historicalPositions: [CGFloat] = [0.25, 0.52, 0.86]
        for position in historicalPositions {
            tapChart(x: position)
            tap("day.log")
            enterWeight("67")
            tap("weight.save")
            waitForNotice("Saved")
            back()
            tap("notice.dismiss")
        }
        XCTAssertFalse(requested.waitForExistence(timeout: 3))

        launch(["-pro"], reset: false, reviewDay: "2026-11-25")
        tap("home.log")
        enterWeight("67")
        tap("weight.save")
        waitForNotice("Saved")
        XCTAssertFalse(requested.exists)
        tap("notice.undo")
        waitForNotice("Undone")
        tap("notice.dismiss")
        XCTAssertFalse(requested.waitForExistence(timeout: 3))

        tap("home.log")
        enterWeight("68")
        tap("weight.save")
        waitForNotice("Saved")
        tap("home.settings")
        tap("notice.dismiss")
        XCTAssertFalse(requested.waitForExistence(timeout: 3))
        back()
        XCTAssertTrue(requested.waitForExistence(timeout: timeout))

        launch(["-pro"], reset: false, reviewDay: "2026-11-26")
        tap("home.log")
        enterWeight("68")
        tap("weight.save")
        waitForNotice("Saved")
        tap("notice.dismiss")
        XCTAssertFalse(requested.waitForExistence(timeout: 3))
    }

    func testReviewAutomaticallyWaitsForSavedNoticeToDisappear() {
        launch(["-pro"], reviewDay: "2026-11-24")
        tap("home.log")
        enterWeight("67")
        tap("weight.save")
        waitForNotice("Saved")

        launch(["-pro"], reset: false, reviewDay: "2026-11-25")
        tap("home.log")
        enterWeight("68")
        tap("weight.save")
        waitForNotice("Saved")
        let requested = app.staticTexts["review.requested"]
        XCTAssertFalse(requested.exists)
        XCTAssertTrue(app.staticTexts["notice.message"].waitForNonExistence(timeout: timeout))
        XCTAssertTrue(requested.waitForExistence(timeout: timeout))
    }

    func testStoreScreenshots() throws {
        for lang in ["en", "zh-Hans", "zh-Hant"] {
            launch(["-demo", "-pro"], lang: lang)
            XCTAssertTrue(app.buttons["home.log"].waitForExistence(timeout: timeout))
            try shot("store-\(lang)-01-home")
            tap("home.log")
            enterWeight("65.2")
            try shot("store-\(lang)-02-log")
            back()
            tapChart()
            tap("day.periodEdit")
            XCTAssertTrue(app.buttons["period.save"].waitForExistence(timeout: timeout))
            try shot("store-\(lang)-03-period")
            back()
            back()
            tap("home.health")
            XCTAssertTrue(app.buttons["health.continue"].waitForExistence(timeout: timeout))
            try shot("store-\(lang)-04-health")
            back()
            tapChart()
            try shot("store-\(lang)-05-day")
        }
    }

    func testPaywallScreenshot() throws {
        launch(["-paywall"], lang: "zh-Hans")
        XCTAssertTrue(app.buttons["paywall.buy"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["paywall.title"].exists)
        XCTAssertTrue(app.buttons["paywall.close"].exists)
        XCTAssertTrue(app.buttons["paywall.restore"].exists)
        try shot("paid-01-paywall")
    }

    func testInitialPaywallIsDismissibleAndOnlyShownOnce() {
        launch(["-show-first-paywall"])
        XCTAssertTrue(app.buttons["paywall.close"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["home.log"].exists)
        tap("paywall.close")
        XCTAssertTrue(app.buttons["home.log"].waitForExistence(timeout: timeout))
        launch(["-show-first-paywall"], reset: false)
        XCTAssertTrue(app.buttons["home.log"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["paywall.close"].exists)
    }

    func testInitialPaywallSkipsExistingAndPurchasedUsers() {
        for access in ["-legacy", "-pro"] {
            launch(["-show-first-paywall", access])
            XCTAssertTrue(app.buttons["home.log"].waitForExistence(timeout: timeout))
            XCTAssertFalse(app.buttons["paywall.close"].exists)
        }
    }

    func testFreeRecordCapKeepsExistingRecordsEditable() {
        launch(["-demo"])
        tap("home.log")
        XCTAssertTrue(app.buttons["paywall.buy"].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.alerts["Use this Premium feature once for free"].exists)
        tap("paywall.close")
        tap("home.history")
        tap("history.open")
        tap("day.editWeight")
        XCTAssertTrue(app.buttons["weight.save"].waitForExistence(timeout: timeout))
        tap("weight.save")
        waitForNotice("Saved")
    }

    func testOneTimeChartAccessPersistsWithoutUsingHistoryAccess() {
        launch()
        tap("chart.unlock")
        tap("Cancel")
        tap("chart.unlock")
        tap("Use once")
        XCTAssertTrue(app.buttons["range.week"].waitForExistence(timeout: timeout))
        back()
        launch(reset: false)
        tap("chart.unlock")
        XCTAssertTrue(app.buttons["paywall.buy"].waitForExistence(timeout: timeout))
        tap("paywall.close")
        tap("home.history")
        tap("history.full")
        XCTAssertTrue(app.alerts["Use this Premium feature once for free"].waitForExistence(timeout: timeout))
    }

    private func shot(_ name: String) throws {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let path = ProcessInfo.processInfo.environment["SHOTS_DIR"] ?? ProcessInfo.processInfo.environment["TEST_RUNNER_SHOTS_DIR"] {
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try screenshot.pngRepresentation.write(to: directory.appendingPathComponent(name + ".png"))
            } catch {
            }
        }
    }
}

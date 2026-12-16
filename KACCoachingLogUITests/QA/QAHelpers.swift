import XCTest

/// QA 공용: 언어 고정 실행 · 온보딩 넘기기 · 화면 남기기.
extension XCTestCase {
    @discardableResult
    func qaLaunch(lang: String = "ko", locale: String = "ko_KR", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(\(lang))", "-AppleLocale", locale] + extra
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        return app
    }

    func qaRelaunch(_ app: XCUIApplication) {
        app.terminate()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
    }

    func qaDump(_ app: XCUIApplication, _ tag: String) {
        print("=== DUMP \(tag) ===\n" + app.debugDescription + "\n=== END \(tag) ===")
        qaShot(app, tag)
    }

    func qaShot(_ app: XCUIApplication, _ tag: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = tag
        a.lifetime = .keepAlways
        add(a)
    }
}

/// 코칭일지 화면 다루기 (한국어 고정).
extension XCTestCase {
    func qaSkipOnboarding(_ app: XCUIApplication) {
        let skip = app.buttons["건너뛰기"].firstMatch
        if skip.waitForExistence(timeout: 3) { skip.tap(); sleep(1) }
    }

    func qaUniqueName(_ prefix: String) -> String {
        "\(prefix)\(Int.random(in: 1000...9999))"
    }

    /// 메인 목록에서 그 고객 이름으로 시작하는 기록 줄을 찾는다(아래로 내리며).
    func qaFindRecord(_ app: XCUIApplication, _ name: String, swipes: Int = 8) -> XCUIElement? {
        let q = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ","))
        for _ in 0...swipes {
            if q.firstMatch.exists && q.firstMatch.isHittable { return q.firstMatch }
            app.collectionViews.firstMatch.swipeUp(velocity: .slow)
        }
        return q.firstMatch.exists ? q.firstMatch : nil
    }

    func qaScrollTop(_ app: XCUIApplication) {
        for _ in 0..<6 { app.collectionViews.firstMatch.swipeDown(velocity: .fast) }
    }

    /// 추가 ▸ 직접 입력 으로 고객 이름만 넣고 완료. 저장 뒤 열린 상세에서 메인으로 돌아온다.
    func qaAddManual(_ app: XCUIApplication, client: String) {
        app.buttons["추가"].firstMatch.tap()
        let manual = app.buttons["직접 입력"].firstMatch
        XCTAssertTrue(manual.waitForExistence(timeout: 5), "추가 메뉴에 '직접 입력'이 없다")
        manual.tap()
        let f = app.textFields["고객 이름"].firstMatch
        XCTAssertTrue(f.waitForExistence(timeout: 5), "직접 입력 화면에 고객 이름 칸이 없다")
        f.tap(); f.typeText(client)
        let done = app.buttons["완료"].firstMatch
        XCTAssertTrue(done.isEnabled, "고객 이름을 넣었는데 완료가 눌리지 않는다")
        done.tap()
        sleep(2)
        let back = app.buttons["뒤로"].firstMatch
        if back.waitForExistence(timeout: 3) { back.tap(); sleep(1) }
    }

    /// 메인의 '누적 코칭시간' 숫자(분).
    func qaTotalMinutes(_ app: XCUIApplication) -> Int? {
        qaScrollTop(app)
        let t = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]+시간 [0-9]+분$")).firstMatch
        guard t.waitForExistence(timeout: 3) else { return nil }
        let nums = t.label.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap { Int($0) }
        return nums.count == 2 ? nums[0] * 60 + nums[1] : nil
    }

    /// 기록 지우기: 밀어서 삭제 → 길게 눌러 삭제 → 상세 화면의 삭제 순으로 해 본다.
    @discardableResult
    func qaDeleteRecord(_ app: XCUIApplication, _ name: String) -> Bool {
        qaScrollTop(app)
        guard let cell = qaFindRecord(app, name) else { return false }
        cell.swipeLeft(); sleep(1)
        var del = app.buttons["삭제"].firstMatch
        if !del.exists {
            app.tap(); cell.press(forDuration: 1.2); sleep(1)
            del = app.buttons["삭제"].firstMatch
        }
        guard del.exists else { qaDump(app, "delete-not-found-\(name)"); return false }
        del.tap(); sleep(1)
        let confirm = app.sheets.buttons["삭제"].firstMatch
        if confirm.exists { confirm.tap() } else if app.alerts.buttons["삭제"].exists { app.alerts.buttons["삭제"].firstMatch.tap() }
        sleep(1)
        return true
    }
}

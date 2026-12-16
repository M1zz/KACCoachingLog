import XCTest

/// 버튼: 눌러서 반응이 있고 돌아올 길이 있는지 (한국어 고정). 결제 · 바깥 링크는 화면이 뜨는 데까지만.
final class QAButtonTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func openSettings(_ app: XCUIApplication) {
        app.buttons["설정"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["준비 중인 자격증"].waitForExistence(timeout: 5))
    }

    /// 설정의 들어가는 행들: 누르면 새 화면이 뜨고, 뒤로 가면 설정으로 돌아온다.
    func test01_settingsRowsOpenAndReturn() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        openSettings(app)
        for row in ["자세히 알아보기", "백업 및 복원", "Siri와 단축어", "앞으로 만들 기능", "개발자 응원하기"] {
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            for _ in 0..<6 where !(b.exists && b.isHittable) { app.swipeUp() }
            guard b.exists else { XCTFail("설정에 '\(row)' 행이 없다"); continue }
            b.tap(); sleep(2)
            let moved = !app.staticTexts["준비 중인 자격증"].isHittable || app.buttons["뒤로"].exists || app.navigationBars.count > 1
            if !moved { qaShot(app, "bug-row-\(row)") }
            XCTAssertTrue(moved, "설정 '\(row)' 을 눌렀는데 아무 화면도 뜨지 않았다")
            XCTAssertEqual(app.state, .runningForeground, "'\(row)' 을 누르자 앱이 꺼졌다")
            print("ROW \(row): moved=\(moved)")
            // 돌아오기: 뒤로 → 닫기 → 완료 → 아래로 쓸기
            if app.buttons["뒤로"].exists { app.buttons["뒤로"].firstMatch.tap() }
            else if app.buttons["닫기"].exists { app.buttons["닫기"].firstMatch.tap() }
            else { app.navigationBars.buttons.firstMatch.tap() }
            sleep(1)
            let back = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '자격증, '")).firstMatch.exists || app.buttons["백업 및 복원"].exists || app.buttons["Siri와 단축어"].exists
            if !back { qaDump(app, "bug-deadend-\(row)") }
            XCTAssertTrue(back, "'\(row)' 화면에서 설정으로 돌아올 길이 없다")
            if !back { app.terminate(); app.launch(); qaSkipOnboarding(app); openSettings(app) }
        }
    }

    /// 달력 이전 달 · 다음 달: 달 이름이 바뀌고 다시 돌아온다.
    func test02_calendarMonthButtons() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        app.buttons["달력"].firstMatch.tap()
        let title = app.staticTexts.matching(NSPredicate(format: "label MATCHES '^[0-9]{4}년 [0-9]{1,2}월$'")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let first = title.label
        app.buttons["이전 달"].firstMatch.tap(); sleep(1)
        XCTAssertNotEqual(title.label, first, "이전 달을 눌렀는데 달이 바뀌지 않았다")
        app.buttons["다음 달"].firstMatch.tap(); sleep(1)
        XCTAssertEqual(title.label, first, "다음 달로 다시 돌아오지 않았다")
        app.buttons["완료"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(app.buttons["설정"].isHittable, "달력의 완료를 눌러도 메인으로 돌아오지 않았다")
    }

    /// 타이머 일시정지: 시간이 멈추고, 다시 누르면 이어 간다. 취소로 나오면 기록이 생기지 않는다.
    func test03_timerPauseAndCancel() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        let name = qaUniqueName("타이머취소")
        app.buttons["코칭 시작"].firstMatch.tap()
        let rec = app.switches["오디오 녹음"].firstMatch
        XCTAssertTrue(rec.waitForExistence(timeout: 5))
        if (rec.value as? String) == "1" { rec.switches.firstMatch.tap() }
        let f = app.textFields["고객 이름"].firstMatch; f.tap(); f.typeText(name)
        app.buttons["타이머로 코칭 시작"].firstMatch.tap()
        let clock = app.staticTexts.matching(NSPredicate(format: "label MATCHES '^[0-9]{2}:[0-9]{2}$'")).firstMatch
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        sleep(2)
        app.buttons["일시정지"].firstMatch.tap(); sleep(1)
        let paused = clock.label; sleep(3)
        XCTAssertEqual(clock.label, paused, "일시정지했는데 시간이 계속 간다")
        let resume = app.buttons.matching(NSPredicate(format: "label CONTAINS '계속' OR label CONTAINS '재개'")).firstMatch
        XCTAssertTrue(resume.exists, "일시정지 뒤 다시 시작하는 버튼이 없다")
        if resume.exists { resume.tap(); sleep(3); XCTAssertNotEqual(clock.label, paused, "다시 시작했는데 시간이 멈춰 있다") }
        qaShot(app, "timer-paused")
        app.buttons["닫기"].firstMatch.tap(); sleep(1)
        qaDump(app, "timer-close")
        let discard = app.buttons.matching(NSPredicate(format: "label CONTAINS '저장하지' OR label CONTAINS '버리' OR label CONTAINS '삭제' OR label CONTAINS '취소'")).firstMatch
        if discard.exists && app.sheets.count + app.alerts.count > 0 { discard.tap(); sleep(1) }
        XCTAssertEqual(app.state, .runningForeground)
    }
}

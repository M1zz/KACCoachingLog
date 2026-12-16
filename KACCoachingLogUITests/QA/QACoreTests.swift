import XCTest

/// 핵심 기능 · 저장 (한국어). 테스트마다 새 고객 이름을 써서 서로 기대지 않는다.
final class QACoreTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// 직접 입력으로 지난 코칭을 넣으면 목록에 그 줄이 생기고 누적 시간이 50분 는다.
    func test01_manualEntryAddsRecordAndHours() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        let before = qaTotalMinutes(app) ?? -1
        let name = qaUniqueName("직접")
        qaAddManual(app, client: name)
        XCTAssertNotNil(qaFindRecord(app, name), "직접 입력한 \(name) 기록이 목록에 없다")
        let after = qaTotalMinutes(app) ?? -1
        if after != before + 50 { qaShot(app, "bug-total") }
        XCTAssertEqual(after, before + 50, "누적 코칭시간이 50분 늘어야 한다 (전 \(before)분, 후 \(after)분)")
        qaDeleteRecord(app, name)
    }

    /// 만든 기록이 앱을 강제로 끄고 다시 켠 뒤에도 남는다. 지운 기록은 다시 켜도 없다.
    func test02_recordSurvivesRelaunchAndDeleteSticks() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        let name = qaUniqueName("저장")
        qaAddManual(app, client: name)
        qaRelaunch(app); qaSkipOnboarding(app)
        XCTAssertNotNil(qaFindRecord(app, name), "다시 켠 뒤 \(name) 기록이 사라졌다")
        XCTAssertTrue(qaDeleteRecord(app, name), "기록을 지울 방법(밀기 · 길게 누르기)을 찾지 못했다")
        qaRelaunch(app); qaSkipOnboarding(app)
        XCTAssertNil(qaFindRecord(app, name, swipes: 4), "지운 \(name) 기록이 다시 켠 뒤 돌아왔다")
    }

    /// 기록을 고친 것(코칭형태 비대면)이 다시 켠 뒤에도 남는다.
    func test03_editSurvivesRelaunch() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        let name = qaUniqueName("수정")
        qaAddManual(app, client: name)
        guard let cell = qaFindRecord(app, name) else { return XCTFail("기록이 목록에 없다") }
        cell.tap(); sleep(2)
        var remote = app.buttons["비대면"].firstMatch
        for _ in 0..<4 where !(remote.exists && remote.isHittable) { app.swipeUp(); remote = app.buttons["비대면"].firstMatch }
        guard remote.exists else { qaDump(app, "edit-no-remote"); return XCTFail("상세 화면에 코칭형태(비대면) 고치는 칸이 없다") }
        remote.tap(); sleep(2)
        if app.buttons["뒤로"].exists { app.buttons["뒤로"].firstMatch.tap() }
        qaRelaunch(app); qaSkipOnboarding(app)
        guard let again = qaFindRecord(app, name) else { return XCTFail("다시 켠 뒤 기록이 없다") }
        XCTAssertTrue(again.label.contains("비대면"), "비대면으로 고친 것이 다시 켠 뒤 남지 않았다: \(again.label)")
        qaDeleteRecord(app, name)
    }

    /// 설정의 자격증 · 응시자 명이 다시 켠 뒤에도 남고, 목표가 그 자격증으로 바뀐다.
    func test04_settingsSurviveRelaunch() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        app.buttons["설정"].firstMatch.tap()
        let cred = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '자격증, '")).firstMatch
        XCTAssertTrue(cred.waitForExistence(timeout: 5))
        cred.tap(); app.buttons["ACC"].firstMatch.tap(); sleep(1)
        let field = app.textFields["응시자 명"].firstMatch
        field.tap()
        if let v = field.value as? String, !v.isEmpty, v != "응시자 명" { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count)) }
        field.typeText("큐에이응시자")
        app.buttons["완료"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'ACC 목표'")).firstMatch.exists, "ACC 로 바꿨는데 메인 목표가 ACC 가 아니다")
        qaRelaunch(app); qaSkipOnboarding(app)
        let ok = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'ACC 목표'")).firstMatch.waitForExistence(timeout: 5)
        if !ok { qaShot(app, "bug-cred-lost") }
        XCTAssertTrue(ok, "다시 켠 뒤 자격증이 ACC 로 남지 않았다")
        app.buttons["설정"].firstMatch.tap(); sleep(1)
        XCTAssertEqual(app.textFields["응시자 명"].firstMatch.value as? String, "큐에이응시자", "응시자 명이 다시 켠 뒤 남지 않았다")
        // 되돌리기
        app.buttons["자격증, ACC"].firstMatch.tap(); app.buttons["KAC"].firstMatch.tap(); sleep(1)
        app.buttons["완료"].firstMatch.tap()
    }

    /// 타이머로 코칭을 시작해 끝내면 기록이 생기고, 30분 미만이면 저장 전에 알려 준다.
    func test05_timerSessionSavesRecord() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        let name = qaUniqueName("타이머")
        app.buttons["코칭 시작"].firstMatch.tap()
        let rec = app.switches["오디오 녹음"].firstMatch
        XCTAssertTrue(rec.waitForExistence(timeout: 5))
        if (rec.value as? String) == "1" { rec.switches.firstMatch.tap() }
        let f = app.textFields["고객 이름"].firstMatch; f.tap(); f.typeText(name)
        app.buttons["타이머로 코칭 시작"].firstMatch.tap()
        let stop = app.buttons["종료 및 저장"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "타이머 화면이 뜨지 않았다")
        sleep(3)
        stop.tap()
        let warn = app.buttons["그래도 종료하고 저장"].firstMatch
        XCTAssertTrue(warn.waitForExistence(timeout: 5), "30분 미만으로 끝낼 때 알림이 없다")
        warn.tap(); sleep(2)
        if app.buttons["뒤로"].exists { app.buttons["뒤로"].firstMatch.tap() }
        if app.buttons["닫기"].exists { app.buttons["닫기"].firstMatch.tap() }
        qaRelaunch(app); qaSkipOnboarding(app)
        let cell = qaFindRecord(app, name)
        if cell == nil { qaDump(app, "bug-timer-missing") }
        XCTAssertNotNil(cell, "타이머로 끝낸 \(name) 기록이 다시 켠 목록에 없다")
        if cell != nil { qaDeleteRecord(app, name) }
    }

    /// 같은 시간에 두 코칭을 넣으면 작성 점검이 시간 겹침을 잡는다.
    func test06_checkCatchesOverlap() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        let a = qaUniqueName("겹침가"), b = qaUniqueName("겹침나")
        qaAddManual(app, client: a)
        qaAddManual(app, client: b)
        qaScrollTop(app)
        let overlap = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '겹'")).firstMatch
        var found = overlap.exists
        for _ in 0..<5 where !found { app.collectionViews.firstMatch.swipeUp(velocity: .slow); found = overlap.exists }
        if !found { qaDump(app, "bug-overlap") }
        XCTAssertTrue(found, "같은 시각 두 코칭을 넣었는데 시간 겹침 안내가 없다")
        qaDeleteRecord(app, a); qaDeleteRecord(app, b)
    }

    /// 내보내기: 응시자 명을 넣고 '공유용 파일 만들기'를 누르면 공유 창에 파일이 뜬다.
    func test07_exportMakesFile() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        let name = qaUniqueName("내보내기")
        qaAddManual(app, client: name)
        app.buttons["엑셀로 내보내기"].firstMatch.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        if (field.value as? String ?? "").isEmpty || (field.value as? String) == field.placeholderValue { field.tap(); field.typeText("큐에이") }
        let included = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '포함되는 코칭, '")).firstMatch
        XCTAssertTrue(included.exists && !included.label.hasSuffix(" 0건"), "기록이 있는데 내보내기에 포함되는 코칭이 0건이다: \(included.label)")
        // 엑셀 파일로 저장 → 파일 저장 창에 코칭일지 파일 이름이 뜬다.
        let save = app.buttons["엑셀 파일로 저장"].firstMatch
        for _ in 0..<4 where !save.isHittable { app.swipeUp() }
        save.tap()
        let fname = app.textFields["DOCPicker.filenameTextField"].firstMatch
        let saved = fname.waitForExistence(timeout: 10)
        if !saved { qaDump(app, "bug-export-save") }
        XCTAssertTrue(saved, "엑셀 파일로 저장을 눌렀는데 파일 저장 창이 뜨지 않았다")
        if saved {
            XCTAssertTrue((fname.value as? String ?? "").hasPrefix("코칭일지"), "저장할 파일 이름이 이상하다: \(String(describing: fname.value))")
            app.buttons["취소"].firstMatch.tap(); sleep(1)
        }
        // 공유: 첫 누름에 파일을 만들고, 버튼이 '공유 (…)' 로 바뀐 뒤 누르면 공유 창이 뜬다.
        let share = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '공유'")).firstMatch
        for _ in 0..<4 where !share.isHittable { app.swipeUp() }
        share.tap(); sleep(2)
        let sheet = app.otherElements["ActivityListView"].firstMatch
        if !sheet.exists { share.tap() }
        let ok = sheet.waitForExistence(timeout: 15)
        if !ok { qaDump(app, "bug-export") }
        XCTAssertTrue(ok, "공유를 눌렀는데 공유 창이 뜨지 않았다")
        if ok { qaShot(app, "export-share"); app.swipeDown(); sleep(1); if sheet.exists { app.buttons["닫기"].firstMatch.tap() } }
        sleep(1)
        if app.buttons["닫기"].exists { app.buttons["닫기"].firstMatch.tap() }
        qaDeleteRecord(app, name)
    }

    /// 달력: 오늘 넣은 코칭이 오늘 칸에 표시된다.
    func test08_calendarShowsToday() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        let name = qaUniqueName("달력")
        qaAddManual(app, client: name)
        app.buttons["달력"].firstMatch.tap(); sleep(2)
        let c = Calendar.current.dateComponents([.month, .day], from: Date())
        let today = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(c.month!)월 \(c.day!)일 ")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 5), "달력에 오늘 칸이 없다")
        XCTAssertNotEqual(today.value as? String, "코칭 없음", "오늘 코칭을 넣었는데 달력 오늘 칸이 '코칭 없음'이다")
        today.tap(); sleep(1)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
        for _ in 0..<5 where !row.exists { app.swipeUp(velocity: .slow) }
        let shown = row.exists
        if !shown { qaDump(app, "calendar-day") }
        XCTAssertTrue(shown, "달력에서 오늘을 눌렀는데 \(name) 코칭이 보이지 않는다")
        app.buttons["완료"].firstMatch.tap(); sleep(1)
        qaDeleteRecord(app, name)
    }

    /// 정리: 지금까지 QA 가 남긴 기록(iCloud 로 돌아오므로)을 지운다. 판정 없음.
    func test99_cleanup() {
        let app = qaLaunch(); qaSkipOnboarding(app)
        for prefix in ["탐색고객", "직접", "저장", "수정", "타이머", "겹침", "내보내기", "달력", "QA", "이름 없음", "No name", "Untitled"] {
            for _ in 0..<4 {
                qaScrollTop(app)
                let q = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS '2026-'", prefix))
                var found = false
                for _ in 0..<6 { if q.firstMatch.exists { found = true; break }; app.collectionViews.firstMatch.swipeUp(velocity: .slow) }
                guard found else { break }
                let label = q.firstMatch.label
                let name = String(label.split(separator: ",").first ?? "")
                print("CLEANUP \(name): \(qaDeleteRecord(app, name))")
            }
        }
    }
}

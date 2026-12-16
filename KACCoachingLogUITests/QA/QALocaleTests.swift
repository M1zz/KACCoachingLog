import XCTest

/// 다국어: 주요 화면을 돌며 그 언어가 아닌 글자 · 키 이름 그대로인 글을 모은다.
/// 문구가 아니라 자리(내비 막대 버튼 순서) · 종류로 찾는다.
final class QALocaleTests: XCTestCase {
    private var problems: [String] = []

    private func scan(_ app: XCUIApplication, _ screen: String, foreignHangul: Bool, lang: String) {
        sleep(1)
        qaShot(app, "\(lang)-\(screen)")
        let dump = app.debugDescription
        print("=== DUMP \(lang)-\(screen) ===\n\(dump)\n=== END \(lang)-\(screen) ===")
        let re = try! NSRegularExpression(pattern: "(label|placeholderValue): '([^']*)'")
        for m in re.matches(in: dump, range: NSRange(dump.startIndex..., in: dump)) {
            guard let r = Range(m.range(at: 2), in: dump) else { continue }
            let t = String(dump[r])
            if foreignHangul, t.range(of: "[가-힣]", options: .regularExpression) != nil { problems.append("[\(screen)] 한글: \(t)") }
            if t.range(of: "^[a-z][a-zA-Z0-9]*(\\.[a-zA-Z0-9_]+)+$", options: .regularExpression) != nil { problems.append("[\(screen)] 키 그대로: \(t)") }
            if t.range(of: "(^|[^0-9])1 [a-z]+s([^a-z]|$)", options: .regularExpression) != nil { problems.append("[\(screen)] 복수형: \(t)") }
        }
    }

    /// 내비 막대 오른쪽 버튼들(코칭 시작 · 추가 · 달력 · 내보내기 · 설정 순).
    private func navButtons(_ app: XCUIApplication) -> [XCUIElement] {
        let bar = app.navigationBars.firstMatch
        return bar.buttons.allElementsBoundByIndex.filter { $0.frame.minX > 100 }.sorted { $0.frame.minX < $1.frame.minX }
    }

    private func closeSheet(_ app: XCUIApplication) {
        // 시트 맨 위 왼쪽(닫기 · 취소) 또는 오른쪽(완료) 버튼.
        let candidates = app.buttons.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.minY > 70 && $0.frame.minY < 100 && ($0.frame.minX < 40 || $0.frame.minX > 360) }
        let left = candidates.first { $0.frame.minX < 40 }
        if let b = left ?? candidates.last(where: { $0.isEnabled }) { b.tap() } else { app.swipeDown(velocity: .fast) }
        sleep(1)
        // 아직 시트 안이면(키보드 · 내려간 막대 등) 한 번 더 닫는다.
        for _ in 0..<2 where navButtons(app).count != 5 {
            if app.keyboards.count > 0 { app.swipeDown(velocity: .fast) }
            app.swipeDown(velocity: .fast); sleep(1)
            let again = app.buttons.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.minY > 70 && $0.frame.minY < 100 && $0.frame.minX < 40 }
            again.first?.tap(); sleep(1)
        }
    }

    private func walk(lang: String, locale: String, foreignHangul: Bool) {
        let app = qaLaunch(lang: lang, locale: locale)
        sleep(2)
        // 온보딩이 떠 있으면 왼쪽 위 버튼(건너뛰기)으로 넘긴다.
        let onbSkip = app.buttons.allElementsBoundByIndex.first { $0.frame.minX < 40 && $0.frame.minY > 70 && $0.frame.minY < 100 && $0.isHittable }
        if app.staticTexts.matching(NSPredicate(format: "label MATCHES '.*[0-9].*[0-9].*'")).count > 0, let s = onbSkip, navButtons(app).isEmpty == false, s.label != navButtons(app).first?.label { s.tap(); sleep(1) }
        scan(app, "main", foreignHangul: foreignHangul, lang: lang)
        var nb = navButtons(app)
        XCTAssertEqual(nb.count, 5, "[\(lang)] 메인 위 버튼이 5개가 아니다")
        guard nb.count == 5 else { return }
        // 코칭 시작
        nb[0].tap(); scan(app, "start", foreignHangul: foreignHangul, lang: lang); closeSheet(app)
        // 추가 ▸ 메뉴 ▸ 첫 항목(직접 입력)
        nb = navButtons(app); guard nb.count == 5 else { return XCTFail("[\(lang)] 시트를 닫은 뒤 메인 위 버튼이 \(nb.count)개") }; nb[1].tap(); sleep(1); scan(app, "addMenu", foreignHangul: foreignHangul, lang: lang)
        let menuFirst = app.buttons["square.and.pencil"].firstMatch
        if menuFirst.exists {
            menuFirst.tap(); scan(app, "manual", foreignHangul: foreignHangul, lang: lang)
            app.swipeUp(); scan(app, "manual2", foreignHangul: foreignHangul, lang: lang)
            closeSheet(app)
            // 닫으면 '작성 중' 초안이 남을 수 있다 → 정리 테스트가 지운다.
        } else { app.tap() }
        nb = navButtons(app); guard nb.count == 5 else { return XCTFail("[\(lang)] 시트를 닫은 뒤 메인 위 버튼이 \(nb.count)개") }; nb[2].tap(); scan(app, "calendar", foreignHangul: foreignHangul, lang: lang); closeSheet(app)
        nb = navButtons(app); guard nb.count == 5 else { return XCTFail("[\(lang)] 시트를 닫은 뒤 메인 위 버튼이 \(nb.count)개") }; nb[3].tap(); scan(app, "export", foreignHangul: foreignHangul, lang: lang)
        app.swipeUp(); app.swipeUp(); scan(app, "export2", foreignHangul: foreignHangul, lang: lang); closeSheet(app)
        nb = navButtons(app); guard nb.count == 5 else { return XCTFail("[\(lang)] 시트를 닫은 뒤 메인 위 버튼이 \(nb.count)개") }; nb[4].tap(); scan(app, "settings", foreignHangul: foreignHangul, lang: lang)
        app.swipeUp(); scan(app, "settings2", foreignHangul: foreignHangul, lang: lang)
        app.swipeUp(); scan(app, "settings3", foreignHangul: foreignHangul, lang: lang)
        app.swipeUp(); scan(app, "settings4", foreignHangul: foreignHangul, lang: lang)
        closeSheet(app)
        XCTAssertTrue(app.state == .runningForeground, "[\(lang)] 화면을 도는 중 앱이 꺼졌다")
        let uniq = Array(Set(problems)).sorted()
        for p in uniq { print("LOCALE_PROBLEM \(lang) \(p)") }
        XCTAssertTrue(uniq.isEmpty, "[\(lang)] 번역 문제 \(uniq.count)건: \(uniq.prefix(15).joined(separator: " | "))")
    }

    func testEnglishUS() { walk(lang: "en-US", locale: "en_US", foreignHangul: true) }
    func testKorean() { walk(lang: "ko", locale: "ko_KR", foreignHangul: false) }
}

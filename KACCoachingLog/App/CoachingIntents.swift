//
//  CoachingIntents.swift
//  KACCoachingLog
//
//  코칭 기록을 Siri · Spotlight · 단축어가 알아보게 한다.
//
//  - "코칭일지 세션 녹음 시작" — 코칭이 시작되면 말로 녹음 화면을 연다.
//    녹음은 사용자가 화면에서 직접 시작한다(상대의 동의를 확인하는 자리라 자동으로 켜지 않는다).
//  - Spotlight · Siri: 코칭 기록마다 고객 이름 · 주제 · 메모를 싣는다(iOS 18+). 누르면 그 기록이 열린다.
//    앱 잠금을 켜 두면 기록을 내보이지 않는다 — 잠금 밖에서 고객 이름이 보이면 안 된다.
//  - 단축어: 기간으로 코칭 기록 찾기 · 기록의 대화 글 가져오기 · 제출용 코칭일지 파일 만들기.
//    고객 이름 · 대화가 담기니 셋 다 기기 잠금을 푼 뒤에만 돈다.
//

import AppIntents
import CoreSpotlight
import Foundation
import SwiftData
import UniformTypeIdentifiers

@MainActor @Observable
final class SiriRouter {
    static let shared = SiriRouter()
    /// 늘어날 때마다 첫 화면이 녹음 화면을 연다.
    var recordingRequest = 0
    /// 열어 달라는 코칭 기록. 첫 화면이 고르고 비운다.
    var sessionID: UUID?
}

// MARK: - 녹음

struct OpenRecordingIntent: AppIntent {
    static let title = LocalizedStringResource("세션 녹음", comment: "Siri: open the coaching session recorder")
    static let description = IntentDescription(
        LocalizedStringResource("코칭 세션 녹음 화면을 엽니다.", comment: "Siri: open recording description")
    )
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        SiriRouter.shared.recordingRequest &+= 1
        return .result()
    }
}

// MARK: - 코칭 기록

struct SessionEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("코칭 기록", comment: "Siri/Spotlight: one logged coaching session")
    )
    static let defaultQuery = SessionQuery()

    let id: UUID
    let title: String
    let date: String
    /// 고객 이름 · 주제 · 메모. 검색 · 색인에 쓴다.
    let text: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(date)")
    }

    init(_ session: CoachingSession) {
        id = session.uuid
        title = session.displayTitle
        date = session.startDate.formatted(date: .abbreviated, time: .shortened)
        text = (session.clientNames + [session.topic, session.notes])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

@available(iOS 18.0, macOS 15.0, *)
extension SessionEntity: IndexedEntity {
    var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        set.textContent = text
        return set
    }
}

struct SessionQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [SessionEntity] {
        let wanted = Set(identifiers)
        return CoachingLibrary.sessions().filter { wanted.contains($0.uuid) }.map(SessionEntity.init)
    }

    func entities(matching string: String) async throws -> [SessionEntity] {
        CoachingLibrary.search(string)
    }

    /// 최근 코칭부터.
    func suggestedEntities() async throws -> [SessionEntity] {
        CoachingLibrary.sessions().prefix(20).map(SessionEntity.init)
    }
}

/// 코칭 기록을 연다. Spotlight · Siri 결과를 누르면 여기로 온다.
struct OpenSessionIntent: OpenIntent {
    static let title = LocalizedStringResource("코칭 기록 열기", comment: "Siri/Spotlight: open a logged coaching session")
    static let description = IntentDescription(
        LocalizedStringResource("고른 코칭 기록을 앱에서 엽니다.", comment: "Siri: open session description")
    )

    @Parameter(title: LocalizedStringResource("코칭 기록", comment: "Siri: session parameter"),
               description: LocalizedStringResource("열 코칭 기록. 고객 이름이나 주제로 찾습니다.", comment: "Siri: session parameter description"))
    var target: SessionEntity

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        SiriRouter.shared.sessionID = target.id
        return .result()
    }
}

// MARK: - 찾기 · 대화 글 · 코칭일지 파일

enum CoachingIntentError: Error, CustomLocalizedStringResourceConvertible {
    case locked
    case notFound
    case noTranscript
    case noSessions

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .locked: LocalizedStringResource("앱 잠금이 켜져 있어 코칭 기록을 꺼내지 않아요.", comment: "Siri: app lock is on, records are hidden")
        case .notFound: LocalizedStringResource("그 코칭 기록을 찾지 못했어요.", comment: "Siri: the chosen session no longer exists")
        case .noTranscript: LocalizedStringResource("이 코칭 기록에는 대화 글이 없어요.", comment: "Siri: the session has no transcript")
        case .noSessions: LocalizedStringResource("그 기간에는 코칭 기록이 없어요.", comment: "Siri: no sessions in the chosen period")
        }
    }
}

/// "코칭일지에서 코칭 기록 찾기" — 고른 기간(끝 날 포함)의 기록, 최근 것부터. 고객 이름 · 주제로 거를 수 있다.
struct FindSessionsIntent: AppIntent {
    static let title = LocalizedStringResource("코칭 기록 찾기", comment: "Siri: find coaching sessions in a period")
    static let description = IntentDescription(
        LocalizedStringResource("고른 기간의 코칭 기록을 최근 것부터 가져옵니다. 기간을 비우면 모든 기록이고, 고객 이름이나 주제로 거를 수 있어요.", comment: "Siri: find sessions description")
    )
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("시작 날짜", comment: "Siri: period start parameter"))
    var from: Date?

    @Parameter(title: LocalizedStringResource("끝 날짜", comment: "Siri: period end parameter"))
    var to: Date?

    @Parameter(title: LocalizedStringResource("고객 이름이나 주제", comment: "Siri: optional keyword filter parameter"))
    var keyword: String?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$from)부터 \(\.$to)까지 코칭 기록 찾기") {
            \.$keyword
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[SessionEntity]> & ProvidesDialog {
        guard !CoachingLibrary.isLocked else { throw CoachingIntentError.locked }
        var found = CoachingLibrary.sessions(from: from, to: to).map(SessionEntity.init)
        if let query = keyword?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
            found = found.filter { $0.text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        guard !found.isEmpty else { throw CoachingIntentError.noSessions }
        return .result(value: found,
                       dialog: IntentDialog(LocalizedStringResource("코칭 기록 \(found.count)개를 찾았어요.", comment: "Siri: number of sessions found")))
    }
}

/// 코칭 기록의 대화 글(녹음을 글로 바꾼 것). 요약 · 메모로 이어 보내라고.
struct GetTranscriptIntent: AppIntent {
    static let title = LocalizedStringResource("대화 글 가져오기", comment: "Siri: get the transcript of a session")
    static let description = IntentDescription(
        LocalizedStringResource("고른 코칭 기록의 녹음을 글로 바꾼 대화를 가져옵니다.", comment: "Siri: get transcript description")
    )
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("코칭 기록", comment: "Siri: session parameter"),
               requestValueDialog: IntentDialog(LocalizedStringResource("어느 코칭 기록의 대화 글을 가져올까요?", comment: "Siri: asks which session")))
    var session: SessionEntity

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$session) 대화 글 가져오기")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard !CoachingLibrary.isLocked else { throw CoachingIntentError.locked }
        guard let found = CoachingLibrary.sessions().first(where: { $0.uuid == session.id }) else {
            throw CoachingIntentError.notFound
        }
        let text = found.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw CoachingIntentError.noTranscript }
        return .result(value: text,
                       dialog: IntentDialog(LocalizedStringResource("‘\(found.displayTitle)’ 대화 글을 가져왔어요.", comment: "Siri: transcript fetched. Argument is the session title")))
    }
}

/// 제출용 코칭일지 파일 — 내보내기 화면과 같은 파일(CoachingLogFile)을 응시자 이름 · 인증 설정 그대로 만든다.
struct MakeCoachingLogIntent: AppIntent {
    static let title = LocalizedStringResource("코칭일지 파일 만들기", comment: "Siri: make the coaching log file to submit")
    static let description = IntentDescription(
        LocalizedStringResource("고른 기간의 코칭 기록으로 제출용 코칭일지 파일을 만듭니다. 한국코치협회는 엑셀, ICF는 CSV예요. 기간을 비우면 모든 기록입니다.", comment: "Siri: make log file description")
    )
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: LocalizedStringResource("시작 날짜", comment: "Siri: period start parameter"))
    var from: Date?

    @Parameter(title: LocalizedStringResource("끝 날짜", comment: "Siri: period end parameter"))
    var to: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$from)부터 \(\.$to)까지 코칭일지 파일 만들기")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        guard !CoachingLibrary.isLocked else { throw CoachingIntentError.locked }
        let sessions = CoachingLibrary.sessions(from: from, to: to)
        guard !sessions.isEmpty else { throw CoachingIntentError.noSessions }
        let defaults = UserDefaults.standard
        let file = CoachingLogFile(
            candidateName: defaults.string(forKey: AppSettings.candidateNameKey) ?? "",
            certification: Certification(rawValue: defaults.string(forKey: AppSettings.certificationKey) ?? "") ?? .kac,
            entries: sessions.map(\.logEntry)
        )
        let result = IntentFile(data: file.data(),
                                filename: "\(file.fileName()).\(file.fileExtension)",
                                type: file.isICF ? .commaSeparatedText : .xlsxSpreadsheet)
        return .result(value: result,
                       dialog: IntentDialog(LocalizedStringResource("코칭 기록 \(sessions.count)개로 코칭일지 파일을 만들었어요.", comment: "Siri: log file made. Argument is the number of sessions")))
    }
}

// MARK: - Siri 문구

struct CoachingLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenRecordingIntent(),
            phrases: ["Record a session in \(.applicationName)", "Start a coaching session in \(.applicationName)"],
            shortTitle: "Record Session",
            systemImageName: "mic"
        )
        AppShortcut(
            intent: MakeCoachingLogIntent(),
            phrases: ["Make a log file in \(.applicationName)", "Export \(.applicationName)", "Make an Excel file in \(.applicationName)"],
            shortTitle: "코칭일지 파일 만들기",
            systemImageName: "tablecells"
        )
        AppShortcut(
            intent: FindSessionsIntent(),
            phrases: ["Find sessions in \(.applicationName)"],
            shortTitle: "코칭 기록 찾기",
            systemImageName: "magnifyingglass"
        )
        AppShortcut(
            intent: GetTranscriptIntent(),
            phrases: ["Get a session transcript from \(.applicationName)"],
            shortTitle: "대화 글 가져오기",
            systemImageName: "text.quote"
        )
    }
}

// MARK: - 읽기 · 색인

enum CoachingLibrary {
    /// 저장한 코칭 기록, 최근 것부터. '작성 중'은 뺀다. 앱 잠금을 켰으면 아무것도 내보이지 않는다.
    static func sessions() -> [CoachingSession] {
        guard !isLocked else { return [] }
        let descriptor = FetchDescriptor<CoachingSession>(
            predicate: #Predicate { !$0.isDraft },
            sortBy: [SortDescriptor(\.startDate, order: .reverse)]
        )
        return (try? ModelContext(KACCoachingLogApp.container).fetch(descriptor)) ?? []
    }

    static var isLocked: Bool { UserDefaults.standard.bool(forKey: AppSettings.appLockKey) }

    /// 고른 기간(날짜 단위, 끝 날 포함)의 기록. 비운 쪽은 끝없이 — 내보내기 화면의 기간과 같은 규칙.
    static func sessions(from start: Date?, to end: Date?) -> [CoachingSession] {
        let calendar = Calendar.current
        let lower = start.map { calendar.startOfDay(for: $0) } ?? .distantPast
        let upper = end.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) } ?? .distantFuture
        return sessions().filter { $0.startDate >= lower && $0.startDate < upper }
    }

    /// 고객 이름 · 주제 · 메모에서 찾는다(대소문자 · 악센트 무시).
    static func search(_ raw: String) -> [SessionEntity] {
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return sessions().map(SessionEntity.init)
            .filter { $0.text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Spotlight 에 싣는 기록을 지금 것에 맞춘다. 앱을 열 때와 뒤로 보낼 때 부른다.
    static func reindex() async {
        guard #available(iOS 18.0, macOS 15.0, *) else { return }
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: SessionEntity.self)
        try? await index.indexAppEntities(sessions().map(SessionEntity.init))
    }
}

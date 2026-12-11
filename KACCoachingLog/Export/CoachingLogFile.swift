import Foundation

/// 제출용 코칭일지 파일 하나 — 내보내기 화면과 단축어가 같은 파일을 만든다.
/// 한국코치협회 인증이면 코칭일지 엑셀(.xlsx), ICF 인증이면 코칭 로그 CSV.
struct CoachingLogFile {
    var candidateName: String
    var certification: Certification
    var entries: [LogEntry]
    var includeExampleRows = false

    var isICF: Bool { certification.body == .icf }

    var fileExtension: String { isICF ? "csv" : "xlsx" }

    /// 예: 코칭일지_홍길동_20261211, ICF_Coaching_Log_홍길동_20261211
    func fileName(on date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let name = candidateName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>"))
            .joined()
        let suffix = name.isEmpty ? "" : "_\(name)"
        let prefix = isICF ? "ICF_Coaching_Log" : "코칭일지"
        return "\(prefix)\(suffix)_\(formatter.string(from: date))"
    }

    func data() -> Data {
        if isICF {
            return ICFLogBuilder(candidateName: candidateName, entries: entries).build()
        }
        return KACWorkbookBuilder(
            candidateName: candidateName,
            entries: entries,
            includeExampleRows: includeExampleRows
        ).build()
    }
}

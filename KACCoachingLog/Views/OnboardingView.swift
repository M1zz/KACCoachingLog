import QuickLook
import SwiftUI
import LeeoKit

/// 처음 설치한 사람에게 한 번 — 예시 코칭 하나를 실제 입력 칸으로 적어 보고, 그 한 줄이 엑셀 코칭일지에 들어가는 걸 본다.
/// 예시는 저장하지 않는다. 엑셀 미리 보기도 임시 파일이라 닫으면 지운다.
struct OnboardingView: View {
    /// 마지막 단계에서 '첫 코칭 기록하기'를 눌렀을 때.
    let onStart: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppSettings.certificationKey) private var certification: Certification = .kac
    @AppStorage(AppSettings.candidateNameKey) private var candidateName = ""

    @State private var step = 0
    // 예시 코칭 — 실제 입력 칸(ParticipantsEditor)에 그대로 묶인다.
    @State private var kind: SessionKind = .paid
    @State private var groupSize = 1
    @State private var clientNames = [String(localized: "김민준", comment: "Onboarding sample client name")]
    @State private var ctcComposition: CTCComposition = .oneOnOne
    @State private var ctcLicenseNumber = ""
    @State private var minutes = 50
    @State private var previewURL: URL?

    private let stepCount = 3

    private var sampleEntry: LogEntry {
        let calendar = Calendar.current
        let start = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: Date()) ?? Date()
        return LogEntry(start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60)),
                        clientNames: clientNames, groupSize: groupSize, kind: kind,
                        ctcComposition: ctcComposition, ctcLicenseNumber: ctcLicenseNumber)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("\(stepCount)단계 중 \(step + 1)단계")
                        .font(.body)
                        .foregroundStyle(.secondary)
                    Text(title)
                        .font(.title2.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(message)
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)

                switch step {
                case 0: sessionStep
                case 1: exportStep
                default: startStep
                }
            }
            .formStyle(.grouped)
            .animation(reduceMotion ? nil : .default, value: step)
            .toolbar {
                if step < stepCount - 1 {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("건너뛰기") { finish(completed: false) }
                            .keyboardShortcut(.cancelAction)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { actions }
        }
        .quickLookPreview($previewURL)
        .interactiveDismissDisabled()
        .onDisappear(perform: removePreviewFile)
        #if os(macOS)
        .frame(width: 460, height: 620)
        #endif
    }

    private var title: LocalizedStringKey {
        switch step {
        case 0: "코칭 하나를 적어 보세요"
        case 1: "엑셀 코칭일지가 채워져요"
        default: "이제 내 코칭을 기록하세요"
        }
    }

    private var message: LocalizedStringKey {
        switch step {
        case 0: "예시 코칭이에요. 고객 이름이나 코칭 시간을 바꾸면 누적 시간이 바로 바뀌어요. 저장되지는 않아요."
        case 1: "방금 적은 코칭이 협회 양식의 한 줄로 들어가요. 합계도 저절로 채워져요."
        default: "‘코칭 시작’을 누르면 녹음하며 시간이 적히고, 지난 코칭은 직접 입력할 수 있어요."
        }
    }

    // MARK: 1단계 — 실제 입력 칸으로 예시 코칭 적기

    @ViewBuilder
    private var sessionStep: some View {
        ParticipantsEditor(kind: $kind, groupSize: $groupSize, clientNames: $clientNames,
                           ctcComposition: $ctcComposition, ctcLicenseNumber: $ctcLicenseNumber,
                           knownClients: [])
        Section {
            Stepper(value: $minutes, in: KACValidator.minSessionMinutes...KACValidator.maxSessionMinutes, step: 10) {
                LabeledContent("코칭 시간", value: String(localized: "\(minutes)분"))
            }
            Picker("구분", selection: $kind) {
                ForEach([SessionKind.paid, .free]) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
        }
        Section {
            let entry = sampleEntry
            let issues = KACValidator.validate(entry: entry, certification: certification)
            SummaryCard(summary: KACSummary(entries: [entry], certification: certification),
                        certification: certification,
                        errorCount: issues.filter { $0.severity == .error }.count,
                        warningCount: issues.filter { $0.severity == .warning }.count)
        }
    }

    // MARK: 2단계 — 실제 내보내기 코드로 만든 엑셀 미리 보기

    @ViewBuilder
    private var exportStep: some View {
        Section("코칭일지에 들어갈 내용") {
            SheetRowPreview(entry: sampleEntry)
        }
        Section {
            Button {
                previewURL = makePreviewFile()
            } label: {
                Label(isICF ? "CSV 파일 미리 보기" : "엑셀 파일 미리 보기", systemImage: "tablecells")
            }
        } footer: {
            Text("실제 기록은 목록 위의 ‘엑셀로 내보내기’에서 파일로 저장해요.")
        }
    }

    // MARK: 3단계 — 내 것으로 시작

    private var startStep: some View {
        Section {
            Label("코칭 시작: 녹음하며 시작과 끝 시각을 적어요", systemImage: "record.circle")
            Label("직접 입력: 지난 코칭을 칸마다 채워요", systemImage: "square.and.pencil")
            Label("엑셀로 내보내기: 협회 양식 그대로 저장해요", systemImage: "square.and.arrow.up")
        }
    }

    // MARK: 아래 단추

    private var actions: some View {
        VStack(spacing: 8) {
            if step < stepCount - 1 {
                Button {
                    step += 1
                } label: {
                    Text("다음").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            } else {
                Button {
                    finish(completed: true)
                    onStart()
                } label: {
                    Text("첫 코칭 기록하기").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                Button("나중에") { finish(completed: true) }
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .controlSize(.large)
        .padding()
        .background(.bar)
    }

    // MARK: Actions

    private var isICF: Bool { certification.body == .icf }

    private func finish(completed: Bool) {
        LeeoAnalyticsCenter.track(.custom(name: completed ? "onboarding_completed" : "onboarding_skipped", parameters: [:]))
        dismiss()
    }

    /// 내보내기와 같은 코드로 파일을 만들어 임시 폴더에 둔다 — 미리 보기용. 닫으면 지운다.
    private func makePreviewFile() -> URL? {
        let name = candidateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(localized: "이하늘", comment: "Onboarding sample candidate name")
            : candidateName
        let entries = [sampleEntry]
        let data = isICF
            ? ICFLogBuilder(candidateName: name, entries: entries).build()
            : KACWorkbookBuilder(candidateName: name, entries: entries).build()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(String(localized: "코칭일지_예시"))
            .appendingPathExtension(isICF ? "csv" : "xlsx")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    private func removePreviewFile() {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(String(localized: "코칭일지_예시"))
        for ext in ["xlsx", "csv"] {
            try? FileManager.default.removeItem(at: base.appendingPathExtension(ext))
        }
    }
}

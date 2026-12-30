import SwiftData
import SwiftUI
import LeeoKit
import AppIntents
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TranscriptionCenter.self) private var transcriptionCenter
    @Query(filter: #Predicate<CoachingSession> { !$0.isDraft }, sort: \CoachingSession.startDate, order: .reverse)
    private var sessions: [CoachingSession]
    /// 직접 입력하다 만 기록 — 목록 맨 위에서 이어 쓴다.
    @Query(filter: #Predicate<CoachingSession> { $0.isDraft }, sort: \CoachingSession.createdAt)
    private var drafts: [CoachingSession]

    @AppStorage(AppSettings.candidateNameKey) private var candidateName = ""
    @AppStorage(AppSettings.trainingStartKey) private var trainingStart = 0.0
    @AppStorage(AppSettings.certificationKey) private var certification: Certification = .kac
    @AppStorage(AppSettings.autoTranscribeKey) private var autoTranscribe = true
    @AppStorage(AppSettings.requireOnDeviceKey) private var requireOnDevice = true
    @AppStorage(AppSettings.backupAudioKey) private var backupAudio = false

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.foldLayout) private var fold
    #endif
    /// 좁은 화면에서 목록과 자세히 중 어느 쪽을 보이나(접힌 화면에서 사용자가 고른 것).
    @State private var compactColumn: NavigationSplitViewColumn = .sidebar

    @State private var selectedID: UUID?
    /// iPad portrait shows the list next to the detail instead of hiding it.
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var showRecording = false
    /// 설정 ▸ 앞으로 만들 기능의 '새 디자인' 스위치. 꺼져 있으면(기본) 지금 짜임 — 코칭 시작 · 추가 · 내보내기가 위 도구 막대에 있다.
    @AppStorage(LeeoPreview.key("design.new")) private var newDesign = false
    /// Siri · Spotlight 로 들어온 요청 (→ App/CoachingIntents.swift)
    @Bindable private var siriRouter = SiriRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var showExport = false
    @State private var showCalendar = false
    /// 직접 입력 중인 '작성 중' 기록. 있으면 입력 화면이 뜬다.
    @State private var editingDraft: CoachingSession?
    @State private var showSettings = false
    @State private var showAudioImporter = false
    @State private var alertMessage: String?
    @State private var pendingDelete: CoachingSession?
    @State private var didRecover = false
    /// 처음 설치한 사람에게만 한 번 보이는 안내. 기존 사용자는 켤 때 본 것으로 적는다.
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var showOnboarding = false
    /// 안내 끝에서 '첫 코칭 기록하기'를 눌렀다 — 안내가 다 닫힌 뒤 직접 입력을 연다(시트 둘이 겹치지 않게).
    @State private var startAfterOnboarding = false

    private var entries: [LogEntry] { sessions.map(\.logEntry) }

    private var selectedSession: CoachingSession? {
        guard let selectedID else { return nil }
        return sessions.first { $0.uuid == selectedID }
    }

    private var knownClients: [KnownClient] { KnownClient.list(from: sessions) }

    var body: some View {
        let issues = KACValidator.validate(
            entries: entries,
            candidateName: candidateName,
            certification: certification,
            trainingStartDate: AppSettings.trainingStartDate(trainingStart)
        )
        foldSplit {
            NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: compactColumnBinding) {
                sidebar(issues: issues)
            } detail: {
                if isUnfolded {
                    // 펼친 화면에서는 자세히가 옆 판에 선다. 여기서 또 그리지 않는다.
                    Color.clear
                } else {
                    detailContent
                }
            }
            .navigationSplitViewStyle(.balanced)
        }
        .onChange(of: siriRouter.recordingRequest, initial: true) { _, request in
            if request > 0 { showRecording = true }
        }
        .onChange(of: siriRouter.sessionID, initial: true) { _, id in
            guard let id else { return }
            selectedID = id
            siriRouter.sessionID = nil
        }
        // 앱을 열 때와 뒤로 보낼 때 Spotlight 의 코칭 기록을 지금 것에 맞춘다.
        .onChange(of: scenePhase) { _, phase in
            if phase != .inactive { Task { await CoachingLibrary.reindex() } }
        }
        .sheet(isPresented: $showRecording) {
            RecordingView(knownClients: knownClients) { session in
                selectedID = session.uuid
            }
            .largeSheetOnPad()
        }
        .sheet(item: $editingDraft) { draft in
            ManualEntryView(session: draft, knownClients: knownClients) { session in
                selectedID = session.uuid
            }
            .largeSheetOnPad()
        }
        .sheet(isPresented: $showCalendar) {
            CalendarView(sessions: sessions) { id in
                selectedID = id
            }
            .largeSheetOnPad()
        }
        .sheet(isPresented: $showOnboarding, onDismiss: {
            hasSeenOnboarding = true
            if startAfterOnboarding {
                startAfterOnboarding = false
                startManualEntry()
            }
        }) {
            OnboardingView { startAfterOnboarding = true }
        }
        .sheet(isPresented: $showExport) {
            ExportView(sessions: sessions)
                .largeSheetOnPad()
        }
        #if os(iOS)
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("완료", systemImage: "checkmark") { showSettings = false }
                                .solidDoneTint()
                        }
                    }
            }
            .largeSheetOnPad()
        }
        #endif
        .fileImporter(isPresented: $showAudioImporter, allowedContentTypes: [.audio]) { result in
            importAudio(result)
        }
        .confirmationDialog(
            "이 코칭 기록을 삭제할까요?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                if let session = pendingDelete { delete(session) }
                pendingDelete = nil
            }
        } message: {
            Text("녹음 파일과 변환된 텍스트도 함께 삭제돼요.")
        }
        .alert(
            "알림",
            isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })
        ) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .task {
            guard !didRecover else { return }
            didRecover = true
            #if DEBUG
            if ScreenshotSupport.isSeeding {
                let newest = ScreenshotSupport.seed(modelContext)
                switch ScreenshotSupport.screen {
                case "detail": selectedID = newest?.uuid
                case "recording": showRecording = true
                case "export": showExport = true
                case "calendar": showCalendar = true
                case "settings", "settingsGuide": showSettings = true
                case "manual": startManualEntry()
                default: break
                }
                if selectedID == nil && isRegularWidth { selectedID = newest?.uuid }
                return
            }
            #endif
            transcriptionCenter.recoverInterrupted(sessions)
            decideOnboarding()
            // On a wide screen the detail column would otherwise start empty.
            if selectedID == nil && isRegularWidth { selectedID = sessions.first?.uuid }
        }
        // 녹음 백업: 받은 녹음은 풀어 두고, 켜져 있으면 새 녹음이 생길 때마다 올리고, 끄면 iCloud 에서 뺀다.
        .onChange(of: sessions.map(\.audioFileName), initial: true) {
            Task {
                await AudioBackup.restore(sessions)
                if backupAudio { AudioBackup.upload(sessions, in: modelContext) }
            }
        }
        .onChange(of: backupAudio) { _, on in
            if on {
                AudioBackup.upload(sessions, in: modelContext)
            } else {
                AudioBackup.remove(sessions, in: modelContext)
            }
        }
    }

    // MARK: 아이폰 듀오

    /// 아이폰 듀오를 폈는가. 아이폰 듀오가 아니면(맥 포함) 늘 거짓이다.
    private var isUnfolded: Bool {
        #if os(iOS)
        fold.isUnfolded
        #else
        false
        #endif
    }

    /// 펼친 화면에서는 자세히가 옆 판에 늘 서 있으므로 목록 판은 목록에 머문다.
    /// 그동안 고른 것은 `compactColumn` 에 적지 않는다. 접으면 펴기 전에 보던 쪽으로 돌아간다.
    private var compactColumnBinding: Binding<NavigationSplitViewColumn> {
        Binding(
            get: { isUnfolded ? .sidebar : compactColumn },
            set: { if !isUnfolded { compactColumn = $0 } }
        )
    }

    /// 아이폰 듀오를 펴면 접힌 선 아래(가로면 왼쪽)에 코칭 목록, 위(오른쪽)에 고른 코칭의 자세히가 선다.
    /// 접혀 있거나 보통 아이폰 · 아이패드 · 맥이면 목록 쪽만 그린다. 지금 화면 그대로.
    @ViewBuilder
    private func foldSplit<Choose: View>(@ViewBuilder _ choose: () -> Choose) -> some View {
        #if os(iOS)
        FoldSplitView {
            choose()
                // 판 한 장은 아이폰 폭이다. 목록 판에서 두 칸으로 벌어지지 않게 한다.
                .environment(\.horizontalSizeClass, isUnfolded ? .compact : horizontalSizeClass)
        } result: {
            NavigationStack { detailContent }
                .environment(\.foldLayout, .single)
        }
        // 펴는 순간 옆 판이 비어 있지 않게 가장 최근 코칭을 보여 준다.
        .onChange(of: fold.isUnfolded, initial: true) { _, unfolded in
            if unfolded, selectedID == nil { selectedID = sessions.first?.uuid }
        }
        #else
        choose()
        #endif
    }

    /// 목록 위에 시트가 떠 있는가.
    private var isSheetUp: Bool {
        showRecording || editingDraft != nil || showCalendar || showExport || showSettings
    }

    private var isRegularWidth: Bool {
        #if os(iOS)
        horizontalSizeClass == .regular
        #else
        true
        #endif
    }

    @ViewBuilder
    private var detailContent: some View {
        if let session = selectedSession {
            SessionDetailView(session: session) {
                pendingDelete = session
            }
            .id(session.uuid)
        } else if !(sessions.isEmpty && drafts.isEmpty) {
            // 기록이 하나도 없으면 목록의 '첫 코칭을 기록해 보세요' 안내 하나만 둔다.
            ContentUnavailableView(
                "코칭을 선택하세요",
                systemImage: "waveform",
                description: Text("코칭을 녹음하면 날짜·시간·분이 자동으로 기록되고, 대화는 텍스트로 변환돼요.")
            )
        }
    }

    // MARK: Sidebar

    @ViewBuilder
    private func sidebar(issues: [ValidationIssue]) -> some View {
        let summary = KACSummary(entries: entries, certification: certification)
        let issuesByEntry = Dictionary(grouping: issues.filter { $0.entryID != nil }, by: { $0.entryID! })
        let globalIssues = issues.filter { $0.entryID == nil }

        List(selection: $selectedID) {
            Section {
                SummaryCard(
                    summary: summary,
                    certification: certification,
                    errorCount: issues.filter { $0.severity == .error }.count,
                    warningCount: issues.filter { $0.severity == .warning }.count
                )
                ForEach(globalIssues) { issue in
                    IssueRow(issue: issue)
                }
                // 점검을 보고 바로 내보낸다. 건별로 걸린 것은 내보내기 화면에 모두 나온다.
                if newDesign {
                    Button {
                        showExport = true
                    } label: {
                        Label("엑셀로 내보내기", systemImage: "square.and.arrow.up")
                    }
                    .help("코칭일지 엑셀로 내보내기")
                }
                // 기록한 코칭 시간이 쌓였을 때만, 드물게 응원을 부탁한다. 코칭을 마치고 돌아온 목록이다 (모달 아님)
                LeeoTipAskSlot<KACCoachingLogSpec>(tipJar: KACCoachingLogSpec.tipJar,
                                                   reached: Self.isScreenshot ? [] : KACCoachingLogTipMoments.reached(totalMinutes: summary.totalMinutes))
            }

            if !drafts.isEmpty {
                Section("작성 중") {
                    ForEach(drafts) { draft in
                        Button {
                            editingDraft = draft
                        } label: {
                            SessionRow(session: draft, issues: [], progress: nil)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                pendingDelete = draft
                            } label: {
                                Label("삭제", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            if sessions.isEmpty && drafts.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("첫 코칭을 기록해 보세요")
                            .font(.headline)
                        Text("‘코칭 시작’을 누르면 녹음과 함께 시작 시각이 기록되고, 종료하면 코칭일지 한 줄이 완성돼요. 지난 코칭은 ‘직접 입력’이나 ‘오디오 파일 가져오기’로 추가할 수 있어요.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
            }

            ForEach(monthGroups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.sessions) { session in
                        NavigationLink(value: session.uuid) {
                            SessionRow(
                                session: session,
                                issues: issuesByEntry[session.uuid] ?? [],
                                progress: transcriptionCenter.progressValue(for: session)
                            )
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                pendingDelete = session
                            } label: {
                                Label("삭제", systemImage: "trash")
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                pendingDelete = session
                            } label: {
                                Label("삭제", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if newDesign { startBar }
        }
        // 피사계 심도: 시트가 뜬 동안 목록이 뒤로 물러난다. 넓은 화면 · 맥은 목록이 한 칸뿐이라 걸지 않는다.
        .leeoDepth(!isRegularWidth && isSheetUp)
        // 목록 위에 앱 이름을 적지 않는다. 맥에서는 창 제목이라 그대로 둔다.
        #if os(iOS)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        #else
        .navigationTitle("코칭일지")
        #endif
        .navigationSplitViewColumnWidth(min: 320, ideal: 400, max: 480)
        .focusedSceneValue(\.coachingActions, CoachingActions(
            record: {
                showRecording = true
                IntentDonationManager.shared.donate(intent: OpenRecordingIntent())
            },
            manualEntry: { startManualEntry() },
            importAudio: { showAudioImporter = true },
            calendar: { showCalendar = true },
            export: { showExport = true }
        ))
        .toolbar {
            // 위에는 달력과 설정만. 코칭 시작과 추가는 아래 막대에, 내보내기는 작성 점검 밑에 있다.
            ToolbarItemGroup(placement: .primaryAction) {
                // 지금 짜임(새 디자인을 켜지 않았을 때): 코칭 시작과 추가가 위에 있다.
                // 새 디자인을 모두에게 내는 배포에서 이 묶음을 지운다.
                if !newDesign {
                    Button {
                        showRecording = true
                        IntentDonationManager.shared.donate(intent: OpenRecordingIntent())
                    } label: {
                        Label("코칭 시작", systemImage: "record.circle")
                    }
                    .help("녹음하며 코칭 시작")

                    Menu {
                        Button {
                            startManualEntry()
                        } label: {
                            Label("직접 입력", systemImage: "square.and.pencil")
                        }
                        Button {
                            showAudioImporter = true
                        } label: {
                            Label("오디오 파일 가져오기", systemImage: "waveform.badge.plus")
                        }
                    } label: {
                        Label("추가", systemImage: "plus")
                    }
                }

                Button {
                    showCalendar = true
                } label: {
                    Label("달력", systemImage: "calendar")
                }
                .help("달력으로 보기")

                // 지금 짜임에서는 내보내기도 위에 있다(새 디자인은 작성 점검 밑).
                if !newDesign {
                    Button {
                        showExport = true
                    } label: {
                        Label("엑셀로 내보내기", systemImage: "square.and.arrow.up")
                    }
                    .help("코칭일지 엑셀로 내보내기")
                }

                #if os(iOS)
                Button {
                    showSettings = true
                } label: {
                    Label("설정", systemImage: "gearshape")
                }
                .keyboardShortcut(",", modifiers: .command)
                #else
                SettingsLink {
                    Label("설정", systemImage: "gearshape")
                }
                #endif
            }
        }
    }

    /// 목록 아래에 늘 서 있는 막대. 가장 자주 하는 일(코칭 시작) 하나를 크게, 나머지 추가 방법은 옆 ＋ 에.
    private var startBar: some View {
        HStack(spacing: 10) {
            Button {
                showRecording = true
                IntentDonationManager.shared.donate(intent: OpenRecordingIntent())
            } label: {
                Label("코칭 시작", systemImage: "record.circle")
            }
            .buttonStyle(FilledButtonStyle())
            .help("녹음하며 코칭 시작")

            Menu {
                Button {
                    startManualEntry()
                } label: {
                    Label("직접 입력", systemImage: "square.and.pencil")
                }
                Button {
                    showAudioImporter = true
                } label: {
                    Label("오디오 파일 가져오기", systemImage: "waveform.badge.plus")
                }
            } label: {
                Label("추가", systemImage: "plus")
                    .labelStyle(.iconOnly)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(minWidth: 50, minHeight: 50, maxHeight: .infinity)
                    // 회색 채움은 고대비에서 진해져 ＋ 가 묻힌다. 잉크색을 옅게 깔아 어느 모양에서도 대비를 지킨다.
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize(horizontal: true, vertical: false)
            .help("추가")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private struct MonthGroup {
        var title: String
        var sessions: [CoachingSession]
    }

    private var monthGroups: [MonthGroup] {
        let calendar = Calendar.current
        var groups: [MonthGroup] = []
        for session in sessions {
            let month = calendar.dateInterval(of: .month, for: session.startDate)?.start ?? session.startDate
            let title = month.formatted(.dateTime.year().month(.wide))
            if groups.last?.title == title {
                groups[groups.count - 1].sessions.append(session)
            } else {
                groups.append(MonthGroup(title: title, sessions: [session]))
            }
        }
        return groups
    }

    // MARK: Actions

    private func importAudio(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            alertMessage = error.localizedDescription
        case .success(let url):
            do {
                let imported = try AudioImporter.importAudio(from: url)
                let minutes = max(1, Int((imported.duration / 60).rounded()))
                let calendar = Calendar.current
                let reference = imported.recordedAt ?? Date().addingTimeInterval(-imported.duration)
                let start = calendar.combine(day: reference, time: reference)
                let end = start.addingTimeInterval(TimeInterval(minutes * 60))
                let session = CoachingSession(startDate: start, endDate: end)
                session.audioFileName = imported.fileName
                modelContext.insert(session)
                try? modelContext.save()
                selectedID = session.uuid
                if autoTranscribe {
                    transcriptionCenter.start(session, requireOnDevice: requireOnDevice)
                }
                alertMessage = String(localized: "오디오를 가져왔어요. 파일의 생성 시각으로 시간을 채웠으니 실제 코칭 시간과 고객명을 확인해 주세요.")
            } catch {
                alertMessage = String(localized: "오디오 파일을 가져오지 못했어요: \(error.localizedDescription)")
            }
        }
    }

    /// 여는 순간 '작성 중' 기록을 만들어 둔다 — 닫아도 이어 쓸 수 있게.
    /// 스크린샷에는 응원 부탁 카드를 띄우지 않는다 (예시 기록이 시간을 채워 매번 뜬다)
    private static var isScreenshot: Bool {
        #if DEBUG
        ScreenshotSupport.isSeeding
        #else
        false
        #endif
    }

    /// 새 설치에만 띄운다. 기록이나 설정이 있으면 이미 쓰던 사람이니 본 것으로 적는다.
    /// Siri 로 바로 녹음하러 왔거나 테스트로 켜졌으면 이번엔 띄우지 않는다.
    private func decideOnboarding() {
        guard !hasSeenOnboarding else { return }
        let defaults = UserDefaults.standard
        let hasSettings = [AppSettings.candidateNameKey, AppSettings.certificationKey, AppSettings.trainingStartKey]
            .contains { defaults.object(forKey: $0) != nil }
        if !sessions.isEmpty || !drafts.isEmpty || hasSettings {
            hasSeenOnboarding = true
            return
        }
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard !isTesting, siriRouter.recordingRequest == 0, siriRouter.sessionID == nil else { return }
        showOnboarding = true
    }

    private func startManualEntry() {
        let draft = CoachingSession.manualDraft()
        modelContext.insert(draft)
        try? modelContext.save()
        editingDraft = draft
    }

    private func delete(_ session: CoachingSession) {
        transcriptionCenter.discard(session)
        if selectedID == session.uuid { selectedID = nil }
        session.deleteAudioFile()
        modelContext.delete(session)
        try? modelContext.save()
    }
}

// MARK: - Rows

struct SessionRow: View {
    let session: CoachingSession
    let issues: [ValidationIssue]
    let progress: Double?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let formatter = KACFormatter()

    var body: some View {
        let entry = session.logEntry
        // 아주 큰 글씨에서는 분 표시를 옆이 아니라 아래로
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(session.displayTitle)
                    .font(.headline)
                    .lineLimit(2)
                Text("\(formatter.dateText(entry))  \(formatter.timeText(entry))")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 6) {
                    KindBadge(kind: session.kind)
                    Text(formatter.formatSummary(entry))
                        .font(.body)
                        .foregroundStyle(.secondary)
                    if session.audioFileName != nil {
                        Image(systemName: "waveform")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(Text("녹음"))
                    }
                    transcriptionBadge
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                Text("\(entry.recordedMinutes)분")
                    .font(.headline)
                    .monospacedDigit()
                if !issues.isEmpty {
                    let hasError = issues.contains { $0.severity == .error }
                    Image(systemName: hasError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(hasError ? LogPalette.rejected : LogPalette.caution)
                        .help(issues.map(\.message).joined(separator: "\n"))
                        .accessibilityLabel(Text(issues.map(\.message).joined(separator: ", ")))
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var transcriptionBadge: some View {
        if let progress {
            ProgressView(value: progress)
                .frame(width: 44)
        } else {
            switch session.transcriptionState {
            case .completed:
                Image(systemName: "text.bubble")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("변환 완료"))
            case .failed:
                Image(systemName: "text.bubble.badge.exclamationmark")
                    .font(.body)
                    .foregroundStyle(LogPalette.caution)
                    .accessibilityLabel(Text("변환에 실패했어요."))
            case .idle, .inProgress:
                EmptyView()
            }
        }
    }
}

struct SummaryCard: View {
    let summary: KACSummary
    let certification: Certification
    let errorCount: Int
    let warningCount: Int

    private var goalMinutes: Int { certification.requiredTotalMinutes }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("누적 코칭시간")
                    .font(.body)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(certification.title) 목표 \(certification.practiceHours)시간")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            Text(KACDuration.hoursMinutes(summary.totalMinutes))
                .font(.title2.weight(.bold))
                .leeoRolling(summary.totalMinutes)
            ProgressView(value: goalMinutes > 0 ? min(1, Double(summary.totalMinutes) / Double(goalMinutes)) : 0)
            // Two columns so "27시간 45분" never runs into the next value at body size.
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 8) {
                stat("유료", KACDuration.hoursMinutes(summary.paidMinutes))
                stat("무료", KACDuration.hoursMinutes(summary.freeCoachingMinutes))
                if certification.countsCoachTheCoach {
                    stat("CTC", KACDuration.hoursMinutes(summary.ctcMinutes))
                }
                stat("고객", String(localized: "\(summary.uniqueClientCount)명"))
            }
            if errorCount > 0 || warningCount > 0 {
                Label(
                    "작성 점검: 오류 \(errorCount)건 · 주의 \(warningCount)건",
                    systemImage: errorCount > 0 ? "xmark.octagon.fill" : "exclamationmark.triangle.fill"
                )
                .font(.body)
                .foregroundStyle(errorCount > 0 ? LogPalette.rejected : LogPalette.caution)
                .leeoRolling([errorCount, warningCount])
            } else if summary.entryCount > 0 {
                Label("작성 점검 통과", systemImage: "checkmark.seal.fill")
                    .font(.body)
                    .foregroundStyle(LogPalette.approved)
            }
        }
        .padding(.vertical, 6)
    }

    private func stat(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.body)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.body.weight(.medium))
                .leeoRolling(value)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

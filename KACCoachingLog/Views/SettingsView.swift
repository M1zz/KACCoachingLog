import SwiftUI
import LeeoKit

struct SettingsView: View {
    @AppStorage(AppSettings.candidateNameKey) private var candidateName = ""
    @AppStorage(AppSettings.trainingStartKey) private var trainingStart = 0.0
    @AppStorage(AppSettings.appLockKey) private var appLockEnabled = false
    @AppStorage(AppSettings.certificationKey) private var certification: Certification = .kac
    @AppStorage(AppSettings.autoTranscribeKey) private var autoTranscribe = true
    @AppStorage(AppSettings.requireOnDeviceKey) private var requireOnDevice = true
    @AppStorage(AppSettings.recordAudioByDefaultKey) private var recordAudioByDefault = true
    @AppStorage(AppSettings.backupAudioKey) private var backupAudio = false
    @AppStorage(AppSettings.defaultSessionMinutesKey) private var defaultSessionMinutes = AppSettings.defaultSessionMinutesFallback

    @State private var engineDescription = String(localized: "확인 중…")
    @State private var storageText = ""
    @State private var lockMessage: String?
    #if DEBUG && os(iOS)
    /// 스크린샷: `-screenshotScreen settingsGuide` 는 설정 안내 화면까지 연다.
    @State private var showGuideForScreenshot = ScreenshotSupport.screen == "settingsGuide"
    #endif

    /// Turning the lock on or off both require authentication, so nobody else can switch it off.
    private var appLockBinding: Binding<Bool> {
        Binding(
            get: { appLockEnabled },
            set: { newValue in
                Task {
                    let reason = newValue
                        ? String(localized: "앱 잠금을 켜려면 인증해 주세요.")
                        : String(localized: "앱 잠금을 끄려면 인증해 주세요.")
                    switch await AppLock.authenticate(reason: reason) {
                    case .success:
                        appLockEnabled = newValue
                        lockMessage = nil
                    case .failure(let message):
                        lockMessage = message
                    }
                }
            }
        )
    }

    private var hasTrainingStart: Binding<Bool> {
        Binding(
            get: { trainingStart > 0 },
            set: { trainingStart = $0 ? Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 : 0 }
        )
    }

    private var trainingStartBinding: Binding<Date> {
        Binding(
            get: { Date(timeIntervalSince1970: trainingStart) },
            set: { trainingStart = Calendar.current.startOfDay(for: $0).timeIntervalSince1970 }
        )
    }

    var body: some View {
        Form {
            // 요금제와 응원: 무료 앱이라 응원 한 줄. 판매 중인 팁이 있어야 칸이 선다.
            TipJarSection()

            Section {
                Picker("자격증", selection: $certification) {
                    Section(CertificationBody.kca.title) {
                        ForEach(Certification.allCases.filter { $0.body == .kca }) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    Section(CertificationBody.icf.title) {
                        ForEach(Certification.allCases.filter { $0.body == .icf }) { item in
                            Text(item.title).tag(item)
                        }
                    }
                }
                LabeledContent("발급 기관", value: certification.body.title)
                ForEach(certification.requirementLines, id: \.self) { line in
                    Label(line, systemImage: "checkmark.circle")
                }
                // 긴 설명은 모두 다음 화면에 모았다. 여기에는 설정마다 한 줄만 둔다.
                GuideRow(certification: certification)
            } header: {
                Text("준비 중인 자격증")
            } footer: {
                Text(certification.body == .kca
                     ? "목표 시간과 작성 점검 규칙이 이 자격증에 맞춰져요."
                     : "ICF 코칭 로그 기준으로 유료·프로보노 시간을 모아요.")
            }

            Section {
                TextField("응시자 명", text: $candidateName)
            } header: {
                Text("응시자")
            } footer: {
                Text(certification.body == .kca
                     ? "코칭일지 상단 ‘응시자 명(필수작성)’ 칸에 들어가요."
                     : "코칭 로그 맨 위 코치 이름 칸에 들어가요.")
            }

            Section {
                Toggle("개인정보 보호 (앱 잠금)", isOn: appLockBinding)
                if let lockMessage {
                    Text(lockMessage)
                        .foregroundStyle(LogPalette.rejected)
                }
            } footer: {
                Text("켜면 앱을 열 때마다 잠금을 풀어야 해요.")
            }

            Section {
                Toggle("코칭 교육 시작일 입력", isOn: hasTrainingStart)
                if trainingStart > 0 {
                    DatePicker("코칭 교육 시작일", selection: trainingStartBinding, displayedComponents: .date)
                }
            } footer: {
                Text("교육을 시작한 날 이후의 코칭만 인정돼요.")
            }

            Section {
                let range = AppSettings.defaultSessionMinutesRange(for: certification)
                Stepper(value: $defaultSessionMinutes, in: range, step: 5) {
                    LabeledContent("기본 코칭 시간", value: String(localized: "\(defaultSessionMinutes)분"))
                }
            } footer: {
                Text("직접 입력할 때 종료 시각이 이 시간만큼 채워져요.")
            }

            Section {
                Toggle("새 코칭은 오디오 녹음으로 시작", isOn: $recordAudioByDefault)
                Toggle("녹음이 끝나면 자동으로 텍스트 변환", isOn: $autoTranscribe)
                Toggle("기기 내 인식만 사용", isOn: $requireOnDevice)
                LabeledContent("변환 엔진", value: engineDescription)
                LabeledContent("녹음 파일 용량", value: storageText)
            } header: {
                Text("녹음 · 텍스트 변환")
            } footer: {
                Text("코칭 녹음은 고객 동의를 받은 경우에만 사용해 주세요.")
            }

            Section {
                Toggle("녹음 파일도 백업", isOn: $backupAudio)
                VaultRow()
            } header: {
                Text("iCloud 백업")
            } footer: {
                Text("기록과 텍스트는 내 iCloud에 자동으로 백업돼요. 개발자는 볼 수 없어요.")
            }

            Section {
                if certification.body == .kca {
                    LabeledContent("코칭일지 양식", value: KACTemplateParts.templateVersion)
                    LabeledContent("점검 규칙", value: String(localized: "작성 시 유의사항 1~9번"))
                } else {
                    LabeledContent("코칭 로그 양식", value: "ICF Coaching Log (CSV)")
                }
            } header: {
                Text("양식")
            } footer: {
                Text("응시 전에 \(certification.body.title)의 최신 안내를 확인해 주세요.")
            }

            // Siri와 단축어 — 앱을 열지 않고 쓸 수 있는 말을 모아 보여 준다 (LeeoKit).
            Section {
                ShortcutsRow()
            }

            // 앞으로 만들 기능 — 새 디자인을 먼저 켜 보는 스위치가 여기 있다.
            Section {
                RoadmapRow()
            }

            // 함께 쓰는 앱 - 같은 사람이 만든 다른 앱 (LeeoKit).
            Section {
                FamilyRow()
            }

            // 내 데이터는 어디에 — 무엇이 어디에 있는지, 개발자에게 보내는 것을 끄는 스위치 (LeeoKit).
            Section {
                DataPromiseRow()
            }
        }
        .formStyle(.grouped)
        .navigationTitle("설정")
        #if DEBUG && os(iOS)
        .navigationDestination(isPresented: $showGuideForScreenshot) {
            SettingsGuideView(certification: certification)
        }
        #endif
        // 자격증을 바꿔 기본 시간이 인정 범위를 벗어나면 범위 안으로 맞춘다.
        .onChange(of: certification, initial: true) {
            defaultSessionMinutes = AppSettings.defaultSessionMinutes(for: certification)
        }
        .task {
            storageText = AudioStorage.totalSizeText()
            engineDescription = await TranscriptionService.engineDescription()
        }
    }
}

/// 설정마다 붙어 있던 긴 설명을 한곳에 모은 화면. 설정 화면에는 한 줄 요약만 남긴다.
struct SettingsGuideView: View {
    let certification: Certification

    var body: some View {
        Form {
            topic("준비 중인 자격증") {
                Text(certification.body == .kca
                     ? "목표 시간, 코치더코치 한도, 작성 점검 규칙이 이 자격증에 맞춰져요. 교육·멘토코칭 시간은 코칭일지와 따로 확인해 주세요."
                     : "ICF 코칭 로그 기준으로 유료·프로보노 시간을 모아요. 받은 코치더코치는 시간에 포함되지 않아요. 교육·멘토코칭 시간은 따로 확인해 주세요.")
            }
            topic("응시자") {
                Text(certification.body == .kca
                     ? "코칭일지 상단 ‘응시자 명(필수작성)’ 칸에 들어가요."
                     : "코칭 로그 맨 위 코치 이름 칸에 들어가요.")
            }
            topic("개인정보 보호 (앱 잠금)") {
                Text("켜면 앱을 열 때마다 Face ID 또는 기기 암호로 잠금을 해제해야 해요. 앱을 나가면 다시 잠기고, 앱 전환 화면에도 내용이 보이지 않아요.")
            }
            topic("코칭 교육 시작일") {
                Text("코칭 실습은 \(certification.title) 교육(\(certification.educationHours)시간)을 시작한 날 이후 기록만 인정돼요. 그 이전 코칭은 오류로 표시돼요.")
            }
            topic("기본 코칭 시간") {
                Text("직접 입력할 때 종료 시각이 이 시간만큼 채워져요. 녹음한 코칭은 실제 시간 그대로 기록돼요.")
            }
            topic("녹음 · 텍스트 변환") {
                Text("iOS 26 · macOS 26 이상에서는 기기 안에서 처리하는 SpeechAnalyzer를 사용해요. 이전 버전에서 ‘기기 내 인식만 사용’을 끄면 음성이 Apple 서버로 전송될 수 있어요. 코칭 녹음은 고객 동의를 받은 경우에만 사용해 주세요.")
            }
            topic("iCloud 백업") {
                Text("코칭 기록과 변환된 텍스트는 내 iCloud에 자동으로 백업돼 다른 기기에서도 볼 수 있어요. 녹음 파일은 용량이 커서 켤 때만 함께 올라가요. 개발자는 볼 수 없어요.")
            }
            topic("양식") {
                Text("응시 요건은 바뀔 수 있어요. 응시 전에 \(certification.body.title)의 최신 안내를 확인해 주세요.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("설정 안내")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func topic(_ title: LocalizedStringKey, @ViewBuilder _ text: () -> Text) -> some View {
        Section(title) {
            text()
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// '자세히 알아보기' 줄. iOS 는 밀어서, macOS 설정 창은 시트로 연다(금고 줄과 같은 방식).
private struct GuideRow: View {
    let certification: Certification
    @State private var showGuide = false

    var body: some View {
        #if os(iOS)
        NavigationLink { SettingsGuideView(certification: certification) } label: {
            Label("자세히 알아보기", systemImage: "info.circle")
        }
        #else
        Button {
            showGuide = true
        } label: {
            Label("자세히 알아보기", systemImage: "info.circle")
        }
        .sheet(isPresented: $showGuide) {
            NavigationStack {
                SettingsGuideView(certification: certification)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("닫기", systemImage: "xmark") { showGuide = false }
                        }
                    }
            }
            .frame(minWidth: 420, minHeight: 520)
        }
        #endif
    }
}

/// 백업 및 복원(LeeoKit 금고) 줄. 응원하기 줄과 같이 iOS 는 밀어서, macOS 설정 창은 시트로 연다.
private struct VaultRow: View {
    @State private var showVault = false

    var body: some View {
        #if os(iOS)
        NavigationLink { LeeoVaultView(appName: KACCoachingLogSpec.displayName) } label: {
            Label(LeeoVaultText.entry, systemImage: "externaldrive.badge.timemachine")
        }
        #else
        Button {
            showVault = true
        } label: {
            Label(LeeoVaultText.entry, systemImage: "externaldrive.badge.timemachine")
        }
        .sheet(isPresented: $showVault) {
            NavigationStack {
                LeeoVaultView(appName: KACCoachingLogSpec.displayName)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("닫기", systemImage: "xmark") { showVault = false }
                        }
                    }
            }
            .frame(minWidth: 420, minHeight: 520)
        }
        #endif
    }
}

/// Siri와 단축어(LeeoKit) 줄. 금고 줄과 같이 iOS 는 밀어서, macOS 설정 창은 시트로 연다.
private struct ShortcutsRow: View {
    @State private var showShortcuts = false

    var body: some View {
        #if os(iOS)
        NavigationLink { LeeoShortcutsView(appName: KACCoachingLogSpec.displayName) } label: {
            Label(LeeoShortcutsText.entry, systemImage: "square.2.layers.3d")
        }
        #else
        Button {
            showShortcuts = true
        } label: {
            Label(LeeoShortcutsText.entry, systemImage: "square.2.layers.3d")
        }
        .sheet(isPresented: $showShortcuts) {
            NavigationStack {
                LeeoShortcutsView(appName: KACCoachingLogSpec.displayName)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("닫기", systemImage: "xmark") { showShortcuts = false }
                        }
                    }
            }
            .frame(minWidth: 420, minHeight: 520)
        }
        #endif
    }
}

/// 함께 쓰는 앱(LeeoKit) 줄. 로드맵 줄과 같이 iOS 는 밀어서, macOS 설정 창은 시트로 연다.
private struct FamilyRow: View {
    @State private var showFamily = false

    var body: some View {
        #if os(iOS)
        LeeoFamilySettingsRow<KACCoachingLogSpec>()
        #else
        Button {
            showFamily = true
        } label: {
            Label(LeeoFamilyText.entry, systemImage: "square.grid.2x2")
        }
        .sheet(isPresented: $showFamily) {
            NavigationStack {
                LeeoFamilyView<KACCoachingLogSpec>()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("닫기", systemImage: "xmark") { showFamily = false }
                        }
                    }
            }
            .frame(minWidth: 420, minHeight: 520)
        }
        #endif
    }
}

/// 내 데이터는 어디에(LeeoKit) 줄. 금고 줄과 같이 iOS 는 밀어서, macOS 설정 창은 시트로 연다.
private struct DataPromiseRow: View {
    @State private var showDataPromise = false

    var body: some View {
        #if os(iOS)
        LeeoDataPromiseLink<KACCoachingLogSpec>()
        #else
        Button {
            showDataPromise = true
        } label: {
            Label(LeeoDataPromiseText.entry, systemImage: "lock.shield")
        }
        .sheet(isPresented: $showDataPromise) {
            NavigationStack {
                LeeoDataPromiseView<KACCoachingLogSpec>()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("닫기", systemImage: "xmark") { showDataPromise = false }
                        }
                    }
            }
            .frame(minWidth: 420, minHeight: 520)
        }
        #endif
    }
}

/// 앞으로 만들 기능(LeeoKit 로드맵) 줄. 금고 줄과 같이 iOS 는 밀어서, macOS 설정 창은 시트로 연다.
private struct RoadmapRow: View {
    @State private var showRoadmap = false

    var body: some View {
        #if os(iOS)
        NavigationLink { LeeoRoadmapView<KACCoachingLogSpec>() } label: {
            Label(LeeoRoadmapText.entry, systemImage: "hammer")
        }
        #else
        Button {
            showRoadmap = true
        } label: {
            Label(LeeoRoadmapText.entry, systemImage: "hammer")
        }
        .sheet(isPresented: $showRoadmap) {
            NavigationStack {
                LeeoRoadmapView<KACCoachingLogSpec>()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("닫기", systemImage: "xmark") { showRoadmap = false }
                        }
                    }
            }
            .frame(minWidth: 420, minHeight: 520)
        }
        #endif
    }
}

/// 설정 맨 위 '요금제와 응원' 칸: 개발자 응원하기 → 내 회원 카드(응원한 사람은 브론즈 카드를 받는다).
/// 팁도 카드도 없으면 칸째 숨는다.
/// iOS 설정은 NavigationStack 안이라 밀어서 열고, macOS 설정 창에는 내비게이션이 없어 시트로 연다.
private struct TipJarSection: View {
    @ObservedObject private var tipJar = KACCoachingLogSpec.tipJar
    @ObservedObject private var membership = LeeoMembership.shared
    @State private var showTipJar = false
    @State private var showCard = false

    var body: some View {
        if tipJar.isAvailable || membership.grade != nil {
            Section {
                tipRow
                cardRow
            } header: {
                Text(LeeoTipText.planSection)
            }
        }
    }

    @ViewBuilder
    private var tipRow: some View {
        #if os(iOS)
        LeeoTipJarLink<KACCoachingLogSpec>(tipJar: tipJar)
        #else
        if tipJar.isAvailable {
            Button {
                showTipJar = true
            } label: {
                Label(LeeoTipText.entry, systemImage: "heart.fill")
            }
            .sheet(isPresented: $showTipJar) {
                NavigationStack {
                    LeeoTipJarView<KACCoachingLogSpec>(tipJar: tipJar)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("닫기", systemImage: "xmark") { showTipJar = false }
                            }
                        }
                }
                .frame(minWidth: 420, minHeight: 520)
            }
        }
        #endif
    }

    @ViewBuilder
    private var cardRow: some View {
        #if os(iOS)
        LeeoMemberCardRow<KACCoachingLogSpec>()
        #else
        if let grade = membership.grade {
            Button {
                showCard = true
            } label: {
                Label {
                    Text(LeeoMemberCardText.entry)
                } icon: {
                    Image(systemName: "creditcard.fill").foregroundStyle(grade.tint)
                }
            }
            .sheet(isPresented: $showCard) {
                NavigationStack {
                    LeeoMemberCardView<KACCoachingLogSpec>()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("닫기", systemImage: "xmark") { showCard = false }
                            }
                        }
                }
                .frame(minWidth: 420, minHeight: 560)
            }
        }
        #endif
    }
}

import SwiftUI
import SwiftData
import Auth

struct RootView: View {

    @AppStorage("appearanceMode") private var appearanceMode: AppearanceMode = .system
    @AppStorage("requireFaceID") private var requireFaceID: Bool = false
    @State private var isUnlocked = false
    @State private var showingAccountSwitch = false
    @State private var showingOnboarding = false
    @AppStorage(OnboardingProgress.completedKey) private var onboardingCompleted = false
    @State private var hasBeenInBackground = false
    @State private var authService = AuthService.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if requireFaceID && !isUnlocked {
                LockScreenView(onUnlock: { isUnlocked = true })
            } else if !authService.isRestoringSession {
                MainTabView()
            }
            if authService.isRestoringSession {
                LaunchLoadingView()
                    .transition(reduceMotion ? .opacity : .circleReveal)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: authService.isRestoringSession)
        .onChange(of: authService.isRestoringSession) { _, restoring in
            if !restoring {
                presentOnboardingIfNeeded()
            }
        }
        .fullScreenCover(isPresented: $showingOnboarding) {
            OnboardingView()
        }
        .preferredColorScheme(appearanceMode.colorScheme)
        // The asset-catalog accent alone didn't reach prominent buttons in sheets; set it explicitly.
        .tint(Color.dbAccent)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                isUnlocked = false
                hasBeenInBackground = true
                SyncCoordinator.scheduleBackgroundRefresh()
            } else if newPhase == .active {
                Task { await SyncCoordinator.syncAll(into: modelContext) }
                // UI tests open the sheet by backgrounding and reopening the app, so the test
                // decides when it appears instead of a timer racing a slow simulator.
                if hasBeenInBackground && TestModelContainer.isUITesting && ProcessInfo.processInfo.arguments.contains("-accountSwitch") {
                    showingAccountSwitch = true
                }
            }
        }
        .onAppear {
            if !authService.isRestoringSession {
                presentOnboardingIfNeeded()
            }
            SyncStatus.shared.startMonitoring {
                Task { await SyncCoordinator.syncAll(into: modelContext) }
            }
        }
        .onChange(of: authService.isSignedIn) { _, isSignedIn in
            if isSignedIn {
                checkAccountOwnership()
            }
        }
        .sheet(isPresented: $showingAccountSwitch) {
            AccountSwitchView {
                showingAccountSwitch = false
                confirmOwnership()
            }
                .interactiveDismissDisabled()
        }
    }

    /// First launch only, never under tests. Installs that already have data count as set up.
    private func presentOnboardingIfNeeded() {
        // UI tests opt in with -showOnboarding; otherwise tests never see it.
        if TestModelContainer.isUITesting && ProcessInfo.processInfo.arguments.contains("-showOnboarding") {
            showingOnboarding = true
            return
        }
        guard !TestModelContainer.isRunningTests, !TestModelContainer.isUITesting else { return }
        let show = OnboardingProgress.shouldShowOnLaunch(
            completed: onboardingCompleted,
            signedIn: authService.isSignedIn,
            hasLocalData: AccountOwnership.hasLocalData(in: modelContext)
        )
        if show {
            showingOnboarding = true
        } else {
            onboardingCompleted = true
        }
    }

    private func checkAccountOwnership() {
        guard let userID = authService.session?.user.id else { return }
        let decision = AccountOwnership.decide(
            owner: AccountOwnership.owner,
            signedIn: userID.uuidString,
            hasLocalData: AccountOwnership.hasLocalData(in: modelContext)
        )
        switch decision {
        case .adopt, .proceed:
            confirmOwnership()
        case .askToSwitch:
            showingAccountSwitch = true
        }
    }

    private func confirmOwnership() {
        guard let userID = authService.session?.user.id else { return }
        AccountOwnership.owner = userID.uuidString
        authService.confirmedOwnerID = userID
        NotificationService.shared.registerIfEnabled()
        Task { await SyncCoordinator.syncAll(into: modelContext) }
    }
}


#Preview {
    RootView()
        .modelContainer(PreviewSampleData.container)
}

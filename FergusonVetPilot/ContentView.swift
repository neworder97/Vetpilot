import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @EnvironmentObject private var workspace: WorkspaceStore
    @EnvironmentObject private var sync: VetPilotSyncController
    @EnvironmentObject private var account: VetPilotAccount
    private var clinicStore: ClinicStore { sync.clinic }
    private var cytology: ClinicStore { sync.cytology }
    @State private var counting = false
    @State private var settings = false

    var body: some View {
        VStack(spacing: 0) {
            BrandHeader { settings = true }
            WorkspaceQuickBar(clinic: clinicStore, cytology: cytology, medications: sync.medications)
            Button { counting = true } label: {
                Label("Pill Counter", systemImage: "pills.fill").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
            }.foregroundStyle(AppTheme.blue).background(Color.blue.opacity(0.06))
            .sheet(isPresented: $counting) {
                NavigationStack {
                    ClinicWebTool(page: "pills").navigationTitle("Pill Counter").navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { counting = false } } }
                }
            }
            TabView(selection: $tab) {
                DoseView(customStore: sync.medications).id(account.userID)
                    .tag(0)
                    .tabItem { Label("Dose", systemImage: "cross.case.fill") }

                MyClinicView(store: clinicStore, onSync: { Task { await clinicStore.sync(account: account) } }, onAccount: { settings = true }).id(account.userID)
                    .tag(1)
                    .tabItem { Label("My Clinic", systemImage: "list.clipboard.fill") }

                BreedView()
                    .tag(2)
                    .tabItem { Label("Breeds", systemImage: "pawprint.fill") }

                NutritionView()
                    .tag(3)
                    .tabItem { Label("Nutrition", systemImage: "scalemass.fill") }

                LabworkView()
                    .tag(4)
                    .tabItem { Label("Labwork", systemImage: "testtube.2") }

                CytologyLibraryView(store: cytology, onSync: { Task { await sync.syncCytology() } }, onAccount: { settings = true }).id(account.userID)
                    .tag(5)
                    .tabItem { Label("Cytology", systemImage: "photo.on.rectangle.angled") }

                NavigationStack { RatingsReviewsView(account: account, onAccount: { settings = true }) }.id(account.userID)
                    .tag(6).tabItem { Label("Reviews", systemImage: "star.bubble") }
                NavigationStack { VetPilotAboutView() }
                    .tag(7).tabItem { Label("About", systemImage: "info.circle") }
                NavigationStack { VetPilotSourcesView() }
                    .tag(8).tabItem { Label("Sources", systemImage: "books.vertical") }
                ClinicWebTool(page: "blood")
                    .tag(9).tabItem { Label("Bloodwork Learn", systemImage: "drop.fill") }
            }
        }
        .environmentObject(workspace)
        .onChange(of: workspace.request?.id) { _, _ in
            guard let request = workspace.request else { return }
            tab = ["Medication":0,"My Clinic":1,"Breed":2,"Lab":4,"Cytology":5][request.target.kind] ?? tab
        }
        .background(Color.white)
        .sheet(isPresented: $settings) { AccountSettingsView(account: account, backgroundStatus: sync.backgroundStatus, onSync: { Task { await sync.syncAll() } }) }
        .task(id: account.userID) {
            workspace.switchAccount(account.userID)
            clinicStore.switchAccount(account.userID); cytology.switchAccount(account.userID); sync.medications.switchAccount(account.userID)
            sync.scheduleBackgroundRefresh()
            while !Task.isCancelled {
                if scenePhase == .active { await sync.syncAll() }
                do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch { break }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { sync.scheduleBackgroundRefresh(); Task { await sync.syncAll() } }
            if phase == .background { sync.syncWhenLeavingApp() }
        }
        .onOpenURL { url in
            guard url.isFileURL || url.scheme != "vetpilot" else { return }
            tab = 1
            clinicStore.prepareImport(url)
        }
    }
}

private struct BrandHeader: View {
    let settings: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            ShepherdLogo(size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text("VetPilot")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Text("Veterinary clinical support")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            Spacer()
            Button(action: settings) { Image(systemName: "gearshape.fill").foregroundStyle(.white).padding(8) }
                .accessibilityLabel("Settings").accessibilityIdentifier("app.settings")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppTheme.blue)
    }
}


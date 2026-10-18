import SwiftUI

struct LabworkView: View {
    @EnvironmentObject private var workspace:WorkspaceStore
    @State private var openedTest:LabTestEntry?
    @State private var query = ""
    @State private var provider = "All"

    private var results: [LabTestEntry] {
        LabworkCatalog.search(query, provider: LabProvider(rawValue: provider), nicknames: workspace.labNicknames)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Specimen quick reference")
                        .font(.title2.bold()).foregroundStyle(AppTheme.blue)
                    Text("Selected dog/cat tests, including U.S. IDEXX send-out wellness, senior, geriatric and cardiac panels. Check the current order before collection; panels and requirements can change.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Picker("Laboratory", selection: $provider) {
                        Text("All").tag("All")
                        Text("IDEXX").tag("IDEXX")
                        Text("Michigan State").tag("MSU")
                    }.pickerStyle(.segmented)
                    Text("\(results.count) tests • reviewed \(LabworkCatalog.reviewed)")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("labwork.count")
                }
                if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
                ForEach(LabProvider.allCases) { lab in
                    let group = results.filter { $0.provider == lab.rawValue }
                    if !group.isEmpty {
                        Section(lab.title) {
                            ForEach(group) { test in
                                NavigationLink {
                                    LabTestDetail(test: test)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(workspace.labNickname(test).isEmpty ? test.name : workspace.labNickname(test)).font(.headline)
                                        Text("\(test.code) • \(test.species)")
                                            .font(.caption).foregroundStyle(.secondary)
                                        Text(test.available ? test.amount : "Unavailable — do not submit")
                                            .font(.subheadline)
                                            .foregroundStyle(test.available ? AppTheme.blue : AppTheme.orange)
                                    }.padding(.vertical, 3)
                                }.accessibilityIdentifier("labwork.test.\(test.id)")
                            }
                        }
                    }
                }
                Section("Full laboratory directories") {
                    Link("IDEXX • public U.S. test directory", destination: URL(string: "https://www.idexx.com/en/veterinary/reference-laboratories/tests-and-services/")!)
                    Link("IDEXX • VetConnect PLUS", destination: URL(string: "https://www.vetconnectplus.com/")!)
                    Link("Michigan State • complete catalog", destination: URL(string: "https://vdl.msu.edu/Bin/Catalog.exe")!)
                    Text("If a test or required volume is not listed, use the official directory or contact the laboratory. Do not substitute another test’s specimen rules.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .onReceive(workspace.$request) { request in
                guard let request,request.target.kind=="Lab" else{return};openedTest=LabworkCatalog.tests.first{$0.id==request.target.id}
            }
            .sheet(item:$openedTest){ test in NavigationStack { LabTestDetail(test:test).toolbar{ToolbarItem(placement:.confirmationAction){Button("Done"){openedTest=nil}}} } }
            .navigationTitle("Labwork")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Test, nickname, code or specimen")
        }
    }
}

private struct LabTestDetail: View {
    @EnvironmentObject private var workspace:WorkspaceStore
    let test: LabTestEntry
    @State private var nickname=""
    @State private var editingNickname=false

    var body: some View {
        Form {
            Section {
                Text(test.name).font(.title2.bold()).foregroundStyle(AppTheme.blue)
                Text("\(test.provider) • \(test.code) • \(test.species)")
                    .font(.subheadline).foregroundStyle(.secondary)
                if !test.available {
                    Label("Unavailable — do not submit", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppTheme.orange)
                }
                WorkspaceFavorite(target:.lab(test))
                Text(test.purpose)
            }
            if !test.components.isEmpty {
                Section("Tests included") {
                    Text(test.components).accessibilityIdentifier("labwork.components")
                }
            }
            if test.available {
                Section("Specimen and amount") {
                    Text(test.specimen).font(.headline)
                    Text(test.amount).accessibilityIdentifier("labwork.amount")
                    Label(test.tube, systemImage: test.specimen.contains("slides") || test.specimen.contains("Slides") ? "rectangle.on.rectangle" : "testtube.2")
                        .foregroundStyle(AppTheme.blue)
                    LabTubeGuide(tube:test.tube)
                    Text(LabworkCatalog.tubeNote).font(.footnote).foregroundStyle(.secondary)
                }
                Section("Clot, spin and separate") {
                    Text(LabworkCatalog.preparation(test.preparation))
                        .accessibilityIdentifier("labwork.preparation")
                }
                Section("Storage and shipping") { Text(test.handling) }
            }
            if !test.notes.isEmpty { Section("Test-specific notes") { Text(test.notes) } }
            Section("Official instructions") {
                if let url = URL(string: test.source) {
                    Link("Open this test’s official source", destination: url)
                }
                if test.provider == "IDEXX", let url = URL(string: LabworkCatalog.idexxGuide) {
                    Link("IDEXX specimen preparation guide", destination: url)
                    Text("Use the exact test code in the current U.S. directory or your VetConnect PLUS order. Standard CBC and CBC-Select profiles have different codes.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Text("Source reviewed \(LabworkCatalog.reviewed). Confirm the current order, patient requirements, and local handling procedure before drawing.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .onAppear { nickname=workspace.labNickname(test);workspace.viewed(.lab(test)) }
        .toolbar {
            ToolbarItem(placement:.topBarTrailing) {
                Button("Nickname") { nickname=workspace.labNickname(test);editingNickname=true }
                    .accessibilityIdentifier("labwork.editNickname")
            }
        }
        .sheet(isPresented:$editingNickname) {
            NavigationStack {
                Form {
            Section("Clinic nickname") {
                TextField("Your clinic’s name for this test", text:$nickname)
                    .accessibilityIdentifier("labwork.nickname")
                Button("Save nickname") { if workspace.saveLabNickname(nickname,for:test) { editingNickname=false } }
                    .accessibilityIdentifier("labwork.saveNickname")
                Text("Searchable in Labwork and VetPilot search. Saved on this device; does not sync between devices. Clear and save to remove.").font(.caption).foregroundStyle(.secondary)
                Text(workspace.labNicknameStatus).font(.caption)
            }
                }
                .navigationTitle("Clinic nickname")
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { editingNickname=false } } }
            }
        }
        .navigationTitle(test.code)
        .navigationBarTitleDisplayMode(.inline)
    }
}

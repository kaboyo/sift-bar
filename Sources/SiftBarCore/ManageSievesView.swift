import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum ManageTab: String, CaseIterable, Identifiable {
    case channels = "Channels & Feeds"
    case engine = "Jev Engine & Proxy"
    var id: String { rawValue }
}

public struct ManageSievesView: View {
    @EnvironmentObject var sieveManager: SieveManager
    @State private var activeTab: ManageTab = .channels
    @State private var selectedChannelId: UUID?

    // New channel / search case creator
    @State private var showNewChannelForm = false
    @State private var newChannelName = ""
    @State private var newChannelTemplate: SearchCaseTemplate = .blank
    @State private var newChannelIcon = SearchCaseTemplate.blank.icon
    @State private var newChannelTopicQuery = ""
    @State private var newChannelQuerySource: SearchQuerySource = .googleNews

    // Channel editor fields
    @State private var channelNameDraft = ""
    @State private var channelIconDraft = "tray.full"
    @State private var channelMode: SieveMode = .balanced
    @State private var channelTargetTrack: String = "any"
    @State private var channelCriteria: String = ""
    @State private var channelPrompt: String = ""
    @State private var channelAntiNoisePrompt: String = ""
    @State private var channelAutoFilterNoise = true
    @State private var channelDeduplicateFeeds = true
    @State private var channelIncludeKeywords: String = ""
    @State private var channelExcludeKeywords: String = ""
    @State private var channelTracks: [String: String] = [:]
    @State private var useCustomThreshold = false
    @State private var customThresholdPct: Double = 45
    @State private var newTrackKey = ""
    @State private var newTrackDescription = ""
    @State private var channelSavedNotice = false
    @State private var transferNotice: String?

    // New feed form & topic generator
    @State private var newFeedURL = ""
    @State private var newFeedTitle = ""
    @State private var newIncludeKeywords = ""
    @State private var newExcludeKeywords = ""
    @State private var topicQuery = ""
    @State private var topicSource: SearchQuerySource = .googleNews
    @State private var feedURLError: String?
    @State private var editingFeed: Feed?

    // Engine & Proxy fields
    @State private var endpointMode: JevEndpointMode = .direct
    @State private var proxyURLInput = ""
    @State private var modelInput = "jev-latest"
    @State private var apiKeyInput = ""
    @State private var proxyTokenInput = ""
    @State private var engineSavedNotice = false
    @State private var isTestingEngine = false
    @State private var engineTestNotice: (ok: Bool, text: String)?

    // Launch at Login
    @State private var launchAtLogin = false
    @State private var launchAtLoginStatus: LaunchAtLoginStatus = .notRegistered
    @State private var launchAtLoginError: String?

    private let initialChannelId: UUID?

    public init(initialChannelId: UUID? = nil) {
        self.initialChannelId = initialChannelId
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("SiftBar Settings")
                    .font(.headline)
                Spacer()
                Picker("", selection: $activeTab) {
                    ForEach(ManageTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 290)
            }
            .padding()

            Divider()

            switch activeTab {
            case .channels:
                channelsAndFeedsTab
            case .engine:
                engineAndProxyTab
            }

            Divider()

            HStack(spacing: 10) {
                Toggle("Launch SiftBar at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in
                        do {
                            let updated = try LaunchAtLoginController.shared.setEnabled(newValue)
                            launchAtLoginStatus = updated
                            launchAtLogin = (updated == .enabled)
                            launchAtLoginError = nil
                        } catch {
                            launchAtLoginStatus = LaunchAtLoginController.shared.status
                            launchAtLogin = (launchAtLoginStatus == .enabled)
                            launchAtLoginError = error.localizedDescription
                        }
                    }
                ))
                .toggleStyle(.checkbox)

                if launchAtLoginStatus == .requiresApproval {
                    Text("Approve in System Settings")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button("Open Login Items") {
                        LaunchAtLoginController.shared.openSystemSettings()
                    }
                    .font(.caption)
                    .buttonStyle(.link)
                } else if let launchAtLoginError {
                    Text(launchAtLoginError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }

                Spacer()

                Text("Auto-refreshes every 30 min")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
        }
        .frame(width: 720, height: 690)
        .onAppear {
            syncEngineInputs()
            if let initialChannelId, sieveManager.channels.contains(where: { $0.id == initialChannelId }) {
                selectedChannelId = initialChannelId
            } else if selectedChannelId == nil {
                selectedChannelId = sieveManager.channels.first?.id
            }
            syncChannelInputs()
            let currentStatus = LaunchAtLoginController.shared.status
            launchAtLoginStatus = currentStatus
            launchAtLogin = (currentStatus == .enabled)
        }
        .onChange(of: selectedChannelId) { _ in
            channelSavedNotice = false
            transferNotice = nil
            feedURLError = nil
            syncChannelInputs()
        }
        .sheet(item: $editingFeed) { feed in
            if let channel = selectedChannel {
                EditFeedSheet(channelId: channel.id, feed: feed)
                    .environmentObject(sieveManager)
            }
        }
    }

    // MARK: - Channels & Feeds Tab

    private var channelsAndFeedsTab: some View {
        HStack(spacing: 0) {
            channelSidebar
                .frame(width: 210)
            Divider()
            channelDetailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var channelSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Search Cases")
                    .font(.subheadline)
                    .fontWeight(.medium)
                Spacer()
                Button {
                    importSearchCase()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .buttonStyle(.plain)
                .help("Import Search Case JSON")

                Button {
                    showNewChannelForm.toggle()
                } label: {
                    Image(systemName: showNewChannelForm ? "xmark" : "plus")
                }
                .buttonStyle(.plain)
                .help("New Search Case")
            }
            .padding(10)

            if showNewChannelForm {
                VStack(alignment: .leading, spacing: 6) {
                    Picker("Template", selection: $newChannelTemplate) {
                        ForEach(SearchCaseTemplate.allCases) { template in
                            Text(template.displayName).tag(template)
                        }
                    }
                    .labelsHidden()
                    .onChange(of: newChannelTemplate) { tmpl in
                        newChannelIcon = tmpl.icon
                        if newChannelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            newChannelName = tmpl.defaultChannelName
                        }
                    }

                    HStack(spacing: 6) {
                        Menu {
                            ForEach(SieveChannel.curatedIcons, id: \.self) { iconName in
                                Button {
                                    newChannelIcon = iconName
                                } label: {
                                    Label(iconName, systemImage: iconName)
                                }
                            }
                        } label: {
                            Image(systemName: newChannelIcon)
                                .frame(width: 22, height: 20)
                        }
                        .menuStyle(.borderedButton)
                        .fixedSize()

                        TextField("Case name", text: $newChannelName)
                            .textFieldStyle(.roundedBorder)
                    }

                    TextField("Topic query (optional RSS)", text: $newChannelTopicQuery)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)

                    if !newChannelTopicQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Picker("Source", selection: $newChannelQuerySource) {
                            ForEach(SearchQuerySource.allCases) { src in
                                Text(src.rawValue).tag(src)
                            }
                        }
                        .labelsHidden()
                    }

                    HStack {
                        Button("Cancel") {
                            resetNewChannelForm()
                        }
                        .font(.caption)
                        Spacer()
                        Button("Create") {
                            createChannelFromForm()
                        }
                        .font(.caption)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                Divider()
            }

            List(selection: $selectedChannelId) {
                ForEach(sieveManager.channels) { channel in
                    HStack(spacing: 6) {
                        Toggle("", isOn: Binding(
                            get: { channel.isEnabled },
                            set: { _ in sieveManager.toggleChannelEnabled(channel) }
                        ))
                        .labelsHidden()

                        Image(systemName: channel.icon)
                            .foregroundStyle(.secondary)
                            .frame(width: 16)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(channel.name)
                                .font(.system(size: 12, weight: .medium))
                            Text("\(channel.feeds.count) feed(s) • \(channel.mode.rawValue)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .tag(channel.id)
                }
            }
            .listStyle(.sidebar)
        }
    }

    private var selectedChannel: SieveChannel? {
        guard let selectedChannelId else { return sieveManager.channels.first }
        return sieveManager.channels.first(where: { $0.id == selectedChannelId })
    }

    @ViewBuilder
    private var channelDetailPane: some View {
        if let channel = selectedChannel {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Menu {
                            ForEach(SieveChannel.curatedIcons, id: \.self) { iconName in
                                Button {
                                    channelIconDraft = iconName
                                } label: {
                                    Label(iconName, systemImage: iconName)
                                }
                            }
                        } label: {
                            Image(systemName: channelIconDraft)
                                .frame(width: 24, height: 22)
                        }
                        .menuStyle(.borderedButton)
                        .fixedSize()
                        .help("Choose channel icon")

                        TextField("Search case name", text: $channelNameDraft)
                            .textFieldStyle(.roundedBorder)
                            .font(.headline)
                            .frame(maxWidth: 200)

                        Spacer()

                        Menu("Add Preset...") {
                            let presets = channel.kind.presets
                            if presets.isEmpty {
                                Text("No presets for custom channel")
                            } else {
                                ForEach(presets) { preset in
                                    let alreadyAdded = channel.feeds.contains {
                                        $0.url.caseInsensitiveCompare(preset.url) == .orderedSame
                                    }
                                    Button(alreadyAdded ? "\(preset.title) (Added)" : preset.title) {
                                        sieveManager.addFeed(
                                            to: channel.id,
                                            url: preset.url,
                                            title: preset.title,
                                            includeKeywords: preset.includeKeywords,
                                            excludeKeywords: preset.excludeKeywords
                                        )
                                    }
                                    .disabled(alreadyAdded)
                                }
                            }
                        }
                        .menuStyle(.borderedButton)
                        .fixedSize()

                        Button {
                            let copy = sieveManager.duplicateChannel(channel)
                            selectedChannelId = copy.id
                        } label: {
                            Image(systemName: "plus.square.on.square")
                        }
                        .buttonStyle(.borderless)
                        .help("Duplicate search case")

                        Button {
                            exportSearchCase(channel)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .buttonStyle(.borderless)
                        .help("Export search case JSON")

                        if sieveManager.channels.count > 1 {
                            Button(role: .destructive) {
                                sieveManager.removeChannel(channel)
                                selectedChannelId = sieveManager.channels.first?.id
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("Delete search case")
                        }
                    }

                    if let transferNotice {
                        Text(transferNotice)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    // Sieve & Keyword Rules
                    GroupBox("Search Case Rules & Jev Sieve") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Picker("Mode", selection: $channelMode) {
                                    ForEach(SieveMode.allCases) { mode in
                                        Text(mode.label).tag(mode)
                                    }
                                }
                                .frame(maxWidth: .infinity)

                                Picker("Target Track", selection: $channelTargetTrack) {
                                    Text("Any Track").tag("any")
                                    ForEach(orderedDraftTrackKeys, id: \.self) { key in
                                        Text(key.replacingOccurrences(of: "_", with: " ").capitalized).tag(key)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }

                            if channelMode != .off {
                                HStack(spacing: 10) {
                                    Toggle("Custom Min Confidence", isOn: $useCustomThreshold)
                                        .toggleStyle(.checkbox)
                                    if useCustomThreshold {
                                        Slider(value: $customThresholdPct, in: 10...95, step: 5)
                                        Text("\(Int(customThresholdPct))%")
                                            .font(.caption)
                                            .monospacedDigit()
                                            .frame(width: 36, alignment: .trailing)
                                    } else {
                                        Text("Using mode default (\(Int(channelMode.minOpportunityProbability * 100))%)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }

                            HStack(spacing: 12) {
                                Toggle("Auto-suppress advice, listicles & expired calls", isOn: $channelAutoFilterNoise)
                                    .toggleStyle(.checkbox)
                                Toggle("Deduplicate across feeds", isOn: $channelDeduplicateFeeds)
                                    .toggleStyle(.checkbox)
                            }
                            .font(.caption)

                            HStack(spacing: 8) {
                                TextField("Include (+required, opt1, opt2)", text: $channelIncludeKeywords)
                                    .textFieldStyle(.roundedBorder)
                                TextField("Exclude keywords", text: $channelExcludeKeywords)
                                    .textFieldStyle(.roundedBorder)
                            }

                            TextField("Selection focus (e.g., East Africa biotech, remote AI, fully funded)", text: $channelCriteria)
                                .textFieldStyle(.roundedBorder)

                            HStack {
                                Text("Opportunity Prompt (is_opportunity)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Reset Prompt") {
                                    channelPrompt = channel.kind.defaultSievePrompt
                                }
                                .font(.caption)
                                .buttonStyle(.link)
                            }
                            TextField("Prompt describing valid opportunities", text: $channelPrompt, axis: .vertical)
                                .textFieldStyle(.roundedBorder)
                                .lineLimit(2...4)

                            HStack {
                                Text("Anti-Noise Gate (is_actionable)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Reset Anti-Noise") {
                                    channelAntiNoisePrompt = channel.kind.defaultAntiNoisePrompt
                                }
                                .font(.caption)
                                .buttonStyle(.link)
                            }
                            TextField("Prompt distinguishing active calls from recaps/advice noise", text: $channelAntiNoisePrompt, axis: .vertical)
                                .textFieldStyle(.roundedBorder)
                                .lineLimit(2...3)

                            DisclosureGroup("Custom Tracks (\(orderedDraftTrackKeys.count))") {
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(orderedDraftTrackKeys, id: \.self) { key in
                                        HStack(spacing: 6) {
                                            Text(key)
                                                .font(.caption.monospaced())
                                                .frame(width: 110, alignment: .leading)
                                            TextField(
                                                "Track description",
                                                text: Binding(
                                                    get: { channelTracks[key] ?? "" },
                                                    set: { channelTracks[key] = $0 }
                                                )
                                            )
                                            .textFieldStyle(.roundedBorder)
                                            .font(.caption)

                                            Button {
                                                channelTracks.removeValue(forKey: key)
                                                if channelTargetTrack == key {
                                                    channelTargetTrack = "any"
                                                }
                                            } label: {
                                                Image(systemName: "minus.circle")
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                            .help("Remove track")
                                        }
                                    }

                                    HStack(spacing: 6) {
                                        TextField("track_key", text: $newTrackKey)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.caption)
                                            .frame(width: 110)
                                        TextField("Description for Jev classifier", text: $newTrackDescription)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.caption)
                                        Button("Add Track") {
                                            addCustomTrack()
                                        }
                                        .font(.caption)
                                        .disabled(newTrackKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    }
                                }
                                .padding(.top, 4)
                            }
                            .font(.caption)

                            HStack {
                                if channelSavedNotice {
                                    Text("Saved & re-sieving...")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Save & Re-sieve") {
                                    saveChannelChanges(channel)
                                }
                            }
                        }
                        .padding(6)
                    }

                    // Feeds list
                    GroupBox("Feeds (\(channel.feeds.count))") {
                        VStack(alignment: .leading, spacing: 6) {
                            if channel.feeds.isEmpty {
                                Text("No feeds in this search case yet.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 6)
                            } else {
                                ForEach(channel.feeds) { feed in
                                    FeedDetailRow(channelId: channel.id, feed: feed) {
                                        editingFeed = feed
                                    }
                                    if feed.id != channel.feeds.last?.id {
                                        Divider()
                                    }
                                }
                            }
                        }
                        .padding(6)
                    }

                    // Add custom feed or search-query feed
                    GroupBox("Add Feed or Generate from Search Topic") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Picker("Topic Source", selection: $topicSource) {
                                    ForEach(SearchQuerySource.allCases) { src in
                                        Text(src.rawValue).tag(src)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 175)

                                TextField("Search topic (e.g., East Africa genomics fellowship)", text: $topicQuery)
                                    .textFieldStyle(.roundedBorder)
                                    .onSubmit { generateTopicFeedURL() }

                                Button("Build URL") {
                                    generateTopicFeedURL()
                                }
                                .disabled(topicQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }

                            Divider()

                            TextField("Feed URL (https://...)", text: $newFeedURL)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { addFeed(to: channel.id) }

                            TextField("Display name (optional)", text: $newFeedTitle)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { addFeed(to: channel.id) }

                            HStack(spacing: 8) {
                                TextField("Include keywords (comma-separated)", text: $newIncludeKeywords)
                                    .textFieldStyle(.roundedBorder)
                                TextField("Exclude keywords (comma-separated)", text: $newExcludeKeywords)
                                    .textFieldStyle(.roundedBorder)
                            }

                            if let feedURLError {
                                Text(feedURLError)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }

                            HStack {
                                Spacer()
                                Button("Add Feed") { addFeed(to: channel.id) }
                                    .disabled(newFeedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                        .padding(6)
                    }
                }
                .padding()
            }
        } else {
            Text("Select or create a channel.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Jev Engine & Proxy Tab

    private var engineAndProxyTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("TypeSafe System One Engine")
                        .font(.headline)
                    Spacer()
                    engineStatusBadge
                }

                GroupBox("Endpoint & Model") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Endpoint Mode", selection: $endpointMode) {
                            ForEach(JevEndpointMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: endpointMode) { newMode in
                            if newMode == .direct {
                                sieveManager.loadStoredAPIKeyIfNeeded()
                                if apiKeyInput.isEmpty {
                                    apiKeyInput = sieveManager.currentAPIKey
                                }
                            }
                        }

                        HStack {
                            Text("Model")
                                .frame(width: 110, alignment: .leading)
                            TextField("jev-latest", text: $modelInput)
                                .textFieldStyle(.roundedBorder)
                        }

                        if endpointMode == .direct {
                            HStack {
                                Text("TypeSafe API Key")
                                    .frame(width: 110, alignment: .leading)
                                SecureField("Stored in macOS Keychain (or TYPESAFE_API_KEY)", text: $apiKeyInput)
                                    .textFieldStyle(.roundedBorder)
                            }
                            Text("Requests are sent directly to https://api.typesafe.ai/v1/systemone.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            HStack {
                                Text("Proxy URL")
                                    .frame(width: 110, alignment: .leading)
                                TextField("http://127.0.0.1:8787/v1/systemone", text: $proxyURLInput)
                                    .textFieldStyle(.roundedBorder)
                            }
                            HStack {
                                Text("Proxy Token")
                                    .frame(width: 110, alignment: .leading)
                                SecureField("Optional Bearer token (Keychain)", text: $proxyTokenInput)
                                    .textFieldStyle(.roundedBorder)
                            }
                            Text("Point to a local proxy/server.mjs or Cloudflare Worker (proxy/worker.js) holding TYPESAFE_API_KEY.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(8)
                }

                if let err = sieveManager.jevLastError {
                    Text("Last Jev error: \(err)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if let testResult = engineTestNotice {
                    Text(testResult.text)
                        .font(.caption)
                        .foregroundStyle(testResult.ok ? .green : .orange)
                }

                HStack {
                    Button("Clear Sieve Cache") {
                        sieveManager.clearJevCache()
                    }

                    Button("Clear Stored Keys") {
                        sieveManager.clearKeychainSecrets()
                        apiKeyInput = ""
                        proxyTokenInput = ""
                        engineTestNotice = (true, "Cleared saved Keychain credentials.")
                    }

                    Button(isTestingEngine ? "Testing..." : "Test Connection") {
                        isTestingEngine = true
                        engineTestNotice = nil
                        let draftConfig = JevEngineConfig(
                            endpointMode: endpointMode,
                            proxyURL: proxyURLInput.trimmingCharacters(in: .whitespacesAndNewlines),
                            model: modelInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "jev-latest" : modelInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        Task {
                            let result = await sieveManager.testEngineConnection(
                                engineConfig: draftConfig,
                                apiKey: apiKeyInput,
                                proxyToken: proxyTokenInput
                            )
                            isTestingEngine = false
                            switch result {
                            case .success(let message):
                                engineTestNotice = (true, message)
                            case .failure(let error):
                                engineTestNotice = (false, error.localizedDescription)
                            }
                        }
                    }
                    .disabled(isTestingEngine)

                    if engineSavedNotice {
                        Text("Engine saved & re-sieving...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("Save & Re-sieve") {
                        if endpointMode == .direct {
                            sieveManager.setAPIKey(apiKeyInput)
                        }
                        sieveManager.setProxyToken(proxyTokenInput)
                        let updated = JevEngineConfig(
                            endpointMode: endpointMode,
                            proxyURL: proxyURLInput.trimmingCharacters(in: .whitespacesAndNewlines),
                            model: modelInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "jev-latest" : modelInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        sieveManager.updateEngineConfig(updated, clearCache: true)
                        engineSavedNotice = true
                        Task { await sieveManager.runJevSieveOnCurrentItems() }
                    }
                }
            }
            .padding()
        }
    }

    private var engineStatusBadge: some View {
        let (label, color): (String, Color) = {
            switch endpointMode {
            case .direct:
                let key = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
                return key.isEmpty ? ("API Key Required", .orange) : ("Active (Direct)", .green)
            case .proxy:
                return validatedHTTPURL(proxyURLInput) == nil
                    ? ("Invalid Proxy URL", .orange)
                    : ("Active (Proxy)", .green)
            }
        }()

        return Text(label)
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    // MARK: - Helpers

    private var orderedDraftTrackKeys: [String] {
        channelTracks.keys.filter { $0 != "other" }.sorted()
    }

    private func syncChannelInputs() {
        guard let channel = selectedChannel else { return }
        channelNameDraft = channel.name
        channelIconDraft = channel.icon
        channelMode = channel.mode
        channelTargetTrack = channel.targetTrack
        channelCriteria = channel.selectionCriteria
        channelPrompt = channel.sievePrompt
        channelAntiNoisePrompt = channel.antiNoisePrompt
        channelAutoFilterNoise = channel.autoFilterNoise
        channelDeduplicateFeeds = channel.deduplicateAcrossFeeds
        channelIncludeKeywords = channel.includeKeywords
        channelExcludeKeywords = channel.excludeKeywords
        channelTracks = channel.tracks
        if let overrideProb = channel.minProbabilityOverride {
            useCustomThreshold = true
            customThresholdPct = (overrideProb * 100).rounded()
        } else {
            useCustomThreshold = false
            customThresholdPct = (channel.mode.minOpportunityProbability * 100).rounded()
        }
        newTrackKey = ""
        newTrackDescription = ""
    }

    private func saveChannelChanges(_ channel: SieveChannel) {
        let liveChannel = sieveManager.channels.first(where: { $0.id == channel.id }) ?? channel
        var updated = liveChannel
        let trimmedName = channelNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            updated.name = trimmedName
        }
        updated.icon = channelIconDraft
        updated.mode = channelMode
        updated.targetTrack = channelTargetTrack
        updated.selectionCriteria = channelCriteria.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPrompt = channelPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.sievePrompt = trimmedPrompt.isEmpty ? liveChannel.kind.defaultSievePrompt : trimmedPrompt
        let trimmedAntiNoise = channelAntiNoisePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.antiNoisePrompt = trimmedAntiNoise.isEmpty ? liveChannel.kind.defaultAntiNoisePrompt : trimmedAntiNoise
        updated.autoFilterNoise = channelAutoFilterNoise
        updated.deduplicateAcrossFeeds = channelDeduplicateFeeds
        updated.includeKeywords = channelIncludeKeywords.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.excludeKeywords = channelExcludeKeywords.trimmingCharacters(in: .whitespacesAndNewlines)
        var sanitizedTracks = channelTracks.filter { !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if sanitizedTracks["other"] == nil {
            sanitizedTracks["other"] = "Advice article, general notice, or non-matching announcement"
        }
        updated.tracks = sanitizedTracks
        updated.minProbabilityOverride = useCustomThreshold ? (customThresholdPct / 100.0) : nil

        let keywordsChanged = updated.includeKeywords != liveChannel.includeKeywords
            || updated.excludeKeywords != liveChannel.excludeKeywords
        sieveManager.updateChannel(updated, clearCache: true)
        channelSavedNotice = true
        Task {
            if keywordsChanged {
                await sieveManager.fetchAll()
            } else {
                await sieveManager.runJevSieveOnCurrentItems(channelId: updated.id)
            }
        }
    }

    private func resetNewChannelForm() {
        showNewChannelForm = false
        newChannelName = ""
        newChannelTemplate = .blank
        newChannelIcon = SearchCaseTemplate.blank.icon
        newChannelTopicQuery = ""
    }

    private func createChannelFromForm() {
        var starterFeed: Feed?
        let trimmedTopic = newChannelTopicQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTopic.isEmpty, let generatedURL = newChannelQuerySource.buildURL(query: trimmedTopic) {
            starterFeed = Feed(
                title: "\(newChannelQuerySource.rawValue): \(trimmedTopic)",
                url: generatedURL
            )
        }
        let created = sieveManager.addChannel(
            from: newChannelTemplate,
            customName: newChannelName,
            icon: newChannelIcon,
            initialFeed: starterFeed
        )
        selectedChannelId = created.id
        resetNewChannelForm()
    }

    private func addCustomTrack() {
        let normalizedKey = newTrackKey
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")
        guard !normalizedKey.isEmpty, normalizedKey != "other", normalizedKey != "any" else { return }
        let desc = newTrackDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        channelTracks[normalizedKey] = desc.isEmpty ? normalizedKey.replacingOccurrences(of: "_", with: " ") : desc
        newTrackKey = ""
        newTrackDescription = ""
    }

    private func generateTopicFeedURL() {
        let trimmed = topicQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = topicSource.buildURL(query: trimmed) else { return }
        newFeedURL = url
        if newFeedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            newFeedTitle = "\(topicSource.rawValue): \(trimmed)"
        }
        feedURLError = nil
    }

    private func exportSearchCase(_ channel: SieveChannel) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(channel.name.lowercased().replacingOccurrences(of: " ", with: "-")).siftcase.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try sieveManager.exportChannelJSON(channel)
            try data.write(to: url, options: .atomic)
            transferNotice = "Exported \(url.lastPathComponent)"
        } catch {
            transferNotice = "Export failed: \(error.localizedDescription)"
        }
    }

    private func importSearchCase() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let imported = try sieveManager.importChannelJSON(data)
            selectedChannelId = imported.id
            transferNotice = "Imported \"\(imported.name)\""
        } catch {
            transferNotice = "Import failed: \(error.localizedDescription)"
        }
    }

    private func syncEngineInputs() {
        endpointMode = sieveManager.engineConfig.endpointMode
        proxyURLInput = sieveManager.engineConfig.proxyURL
        modelInput = sieveManager.engineConfig.model
        apiKeyInput = sieveManager.currentAPIKey
        proxyTokenInput = sieveManager.currentProxyToken
    }

    private func addFeed(to channelId: UUID) {
        var urlString = newFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urlString.isEmpty else { return }

        if !urlString.contains("://") {
            urlString = "https://" + urlString
        }

        guard validatedHTTPURL(urlString) != nil else {
            feedURLError = "Please enter a valid http:// or https:// feed URL."
            return
        }

        let added = sieveManager.addFeed(
            to: channelId,
            url: urlString,
            title: newFeedTitle,
            includeKeywords: newIncludeKeywords,
            excludeKeywords: newExcludeKeywords
        )

        if !added {
            feedURLError = "That feed URL is already configured in this channel."
            return
        }

        newFeedURL = ""
        newFeedTitle = ""
        newIncludeKeywords = ""
        newExcludeKeywords = ""
        feedURLError = nil
    }
}

private struct FeedDetailRow: View {
    @EnvironmentObject var sieveManager: SieveManager
    let channelId: UUID
    let feed: Feed
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { feed.isEnabled },
                set: { _ in sieveManager.toggleFeedEnabled(feed, in: channelId) }
            ))
            .labelsHidden()

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(feed.title)
                        .font(.system(size: 12, weight: .medium))
                    if let status = sieveManager.statuses[feed.id], let error = status.lastError {
                        Text(error)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                Text(feed.url)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !feed.includeKeywords.isEmpty || !feed.excludeKeywords.isEmpty {
                    let parts = [
                        feed.includeKeywords.isEmpty ? nil : "Include: \(feed.includeKeywords)",
                        feed.excludeKeywords.isEmpty ? nil : "Exclude: \(feed.excludeKeywords)"
                    ].compactMap { $0 }
                    Text(parts.joined(separator: " • "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .foregroundStyle(.secondary)
                    .imageScale(.small)
            }
            .buttonStyle(.plain)
            .help("Edit feed")

            Button {
                sieveManager.removeFeed(feed, from: channelId)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
                    .imageScale(.small)
            }
            .buttonStyle(.plain)
            .help("Remove feed")
        }
        .padding(.vertical, 2)
    }
}

private struct EditFeedSheet: View {
    @EnvironmentObject var sieveManager: SieveManager
    @Environment(\.dismiss) private var dismiss

    let channelId: UUID
    let feed: Feed

    @State private var title = ""
    @State private var url = ""
    @State private var includeKeywords = ""
    @State private var excludeKeywords = ""
    @State private var validationError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Feed")
                .font(.headline)

            TextField("Display name", text: $title)
                .textFieldStyle(.roundedBorder)

            TextField("Feed URL (https://...)", text: $url)
                .textFieldStyle(.roundedBorder)

            TextField("Include keywords (comma-separated)", text: $includeKeywords)
                .textFieldStyle(.roundedBorder)

            TextField("Exclude keywords (comma-separated)", text: $excludeKeywords)
                .textFieldStyle(.roundedBorder)

            if let validationError {
                Text(validationError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 440)
        .onAppear {
            title = feed.title
            url = feed.url
            includeKeywords = feed.includeKeywords
            excludeKeywords = feed.excludeKeywords
        }
    }

    private func save() {
        var urlString = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !urlString.contains("://") && !urlString.isEmpty {
            urlString = "https://" + urlString
        }
        guard validatedHTTPURL(urlString) != nil else {
            validationError = "Please enter a valid http:// or https:// URL."
            return
        }
        let updated = Feed(
            id: feed.id,
            title: title,
            url: urlString,
            isEnabled: feed.isEnabled,
            includeKeywords: includeKeywords,
            excludeKeywords: excludeKeywords
        )
        guard sieveManager.updateFeed(updated, in: channelId) else {
            validationError = "Another feed in this search case already uses that URL."
            return
        }
        dismiss()
    }
}

import SwiftUI

private enum ManageTab: String, CaseIterable, Identifiable {
    case channels = "Channels & Feeds"
    case engine = "Jev Engine & Proxy"
    var id: String { rawValue }
}

public struct ManageSievesView: View {
    @EnvironmentObject var sieveManager: SieveManager
    @State private var activeTab: ManageTab = .channels
    @State private var selectedChannelId: UUID?

    // New channel form
    @State private var showNewChannelForm = false
    @State private var newChannelName = ""
    @State private var newChannelKind: ChannelKind = .custom

    // Channel editor fields
    @State private var channelMode: SieveMode = .balanced
    @State private var channelTargetTrack: String = "any"
    @State private var channelCriteria: String = ""
    @State private var channelPrompt: String = ""
    @State private var channelSavedNotice = false

    // New feed form
    @State private var newFeedURL = ""
    @State private var newFeedTitle = ""
    @State private var newIncludeKeywords = ""
    @State private var newExcludeKeywords = ""
    @State private var feedURLError: String?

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

    public init() {}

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
        .frame(width: 640, height: 660)
        .onAppear {
            syncEngineInputs()
            if selectedChannelId == nil {
                selectedChannelId = sieveManager.channels.first?.id
            }
            syncChannelInputs()
            let currentStatus = LaunchAtLoginController.shared.status
            launchAtLoginStatus = currentStatus
            launchAtLogin = (currentStatus == .enabled)
        }
        .onChange(of: selectedChannelId) { _ in
            channelSavedNotice = false
            feedURLError = nil
            syncChannelInputs()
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
                Text("Channels")
                    .font(.subheadline)
                    .fontWeight(.medium)
                Spacer()
                Button {
                    showNewChannelForm.toggle()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.plain)
                .help("New Channel")
            }
            .padding(10)

            if showNewChannelForm {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Channel name", text: $newChannelName)
                        .textFieldStyle(.roundedBorder)
                    Picker("Kind", selection: $newChannelKind) {
                        ForEach(ChannelKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .labelsHidden()
                    HStack {
                        Button("Cancel") {
                            showNewChannelForm = false
                            newChannelName = ""
                        }
                        .font(.caption)
                        Spacer()
                        Button("Create") {
                            if let created = sieveManager.addChannel(name: newChannelName, kind: newChannelKind) {
                                selectedChannelId = created.id
                                newChannelName = ""
                                showNewChannelForm = false
                            }
                        }
                        .font(.caption)
                        .disabled(newChannelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
                    HStack {
                        Label(channel.name, systemImage: channel.icon)
                            .font(.headline)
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

                        if sieveManager.channels.count > 1 {
                            Button(role: .destructive) {
                                sieveManager.removeChannel(channel)
                                selectedChannelId = sieveManager.channels.first?.id
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("Delete channel")
                        }
                    }

                    // Sieve settings
                    GroupBox("Channel Jev Sieve") {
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
                                    ForEach(channel.orderedTrackKeys, id: \.self) { key in
                                        Text(key.replacingOccurrences(of: "_", with: " ").capitalized).tag(key)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }

                            TextField("Selection focus (e.g., remote AI/ML, fully funded, EU/US)", text: $channelCriteria)
                                .textFieldStyle(.roundedBorder)

                            Text("Opportunity Prompt (noul instruction)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("Prompt describing valid opportunities", text: $channelPrompt, axis: .vertical)
                                .textFieldStyle(.roundedBorder)
                                .lineLimit(2...4)

                            HStack {
                                if channelSavedNotice {
                                    Text("Saved & re-sieving...")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Save & Re-sieve") {
                                    var updated = channel
                                    updated.mode = channelMode
                                    updated.targetTrack = channelTargetTrack
                                    updated.selectionCriteria = channelCriteria
                                    updated.sievePrompt = channelPrompt
                                    sieveManager.updateChannel(updated, clearCache: true)
                                    channelSavedNotice = true
                                    Task { await sieveManager.runJevSieveOnCurrentItems(channelId: updated.id) }
                                }
                            }
                        }
                        .padding(6)
                    }

                    // Feeds list
                    GroupBox("Feeds (\(channel.feeds.count))") {
                        VStack(alignment: .leading, spacing: 6) {
                            if channel.feeds.isEmpty {
                                Text("No feeds in this channel yet.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.vertical, 6)
                            } else {
                                ForEach(channel.feeds) { feed in
                                    FeedDetailRow(channelId: channel.id, feed: feed)
                                    if feed.id != channel.feeds.last?.id {
                                        Divider()
                                    }
                                }
                            }
                        }
                        .padding(6)
                    }

                    // Add custom feed
                    GroupBox("Add Custom Feed") {
                        VStack(alignment: .leading, spacing: 8) {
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
                        sieveManager.setAPIKey(apiKeyInput)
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

    private func syncChannelInputs() {
        guard let channel = selectedChannel else { return }
        channelMode = channel.mode
        channelTargetTrack = channel.targetTrack
        channelCriteria = channel.selectionCriteria
        channelPrompt = channel.sievePrompt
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

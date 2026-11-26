import SwiftUI

public struct ManageSievesView: View {
    public enum Selection: Hashable {
        case channel(UUID)
        case engine
    }

    @EnvironmentObject var manager: SieveManager
    @State private var selection: Selection?

    // New channel popover/inline creator
    @State private var isCreatingChannel = false
    @State private var newChannelName = ""
    @State private var newChannelKind: ChannelKind = .custom

    // Channel editor draft state
    @State private var channelNameDraft = ""
    @State private var channelMode: SieveMode = .balanced
    @State private var channelTargetTrack = "any"
    @State private var channelCriteria = ""
    @State private var channelPrompt = ""
    @State private var channelSavedNotice = false

    // Add custom feed state
    @State private var newFeedURL = ""
    @State private var newFeedTitle = ""
    @State private var newIncludeKeywords = ""
    @State private var newExcludeKeywords = ""
    @State private var urlError: String?

    // Engine configuration draft state
    @State private var endpointMode: JevEndpointMode = .direct
    @State private var apiKeyInput = ""
    @State private var proxyURLInput = ""
    @State private var proxyTokenInput = ""
    @State private var modelInput = "jev-latest"
    @State private var engineError: String?
    @State private var engineSavedNotice = false

    public init() {}

    public var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 215)
            Divider()
            detailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 680, idealWidth: 760, minHeight: 520, idealHeight: 600)
        .onAppear {
            if selection == nil {
                if let first = manager.channels.first {
                    selection = .channel(first.id)
                } else {
                    selection = .engine
                }
            }
            loadSelectedChannelDraft()
            loadEngineDraft()
        }
        .onChange(of: selection) { _ in
            urlError = nil
            channelSavedNotice = false
            engineSavedNotice = false
            loadSelectedChannelDraft()
            loadEngineDraft()
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Channels")
                    .font(.headline)
                Spacer()
                Button {
                    isCreatingChannel.toggle()
                    newChannelName = ""
                    newChannelKind = .custom
                } label: {
                    Image(systemName: isCreatingChannel ? "xmark" : "plus")
                        .imageScale(.small)
                }
                .buttonStyle(.plain)
                .help("Add channel")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            if isCreatingChannel {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Channel name", text: $newChannelName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { createChannel() }
                    Picker("Type", selection: $newChannelKind) {
                        ForEach(ChannelKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .labelsHidden()
                    HStack {
                        Button("Cancel") {
                            isCreatingChannel = false
                        }
                        .font(.caption)
                        Spacer()
                        Button("Add") {
                            createChannel()
                        }
                        .font(.caption)
                        .disabled(newChannelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                Divider()
            }

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(manager.channels) { channel in
                        sidebarChannelRow(channel)
                    }
                }
                .padding(8)
            }

            Divider()

            Button {
                selection = .engine
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3")
                        .frame(width: 16)
                    Text("Jev Engine & API")
                        .font(.system(size: 13))
                    Spacer()
                    Circle()
                        .fill(manager.isJevConfigured ? Color.green : Color.secondary.opacity(0.4))
                        .frame(width: 7, height: 7)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(selection == .engine ? Color.accentColor.opacity(0.15) : Color.clear)
                .cornerRadius(6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(8)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
    }

    private func sidebarChannelRow(_ channel: SieveChannel) -> some View {
        let isSelected = selection == .channel(channel.id)
        return Button {
            selection = .channel(channel.id)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: channel.icon)
                    .frame(width: 16)
                Text(channel.name)
                    .font(.system(size: 13))
                    .lineLimit(1)
                Spacer()
                Text("\(channel.feeds.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .opacity(channel.isEnabled ? 1.0 : 0.5)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
            .cornerRadius(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Detail Pane

    @ViewBuilder
    private var detailPane: some View {
        switch selection {
        case .channel(let channelId):
            if let channel = manager.channels.first(where: { $0.id == channelId }) {
                channelEditor(channel)
            } else {
                Text("Select a channel or Jev Engine.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .engine, .none:
            engineEditor
        }
    }

    private func channelEditor(_ channel: SieveChannel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Header
                HStack(spacing: 10) {
                    Image(systemName: channel.icon)
                        .font(.title3)
                    TextField("Channel name", text: $channelNameDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.headline)
                        .frame(maxWidth: 220)
                    Text(channel.kind.displayName)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14))
                        .clipShape(Capsule())
                    Spacer()
                    Toggle("Enabled", isOn: Binding(
                        get: { channel.isEnabled },
                        set: { _ in manager.toggleChannelEnabled(channel) }
                    ))
                    Button(role: .destructive) {
                        removeChannel(channel)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Remove channel")
                }

                Divider()

                // Feeds section
                HStack {
                    Text("Feeds")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Spacer()
                    if !channel.kind.presets.isEmpty {
                        Menu("Add Preset...") {
                            ForEach(channel.kind.presets) { preset in
                                let alreadyAdded = channel.feeds.contains {
                                    $0.url.caseInsensitiveCompare(preset.url) == .orderedSame
                                }
                                Button(alreadyAdded ? "\(preset.title) (Added)" : preset.title) {
                                    manager.addFeed(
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
                        .menuStyle(.borderedButton)
                        .fixedSize()
                    }
                }

                if channel.feeds.isEmpty {
                    Text("No feeds in this channel yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 6) {
                        ForEach(channel.feeds) { feed in
                            ChannelFeedRow(channelId: channel.id, feed: feed)
                        }
                    }
                }

                // Add Custom Feed form
                VStack(alignment: .leading, spacing: 6) {
                    Text("Add Custom Feed")
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)

                    TextField("Feed URL (https://...)", text: $newFeedURL)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addFeed(to: channel.id) }

                    HStack(spacing: 8) {
                        TextField("Display name (optional)", text: $newFeedTitle)
                            .textFieldStyle(.roundedBorder)
                        TextField("Include keywords (comma-separated)", text: $newIncludeKeywords)
                            .textFieldStyle(.roundedBorder)
                        TextField("Exclude keywords", text: $newExcludeKeywords)
                            .textFieldStyle(.roundedBorder)
                    }

                    if let urlError {
                        Text(urlError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    HStack {
                        Spacer()
                        Button("Add Feed") { addFeed(to: channel.id) }
                            .disabled(newFeedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
                .cornerRadius(8)

                Divider()

                // Per-Channel Jev Sieve
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Channel Jev Sieve")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Spacer()
                        channelSieveStatusLabel(for: channel)
                    }

                    HStack(spacing: 10) {
                        Picker("Mode", selection: $channelMode) {
                            ForEach(SieveMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .frame(maxWidth: .infinity)

                        Picker("Target Track", selection: $channelTargetTrack) {
                            Text("Any track").tag("any")
                            ForEach(channel.orderedTrackKeys, id: \.self) { key in
                                Text(humanizeTrackKey(key)).tag(key)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }

                    TextField("Selection focus (e.g., computational biology, EU/US, fully funded)", text: $channelCriteria)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        Text("Opportunity prompt")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Reset Prompt") {
                            channelPrompt = channel.kind.defaultSievePrompt
                        }
                        .font(.caption)
                        .buttonStyle(.link)
                    }

                    TextEditor(text: $channelPrompt)
                        .font(.system(size: 12))
                        .frame(height: 64)
                        .padding(4)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                        )

                    if let err = manager.jevLastError {
                        Text("Last Jev error: \(err)")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    HStack {
                        if channelSavedNotice {
                            Text("Saved & sieving items...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Save & Apply Sieve") {
                            saveChannelDraft(channel)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func channelSieveStatusLabel(for channel: SieveChannel) -> some View {
        if channelMode == .off {
            Text("Disabled")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } else if manager.isJevConfigured {
            Text("Active")
                .font(.caption2)
                .foregroundStyle(.green)
        } else {
            Button("Configure Jev Engine") {
                selection = .engine
            }
            .font(.caption2)
            .buttonStyle(.link)
        }
    }

    // MARK: - Engine Editor

    private var engineEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Jev Engine (TypeSafe AI)")
                        .font(.headline)
                    Spacer()
                    Text(manager.isJevConfigured ? "Configured" : "Not configured")
                        .font(.caption2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background((manager.isJevConfigured ? Color.green : Color.secondary).opacity(0.15))
                        .foregroundStyle(manager.isJevConfigured ? Color.green : Color.secondary)
                        .clipShape(Capsule())
                }

                Divider()

                Picker("Connection", selection: $endpointMode) {
                    ForEach(JevEndpointMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if endpointMode == .direct {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("TypeSafe API Key")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        SecureField("TypeSafe API Key (stored in macOS Keychain)", text: $apiKeyInput)
                            .textFieldStyle(.roundedBorder)
                        Text("Stored securely in macOS Keychain. Falls back to the TYPESAFE_API_KEY environment variable if left blank.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Proxy Endpoint URL")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("https://your-worker.workers.dev/v1/systemone", text: $proxyURLInput)
                            .textFieldStyle(.roundedBorder)

                        Text("Proxy Auth Token (optional)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        SecureField("Proxy Auth Token (stored in macOS Keychain)", text: $proxyTokenInput)
                            .textFieldStyle(.roundedBorder)

                        Text("Sends requests to your proxy/ relay without storing a TypeSafe API key on this Mac. Falls back to SIEVEBAR_PROXY_TOKEN if blank.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Model")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("jev-latest", text: $modelInput)
                        .textFieldStyle(.roundedBorder)
                }

                if let engineError {
                    Text(engineError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if let err = manager.jevLastError {
                    Text("Last Jev error: \(err)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                HStack {
                    Button("Clear Sieve Cache") {
                        manager.clearJevCache()
                        engineSavedNotice = false
                    }
                    Spacer()
                    if engineSavedNotice {
                        Text("Saved engine settings...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button("Save Engine Settings") {
                        saveEngineSettings()
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: - Actions

    private func createChannel() {
        guard let created = manager.addChannel(name: newChannelName, kind: newChannelKind) else {
            return
        }
        isCreatingChannel = false
        newChannelName = ""
        selection = .channel(created.id)
    }

    private func removeChannel(_ channel: SieveChannel) {
        manager.removeChannel(channel)
        if let first = manager.channels.first {
            selection = .channel(first.id)
        } else {
            selection = .engine
        }
    }

    private func loadSelectedChannelDraft() {
        guard case .channel(let id) = selection,
              let channel = manager.channels.first(where: { $0.id == id })
        else { return }
        channelNameDraft = channel.name
        channelMode = channel.mode
        channelTargetTrack = channel.targetTrack
        channelCriteria = channel.selectionCriteria
        channelPrompt = channel.sievePrompt
    }

    private func saveChannelDraft(_ channel: SieveChannel) {
        let liveChannel = manager.channels.first(where: { $0.id == channel.id }) ?? channel
        let trimmedName = channelNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = liveChannel
        if !trimmedName.isEmpty {
            updated.name = trimmedName
        }
        updated.mode = channelMode
        updated.targetTrack = channelTargetTrack
        updated.selectionCriteria = channelCriteria.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPrompt = channelPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.sievePrompt = trimmedPrompt.isEmpty ? liveChannel.kind.defaultSievePrompt : trimmedPrompt

        manager.updateChannel(updated, clearCache: true)
        channelSavedNotice = true
        Task { await manager.runJevSieveOnCurrentItems(channelId: updated.id) }
    }

    private func addFeed(to channelId: UUID) {
        var urlString = newFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !urlString.isEmpty else { return }

        if !urlString.contains("://") {
            urlString = "https://" + urlString
        }

        guard validatedHTTPURL(urlString) != nil else {
            urlError = "Please enter a valid http:// or https:// feed URL."
            return
        }

        let added = manager.addFeed(
            to: channelId,
            url: urlString,
            title: newFeedTitle,
            includeKeywords: newIncludeKeywords,
            excludeKeywords: newExcludeKeywords
        )

        if !added {
            urlError = "That feed URL is already configured in this channel."
            return
        }

        newFeedURL = ""
        newFeedTitle = ""
        newIncludeKeywords = ""
        newExcludeKeywords = ""
        urlError = nil
    }

    private func loadEngineDraft() {
        endpointMode = manager.engineConfig.endpointMode
        apiKeyInput = manager.currentAPIKey
        proxyURLInput = manager.engineConfig.proxyURL
        proxyTokenInput = manager.currentProxyToken
        modelInput = manager.engineConfig.model
        engineError = nil
    }

    private func saveEngineSettings() {
        let trimmedProxy = proxyURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if endpointMode == .proxy && validatedHTTPURL(trimmedProxy) == nil {
            engineError = "Please enter a valid http:// or https:// proxy endpoint URL."
            return
        }

        engineError = nil
        manager.setAPIKey(apiKeyInput)
        manager.setProxyToken(proxyTokenInput)

        let trimmedModel = modelInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let newConfig = JevEngineConfig(
            endpointMode: endpointMode,
            proxyURL: trimmedProxy,
            model: trimmedModel.isEmpty ? "jev-latest" : trimmedModel
        )
        manager.updateEngineConfig(newConfig, clearCache: true)
        engineSavedNotice = true
        Task { await manager.runJevSieveOnCurrentItems() }
    }

    private func humanizeTrackKey(_ key: String) -> String {
        key.replacingOccurrences(of: "_", with: " ").capitalized
    }
}

private struct ChannelFeedRow: View {
    @EnvironmentObject var manager: SieveManager
    let channelId: UUID
    let feed: Feed

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { feed.isEnabled },
                set: { _ in manager.toggleFeedEnabled(feed, in: channelId) }
            ))
            .labelsHidden()

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(feed.title)
                        .font(.system(size: 13))
                    if let status = manager.statuses[feed.id], let error = status.lastError {
                        Text(error)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                Text(feed.url)
                    .font(.caption)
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
                manager.removeFeed(feed, from: channelId)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
                    .imageScale(.small)
            }
            .buttonStyle(.plain)
            .help("Remove feed")
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
        .cornerRadius(6)
    }
}

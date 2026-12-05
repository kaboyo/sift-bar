import SwiftUI

private enum ItemSortOrder: String, CaseIterable {
    case newest = "Newest"
    case signal = "Best Signal"
}

public struct ContentView: View {
    @EnvironmentObject var sieveManager: SieveManager
    @State private var selectedChannelId: UUID? = nil
    @State private var showSavedOnly = false
    @State private var searchText = ""
    @State private var showSievedOut = false
    @State private var sortOrder: ItemSortOrder = .newest
    let onManageSieves: () -> Void
    let onManageChannel: ((UUID) -> Void)?

    public init(
        onManageSieves: @escaping () -> Void,
        onManageChannel: ((UUID) -> Void)? = nil
    ) {
        self.onManageSieves = onManageSieves
        self.onManageChannel = onManageChannel
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            channelFilterBar
            Divider()
            searchBar
            Divider()
            itemList
            Divider()
            footer
        }
        .frame(width: 460, height: 580)
        .onChange(of: sieveManager.channels) { _ in
            if let selected = selectedChannelId,
               !sieveManager.channels.contains(where: { $0.id == selected && $0.isEnabled })
            {
                selectedChannelId = nil
            }
        }
    }

    // MARK: - Subviews

    private var header: some View {
        HStack(spacing: 8) {
            Text("SiftBar")
                .font(.headline)

            if sieveManager.hasAnyActiveJevChannel {
                Text(sieveManager.engineConfig.endpointMode == .proxy ? "Jev: Proxy" : "Jev: Direct")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(Capsule())
            }

            if sieveManager.isRefreshing {
                ProgressView()
                    .scaleEffect(0.6)
                    .frame(width: 14, height: 14)
            }

            if failedFeedCount > 0 || sieveManager.jevLastError != nil {
                Button {
                    onManageSieves()
                } label: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .imageScale(.small)
                }
                .buttonStyle(.plain)
                .help(sieveManager.jevLastError ?? "\(failedFeedCount) feed(s) failed to refresh")
            }

            Spacer()

            if let date = sieveManager.lastRefreshed {
                Text(date.formatted(.relative(presentation: .named)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Button {
                Task { await sieveManager.fetchAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .imageScale(.small)
            }
            .buttonStyle(.plain)
            .disabled(sieveManager.isRefreshing)
            .help("Refresh now")

            Button {
                onManageSieves()
            } label: {
                Image(systemName: "gear")
                    .imageScale(.small)
            }
            .buttonStyle(.plain)
            .help("Manage channels & Jev Sieve")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var channelFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ChannelPill(
                    title: "All",
                    icon: "tray.2",
                    count: countVisibleItems(for: nil),
                    isSelected: !showSavedOnly && selectedChannelId == nil
                ) {
                    showSavedOnly = false
                    selectedChannelId = nil
                }

                if savedVisibleCount > 0 || showSavedOnly {
                    ChannelPill(
                        title: "Saved",
                        icon: "star.fill",
                        count: savedVisibleCount,
                        isSelected: showSavedOnly
                    ) {
                        showSavedOnly = true
                        selectedChannelId = nil
                    }
                }

                ForEach(enabledChannels) { channel in
                    ChannelPill(
                        title: channel.name,
                        icon: channel.icon,
                        count: countVisibleItems(for: channel.id),
                        isSelected: !showSavedOnly && selectedChannelId == channel.id
                    ) {
                        showSavedOnly = false
                        selectedChannelId = channel.id
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .imageScale(.small)
            TextField("Search (e.g. postdoc europe -webinar)...", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
            if !searchText.isEmpty {
                Button {
                    saveCurrentSearchAsChannel()
                } label: {
                    Label("Save", systemImage: "plus.circle")
                        .font(.caption2)
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .help("Create a custom Search Case from this query")

                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .imageScale(.small)
                }
                .buttonStyle(.plain)
            }
            if sievedOutCount > 0 {
                Button(showSievedOut ? "Hide \(sievedOutCount) sieved" : "+\(sievedOutCount) sieved") {
                    showSievedOut.toggle()
                }
                .buttonStyle(.plain)
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            if let activeChannel = selectedChannel {
                Menu {
                    Section("Mode: \(activeChannel.name)") {
                        ForEach(SieveMode.allCases) { mode in
                            Button {
                                var updated = activeChannel
                                updated.mode = mode
                                sieveManager.updateChannel(updated, clearCache: true)
                                Task { await sieveManager.runJevSieveOnCurrentItems(channelId: updated.id) }
                            } label: {
                                if activeChannel.mode == mode {
                                    Label(mode.label, systemImage: "checkmark")
                                } else {
                                    Text(mode.label)
                                }
                            }
                        }
                    }
                    Divider()
                    Button {
                        var updated = activeChannel
                        updated.autoFilterNoise.toggle()
                        sieveManager.updateChannel(updated, clearCache: false)
                    } label: {
                        Label("Auto-Suppress Noise", systemImage: activeChannel.autoFilterNoise ? "checkmark.square" : "square")
                    }
                    Button {
                        var updated = activeChannel
                        updated.deduplicateAcrossFeeds.toggle()
                        sieveManager.updateChannel(updated, clearCache: false)
                    } label: {
                        Label("Deduplicate Feeds", systemImage: activeChannel.deduplicateAcrossFeeds ? "checkmark.square" : "square")
                    }
                    Divider()
                    Button("Edit Search Case...") {
                        if let onManageChannel {
                            onManageChannel(activeChannel.id)
                        } else {
                            onManageSieves()
                        }
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .imageScale(.small)
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Quick customize \(activeChannel.name)")
            }

            Button {
                sortOrder = (sortOrder == .newest) ? .signal : .newest
            } label: {
                Label(sortOrder.rawValue, systemImage: sortOrder == .newest ? "clock" : "sparkles")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Toggle sort order (Newest vs Best Signal)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
    }

    // MARK: - Computed Filtering

    private var enabledChannels: [SieveChannel] {
        sieveManager.channels.filter(\.isEnabled)
    }

    private var channelMap: [UUID: SieveChannel] {
        Dictionary(uniqueKeysWithValues: sieveManager.channels.map { ($0.id, $0) })
    }

    private var enabledFeedIds: Set<UUID> {
        Set(enabledChannels.flatMap { $0.feeds.filter(\.isEnabled).map(\.id) })
    }

    private var failedFeedCount: Int {
        let activeIds = enabledFeedIds
        return sieveManager.statuses.filter { activeIds.contains($0.key) && $0.value.lastError != nil }.count
    }

    private var sievedOutCount: Int {
        let activeFeedIds = enabledFeedIds
        return sieveManager.items.filter { item in
            guard activeFeedIds.contains(item.feedId) else { return false }
            if let selectedChannelId, item.channelId != selectedChannelId { return false }
            return !sieveManager.effectiveSieveOutcome(for: item).passed
        }.count
    }

    private func countVisibleItems(for channelId: UUID?) -> Int {
        let activeFeedIds = enabledFeedIds
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return sieveManager.items.filter { item in
            guard activeFeedIds.contains(item.feedId) else { return false }
            if let channelId, item.channelId != channelId { return false }
            if !showSievedOut && !sieveManager.effectiveSieveOutcome(for: item).passed {
                return false
            }
            guard !query.isEmpty else { return true }
            return matchesQuery(item, query: query)
        }.count
    }

    private var savedVisibleCount: Int {
        let activeFeedIds = enabledFeedIds
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return sieveManager.items.filter { item in
            guard activeFeedIds.contains(item.feedId), sieveManager.isSaved(item) else { return false }
            guard !query.isEmpty else { return true }
            return matchesQuery(item, query: query)
        }.count
    }

    private var visibleItems: [FeedItem] {
        let activeFeedIds = enabledFeedIds
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var filtered = sieveManager.items.filter { item in
            guard activeFeedIds.contains(item.feedId) else { return false }
            if showSavedOnly {
                guard sieveManager.isSaved(item) else { return false }
            } else {
                if let selectedChannelId, item.channelId != selectedChannelId { return false }
                if !showSievedOut && !sieveManager.effectiveSieveOutcome(for: item).passed {
                    return false
                }
            }
            guard !query.isEmpty else { return true }
            return matchesQuery(item, query: query)
        }
        if sortOrder == .signal {
            filtered.sort { lhs, rhs in
                let lScore = signalRank(for: lhs)
                let rScore = signalRank(for: rhs)
                if lScore != rScore { return lScore > rScore }
                return (lhs.pubDate ?? .distantPast) > (rhs.pubDate ?? .distantPast)
            }
        }
        return Array(filtered.prefix(80))
    }

    private func signalRank(for item: FeedItem) -> Int {
        let outcome = sieveManager.effectiveSieveOutcome(for: item)
        if !outcome.passed { return -1 }
        var score = sieveManager.jevDecisions[item.id]?.signalScore ?? 50
        if sieveManager.localAssessments[item.id]?.isUrgentDeadline == true {
            score += 15
        }
        return score
    }

    private var selectedChannel: SieveChannel? {
        guard let selectedChannelId else { return nil }
        return channelMap[selectedChannelId]
    }

    private func matchesQuery(_ item: FeedItem, query: String) -> Bool {
        let track = sieveManager.jevDecisions[item.id]?.trackChoice.replacingOccurrences(of: "_", with: " ") ?? ""
        let deadline = sieveManager.localAssessments[item.id]?.deadlineLabel ?? ""
        return KeywordFilter.matchesSearchQuery(
            query,
            in: [item.title, item.feedTitle, item.channelName, item.summary, track, deadline]
        )
    }

    private func saveCurrentSearchAsChannel() {
        let topic = KeywordFilter.positiveSearchTopic(from: searchText)
        let raw = topic.isEmpty ? searchText.trimmingCharacters(in: .whitespacesAndNewlines) : topic
        guard !raw.isEmpty, let rssURL = SearchQuerySource.googleNews.buildURL(query: raw) else { return }

        let title = raw.prefix(24).trimmingCharacters(in: .whitespacesAndNewlines)
        let starterFeed = Feed(title: "Google News: \(raw)", url: rssURL)
        let created = sieveManager.addChannel(
            from: .blank,
            customName: title.capitalized,
            icon: "magnifyingglass",
            initialFeed: starterFeed
        )
        showSavedOnly = false
        selectedChannelId = created.id
        searchText = ""
    }

    private var itemList: some View {
        Group {
            if visibleItems.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visibleItems) { item in
                            let decision: JevDecision? = {
                                guard let channel = channelMap[item.channelId],
                                      sieveManager.isJevActive(for: channel)
                                else { return nil }
                                return sieveManager.jevDecisions[item.id]
                            }()
                            let outcome = sieveManager.effectiveSieveOutcome(for: item)
                            let local = sieveManager.localAssessments[item.id]
                            ItemRow(
                                item: item,
                                showChannelBadge: showSavedOnly || selectedChannelId == nil,
                                decision: decision,
                                localAssessment: local,
                                sievedOutReason: outcome.passed ? nil : outcome.reason,
                                isSaved: sieveManager.isSaved(item),
                                onToggleSave: { sieveManager.toggleSaved(item) }
                            )
                            Divider()
                                .padding(.leading, 12)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            if sieveManager.isRefreshing {
                ProgressView("Loading feeds...")
            } else if enabledChannels.isEmpty || enabledFeedIds.isEmpty {
                Text("No enabled search cases or feeds configured.")
                    .foregroundStyle(.secondary)
                Button("Customize Search Cases") { onManageSieves() }
                    .buttonStyle(.link)
            } else if !searchText.isEmpty {
                Text("No opportunities match \"\(searchText)\".")
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Button("Monitor \"\(KeywordFilter.positiveSearchTopic(from: searchText).isEmpty ? searchText : KeywordFilter.positiveSearchTopic(from: searchText))\"") {
                        saveCurrentSearchAsChannel()
                    }
                    Button("Clear search") { searchText = "" }
                        .buttonStyle(.link)
                }
            } else {
                Text("No opportunities passed the current filter.")
                    .foregroundStyle(.secondary)
                Button("Refresh") {
                    Task { await sieveManager.fetchAll() }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack {
            Text("\(visibleItems.count) shown")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Manage Sieves") { onManageSieves() }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("•")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

// MARK: - Subcomponents

private struct ChannelPill: View {
    let title: String
    let icon: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .imageScale(.small)
                Text(title)
                    .font(.caption)
                    .fontWeight(isSelected ? .semibold : .regular)
                Text("\(count)")
                    .font(.caption2)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.9)) : AnyShapeStyle(.secondary))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isSelected ? Color.accentColor : Color(nsColor: .controlColor).opacity(0.45))
            .foregroundStyle(isSelected ? .white : .primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct ItemRow: View {
    let item: FeedItem
    let showChannelBadge: Bool
    let decision: JevDecision?
    let localAssessment: LocalSieveAssessment?
    let sievedOutReason: String?
    let isSaved: Bool
    let onToggleSave: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Button {
                openFeedURL(item.link)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(sievedOutReason != nil ? .secondary : .primary)

                    HStack(spacing: 6) {
                        if showChannelBadge {
                            Label(item.channelName, systemImage: item.channelIcon)
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.secondary.opacity(0.12))
                                .foregroundStyle(.secondary)
                                .clipShape(Capsule())
                                .lineLimit(1)
                        }
                        Text(item.feedTitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let deadlineLabel = localAssessment?.deadlineLabel, sievedOutReason == nil {
                            let urgent = localAssessment?.isUrgentDeadline == true
                            Text(deadlineLabel)
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background((urgent ? Color.orange : Color.blue).opacity(0.12))
                                .foregroundStyle(urgent ? Color.orange : Color.blue)
                                .clipShape(Capsule())
                        }
                        if let sievedOutReason {
                            Text(sievedOutReason)
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.orange.opacity(0.14))
                                .foregroundStyle(Color.orange)
                                .clipShape(Capsule())
                                .lineLimit(1)
                        } else if let decision {
                            Text(decision.badgeText)
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background((decision.passed ? Color.green : Color.orange).opacity(0.14))
                                .foregroundStyle(decision.passed ? Color.green : Color.orange)
                                .clipShape(Capsule())
                        }
                        Spacer()
                        if let date = item.pubDate {
                            Text(date.formatted(.relative(presentation: .named)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isSaved || isHovered {
                Button(action: onToggleSave) {
                    Image(systemName: isSaved ? "star.fill" : "star")
                        .font(.caption)
                        .foregroundStyle(isSaved ? Color.yellow : Color.secondary)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
                .help(isSaved ? "Remove bookmark" : "Bookmark opportunity")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isHovered ? Color.accentColor.opacity(0.12) : Color.clear)
        .onHover { isHovered = $0 }
        .help(item.summary.isEmpty ? item.title : String(item.summary.prefix(240)))
        .contextMenu {
            Button("Open in Browser") {
                openFeedURL(item.link)
            }
            Button(isSaved ? "Remove Bookmark" : "Bookmark Opportunity") {
                onToggleSave()
            }
            Divider()
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.link, forType: .string)
            }
            Button("Copy Title & Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("\(item.title)\n\(item.link)", forType: .string)
            }
        }
    }
}

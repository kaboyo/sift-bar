import SwiftUI

public struct ContentView: View {
    @EnvironmentObject var sieveManager: SieveManager
    @State private var selectedChannelId: UUID? = nil
    @State private var showSavedOnly = false
    @State private var searchText = ""
    @State private var showSievedOut = false
    let onManageSieves: () -> Void

    public init(onManageSieves: @escaping () -> Void) {
        self.onManageSieves = onManageSieves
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
            TextField("Filter opportunities...", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .imageScale(.small)
                }
                .buttonStyle(.plain)
            }
            if sieveOutAvailable && sievedOutCount > 0 {
                Button(showSievedOut ? "Hide \(sievedOutCount) sieved" : "+\(sievedOutCount) sieved") {
                    showSievedOut.toggle()
                }
                .buttonStyle(.plain)
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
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

    private var sieveOutAvailable: Bool {
        if let selectedChannelId, let channel = channelMap[selectedChannelId] {
            return sieveManager.isJevActive(for: channel)
        }
        return sieveManager.hasAnyActiveJevChannel
    }

    private var sievedOutCount: Int {
        let activeFeedIds = enabledFeedIds
        let map = channelMap
        return sieveManager.items.filter { item in
            guard activeFeedIds.contains(item.feedId) else { return false }
            if let selectedChannelId, item.channelId != selectedChannelId { return false }
            guard let channel = map[item.channelId], sieveManager.isJevActive(for: channel) else { return false }
            return sieveManager.jevDecisions[item.id]?.passed == false
        }.count
    }

    private func countVisibleItems(for channelId: UUID?) -> Int {
        let activeFeedIds = enabledFeedIds
        let map = channelMap
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return sieveManager.items.filter { item in
            guard activeFeedIds.contains(item.feedId) else { return false }
            if let channelId, item.channelId != channelId { return false }
            if let channel = map[item.channelId], sieveManager.isJevActive(for: channel), !showSievedOut {
                if let decision = sieveManager.jevDecisions[item.id], !decision.passed {
                    return false
                }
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
        let map = channelMap
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = sieveManager.items.filter { item in
            guard activeFeedIds.contains(item.feedId) else { return false }
            if showSavedOnly {
                guard sieveManager.isSaved(item) else { return false }
            } else {
                if let selectedChannelId, item.channelId != selectedChannelId { return false }
                if let channel = map[item.channelId], sieveManager.isJevActive(for: channel), !showSievedOut {
                    if let decision = sieveManager.jevDecisions[item.id], !decision.passed {
                        return false
                    }
                }
            }
            guard !query.isEmpty else { return true }
            return matchesQuery(item, query: query)
        }
        return Array(filtered.prefix(80))
    }

    private func matchesQuery(_ item: FeedItem, query: String) -> Bool {
        item.title.lowercased().contains(query)
            || item.feedTitle.lowercased().contains(query)
            || item.channelName.lowercased().contains(query)
            || item.summary.lowercased().contains(query)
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
                            ItemRow(
                                item: item,
                                showChannelBadge: showSavedOnly || selectedChannelId == nil,
                                decision: decision,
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
                Button("Clear search") { searchText = "" }
                    .buttonStyle(.link)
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
                        .foregroundStyle(decision?.passed == false ? .secondary : .primary)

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
                        if let decision {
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

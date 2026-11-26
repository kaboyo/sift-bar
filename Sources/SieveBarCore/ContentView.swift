import SwiftUI

public struct ContentView: View {
    @EnvironmentObject var manager: SieveManager
    @State private var selectedChannelId: UUID? = nil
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
            channelStrip
            Divider()
            searchBar
            Divider()
            itemList
            Divider()
            footer
        }
        .frame(width: 480, height: 580)
        .onChange(of: manager.channels) { channels in
            if let selectedChannelId,
               !channels.contains(where: { $0.id == selectedChannelId && $0.isEnabled })
            {
                self.selectedChannelId = nil
            }
        }
    }

    // MARK: - Subviews

    private var header: some View {
        HStack(spacing: 8) {
            Text("SieveBar")
                .font(.headline)

            if manager.hasAnyActiveJevChannel {
                Text(manager.engineConfig.endpointMode == .proxy ? "Jev Proxy" : "Jev")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(Capsule())
            }

            if manager.isRefreshing {
                ProgressView()
                    .scaleEffect(0.6)
                    .frame(width: 14, height: 14)
            }

            if failedFeedCount > 0 || manager.jevLastError != nil {
                Button {
                    onManageSieves()
                } label: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .imageScale(.small)
                }
                .buttonStyle(.plain)
                .help(manager.jevLastError ?? "\(failedFeedCount) feed(s) failed to refresh")
            }

            Spacer()

            if let date = manager.lastRefreshed {
                Text(date.formatted(.relative(presentation: .named)))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Button {
                Task { await manager.fetchAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .imageScale(.small)
            }
            .buttonStyle(.plain)
            .disabled(manager.isRefreshing)
            .help("Refresh now")

            Button {
                onManageSieves()
            } label: {
                Image(systemName: "gear")
                    .imageScale(.small)
            }
            .buttonStyle(.plain)
            .help("Manage channels, feeds & Jev Sieve")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var channelStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                channelPill(title: "All", icon: nil, isSelected: selectedChannelId == nil) {
                    selectedChannelId = nil
                }

                ForEach(enabledChannels) { channel in
                    channelPill(
                        title: channel.name,
                        icon: channel.icon,
                        isSelected: selectedChannelId == channel.id
                    ) {
                        selectedChannelId = channel.id
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    private func channelPill(
        title: String,
        icon: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.caption2)
                }
                Text(title)
                    .font(.caption)
                    .fontWeight(isSelected ? .semibold : .regular)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(isSelected ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor).opacity(0.7))
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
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
            if sievedOutCount > 0 {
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

    // MARK: - Derived Data

    private var enabledChannels: [SieveChannel] {
        manager.channels.filter(\.isEnabled)
    }

    private var enabledChannelMap: [UUID: SieveChannel] {
        Dictionary(uniqueKeysWithValues: enabledChannels.map { ($0.id, $0) })
    }

    private var enabledFeedIds: Set<UUID> {
        Set(enabledChannels.flatMap { $0.feeds.filter(\.isEnabled).map(\.id) })
    }

    private var failedFeedCount: Int {
        let ids = enabledFeedIds
        return manager.statuses.filter { ids.contains($0.key) && $0.value.lastError != nil }.count
    }

    private var channelScopedItems: [FeedItem] {
        let channelMap = enabledChannelMap
        let feedIds = enabledFeedIds
        return manager.items.filter { item in
            guard channelMap[item.channelId] != nil, feedIds.contains(item.feedId) else {
                return false
            }
            if let selectedChannelId, item.channelId != selectedChannelId {
                return false
            }
            return true
        }
    }

    private var sievedOutCount: Int {
        let channelMap = enabledChannelMap
        return channelScopedItems.filter { item in
            guard let channel = channelMap[item.channelId], manager.isJevActive(for: channel) else {
                return false
            }
            return manager.jevDecisions[item.id]?.passed == false
        }.count
    }

    private var visibleItems: [FeedItem] {
        let channelMap = enabledChannelMap
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filtered = channelScopedItems.filter { item in
            if let channel = channelMap[item.channelId],
               manager.isJevActive(for: channel),
               !showSievedOut,
               let decision = manager.jevDecisions[item.id],
               !decision.passed
            {
                return false
            }
            guard !query.isEmpty else { return true }
            return item.title.lowercased().contains(query)
                || item.feedTitle.lowercased().contains(query)
                || item.channelName.lowercased().contains(query)
                || item.summary.lowercased().contains(query)
        }

        return Array(filtered.prefix(80))
    }

    // MARK: - List & Footer

    private var itemList: some View {
        Group {
            if visibleItems.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visibleItems) { item in
                            let channel = enabledChannelMap[item.channelId]
                            let decision = channel.flatMap { manager.isJevActive(for: $0) ? manager.jevDecisions[item.id] : nil }
                            SieveItemRow(
                                item: item,
                                decision: decision,
                                showChannelBadge: selectedChannelId == nil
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
            if manager.isRefreshing {
                ProgressView("Loading feeds...")
            } else if enabledChannels.isEmpty || enabledFeedIds.isEmpty {
                Text("No enabled channels or feeds configured.")
                    .foregroundStyle(.secondary)
                Button("Configure channels & feeds") { onManageSieves() }
                    .buttonStyle(.link)
            } else if !searchText.isEmpty {
                Text("No opportunities match \"\(searchText)\".")
                    .foregroundStyle(.secondary)
                Button("Clear search") { searchText = "" }
                    .buttonStyle(.link)
            } else {
                Text("No announcements passed the current filter.")
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    if sievedOutCount > 0 {
                        Button("Show sieved (\(sievedOutCount))") {
                            showSievedOut = true
                        }
                    }
                    Button("Refresh") {
                        Task { await manager.fetchAll() }
                    }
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
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

// MARK: - Item Row

struct SieveItemRow: View {
    let item: FeedItem
    let decision: JevDecision?
    let showChannelBadge: Bool
    @State private var isHovered = false

    var body: some View {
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
                        HStack(spacing: 3) {
                            Image(systemName: item.channelIcon)
                            Text(item.channelName)
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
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
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHovered ? Color.accentColor.opacity(0.12) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

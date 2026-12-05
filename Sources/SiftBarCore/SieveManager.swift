import Foundation
import UserNotifications

// MARK: - Feed HTTP Transport (Testable)

public protocol FeedHTTPTransport: Sendable {
    func fetch(_ request: URLRequest) async throws -> (Data, URLResponse)
}

public struct URLSessionFeedTransport: FeedHTTPTransport {
    public init() {}

    public func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await URLSession.shared.data(for: request)
    }
}

// MARK: - Persisted Config

public struct SievePersistedConfig: Codable, Equatable, Sendable {
    public var channels: [SieveChannel]
    public var engineConfig: JevEngineConfig

    public init(channels: [SieveChannel], engineConfig: JevEngineConfig = JevEngineConfig()) {
        self.channels = channels
        self.engineConfig = engineConfig
    }
}

// MARK: - SieveManager

@MainActor
public final class SieveManager: ObservableObject {
    public static let shared = SieveManager()

    public static let keychainService = "com.local.siftbar.typesafe"
    public static let apiKeyAccount = "TYPESAFE_API_KEY"
    public static let proxyTokenAccount = "PROXY_TOKEN"

    public static let defaultChannels: [SieveChannel] = [
        SieveChannel(
            id: UUID(uuidString: "46B2EFFC-E0D3-4D2A-82D9-FF738D083532")!,
            name: "Fellowships",
            icon: "rosette",
            kind: .fellowships,
            feeds: [
                Feed(title: "ProFellow", url: "https://www.profellow.com/feed/"),
                Feed(title: "Opportunity Desk — Fellowships", url: "https://opportunitydesk.org/category/fellowships/feed/"),
                Feed(title: "Opportunities For Africans — Fellowships", url: "https://www.opportunitiesforafricans.com/category/fellowships/feed/"),
                Feed(title: "EURAXESS Research & MSCA", url: "https://euraxess.ec.europa.eu/job-feed")
            ]
        ),
        SieveChannel(
            id: UUID(uuidString: "AFC60FE3-74F0-4412-AADF-D6DFD3534F8B")!,
            name: "Scholarships",
            icon: "graduationcap",
            kind: .scholarships,
            feeds: [
                Feed(title: "Scholars4Dev", url: "https://www.scholars4dev.com/feed/"),
                Feed(title: "Opportunities For Africans — Scholarships", url: "https://www.opportunitiesforafricans.com/category/scholarships/feed/"),
                Feed(title: "IOScholarships", url: "https://ioscholarships.com/feed/"),
                Feed(title: "Opportunities Corners", url: "https://opportunitiescorners.com/feed/")
            ]
        ),
        SieveChannel(
            id: UUID(uuidString: "1298D97C-DFB2-44E1-A124-333129CF874B")!,
            name: "Jobs",
            icon: "briefcase",
            kind: .jobs,
            feeds: [
                Feed(title: "Himalayas Remote Jobs", url: "https://himalayas.app/jobs/rss"),
                Feed(title: "We Work Remotely — Programming", url: "https://weworkremotely.com/categories/remote-programming-jobs.rss"),
                Feed(title: "Jobicy — Data Science & AI", url: "https://jobicy.com/?feed=job_feed&job_categories=data-science"),
                Feed(title: "Remotive — All Remote Jobs", url: "https://remotive.com/remote-jobs/feed")
            ]
        ),
        SieveChannel(
            id: UUID(uuidString: "D9A31E70-5C14-4F8B-9A22-0B8F6C21A410")!,
            name: "Grants",
            icon: "building.columns",
            kind: .grants,
            feeds: [
                Feed(title: "UKRI Funding Opportunities", url: "https://www.ukri.org/opportunity/feed/"),
                Feed(title: "NSF Funding Announcements", url: "https://www.nsf.gov/rss/rss_www_funding_pgm_annc_inf.xml"),
                Feed(title: "NSF Upcoming Due Dates", url: "https://www.nsf.gov/rss/rss_www_funding-upcoming/rss.xml")
            ]
        )
    ]

    public static func defaultStorageDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport.appendingPathComponent("com.local.siftbar", isDirectory: true)
    }

    @Published public var channels: [SieveChannel] = []
    @Published public var engineConfig: JevEngineConfig = JevEngineConfig()
    @Published public var items: [FeedItem] = []
    @Published public var statuses: [UUID: FeedStatus] = [:]
    @Published public var jevDecisions: [String: JevDecision] = [:]
    @Published public var jevLastError: String?
    @Published public var localAssessments: [String: LocalSieveAssessment] = [:]
    @Published public var duplicateReasons: [String: String] = [:]
    @Published public var savedItemIds: Set<String> = []
    @Published public var isRefreshing = false
    @Published public var lastRefreshed: Date?

    private var seenItemOrder: [String] = []
    private var seenItemIds: Set<String> = []
    private var jevDecisionOrder: [String] = []
    private let defaults: UserDefaults
    private let storageDirectory: URL
    private let configFileURL: URL
    private let feedTransport: any FeedHTTPTransport
    private let jevClient: JevSieveClient
    private let useKeychain: Bool
    private var cachedAPIKey: String = ""
    private var cachedProxyToken: String = ""
    private let maxSeenIds = 2500

    private enum Keys {
        static let seenIds = "seenItemIds"
        static let jevDecisions = "jevSieveDecisions"
        static let savedIds = "savedItemIds"
    }

    public init(
        userDefaults: UserDefaults = .standard,
        storageDirectory: URL? = nil,
        feedTransport: any FeedHTTPTransport = URLSessionFeedTransport(),
        jevClient: JevSieveClient = JevSieveClient(),
        useKeychain: Bool = true
    ) {
        let resolvedDir = storageDirectory ?? Self.defaultStorageDirectory()
        self.defaults = userDefaults
        self.storageDirectory = resolvedDir
        self.configFileURL = resolvedDir.appendingPathComponent("config.json")
        self.feedTransport = feedTransport
        self.jevClient = jevClient
        self.useKeychain = useKeychain

        loadConfig()
        loadSeenIds()
        loadJevDecisions()
        loadSavedIds()
        if useKeychain {
            if engineConfig.endpointMode == .direct {
                cachedAPIKey = KeychainStore.load(service: Self.keychainService, account: Self.apiKeyAccount)
            }
            cachedProxyToken = KeychainStore.load(service: Self.keychainService, account: Self.proxyTokenAccount)
        }
    }

    // MARK: - Credentials & Engine Status

    public var currentAPIKey: String {
        if !cachedAPIKey.isEmpty { return cachedAPIKey }
        return ProcessInfo.processInfo.environment["TYPESAFE_API_KEY"] ?? ""
    }

    public var currentProxyToken: String {
        if !cachedProxyToken.isEmpty { return cachedProxyToken }
        return ProcessInfo.processInfo.environment["SIFTBAR_PROXY_TOKEN"] ?? ""
    }

    public var hasAPIKey: Bool {
        !currentAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var isJevConfigured: Bool {
        switch engineConfig.endpointMode {
        case .direct:
            return hasAPIKey
        case .proxy:
            return engineConfig.resolvedEndpointURL() != nil
        }
    }

    public func isJevActive(for channel: SieveChannel) -> Bool {
        channel.mode != .off && isJevConfigured
    }

    public var hasAnyActiveJevChannel: Bool {
        isJevConfigured && channels.contains { $0.isEnabled && $0.mode != .off }
    }

    public func setAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        cachedAPIKey = trimmed
        if useKeychain {
            KeychainStore.save(service: Self.keychainService, account: Self.apiKeyAccount, value: trimmed)
        }
        jevLastError = nil
    }

    public func setProxyToken(_ token: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        cachedProxyToken = trimmed
        if useKeychain {
            KeychainStore.save(service: Self.keychainService, account: Self.proxyTokenAccount, value: trimmed)
        }
        jevLastError = nil
    }

    public func loadStoredAPIKeyIfNeeded() {
        guard useKeychain, cachedAPIKey.isEmpty else { return }
        cachedAPIKey = KeychainStore.load(service: Self.keychainService, account: Self.apiKeyAccount)
    }

    public func clearKeychainSecrets() {
        setAPIKey("")
        setProxyToken("")
    }

    public func updateEngineConfig(_ newConfig: JevEngineConfig, clearCache: Bool = true) {
        engineConfig = newConfig
        if newConfig.endpointMode == .direct {
            loadStoredAPIKeyIfNeeded()
        }
        saveConfig()
        if clearCache {
            clearJevCache()
        } else {
            jevLastError = nil
        }
    }

    public func clearJevCache() {
        jevDecisions.removeAll()
        jevDecisionOrder.removeAll()
        saveJevDecisions()
        jevLastError = nil
    }

    // MARK: - Bookmarks & Engine Connection Test

    public func isSaved(_ item: FeedItem) -> Bool {
        savedItemIds.contains(item.id)
    }

    public func toggleSaved(_ item: FeedItem) {
        if savedItemIds.contains(item.id) {
            savedItemIds.remove(item.id)
        } else {
            savedItemIds.insert(item.id)
        }
        saveSavedIds()
    }

    public func clearSavedItems() {
        savedItemIds.removeAll()
        saveSavedIds()
    }

    /// Evaluates local pre-sieve rules, cross-feed deduplication, and cached Jev decisions for an item.
    public func effectiveSieveOutcome(for item: FeedItem) -> (passed: Bool, reason: String?) {
        if let dupReason = duplicateReasons[item.id] {
            return (false, dupReason)
        }
        if let local = localAssessments[item.id], local.isNoise {
            return (false, local.reason ?? "Filtered noise")
        }
        if let channel = channels.first(where: { $0.id == item.channelId }),
           isJevActive(for: channel),
           let decision = jevDecisions[item.id]
        {
            return (decision.passed, decision.reason)
        }
        return (true, nil)
    }

    public func refreshNoiseEvaluations(referenceDate: Date = Date()) {
        let channelMap = Dictionary(uniqueKeysWithValues: channels.map { ($0.id, $0) })
        var nextAssessments: [String: LocalSieveAssessment] = [:]
        for item in items {
            guard let channel = channelMap[item.channelId] else { continue }
            nextAssessments[item.id] = NoisePreSieve.assess(item: item, channel: channel, referenceDate: referenceDate)
        }
        localAssessments = nextAssessments
        duplicateReasons = FeedDeduplicator.findDuplicates(in: items, channelsById: channelMap)
    }

    public func testEngineConnection(
        engineConfig overrideConfig: JevEngineConfig? = nil,
        apiKey overrideAPIKey: String? = nil,
        proxyToken overrideProxyToken: String? = nil
    ) async -> Result<String, Error> {
        let cfg = overrideConfig ?? engineConfig
        let key = overrideAPIKey ?? currentAPIKey
        let token = overrideProxyToken ?? currentProxyToken

        if cfg.endpointMode == .proxy {
            guard let endpointURL = cfg.resolvedEndpointURL(),
                  var components = URLComponents(url: endpointURL, resolvingAgainstBaseURL: false)
            else {
                return .failure(JevSieveError.invalidEndpoint)
            }
            components.path = "/health"
            components.query = nil
            guard let healthURL = components.url else {
                return .failure(JevSieveError.invalidEndpoint)
            }

            do {
                var request = URLRequest(url: healthURL)
                request.timeoutInterval = 10
                let (_, response) = try await feedTransport.fetch(request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    return .failure(JevSieveError.httpError(http.statusCode))
                }
                return .success("Proxy reachable (\(healthURL.host ?? "OK") /health)")
            } catch {
                return .failure(error)
            }
        }

        let probeChannel = channels.first ?? Self.defaultChannels[0]
        let probeItem = FeedItem(
            id: "connection-probe",
            title: "Postdoctoral Research Fellowship 2026",
            link: "https://example.org/fellowship",
            summary: "Fully funded 2-year postdoctoral research fellowship.",
            pubDate: Date(),
            feedTitle: "Connection Test",
            feedId: UUID(),
            channelId: probeChannel.id,
            channelName: probeChannel.name,
            channelIcon: probeChannel.icon
        )
        do {
            let decision = try await jevClient.evaluate(
                item: probeItem,
                channel: probeChannel,
                engineConfig: cfg,
                apiKey: key,
                proxyToken: token
            )
            return .success("Connected (\(decision.badgeText))")
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Persistence

    private func loadConfig() {
        if let data = try? Data(contentsOf: configFileURL),
           let decoded = try? JSONDecoder().decode(SievePersistedConfig.self, from: data)
        {
            channels = decoded.channels
            engineConfig = decoded.engineConfig
            return
        }
        channels = Self.defaultChannels
        engineConfig = JevEngineConfig()
        saveConfig()
    }

    public func saveConfig() {
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        let payload = SievePersistedConfig(channels: channels, engineConfig: engineConfig)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(payload) {
            try? data.write(to: configFileURL, options: .atomic)
        }
    }

    private func loadSeenIds() {
        let stored = defaults.stringArray(forKey: Keys.seenIds) ?? []
        seenItemOrder = stored
        seenItemIds = Set(stored)
    }

    private func saveSeenIds() {
        if seenItemOrder.count > maxSeenIds {
            let overflow = seenItemOrder.count - maxSeenIds
            seenItemOrder.removeFirst(overflow)
            seenItemIds = Set(seenItemOrder)
        }
        defaults.set(seenItemOrder, forKey: Keys.seenIds)
    }

    private func recordSeenId(_ id: String) {
        guard !seenItemIds.contains(id) else { return }
        seenItemIds.insert(id)
        seenItemOrder.append(id)
    }

    private func loadJevDecisions() {
        if let data = defaults.data(forKey: Keys.jevDecisions),
           let decoded = try? JSONDecoder().decode([String: JevDecision].self, from: data)
        {
            jevDecisions = decoded
            jevDecisionOrder = Array(decoded.keys)
        }
    }

    private func saveJevDecisions() {
        if jevDecisionOrder.count > maxSeenIds {
            let overflow = jevDecisionOrder.count - maxSeenIds
            let removed = jevDecisionOrder.prefix(overflow)
            jevDecisionOrder.removeFirst(overflow)
            for key in removed {
                jevDecisions.removeValue(forKey: key)
            }
        }
        if let data = try? JSONEncoder().encode(jevDecisions) {
            defaults.set(data, forKey: Keys.jevDecisions)
        }
    }

    private func loadSavedIds() {
        let stored = defaults.stringArray(forKey: Keys.savedIds) ?? []
        savedItemIds = Set(stored)
    }

    private func saveSavedIds() {
        defaults.set(Array(savedItemIds).sorted(), forKey: Keys.savedIds)
    }

    // MARK: - Channel Management

    @discardableResult
    public func addChannel(name: String, kind: ChannelKind, icon: String? = nil) -> SieveChannel? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let channel = SieveChannel(name: trimmed, icon: icon, kind: kind)
        channels.append(channel)
        saveConfig()
        return channel
    }

    @discardableResult
    public func addChannel(
        from template: SearchCaseTemplate,
        customName: String? = nil,
        icon: String? = nil,
        initialFeed: Feed? = nil
    ) -> SieveChannel {
        let trimmed = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedName = trimmed.isEmpty ? template.defaultChannelName : trimmed
        var feeds = template.starterFeeds
        if let initialFeed, validatedHTTPURL(initialFeed.url) != nil {
            if !feeds.contains(where: { $0.url.caseInsensitiveCompare(initialFeed.url) == .orderedSame }) {
                feeds.insert(initialFeed, at: 0)
            }
        }
        let channel = SieveChannel(
            name: resolvedName,
            icon: icon ?? template.icon,
            kind: template.kind,
            feeds: feeds,
            sievePrompt: template.sievePrompt,
            tracks: template.tracks
        )
        channels.append(channel)
        saveConfig()

        if !channel.feeds.isEmpty {
            let suppressNotification = seenItemIds.isEmpty
            let transport = feedTransport
            Task {
                var results: [FetchResult] = []
                for feed in channel.feeds where feed.isEnabled {
                    results.append(await Self.downloadFeed(feed, channel: channel, transport: transport))
                }
                await self.processFetchResults(results, suppressNotifications: suppressNotification)
            }
        }
        return channel
    }

    @discardableResult
    public func duplicateChannel(_ channel: SieveChannel) -> SieveChannel {
        let clonedFeeds = channel.feeds.map {
            Feed(
                title: $0.title,
                url: $0.url,
                isEnabled: $0.isEnabled,
                includeKeywords: $0.includeKeywords,
                excludeKeywords: $0.excludeKeywords
            )
        }
        let copy = SieveChannel(
            name: "\(channel.name) (Copy)",
            icon: channel.icon,
            kind: channel.kind,
            isEnabled: channel.isEnabled,
            feeds: clonedFeeds,
            mode: channel.mode,
            sievePrompt: channel.sievePrompt,
            tracks: channel.tracks,
            targetTrack: channel.targetTrack,
            selectionCriteria: channel.selectionCriteria,
            includeKeywords: channel.includeKeywords,
            excludeKeywords: channel.excludeKeywords,
            minProbabilityOverride: channel.minProbabilityOverride,
            autoFilterNoise: channel.autoFilterNoise,
            deduplicateAcrossFeeds: channel.deduplicateAcrossFeeds,
            antiNoisePrompt: channel.antiNoisePrompt
        )
        channels.append(copy)
        saveConfig()
        return copy
    }

    public func exportChannelJSON(_ channel: SieveChannel) throws -> Data {
        let export = SieveChannelExport(channel: channel)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(export)
    }

    @discardableResult
    public func importChannelJSON(_ data: Data) throws -> SieveChannel {
        let exported = try JSONDecoder().decode(SieveChannelExport.self, from: data)
        let trimmedName = exported.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw SieveImportError.invalidChannelName
        }

        var validatedFeeds: [Feed] = []
        for entry in exported.feeds {
            guard let validURL = validatedHTTPURL(entry.url) else {
                throw SieveImportError.unsafeFeedURL(entry.url)
            }
            let normalized = validURL.absoluteString
            guard !validatedFeeds.contains(where: { $0.url.caseInsensitiveCompare(normalized) == .orderedSame }) else {
                continue
            }
            let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            validatedFeeds.append(Feed(
                title: title.isEmpty ? normalized : title,
                url: normalized,
                isEnabled: entry.isEnabled,
                includeKeywords: entry.includeKeywords.trimmingCharacters(in: .whitespacesAndNewlines),
                excludeKeywords: entry.excludeKeywords.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }

        var tracks = exported.tracks
        if tracks["other"] == nil {
            tracks["other"] = "Unrelated or non-matching announcement"
        }

        let imported = SieveChannel(
            name: trimmedName,
            icon: exported.icon.isEmpty ? exported.kind.defaultIcon : exported.icon,
            kind: exported.kind,
            isEnabled: true,
            feeds: validatedFeeds,
            mode: exported.mode,
            sievePrompt: exported.sievePrompt,
            tracks: tracks,
            targetTrack: exported.targetTrack,
            selectionCriteria: exported.selectionCriteria,
            includeKeywords: exported.includeKeywords,
            excludeKeywords: exported.excludeKeywords,
            minProbabilityOverride: exported.minProbabilityOverride,
            autoFilterNoise: exported.autoFilterNoise ?? true,
            deduplicateAcrossFeeds: exported.deduplicateAcrossFeeds ?? true,
            antiNoisePrompt: exported.antiNoisePrompt
        )
        channels.append(imported)
        saveConfig()

        if !imported.feeds.isEmpty {
            let suppressNotification = seenItemIds.isEmpty
            let transport = feedTransport
            Task {
                var results: [FetchResult] = []
                for feed in imported.feeds where feed.isEnabled {
                    results.append(await Self.downloadFeed(feed, channel: imported, transport: transport))
                }
                await self.processFetchResults(results, suppressNotifications: suppressNotification)
            }
        }
        return imported
    }

    public func updateChannel(_ updated: SieveChannel, clearCache: Bool = true) {
        guard let idx = channels.firstIndex(where: { $0.id == updated.id }) else { return }
        channels[idx] = updated
        saveConfig()

        if clearCache {
            let prefix = "\(updated.id.uuidString)::"
            jevDecisionOrder.removeAll { $0.hasPrefix(prefix) }
            for key in jevDecisions.keys where key.hasPrefix(prefix) {
                jevDecisions.removeValue(forKey: key)
            }
            saveJevDecisions()
        }
        refreshNoiseEvaluations()
        jevLastError = nil
    }

    public func removeChannel(_ channel: SieveChannel) {
        channels.removeAll { $0.id == channel.id }
        items.removeAll { $0.channelId == channel.id }
        for feed in channel.feeds {
            statuses.removeValue(forKey: feed.id)
        }
        saveConfig()
    }

    public func toggleChannelEnabled(_ channel: SieveChannel) {
        guard let idx = channels.firstIndex(where: { $0.id == channel.id }) else { return }
        channels[idx].isEnabled.toggle()
        if !channels[idx].isEnabled {
            items.removeAll { $0.channelId == channel.id }
        }
        saveConfig()
    }

    // MARK: - Feed Management

    @discardableResult
    public func addFeed(
        to channelId: UUID,
        url: String,
        title: String = "",
        includeKeywords: String = "",
        excludeKeywords: String = ""
    ) -> Bool {
        guard let channelIdx = channels.firstIndex(where: { $0.id == channelId }),
              let validURL = validatedHTTPURL(url)
        else { return false }

        let normalized = validURL.absoluteString
        guard !channels[channelIdx].feeds.contains(where: { $0.url.caseInsensitiveCompare(normalized) == .orderedSame }) else {
            return false
        }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let feed = Feed(
            title: trimmedTitle.isEmpty ? normalized : trimmedTitle,
            url: normalized,
            includeKeywords: includeKeywords.trimmingCharacters(in: .whitespacesAndNewlines),
            excludeKeywords: excludeKeywords.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        channels[channelIdx].feeds.append(feed)
        saveConfig()

        let channel = channels[channelIdx]
        if channel.isEnabled {
            let suppressNotification = seenItemIds.isEmpty
            let transport = feedTransport
            Task {
                let result = await Self.downloadFeed(feed, channel: channel, transport: transport)
                await self.processFetchResults([result], suppressNotifications: suppressNotification)
            }
        }
        return true
    }

    @discardableResult
    public func updateFeed(_ updatedFeed: Feed, in channelId: UUID) -> Bool {
        guard let channelIdx = channels.firstIndex(where: { $0.id == channelId }),
              let feedIdx = channels[channelIdx].feeds.firstIndex(where: { $0.id == updatedFeed.id }),
              let validURL = validatedHTTPURL(updatedFeed.url)
        else { return false }

        let normalized = validURL.absoluteString
        let duplicateExists = channels[channelIdx].feeds.contains {
            $0.id != updatedFeed.id && $0.url.caseInsensitiveCompare(normalized) == .orderedSame
        }
        guard !duplicateExists else { return false }

        let trimmedTitle = updatedFeed.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanFeed = Feed(
            id: updatedFeed.id,
            title: trimmedTitle.isEmpty ? normalized : trimmedTitle,
            url: normalized,
            isEnabled: updatedFeed.isEnabled,
            includeKeywords: updatedFeed.includeKeywords.trimmingCharacters(in: .whitespacesAndNewlines),
            excludeKeywords: updatedFeed.excludeKeywords.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let previous = channels[channelIdx].feeds[feedIdx]
        channels[channelIdx].feeds[feedIdx] = cleanFeed
        saveConfig()

        if !cleanFeed.isEnabled || previous.url.caseInsensitiveCompare(cleanFeed.url) != .orderedSame {
            items.removeAll { $0.feedId == cleanFeed.id }
            statuses.removeValue(forKey: cleanFeed.id)
        }

        let channel = channels[channelIdx]
        if channel.isEnabled && cleanFeed.isEnabled {
            let suppressNotification = seenItemIds.isEmpty
            let transport = feedTransport
            Task {
                let result = await Self.downloadFeed(cleanFeed, channel: channel, transport: transport)
                await self.processFetchResults([result], suppressNotifications: suppressNotification)
            }
        }
        return true
    }

    public func removeFeed(_ feed: Feed, from channelId: UUID) {
        guard let channelIdx = channels.firstIndex(where: { $0.id == channelId }) else { return }
        channels[channelIdx].feeds.removeAll { $0.id == feed.id }
        items.removeAll { $0.feedId == feed.id }
        statuses.removeValue(forKey: feed.id)
        saveConfig()
    }

    public func toggleFeedEnabled(_ feed: Feed, in channelId: UUID) {
        guard let channelIdx = channels.firstIndex(where: { $0.id == channelId }),
              let feedIdx = channels[channelIdx].feeds.firstIndex(where: { $0.id == feed.id })
        else { return }
        channels[channelIdx].feeds[feedIdx].isEnabled.toggle()
        if !channels[channelIdx].feeds[feedIdx].isEnabled {
            items.removeAll { $0.feedId == feed.id }
        }
        saveConfig()
    }

    // MARK: - Refreshing & Sieving

    public func startRefreshTimer() {
        Task { await fetchAll() }
        Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in await self.fetchAll() }
        }
    }

    public func fetchAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer {
            isRefreshing = false
            lastRefreshed = Date()
        }

        let targets: [(channel: SieveChannel, feed: Feed)] = channels
            .filter(\.isEnabled)
            .flatMap { channel in
                channel.feeds.filter(\.isEnabled).map { (channel, $0) }
            }

        let activeFeedIds = Set(targets.map(\.feed.id))
        items.removeAll { !activeFeedIds.contains($0.feedId) }

        let suppressNotifications = seenItemIds.isEmpty
        let transport = feedTransport

        var results: [FetchResult] = []
        await withTaskGroup(of: FetchResult.self) { group in
            for target in targets {
                group.addTask {
                    await Self.downloadFeed(target.feed, channel: target.channel, transport: transport)
                }
            }
            for await result in group {
                results.append(result)
            }
        }

        await processFetchResults(results, suppressNotifications: suppressNotifications)
    }

    public func runJevSieveOnCurrentItems(channelId: UUID? = nil) async {
        guard isJevConfigured else { return }
        let channelMap = Dictionary(uniqueKeysWithValues: channels.map { ($0.id, $0) })
        refreshNoiseEvaluations()
        let candidates = Array(items.filter { item in
            if let channelId, item.channelId != channelId { return false }
            guard let channel = channelMap[item.channelId], isJevActive(for: channel) else { return false }
            if duplicateReasons[item.id] != nil { return false }
            if localAssessments[item.id]?.isNoise == true { return false }
            return jevDecisions[item.id] == nil
        }.prefix(40))

        guard !candidates.isEmpty else { return }
        await evaluateWithJev(items: candidates)
    }

    // MARK: - Private fetch + sieve pipeline

    private static func downloadFeed(
        _ feed: Feed,
        channel: SieveChannel,
        transport: any FeedHTTPTransport
    ) async -> FetchResult {
        guard let url = validatedHTTPURL(feed.url) else {
            return FetchResult(channel: channel, feed: feed, parsedTitle: "", items: [], error: "Invalid feed URL")
        }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15 SiftBar/1.0", forHTTPHeaderField: "User-Agent")
            request.setValue("application/rss+xml, application/atom+xml, application/xml, text/xml;q=0.9, */*;q=0.8", forHTTPHeaderField: "Accept")

            let (data, response) = try await transport.fetch(request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                return FetchResult(channel: channel, feed: feed, parsedTitle: "", items: [], error: "HTTP \(http.statusCode)")
            }

            let parsed = RSSParser().parse(data: data)
            let dateParser = RSSDateParser()
            let feedItems = parsed.items.compactMap { item -> FeedItem? in
                guard channel.matches(title: item.title, summary: item.description),
                      feed.matches(title: item.title, summary: item.description)
                else {
                    return nil
                }
                let rawId = item.guid.isEmpty ? item.link : item.guid
                let scopedBase = rawId.isEmpty ? "\(feed.id.uuidString):\(item.title)" : rawId
                let id = "\(channel.id.uuidString)::\(scopedBase)"
                return FeedItem(
                    id: id,
                    title: item.title,
                    link: item.link,
                    summary: item.description,
                    pubDate: dateParser.parse(item.pubDate),
                    feedTitle: feed.title,
                    feedId: feed.id,
                    channelId: channel.id,
                    channelName: channel.name,
                    channelIcon: channel.icon
                )
            }
            return FetchResult(channel: channel, feed: feed, parsedTitle: parsed.title, items: feedItems, error: nil)
        } catch {
            return FetchResult(channel: channel, feed: feed, parsedTitle: "", items: [], error: error.localizedDescription)
        }
    }

    private func processFetchResults(_ results: [FetchResult], suppressNotifications: Bool) async {
        var newItemsByFeed: [(channel: SieveChannel, feedTitle: String, items: [FeedItem])] = []

        for result in results {
            let feed = result.feed
            if let error = result.error {
                statuses[feed.id] = FeedStatus(lastError: error, lastItemCount: 0)
                continue
            }

            statuses[feed.id] = FeedStatus(lastError: nil, lastItemCount: result.items.count)

            if !result.parsedTitle.isEmpty,
               let cIdx = channels.firstIndex(where: { $0.id == result.channel.id }),
               let fIdx = channels[cIdx].feeds.firstIndex(where: { $0.id == feed.id }),
               channels[cIdx].feeds[fIdx].title == channels[cIdx].feeds[fIdx].url
            {
                channels[cIdx].feeds[fIdx].title = result.parsedTitle
                saveConfig()
            }

            let fresh = result.items.filter { !seenItemIds.contains($0.id) }
            if !fresh.isEmpty {
                newItemsByFeed.append((result.channel, feed.title, fresh))
            }

            for item in result.items {
                recordSeenId(item.id)
            }

            items.removeAll { $0.feedId == feed.id }
            items.append(contentsOf: result.items)
        }

        items.sort { ($0.pubDate ?? .distantPast) > ($1.pubDate ?? .distantPast) }
        saveSeenIds()
        refreshNoiseEvaluations()

        // Evaluate top non-noise, non-duplicate uncached items from Jev-active channels
        let channelMap = Dictionary(uniqueKeysWithValues: channels.map { ($0.id, $0) })
        let candidates = Array(items.filter { item in
            guard let channel = channelMap[item.channelId], isJevActive(for: channel) else { return false }
            if duplicateReasons[item.id] != nil { return false }
            if localAssessments[item.id]?.isNoise == true { return false }
            return jevDecisions[item.id] == nil
        }.prefix(40))

        if !candidates.isEmpty {
            await evaluateWithJev(items: candidates)
        }

        guard !suppressNotifications else { return }

        for entry in newItemsByFeed {
            let liveChannel = channelMap[entry.channel.id] ?? entry.channel
            let notifiable = entry.items.filter { effectiveSieveOutcome(for: $0).passed }
            if !notifiable.isEmpty {
                await sendNotification(newItems: notifiable, channelName: liveChannel.name, feedTitle: entry.feedTitle)
            }
        }
    }

    private func evaluateWithJev(items targetItems: [FeedItem]) async {
        let channelMap = Dictionary(uniqueKeysWithValues: channels.map { ($0.id, $0) })
        let currentEngine = engineConfig
        let apiKey = currentAPIKey
        let proxyToken = currentProxyToken
        let client = jevClient
        var lastErr: String?

        await withTaskGroup(of: Result<JevDecision, Error>?.self) { group in
            for item in targetItems {
                guard let channel = channelMap[item.channelId], isJevActive(for: channel) else {
                    continue
                }
                group.addTask {
                    do {
                        let decision = try await client.evaluate(
                            item: item,
                            channel: channel,
                            engineConfig: currentEngine,
                            apiKey: apiKey,
                            proxyToken: proxyToken
                        )
                        return .success(decision)
                    } catch {
                        return .failure(error)
                    }
                }
            }

            for await outcome in group {
                guard let outcome else { continue }
                switch outcome {
                case .success(let decision):
                    if jevDecisions[decision.itemId] == nil {
                        jevDecisionOrder.append(decision.itemId)
                    }
                    jevDecisions[decision.itemId] = decision
                case .failure(let error):
                    lastErr = error.localizedDescription
                }
            }
        }

        jevLastError = lastErr
        saveJevDecisions()
    }

    // MARK: - Notifications

    private func sendNotification(newItems: [FeedItem], channelName: String, feedTitle: String) async {
        guard Bundle.main.bundleIdentifier != nil else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(channelName) • \(feedTitle)"
        if newItems.count == 1 {
            content.body = newItems[0].title
            content.userInfo = ["url": newItems[0].link]
        } else {
            content.body = "\(newItems.count) new opportunities"
        }
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }
}

public enum SieveImportError: Error, LocalizedError, Equatable, Sendable {
    case invalidChannelName
    case unsafeFeedURL(String)

    public var errorDescription: String? {
        switch self {
        case .invalidChannelName:
            return "Imported search case has an empty name"
        case .unsafeFeedURL(let url):
            return "Rejected unsafe feed URL: \(url)"
        }
    }
}

private struct FetchResult: Sendable {
    let channel: SieveChannel
    let feed: Feed
    let parsedTitle: String
    let items: [FeedItem]
    let error: String?
}

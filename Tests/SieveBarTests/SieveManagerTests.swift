import Foundation
import Testing
@testable import SieveBarCore

private final class MockFeedTransport: FeedHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let handler: (URLRequest) throws -> (Int, Data)
    private(set) var requestedURLs: [String] = []

    init(handler: @escaping (URLRequest) throws -> (Int, Data)) {
        self.handler = handler
    }

    func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        lock.withLock {
            if let url = request.url?.absoluteString {
                requestedURLs.append(url)
            }
        }

        let (status, data) = try handler(request)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.org")!,
            statusCode: status,
            httpVersion: nil,
            headerFields: nil
        )!
        return (data, response)
    }

    var allRequestedURLs: [String] {
        lock.withLock {
            requestedURLs
        }
    }
}

private final class MockJevTransport: JevHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var callCount = 0

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        lock.withLock {
            callCount += 1
        }

        let json = """
        {
          "model": "jev-latest",
          "answers": {
            "is_opportunity": { "type": "noul", "noul": 0.91 },
            "track": { "type": "choice", "choice": "postdoctoral", "confidence": 0.90 },
            "fit": { "type": "score", "score": "strong", "confidence": 0.85 }
          }
        }
        """
        let response = HTTPURLResponse(
            url: request.url ?? JevSieveClient.defaultEndpoint,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!
        return (Data(json.utf8), response)
    }

    var totalCalls: Int {
        lock.withLock {
            callCount
        }
    }
}

@Suite("SieveBar SieveManager Tests")
struct SieveManagerTests {

    private func makeSandbox() -> (UserDefaults, String, URL) {
        let suiteName = "SieveBarTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let storageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sievebar-tests-\(UUID().uuidString)", isDirectory: true)
        return (defaults, suiteName, storageDir)
    }

    private func cleanupSandbox(suiteName: String, storageDir: URL) {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        if let defaults = UserDefaults(suiteName: suiteName) {
            defaults.removePersistentDomain(forName: suiteName)
        }
        try? FileManager.default.removeItem(at: storageDir)
    }

    @Test("Persists default and custom channels across reloads")
    @MainActor
    func persistsChannelsAndEngineConfig() {
        let (defaults, suiteName, storageDir) = makeSandbox()
        defer { cleanupSandbox(suiteName: suiteName, storageDir: storageDir) }

        let manager = SieveManager(
            userDefaults: defaults,
            storageDirectory: storageDir,
            useKeychain: false
        )
        #expect(manager.channels.count == SieveManager.defaultChannels.count)

        #expect(manager.addChannel(name: "   ", kind: .custom) == nil)
        let custom = manager.addChannel(name: "Internships", kind: .jobs)
        #expect(custom != nil)

        manager.updateEngineConfig(
            JevEngineConfig(endpointMode: .proxy, proxyURL: "https://relay.example.com/v1/systemone", model: "jev-custom")
        )

        let reloaded = SieveManager(
            userDefaults: defaults,
            storageDirectory: storageDir,
            useKeychain: false
        )
        #expect(reloaded.channels.contains { $0.id == custom?.id && $0.name == "Internships" })
        #expect(reloaded.engineConfig.endpointMode == .proxy)
        #expect(reloaded.engineConfig.proxyURL == "https://relay.example.com/v1/systemone")
        #expect(reloaded.engineConfig.model == "jev-custom")
    }

    @Test("Channel and feed lifecycle enforces uniqueness, URL safety, and cache clearing")
    @MainActor
    func channelAndFeedLifecycle() {
        let (defaults, suiteName, storageDir) = makeSandbox()
        defer { cleanupSandbox(suiteName: suiteName, storageDir: storageDir) }

        let manager = SieveManager(
            userDefaults: defaults,
            storageDirectory: storageDir,
            useKeychain: false
        )
        let firstChannel = manager.channels[0]
        let initialFeedCount = firstChannel.feeds.count

        // Reject duplicate and unsafe URLs
        #expect(!manager.addFeed(to: firstChannel.id, url: firstChannel.feeds[0].url))
        #expect(!manager.addFeed(to: firstChannel.id, url: "file:///etc/hosts"))
        #expect(manager.channels[0].feeds.count == initialFeedCount)

        // Disable feed removes its items; removeFeed cleans up
        let targetFeed = firstChannel.feeds[0]
        manager.items = [
            FeedItem(
                id: "\(firstChannel.id.uuidString)::1",
                title: "Item 1",
                link: "https://example.org/1",
                summary: "Summary",
                pubDate: Date(),
                feedTitle: targetFeed.title,
                feedId: targetFeed.id,
                channelId: firstChannel.id,
                channelName: firstChannel.name,
                channelIcon: firstChannel.icon
            )
        ]

        manager.toggleFeedEnabled(targetFeed, in: firstChannel.id)
        #expect(manager.items.isEmpty)

        manager.removeFeed(targetFeed, from: firstChannel.id)
        #expect(manager.channels[0].feeds.count == initialFeedCount - 1)

        // Toggle channel enabled removes channel items
        let secondChannel = manager.channels[1]
        manager.items = [
            FeedItem(
                id: "\(secondChannel.id.uuidString)::2",
                title: "Item 2",
                link: "https://example.org/2",
                summary: "Summary",
                pubDate: Date(),
                feedTitle: "Feed",
                feedId: secondChannel.feeds[0].id,
                channelId: secondChannel.id,
                channelName: secondChannel.name,
                channelIcon: secondChannel.icon
            )
        ]
        manager.toggleChannelEnabled(secondChannel)
        #expect(manager.items.isEmpty)

        manager.removeChannel(secondChannel)
        #expect(!manager.channels.contains { $0.id == secondChannel.id })
    }

    @Test("fetchAll parses enabled feeds, applies keywords, records errors, and sieves Jev-active channels only")
    @MainActor
    func fetchAllEndToEndWithMocks() async throws {
        let (defaults, suiteName, storageDir) = makeSandbox()
        defer { cleanupSandbox(suiteName: suiteName, storageDir: storageDir) }

        let activeFeedURL = "https://example.org/fellowships.xml"
        let offFeedURL = "https://example.org/jobs.xml"
        let brokenFeedURL = "https://example.org/broken.xml"
        let disabledFeedURL = "https://example.org/disabled.xml"

        let activeFeed = Feed(
            title: activeFeedURL,
            url: activeFeedURL,
            includeKeywords: "fellowship",
            excludeKeywords: "webinar"
        )
        let brokenFeed = Feed(title: "Broken", url: brokenFeedURL)
        let disabledFeed = Feed(title: "Disabled", url: disabledFeedURL, isEnabled: false)
        let offFeed = Feed(title: "Jobs", url: offFeedURL)

        let activeChannel = SieveChannel(
            name: "Fellowships",
            kind: .fellowships,
            feeds: [activeFeed, brokenFeed, disabledFeed],
            mode: .balanced
        )
        let offChannel = SieveChannel(
            name: "Jobs",
            kind: .jobs,
            feeds: [offFeed],
            mode: .off
        )

        let activeRSS = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Mock Fellowships</title>
            <item>
              <title>Postdoctoral Fellowship 2026</title>
              <link>https://example.org/f1</link>
              <guid>f1</guid>
              <pubDate>Tue, 24 Nov 2026 18:04:05 +0000</pubDate>
              <description>Funded fellowship.</description>
            </item>
            <item>
              <title>Fellowship Info Webinar</title>
              <link>https://example.org/f2</link>
              <guid>f2</guid>
              <description>Excluded by keyword.</description>
            </item>
          </channel>
        </rss>
        """

        let offRSS = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Mock Jobs</title>
            <item>
              <title>ML Engineer</title>
              <link>https://example.org/j1</link>
              <guid>j1</guid>
              <pubDate>Mon, 23 Nov 2026 12:00:00 +0000</pubDate>
              <description>Remote AI job.</description>
            </item>
          </channel>
        </rss>
        """

        let feedTransport = MockFeedTransport { request in
            switch request.url?.absoluteString {
            case activeFeedURL:
                return (200, Data(activeRSS.utf8))
            case offFeedURL:
                return (200, Data(offRSS.utf8))
            case brokenFeedURL:
                return (503, Data())
            default:
                return (404, Data())
            }
        }
        let jevTransport = MockJevTransport()
        let manager = SieveManager(
            userDefaults: defaults,
            storageDirectory: storageDir,
            feedTransport: feedTransport,
            jevClient: JevSieveClient(transport: jevTransport),
            useKeychain: false
        )

        manager.channels = [activeChannel, offChannel]
        manager.saveConfig()
        manager.setAPIKey("test-key")

        await manager.fetchAll()

        // Disabled feed should not be requested
        #expect(!feedTransport.allRequestedURLs.contains(disabledFeedURL))

        // Broken feed status recorded
        #expect(manager.statuses[brokenFeed.id]?.lastError == "HTTP 503")
        #expect(manager.statuses[activeFeed.id]?.lastError == nil)

        // Title auto-updated when feed title equaled URL
        #expect(manager.channels[0].feeds[0].title == "Mock Fellowships")

        // Keyword filter kept 1 fellowship + 1 job
        #expect(manager.items.count == 2)
        let fellowshipItem = try #require(manager.items.first { $0.channelId == activeChannel.id })
        let jobItem = try #require(manager.items.first { $0.channelId == offChannel.id })

        #expect(fellowshipItem.title == "Postdoctoral Fellowship 2026")

        // Only the Jev-active channel item should be evaluated
        #expect(jevTransport.totalCalls == 1)
        #expect(manager.jevDecisions[fellowshipItem.id]?.passed == true)
        #expect(manager.jevDecisions[jobItem.id] == nil)

        // Switching to proxy without URL makes isJevConfigured false and clears cache
        manager.updateEngineConfig(JevEngineConfig(endpointMode: .proxy, proxyURL: ""), clearCache: true)
        #expect(!manager.isJevConfigured)
        #expect(manager.jevDecisions.isEmpty)

        manager.updateEngineConfig(
            JevEngineConfig(endpointMode: .proxy, proxyURL: "https://relay.example.com/v1/systemone"),
            clearCache: false
        )
        #expect(manager.isJevConfigured)
    }
}

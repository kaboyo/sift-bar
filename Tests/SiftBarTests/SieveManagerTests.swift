import Foundation
import Testing
@testable import SiftBarCore

private struct MockFeedTransport: FeedHTTPTransport {
    let feedsByURL: [String: String]

    func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let urlString = request.url?.absoluteString ?? ""
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.org")!,
            statusCode: feedsByURL[urlString] == nil ? 404 : 200,
            httpVersion: nil,
            headerFields: nil
        )!
        let body = feedsByURL[urlString] ?? ""
        return (Data(body.utf8), response)
    }
}

private struct MockDecisionTransport: JevHTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let bodyData = request.httpBody ?? Data()
        let bodyText = String(data: bodyData, encoding: .utf8) ?? ""
        let isAdvice = bodyText.contains("Advice Blog Post")
        let json: String
        if isAdvice {
            json = """
            {
              "model": "jev-latest",
              "answers": {
                "is_opportunity": { "type": "noul", "noul": 0.15 },
                "track": { "type": "choice", "choice": "other", "confidence": 0.94 },
                "fit": { "type": "score", "score": "poor", "confidence": 0.95 }
              }
            }
            """
        } else {
            json = """
            {
              "model": "jev-latest",
              "answers": {
                "is_opportunity": { "type": "noul", "noul": 0.93 },
                "track": { "type": "choice", "choice": "postdoctoral", "confidence": 0.91 },
                "fit": { "type": "score", "score": "strong", "confidence": 0.89 }
              }
            }
            """
        }
        let response = HTTPURLResponse(
            url: request.url ?? JevSieveClient.defaultEndpoint,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!
        return (Data(json.utf8), response)
    }
}

@Suite("SiftBar Manager Tests")
struct SieveManagerTests {

    private func makeIsolatedStorage() -> (suiteName: String, defaults: UserDefaults, tempDir: URL) {
        let suiteName = "SiftBarTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SiftBarTests-\(UUID().uuidString)", isDirectory: true)
        return (suiteName, defaults, tempDir)
    }

    private func cleanupStorage(suiteName: String, defaults: UserDefaults, tempDir: URL) {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: tempDir)
    }

    @Test("Initializes 4 default channels and persists config round-trip")
    @MainActor
    func initializesDefaultChannelsAndPersistsConfig() {
        let (suiteName, defaults, tempDir) = makeIsolatedStorage()
        defer { cleanupStorage(suiteName: suiteName, defaults: defaults, tempDir: tempDir) }

        let manager = SieveManager(userDefaults: defaults, storageDirectory: tempDir, useKeychain: false)
        #expect(manager.channels.count == 4)
        #expect(manager.channels.map(\.kind) == [.fellowships, .scholarships, .jobs, .grants])

        let custom = manager.addChannel(name: "Bioinformatics", kind: .custom)
        #expect(custom != nil)
        manager.updateEngineConfig(JevEngineConfig(
            endpointMode: .proxy,
            proxyURL: "http://127.0.0.1:8787/v1/systemone",
            model: "jev-latest"
        ))

        let reloaded = SieveManager(userDefaults: defaults, storageDirectory: tempDir, useKeychain: false)
        #expect(reloaded.channels.count == 5)
        #expect(reloaded.channels.last?.name == "Bioinformatics")
        #expect(reloaded.engineConfig.endpointMode == .proxy)
        #expect(reloaded.engineConfig.proxyURL == "http://127.0.0.1:8787/v1/systemone")
    }

    @Test("Prevents duplicate and unsafe feed URLs within a channel")
    @MainActor
    func preventsDuplicateAndUnsafeFeedURLs() {
        let (suiteName, defaults, tempDir) = makeIsolatedStorage()
        defer { cleanupStorage(suiteName: suiteName, defaults: defaults, tempDir: tempDir) }

        let manager = SieveManager(userDefaults: defaults, storageDirectory: tempDir, useKeychain: false)
        let firstChannel = manager.channels[0]
        let initialFeedCount = firstChannel.feeds.count

        #expect(!manager.addFeed(to: firstChannel.id, url: firstChannel.feeds[0].url))
        #expect(!manager.addFeed(to: firstChannel.id, url: "file:///tmp/evil.xml"))
        #expect(!manager.addFeed(to: firstChannel.id, url: "javascript:alert(1)"))
        #expect(manager.channels[0].feeds.count == initialFeedCount)
    }

    @Test("End-to-end fetch and Jev sieve pipeline scopes IDs, sorts newest-first, and invalidates cache")
    @MainActor
    func endToEndFetchAndJevSievePipeline() async {
        let (suiteName, defaults, tempDir) = makeIsolatedStorage()
        defer { cleanupStorage(suiteName: suiteName, defaults: defaults, tempDir: tempDir) }

        let feedURL = "https://example.org/fellowships.xml"
        let rssXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>Test Fellowships</title>
            <item>
              <title>Advice Blog Post: How to Write a CV</title>
              <link>https://example.org/advice</link>
              <guid>advice-1</guid>
              <pubDate>Tue, 24 Nov 2026 10:00:00 +0000</pubDate>
              <description>General resume tips.</description>
            </item>
            <item>
              <title>MSCA Postdoctoral Fellowship 2026</title>
              <link>https://example.org/msca</link>
              <guid>msca-1</guid>
              <pubDate>Wed, 25 Nov 2026 12:00:00 +0000</pubDate>
              <description>Funded postdoctoral research fellowship.</description>
            </item>
          </channel>
        </rss>
        """

        let manager = SieveManager(
            userDefaults: defaults,
            storageDirectory: tempDir,
            feedTransport: MockFeedTransport(feedsByURL: [feedURL: rssXML]),
            jevClient: JevSieveClient(transport: MockDecisionTransport()),
            useKeychain: false
        )

        var channel = SieveChannel(
            name: "Fellowships",
            kind: .fellowships,
            feeds: [Feed(title: "Test Fellowships", url: feedURL)],
            mode: .balanced,
            targetTrack: "postdoctoral",
            autoFilterNoise: false
        )
        manager.channels = [channel]
        manager.setAPIKey("test-key")
        manager.saveConfig()

        await manager.fetchAll()

        #expect(manager.items.count == 2)
        #expect(manager.items[0].title == "MSCA Postdoctoral Fellowship 2026")
        #expect(manager.items[0].id == "\(channel.id.uuidString)::msca-1")
        #expect(manager.items[1].id == "\(channel.id.uuidString)::advice-1")

        #expect(manager.jevDecisions[manager.items[0].id]?.passed == true)
        #expect(manager.jevDecisions[manager.items[1].id]?.passed == false)
        #expect(manager.effectiveSieveOutcome(for: manager.items[1]).passed == false)

        // Updating channel configuration clears cached decisions for that channel
        channel.mode = .strict
        manager.updateChannel(channel, clearCache: true)
        #expect(manager.jevDecisions.isEmpty)
    }

    @Test("LaunchAtLoginController toggles registration and reports status")
    func launchAtLoginControllerTogglesStatus() throws {
        final class MockLaunchBackend: LaunchAtLoginBackend, @unchecked Sendable {
            private let lock = NSLock()
            private var currentStatus: LaunchAtLoginStatus = .notRegistered
            var shouldThrow = false

            var status: LaunchAtLoginStatus {
                lock.withLock { currentStatus }
            }

            func register() throws {
                if shouldThrow {
                    throw NSError(domain: "LaunchTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "Denied"])
                }
                lock.withLock { currentStatus = .enabled }
            }

            func unregister() throws {
                if shouldThrow {
                    throw NSError(domain: "LaunchTest", code: 2, userInfo: [NSLocalizedDescriptionKey: "Denied"])
                }
                lock.withLock { currentStatus = .notRegistered }
            }

            func openSystemSettings() {}
        }

        let backend = MockLaunchBackend()
        let controller = LaunchAtLoginController(backend: backend)

        #expect(controller.status == .notRegistered)
        #expect(!controller.isEnabled)

        let enabledStatus = try controller.setEnabled(true)
        #expect(enabledStatus == .enabled)
        #expect(controller.isEnabled)

        let disabledStatus = try controller.setEnabled(false)
        #expect(disabledStatus == .notRegistered)
        #expect(!controller.isEnabled)

        backend.shouldThrow = true
        #expect(throws: NSError.self) {
            _ = try controller.setEnabled(true)
        }
    }

    @Test("Bookmarks persist across reloads and can be cleared")
    @MainActor
    func bookmarksPersistAndClear() {
        let (suiteName, defaults, tempDir) = makeIsolatedStorage()
        defer { cleanupStorage(suiteName: suiteName, defaults: defaults, tempDir: tempDir) }

        let manager = SieveManager(userDefaults: defaults, storageDirectory: tempDir, useKeychain: false)
        let ch = manager.channels[0]
        let item = FeedItem(
            id: "\(ch.id.uuidString)::saved-1",
            title: "Saved Fellowship",
            link: "https://example.org/saved",
            summary: "Details",
            pubDate: Date(),
            feedTitle: "ProFellow",
            feedId: ch.feeds[0].id,
            channelId: ch.id,
            channelName: ch.name,
            channelIcon: ch.icon
        )

        #expect(!manager.isSaved(item))
        manager.toggleSaved(item)
        #expect(manager.isSaved(item))

        let reloaded = SieveManager(userDefaults: defaults, storageDirectory: tempDir, useKeychain: false)
        #expect(reloaded.isSaved(item))

        reloaded.clearSavedItems()
        #expect(!reloaded.isSaved(item))
    }

    @Test("testEngineConnection verifies direct Jev and proxy /health endpoints")
    @MainActor
    func testEngineConnectionVerifiesDirectAndProxy() async throws {
        let (suiteName, defaults, tempDir) = makeIsolatedStorage()
        defer { cleanupStorage(suiteName: suiteName, defaults: defaults, tempDir: tempDir) }

        let healthFeedTransport = MockFeedTransport(feedsByURL: [
            "https://relay.example.com/health": "{\"ok\":true}"
        ])
        let manager = SieveManager(
            userDefaults: defaults,
            storageDirectory: tempDir,
            feedTransport: healthFeedTransport,
            jevClient: JevSieveClient(transport: MockDecisionTransport()),
            useKeychain: false
        )

        let directResult = await manager.testEngineConnection(
            engineConfig: JevEngineConfig(endpointMode: .direct),
            apiKey: "test-key"
        )
        let directMessage = try directResult.get()
        #expect(directMessage.contains("Connected"))

        let proxyResult = await manager.testEngineConnection(
            engineConfig: JevEngineConfig(endpointMode: .proxy, proxyURL: "https://relay.example.com/v1/systemone")
        )
        let proxyMessage = try proxyResult.get()
        #expect(proxyMessage.contains("Proxy reachable"))
    }

    @Test("Supports templates, duplicating, in-place feed editing, channel keywords, and JSON import/export")
    @MainActor
    func customizableSearchCasesLifecycleAndTransfer() throws {
        let (suiteName, defaults, tempDir) = makeIsolatedStorage()
        defer { cleanupStorage(suiteName: suiteName, defaults: defaults, tempDir: tempDir) }

        let manager = SieveManager(userDefaults: defaults, storageDirectory: tempDir, useKeychain: false)

        // Create from template with custom starter feed
        let starterURL = "https://example.org/climate.xml"
        let created = manager.addChannel(
            from: .climateImpact,
            customName: "Africa Climate",
            icon: "leaf",
            initialFeed: Feed(title: "Climate Feed", url: starterURL)
        )
        #expect(created.name == "Africa Climate")
        #expect(created.icon == "leaf")
        #expect(created.feeds.contains { $0.url == starterURL })

        // In-place feed editing
        let originalFeed = created.feeds[0]
        let updatedFeed = Feed(
            id: originalFeed.id,
            title: "Renamed Climate Feed",
            url: "https://example.org/climate-v2.xml",
            isEnabled: originalFeed.isEnabled,
            includeKeywords: "solar",
            excludeKeywords: "webinar"
        )
        #expect(manager.updateFeed(updatedFeed, in: created.id))
        let liveUpdated = try #require(manager.channels.first { $0.id == created.id }?.feeds.first { $0.id == originalFeed.id })
        #expect(liveUpdated.title == "Renamed Climate Feed")
        #expect(liveUpdated.url == "https://example.org/climate-v2.xml")
        #expect(liveUpdated.includeKeywords == "solar")

        // Duplicate search case
        let liveChannel = try #require(manager.channels.first { $0.id == created.id })
        let copy = manager.duplicateChannel(liveChannel)
        #expect(copy.id != liveChannel.id)
        #expect(copy.name == "Africa Climate (Copy)")
        #expect(copy.feeds.count == liveChannel.feeds.count)

        // Export and re-import JSON round-trip
        let exportedData = try manager.exportChannelJSON(liveChannel)
        let imported = try manager.importChannelJSON(exportedData)
        #expect(imported.id != liveChannel.id)
        #expect(imported.name == liveChannel.name)
        #expect(imported.tracks == liveChannel.tracks)
        #expect(imported.feeds.map(\.url) == liveChannel.feeds.map(\.url))

        // Reject unsafe URLs during JSON import
        let badJSON = """
        {
          "name": "Bad Import",
          "icon": "globe",
          "kind": "custom",
          "mode": "balanced",
          "sievePrompt": "Test",
          "tracks": { "other": "Other" },
          "targetTrack": "any",
          "selectionCriteria": "",
          "includeKeywords": "",
          "excludeKeywords": "",
          "feeds": [{ "title": "Evil", "url": "file:///etc/passwd", "isEnabled": true, "includeKeywords": "", "excludeKeywords": "" }]
        }
        """
        #expect(throws: SieveImportError.unsafeFeedURL("file:///etc/passwd")) {
            _ = try manager.importChannelJSON(Data(badJSON.utf8))
        }
    }

    @Test("Legacy config.json decodes cleanly and channel-level keywords filter fetchAll")
    @MainActor
    func legacyConfigDecodeAndChannelKeywordsFilterFetchAll() async throws {
        let (suiteName, defaults, tempDir) = makeIsolatedStorage()
        defer { cleanupStorage(suiteName: suiteName, defaults: defaults, tempDir: tempDir) }

        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let chId = UUID()
        let feedId = UUID()
        let feedURL = "https://example.org/legacy.xml"
        // Legacy config omits includeKeywords, excludeKeywords, and minProbabilityOverride
        let legacyConfig = """
        {
          "channels": [
            {
              "id": "\(chId.uuidString)",
              "name": "Legacy Channel",
              "kind": "custom",
              "isEnabled": true,
              "mode": "off",
              "feeds": [
                { "id": "\(feedId.uuidString)", "title": "Legacy Feed", "url": "\(feedURL)", "isEnabled": true }
              ]
            }
          ],
          "engineConfig": { "endpointMode": "direct", "proxyURL": "", "model": "jev-latest" }
        }
        """
        try Data(legacyConfig.utf8).write(to: tempDir.appendingPathComponent("config.json"))

        let rss = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0"><channel><title>Legacy</title>
          <item><title>Genomics Fellowship</title><link>https://example.org/1</link><guid>1</guid></item>
          <item><title>Accounting Role</title><link>https://example.org/2</link><guid>2</guid></item>
        </channel></rss>
        """
        let manager = SieveManager(
            userDefaults: defaults,
            storageDirectory: tempDir,
            feedTransport: MockFeedTransport(feedsByURL: [feedURL: rss]),
            useKeychain: false
        )
        #expect(manager.channels.count == 1)
        var ch = try #require(manager.channels.first)
        #expect(ch.includeKeywords.isEmpty)

        ch.includeKeywords = "genomics"
        manager.updateChannel(ch, clearCache: false)
        await manager.fetchAll()

        #expect(manager.items.count == 1)
        #expect(manager.items[0].title == "Genomics Fellowship")
    }
}

import Foundation
import Testing
@testable import SiftBarCore

private final class CountingJevTransport: JevHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var callCount = 0

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        lock.withLock { callCount += 1 }
        let json = """
        {
          "model": "jev-1.14.0",
          "answers": {
            "is_opportunity": { "type": "noul", "noul": 0.82 },
            "is_actionable": { "type": "noul", "noul": 0.88 },
            "track": { "type": "choice", "choice": "postdoctoral", "confidence": 0.95 },
            "fit": { "type": "score", "score": 2.6, "confidence": 0.90 }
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
        lock.withLock { callCount }
    }
}

private struct StaticFeedTransport: FeedHTTPTransport {
    let feeds: [String: String]

    func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let key = request.url?.absoluteString ?? ""
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.org")!,
            statusCode: feeds[key] == nil ? 404 : 200,
            httpVersion: nil,
            headerFields: nil
        )!
        return (Data((feeds[key] ?? "").utf8), response)
    }
}

@Suite("SiftBar Multi-Task NoiseSieve Tests")
struct NoiseSieveTests {

    private let refDate: Date = {
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 12
        comps.day = 5
        comps.hour = 12
        return Calendar(identifier: .gregorian).date(from: comps)!
    }()

    private func makeItem(
        id: String = "id-1",
        title: String,
        link: String = "https://example.org/call",
        summary: String = "",
        feedTitle: String = "Feed A",
        channel: SieveChannel
    ) -> FeedItem {
        FeedItem(
            id: id,
            title: title,
            link: link,
            summary: summary,
            pubDate: refDate,
            feedTitle: feedTitle,
            feedId: UUID(),
            channelId: channel.id,
            channelName: channel.name,
            channelIcon: channel.icon
        )
    }

    @Test("Detects task-specific noise across Fellowships, Scholarships, Jobs, and Grants")
    func detectsTaskSpecificNoise() {
        let fellowships = SieveChannel(name: "Fellowships", kind: .fellowships)
        let scholarships = SieveChannel(name: "Scholarships", kind: .scholarships)
        let jobs = SieveChannel(name: "Jobs", kind: .jobs)
        let grants = SieveChannel(name: "Grants", kind: .grants)

        let congrats = NoisePreSieve.assess(
            item: makeItem(title: "Congratulations to our 2026 Fellows", channel: fellowships),
            channel: fellowships,
            referenceDate: refDate
        )
        #expect(congrats.isNoise)
        #expect(congrats.noiseCategory == .pastWinnersOrRecap)

        let realFellowship = NoisePreSieve.assess(
            item: makeItem(title: "MSCA Postdoctoral Fellowship 2026", summary: "Deadline: Dec 15, 2026", channel: fellowships),
            channel: fellowships,
            referenceDate: refDate
        )
        #expect(!realFellowship.isNoise)
        #expect(realFellowship.deadlineLabel == "Due Dec 15")
        #expect(realFellowship.isUrgentDeadline)

        let loanPolicy = NoisePreSieve.assess(
            item: makeItem(title: "Student Loan Forgiveness Policy Update", channel: scholarships),
            channel: scholarships,
            referenceDate: refDate
        )
        #expect(loanPolicy.isNoise)
        #expect(loanPolicy.noiseCategory == .policyOrMarketNoise)

        let listicle = NoisePreSieve.assess(
            item: makeItem(title: "Top 10 Scholarships You Should Know", channel: scholarships),
            channel: scholarships,
            referenceDate: refDate
        )
        #expect(listicle.isNoise)
        #expect(listicle.noiseCategory == .adviceOrListicle)

        let layoffs = NoisePreSieve.assess(
            item: makeItem(title: "2026 Tech Layoffs and Hiring Freeze Analysis", channel: jobs),
            channel: jobs,
            referenceDate: refDate
        )
        #expect(layoffs.isNoise)
        #expect(layoffs.noiseCategory == .policyOrMarketNoise)

        let grantNotice = NoisePreSieve.assess(
            item: makeItem(title: "Administrative Notice of Correction for RFA-26", channel: grants),
            channel: grants,
            referenceDate: refDate
        )
        #expect(grantNotice.isNoise)
        #expect(grantNotice.noiseCategory == .policyOrMarketNoise)
    }

    @Test("Flags expired deadlines as noise and respects autoFilterNoise = false")
    func deadlineExpiryAndToggleBehavior() {
        var channel = SieveChannel(name: "Grants", kind: .grants, autoFilterNoise: true)
        let expiredItem = makeItem(
            title: "NSF Research Grant",
            summary: "Submission deadline: 2026-11-15",
            channel: channel
        )
        let expired = NoisePreSieve.assess(item: expiredItem, channel: channel, referenceDate: refDate)
        #expect(expired.isNoise)
        #expect(expired.noiseCategory == .expiredDeadline)
        #expect(expired.deadlineLabel == "Expired")

        channel.autoFilterNoise = false
        let bypassed = NoisePreSieve.assess(item: expiredItem, channel: channel, referenceDate: refDate)
        #expect(!bypassed.isNoise)
        #expect(bypassed.deadlineLabel == "Expired")
    }

    @Test("FeedDeduplicator strips tracking parameters and deduplicates within a channel only")
    func deduplicatesWithinChannelOnly() {
        let ch1 = SieveChannel(name: "Fellowships", kind: .fellowships, deduplicateAcrossFeeds: true)
        let ch2 = SieveChannel(name: "Grants", kind: .grants, deduplicateAcrossFeeds: true)

        let primary = makeItem(
            id: "1",
            title: "Human Frontier Science Program Fellowship",
            link: "https://example.org/hfsp?utm_source=rss&utm_medium=feed",
            feedTitle: "ProFellow",
            channel: ch1
        )
        let sameURLOtherFeed = makeItem(
            id: "2",
            title: "HFSP Postdoc Call",
            link: "https://example.org/hfsp/",
            feedTitle: "Opportunity Desk",
            channel: ch1
        )
        let sameTitleOtherFeed = makeItem(
            id: "3",
            title: "Human Frontier Science Program Fellowship!",
            link: "https://news.example.com/hfsp-mirror",
            feedTitle: "Google News",
            channel: ch1
        )
        let differentChannelSameURL = makeItem(
            id: "4",
            title: "Human Frontier Science Program Fellowship",
            link: "https://example.org/hfsp",
            feedTitle: "UKRI",
            channel: ch2
        )

        let dupes = FeedDeduplicator.findDuplicates(
            in: [primary, sameURLOtherFeed, sameTitleOtherFeed, differentChannelSameURL],
            channelsById: [ch1.id: ch1, ch2.id: ch2]
        )
        #expect(dupes["1"] == nil)
        #expect(dupes["2"] == "Duplicate of ProFellow")
        #expect(dupes["3"] == "Duplicate of ProFellow")
        #expect(dupes["4"] == nil)
    }

    @Test("KeywordFilter supports +required AND-terms alongside optional and excluded keywords")
    func keywordFilterRequiredAndTerms() {
        #expect(KeywordFilter.matches(
            title: "Postdoctoral Fellowship in Genomics",
            summary: "Fully funded",
            includeKeywords: "+genomics, postdoc, grant",
            excludeKeywords: "webinar"
        ))
        #expect(!KeywordFilter.matches(
            title: "Postdoctoral Fellowship in Economics",
            summary: "Fully funded",
            includeKeywords: "+genomics, postdoc, grant",
            excludeKeywords: ""
        ))
        #expect(!KeywordFilter.matches(
            title: "Genomics Symposium",
            summary: "Workshop only",
            includeKeywords: "+genomics, postdoc, grant",
            excludeKeywords: ""
        ))
    }

    @Test("SieveManager skips Jev API calls for local noise and cross-feed duplicates")
    @MainActor
    func managerSkipsJevForLocalNoiseAndDuplicates() async {
        let suiteName = "SiftBarNoiseTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SiftBarNoiseTests-\(UUID().uuidString)", isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let feedAURL = "https://example.org/a.xml"
        let feedBURL = "https://example.org/b.xml"
        let rssA = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0"><channel><title>Feed A</title>
          <item><title>MSCA Postdoctoral Fellowship 2026</title><link>https://example.org/msca</link><guid>a1</guid><pubDate>Thu, 04 Dec 2026 12:00:00 +0000</pubDate></item>
          <item><title>5 Tips to Win Any Fellowship</title><link>https://example.org/tips</link><guid>a2</guid><pubDate>Thu, 04 Dec 2026 11:00:00 +0000</pubDate></item>
        </channel></rss>
        """
        let rssB = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0"><channel><title>Feed B</title>
          <item><title>MSCA Postdoctoral Fellowship Mirror</title><link>https://example.org/msca?utm_source=feedb</link><guid>b1</guid><pubDate>Thu, 04 Dec 2026 10:00:00 +0000</pubDate></item>
        </channel></rss>
        """

        let jevTransport = CountingJevTransport()
        let manager = SieveManager(
            userDefaults: defaults,
            storageDirectory: tempDir,
            feedTransport: StaticFeedTransport(feeds: [feedAURL: rssA, feedBURL: rssB]),
            jevClient: JevSieveClient(transport: jevTransport),
            useKeychain: false
        )

        let channel = SieveChannel(
            name: "Fellowships",
            kind: .fellowships,
            feeds: [
                Feed(title: "Feed A", url: feedAURL),
                Feed(title: "Feed B", url: feedBURL)
            ],
            mode: .balanced,
            targetTrack: "postdoctoral"
        )
        manager.channels = [channel]
        manager.setAPIKey("test-key")
        manager.saveConfig()

        await manager.fetchAll()

        // 3 items downloaded, but 1 is local advice noise and 1 is a duplicate -> only 1 Jev API call!
        #expect(manager.items.count == 3)
        #expect(jevTransport.totalCalls == 1)

        let realItem = manager.items.first { $0.title == "MSCA Postdoctoral Fellowship 2026" }!
        let noiseItem = manager.items.first { $0.title == "5 Tips to Win Any Fellowship" }!
        let dupItem = manager.items.first { $0.title == "MSCA Postdoctoral Fellowship Mirror" }!

        #expect(manager.effectiveSieveOutcome(for: realItem).passed)
        #expect(!manager.effectiveSieveOutcome(for: noiseItem).passed)
        #expect(manager.effectiveSieveOutcome(for: noiseItem).reason == "Advice / listicle")
        #expect(!manager.effectiveSieveOutcome(for: dupItem).passed)
        #expect(manager.effectiveSieveOutcome(for: dupItem).reason == "Duplicate of Feed A")
    }
}

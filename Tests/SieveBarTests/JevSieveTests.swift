import Foundation
import Testing
@testable import SieveBarCore

private final class CapturingJevTransport: JevHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let statusCode: Int
    private let responseJSON: String
    private(set) var capturedRequests: [URLRequest] = []

    init(statusCode: Int, responseJSON: String) {
        self.statusCode = statusCode
        self.responseJSON = responseJSON
    }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        lock.withLock {
            capturedRequests.append(request)
        }

        let response = HTTPURLResponse(
            url: request.url ?? JevSieveClient.defaultEndpoint,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        )!
        return (Data(responseJSON.utf8), response)
    }

    var lastRequest: URLRequest? {
        lock.withLock {
            capturedRequests.last
        }
    }
}

@Suite("SieveBar JevSieve Tests")
struct JevSieveTests {

    private let channel = SieveChannel(
        name: "Fellowships",
        kind: .fellowships,
        mode: .balanced,
        targetTrack: "postdoctoral",
        selectionCriteria: "Europe postdoc"
    )

    private var sampleItem: FeedItem {
        FeedItem(
            id: "\(channel.id.uuidString)::item-1",
            title: "MSCA Postdoctoral Fellowship 2026",
            link: "https://euraxess.ec.europa.eu/jobs/123",
            summary: "Fully funded 2-year postdoctoral research fellowship in Europe.",
            pubDate: Date(),
            feedTitle: "EURAXESS",
            feedId: UUID(),
            channelId: channel.id,
            channelName: channel.name,
            channelIcon: channel.icon
        )
    }

    @Test("Direct mode sends Authorization header and typed SystemOne questions")
    func directModeEvaluatesAndFormatsDecision() async throws {
        let json = """
        {
          "model": "jev-latest",
          "answers": {
            "is_opportunity": { "type": "noul", "noul": 0.93 },
            "track": { "type": "choice", "choice": "postdoctoral", "confidence": 0.91 },
            "fit": { "type": "score", "score": "strong", "confidence": 0.88 }
          }
        }
        """

        let transport = CapturingJevTransport(statusCode: 200, responseJSON: json)
        let client = JevSieveClient(transport: transport)
        let decision = try await client.evaluate(
            item: sampleItem,
            channel: channel,
            engineConfig: JevEngineConfig(endpointMode: .direct, model: "jev-latest"),
            apiKey: "ts-direct-key"
        )

        #expect(decision.passed)
        #expect(decision.trackChoice == "postdoctoral")
        #expect(decision.fitScore == "strong")
        #expect(abs(decision.isOpportunityProbability - 0.93) < 0.001)
        #expect(decision.badgeText == "postdoctoral • strong • 93%")

        let req = try #require(transport.lastRequest)
        #expect(req.url == JevSieveClient.defaultEndpoint)
        #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer ts-direct-key")

        let body = try #require(req.httpBody)
        let bodyObj = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(bodyObj["model"] as? String == "jev-latest")
        #expect((bodyObj["state"] as? String)?.contains("MSCA Postdoctoral Fellowship") == true)
        let questions = try #require(bodyObj["questions"] as? [String: [String: Any]])
        #expect(questions["is_opportunity"]?["type"] as? String == "noul")
        #expect(questions["track"]?["type"] as? String == "choice")
        #expect(questions["fit"]?["type"] as? String == "score")
    }

    @Test("Proxy mode targets custom URL and handles optional bearer token")
    func proxyModeRoutesAndHandlesToken() async throws {
        let json = """
        {
          "model": "jev-latest",
          "answers": {
            "is_opportunity": { "type": "noul", "noul": 0.85 },
            "track": { "type": "choice", "choice": "postdoctoral", "confidence": 0.80 },
            "fit": { "type": "score", "score": "exact", "confidence": 0.92 }
          }
        }
        """

        let transport = CapturingJevTransport(statusCode: 200, responseJSON: json)
        let client = JevSieveClient(transport: transport)
        let proxyConfig = JevEngineConfig(
            endpointMode: .proxy,
            proxyURL: "https://relay.example.com/v1/systemone"
        )

        _ = try await client.evaluate(
            item: sampleItem,
            channel: channel,
            engineConfig: proxyConfig,
            proxyToken: "proxy-secret"
        )
        #expect(transport.lastRequest?.url?.absoluteString == "https://relay.example.com/v1/systemone")
        #expect(transport.lastRequest?.value(forHTTPHeaderField: "Authorization") == "Bearer proxy-secret")

        _ = try await client.evaluate(
            item: sampleItem,
            channel: channel,
            engineConfig: proxyConfig,
            proxyToken: "   "
        )
        #expect(transport.lastRequest?.value(forHTTPHeaderField: "Authorization") == nil)

        let badProxy = JevEngineConfig(endpointMode: .proxy, proxyURL: "file:///tmp/bad")
        await #expect(throws: JevSieveError.invalidEndpoint) {
            _ = try await client.evaluate(item: sampleItem, channel: channel, engineConfig: badProxy)
        }
    }

    @Test("Throws expected errors for missing key, HTTP error, and malformed response")
    func errorCases() async {
        let blankClient = JevSieveClient(transport: CapturingJevTransport(statusCode: 200, responseJSON: "{}"))
        await #expect(throws: JevSieveError.missingAPIKey) {
            _ = try await blankClient.evaluate(item: sampleItem, channel: channel, apiKey: "   ")
        }

        let httpErrorClient = JevSieveClient(transport: CapturingJevTransport(statusCode: 429, responseJSON: "{}"))
        await #expect(throws: JevSieveError.httpError(429)) {
            _ = try await httpErrorClient.evaluate(item: sampleItem, channel: channel, apiKey: "test-key")
        }

        let malformedClient = JevSieveClient(
            transport: CapturingJevTransport(
                statusCode: 200,
                responseJSON: "{\"answers\":{\"is_opportunity\":{\"type\":\"noul\",\"noul\":0.9}}}"
            )
        )
        await #expect(throws: JevSieveError.malformedResponse) {
            _ = try await malformedClient.evaluate(item: sampleItem, channel: channel, apiKey: "test-key")
        }
    }

    @Test("shouldPass enforces mode thresholds, other rejection, and targetTrack rules")
    func shouldPassMatrix() {
        #expect(JevSieveClient.shouldPass(
            isOpportunityProbability: 0.1,
            trackChoice: "other",
            fitScore: "poor",
            mode: .off,
            targetTrack: "postdoctoral"
        ))

        #expect(!JevSieveClient.shouldPass(
            isOpportunityProbability: 0.59,
            trackChoice: "postdoctoral",
            fitScore: "exact",
            mode: .balanced,
            targetTrack: "any"
        ))

        #expect(!JevSieveClient.shouldPass(
            isOpportunityProbability: 0.95,
            trackChoice: "other",
            fitScore: "exact",
            mode: .balanced,
            targetTrack: "any"
        ))

        #expect(JevSieveClient.shouldPass(
            isOpportunityProbability: 0.65,
            trackChoice: "predoctoral",
            fitScore: "strong",
            mode: .balanced,
            targetTrack: "postdoctoral"
        ))

        #expect(!JevSieveClient.shouldPass(
            isOpportunityProbability: 0.65,
            trackChoice: "predoctoral",
            fitScore: "partial",
            mode: .balanced,
            targetTrack: "postdoctoral"
        ))

        #expect(!JevSieveClient.shouldPass(
            isOpportunityProbability: 0.85,
            trackChoice: "predoctoral",
            fitScore: "exact",
            mode: .strict,
            targetTrack: "postdoctoral"
        ))

        #expect(!JevSieveClient.shouldPass(
            isOpportunityProbability: 0.79,
            trackChoice: "postdoctoral",
            fitScore: "exact",
            mode: .strict,
            targetTrack: "postdoctoral"
        ))

        #expect(JevSieveClient.shouldPass(
            isOpportunityProbability: 0.80,
            trackChoice: "postdoctoral",
            fitScore: "strong",
            mode: .strict,
            targetTrack: "postdoctoral"
        ))
    }
}

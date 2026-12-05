import Foundation
import Testing
@testable import SiftBarCore

private final class RecordingJevTransport: JevHTTPTransport, @unchecked Sendable {
    let statusCode: Int
    let responseJSON: String
    var lastRequest: URLRequest?

    init(statusCode: Int, responseJSON: String) {
        self.statusCode = statusCode
        self.responseJSON = responseJSON
    }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        lastRequest = request
        let response = HTTPURLResponse(
            url: request.url ?? JevSieveClient.defaultEndpoint,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        )!
        return (Data(responseJSON.utf8), response)
    }
}

@Suite("SiftBar JevSieve Tests")
struct JevSieveTests {

    private func makeSampleItem(for channel: SieveChannel) -> FeedItem {
        FeedItem(
            id: "\(channel.id.uuidString)::item-1",
            title: "Sample Opportunity 2026",
            link: "https://example.org/opportunity/1",
            summary: "Fully funded opportunity in computational biology and AI.",
            pubDate: Date(),
            feedTitle: "Example Feed",
            feedId: UUID(),
            channelId: channel.id,
            channelName: channel.name,
            channelIcon: channel.icon
        )
    }

    @Test("Direct mode evaluates Fellowships, Scholarships, Jobs, and Grants channels")
    func evaluatesAcrossChannelKindsInDirectMode() async throws {
        let cases: [(ChannelKind, String)] = [
            (.fellowships, "postdoctoral"),
            (.scholarships, "phd"),
            (.jobs, "ai_ml"),
            (.grants, "r01_major")
        ]

        for (kind, track) in cases {
            let channel = SieveChannel(
                name: kind.displayName,
                kind: kind,
                mode: .balanced,
                targetTrack: track,
                selectionCriteria: "computational biology"
            )
            let json = """
            {
              "model": "jev-latest",
              "answers": {
                "is_opportunity": { "type": "noul", "noul": 0.91 },
                "track": { "type": "choice", "choice": "\(track)", "confidence": 0.89 },
                "fit": { "type": "score", "score": "strong", "confidence": 0.86 }
              }
            }
            """
            let transport = RecordingJevTransport(statusCode: 200, responseJSON: json)
            let client = JevSieveClient(transport: transport)
            let decision = try await client.evaluate(
                item: makeSampleItem(for: channel),
                channel: channel,
                engineConfig: JevEngineConfig(endpointMode: .direct, model: "jev-latest"),
                apiKey: "ts-secret-key"
            )

            #expect(decision.passed)
            #expect(decision.trackChoice == track)
            #expect(decision.fitScore == "strong")
            #expect(transport.lastRequest?.url == JevSieveClient.defaultEndpoint)
            #expect(transport.lastRequest?.value(forHTTPHeaderField: "Authorization") == "Bearer ts-secret-key")

            let bodyData = try #require(transport.lastRequest?.httpBody)
            let bodyObj = try #require(try JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
            let questions = try #require(bodyObj["questions"] as? [String: Any])
            #expect(questions["is_opportunity"] != nil)
            #expect(questions["track"] != nil)
            #expect(questions["fit"] != nil)
        }
    }

    @Test("Proxy mode works without direct API key and sends optional proxy token")
    func proxyModeRoutesToCustomEndpoint() async throws {
        let channel = SieveChannel(name: "Jobs", kind: .jobs, mode: .balanced)
        let json = """
        {
          "model": "jev-latest",
          "answers": {
            "is_opportunity": { "type": "noul", "noul": 0.88 },
            "track": { "type": "choice", "choice": "ai_ml", "confidence": 0.92 },
            "fit": { "type": "score", "score": "exact", "confidence": 0.90 }
          }
        }
        """

        let transport = RecordingJevTransport(statusCode: 200, responseJSON: json)
        let client = JevSieveClient(transport: transport)
        let engine = JevEngineConfig(
            endpointMode: .proxy,
            proxyURL: "http://127.0.0.1:8787/v1/systemone"
        )

        let decision = try await client.evaluate(
            item: makeSampleItem(for: channel),
            channel: channel,
            engineConfig: engine,
            apiKey: "",
            proxyToken: ""
        )

        #expect(decision.passed)
        #expect(transport.lastRequest?.url?.absoluteString == "http://127.0.0.1:8787/v1/systemone")
        #expect(transport.lastRequest?.value(forHTTPHeaderField: "Authorization") == nil)

        _ = try await client.evaluate(
            item: makeSampleItem(for: channel),
            channel: channel,
            engineConfig: engine,
            apiKey: "",
            proxyToken: "worker-token"
        )
        #expect(transport.lastRequest?.value(forHTTPHeaderField: "Authorization") == "Bearer worker-token")
    }

    @Test("Enforces mode thresholds, other rejection, and target track rules")
    func shouldPassThresholdsAndTrackMatching() {
        #expect(JevSieveClient.shouldPass(
            isOpportunityProbability: 0.1,
            trackChoice: "other",
            fitScore: "poor",
            mode: .off,
            targetTrack: "postdoctoral"
        ))

        #expect(!JevSieveClient.shouldPass(
            isOpportunityProbability: 0.95,
            trackChoice: "other",
            fitScore: "exact",
            mode: .balanced,
            targetTrack: "any"
        ))

        #expect(!JevSieveClient.shouldPass(
            isOpportunityProbability: 0.65,
            trackChoice: "postdoctoral",
            fitScore: "strong",
            mode: .strict,
            targetTrack: "postdoctoral"
        ))

        // Calibrated balanced threshold (0.45) passes 0.50 and rejects 0.40
        #expect(JevSieveClient.shouldPass(
            isOpportunityProbability: 0.50,
            trackChoice: "postdoctoral",
            fitScore: "strong",
            mode: .balanced,
            targetTrack: "postdoctoral"
        ))
        #expect(!JevSieveClient.shouldPass(
            isOpportunityProbability: 0.40,
            trackChoice: "postdoctoral",
            fitScore: "strong",
            mode: .balanced,
            targetTrack: "postdoctoral"
        ))

        // Custom per-channel minProbabilityOverride supersedes mode default
        #expect(JevSieveClient.shouldPass(
            isOpportunityProbability: 0.30,
            trackChoice: "postdoctoral",
            fitScore: "strong",
            mode: .balanced,
            targetTrack: "postdoctoral",
            minProbabilityOverride: 0.25
        ))
        #expect(!JevSieveClient.shouldPass(
            isOpportunityProbability: 0.80,
            trackChoice: "postdoctoral",
            fitScore: "strong",
            mode: .balanced,
            targetTrack: "postdoctoral",
            minProbabilityOverride: 0.90
        ))

        // Interdisciplinary exception allowed in balanced mode when fit is strong/exact
        #expect(JevSieveClient.shouldPass(
            isOpportunityProbability: 0.80,
            trackChoice: "early_career",
            fitScore: "strong",
            mode: .balanced,
            targetTrack: "postdoctoral"
        ))

        // Strict mode requires exact target track match
        #expect(!JevSieveClient.shouldPass(
            isOpportunityProbability: 0.95,
            trackChoice: "early_career",
            fitScore: "exact",
            mode: .strict,
            targetTrack: "postdoctoral"
        ))
    }

    @Test("Throws expected errors for missing key, invalid proxy, HTTP error, and malformed JSON")
    func errorHandlingCases() async {
        let channel = SieveChannel(name: "Fellowships", kind: .fellowships)
        let item = makeSampleItem(for: channel)

        let okClient = JevSieveClient(transport: RecordingJevTransport(statusCode: 200, responseJSON: "{}"))
        await #expect(throws: JevSieveError.missingAPIKey) {
            _ = try await okClient.evaluate(
                item: item,
                channel: channel,
                engineConfig: JevEngineConfig(endpointMode: .direct),
                apiKey: "   "
            )
        }

        await #expect(throws: JevSieveError.invalidEndpoint) {
            _ = try await okClient.evaluate(
                item: item,
                channel: channel,
                engineConfig: JevEngineConfig(endpointMode: .proxy, proxyURL: "file:///tmp/proxy")
            )
        }

        let errClient = JevSieveClient(transport: RecordingJevTransport(statusCode: 401, responseJSON: "{}"))
        await #expect(throws: JevSieveError.httpError(401)) {
            _ = try await errClient.evaluate(
                item: item,
                channel: channel,
                engineConfig: JevEngineConfig(endpointMode: .direct),
                apiKey: "bad-key"
            )
        }

        let malformedClient = JevSieveClient(transport: RecordingJevTransport(statusCode: 200, responseJSON: "{\"answers\":{}}"))
        await #expect(throws: JevSieveError.malformedResponse) {
            _ = try await malformedClient.evaluate(
                item: item,
                channel: channel,
                engineConfig: JevEngineConfig(endpointMode: .direct),
                apiKey: "key"
            )
        }
    }

    @Test("Decodes live TypeSafe numeric score responses using legend mapping")
    func decodesLiveNumericScoreWithLegend() async throws {
        let liveJSON = """
        {
          "model": "jev-1.14.0",
          "answers": {
            "is_opportunity": { "type": "noul", "noul": 0.84 },
            "track": { "type": "choice", "choice": "postdoctoral", "confidence": 1.0 },
            "fit": {
              "type": "score",
              "score": 2.91,
              "confidence": 0.92,
              "legend": { "0": "poor", "1": "partial", "2": "strong", "3": "exact" },
              "probabilities": { "0": 0.0, "1": 0.0, "2": 0.08, "3": 0.92 }
            }
          }
        }
        """

        let channel = SieveChannel(name: "Fellowships", kind: .fellowships, mode: .strict, targetTrack: "postdoctoral")
        let client = JevSieveClient(transport: RecordingJevTransport(statusCode: 200, responseJSON: liveJSON))
        let decision = try await client.evaluate(
            item: makeSampleItem(for: channel),
            channel: channel,
            engineConfig: JevEngineConfig(endpointMode: .proxy, proxyURL: "https://siftbar-proxy.panobooking.workers.dev/v1/systemone")
        )

        #expect(decision.fitScore == "exact")
        #expect(abs(decision.fitConfidence - 0.92) < 0.001)
        #expect(decision.passed)
    }

    @Test("Custom channel tracks are encoded in Jev choice question")
    func customTracksEncodedInRequest() async throws {
        let responseJSON = """
        {
          "model": "jev-1.14.0",
          "answers": {
            "is_opportunity": { "type": "noul", "noul": 0.72 },
            "track": { "type": "choice", "choice": "seed_grant", "confidence": 0.95 },
            "fit": { "type": "score", "score": 2.4, "confidence": 0.85 }
          }
        }
        """
        let transport = RecordingJevTransport(statusCode: 200, responseJSON: responseJSON)
        let client = JevSieveClient(transport: transport)
        let customChannel = SieveChannel(
            name: "Climate Tech",
            kind: .custom,
            tracks: [
                "seed_grant": "Non-dilutive climate seed grant",
                "other": "General climate news"
            ],
            targetTrack: "seed_grant"
        )
        let decision = try await client.evaluate(
            item: makeSampleItem(for: customChannel),
            channel: customChannel,
            engineConfig: JevEngineConfig(endpointMode: .direct),
            apiKey: "test-key"
        )

        #expect(decision.passed)
        #expect(decision.trackChoice == "seed_grant")
        let body = try #require(transport.lastRequest?.httpBody)
        let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let questions = try #require(payload["questions"] as? [String: [String: Any]])
        #expect(questions["is_actionable"]?["type"] as? String == "noul")
        let criteria = try #require(questions["track"]?["criteria"] as? [String: String])
        #expect(criteria["seed_grant"] == "Non-dilutive climate seed grant")
    }

    @Test("Rejects low actionability anti-noise scores and decodes legacy cached JevDecision")
    func antiNoiseGateAndLegacyDecisionDecode() async throws {
        let recapJSON = """
        {
          "model": "jev-1.14.0",
          "answers": {
            "is_opportunity": { "type": "noul", "noul": 0.72 },
            "is_actionable": { "type": "noul", "noul": 0.14 },
            "track": { "type": "choice", "choice": "postdoctoral", "confidence": 0.90 },
            "fit": { "type": "score", "score": 2.8, "confidence": 0.88 }
          }
        }
        """
        let channel = SieveChannel(name: "Fellowships", kind: .fellowships, mode: .balanced, targetTrack: "postdoctoral")
        let client = JevSieveClient(transport: RecordingJevTransport(statusCode: 200, responseJSON: recapJSON))
        let decision = try await client.evaluate(
            item: makeSampleItem(for: channel),
            channel: channel,
            engineConfig: JevEngineConfig(endpointMode: .direct),
            apiKey: "test-key"
        )

        #expect(!decision.passed)
        #expect(decision.reason == "Likely noise/recap (14%)")

        let legacyJSON = """
        {
          "itemId": "legacy-1",
          "isOpportunityProbability": 0.85,
          "trackChoice": "postdoctoral",
          "trackConfidence": 0.90,
          "fitScore": "strong",
          "fitConfidence": 0.88,
          "passed": true,
          "evaluatedAt": 0
        }
        """
        let decoded = try JSONDecoder().decode(JevDecision.self, from: Data(legacyJSON.utf8))
        #expect(decoded.actionabilityProbability == 0.85)
        #expect(decoded.signalScore > 80)
        #expect(decoded.passed)
    }
}

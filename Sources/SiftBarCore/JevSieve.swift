import Foundation
import Security

// MARK: - Sieve Configuration

public enum SieveMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case off = "off"
    case balanced = "balanced"
    case strict = "strict"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .off: return "Off (Keywords only)"
        case .balanced: return "Balanced (≥ 45%)"
        case .strict: return "Strict (≥ 70%)"
        }
    }

    public var minOpportunityProbability: Double {
        switch self {
        case .off: return 0.0
        case .balanced: return 0.45
        case .strict: return 0.70
        }
    }

    public var allowedScores: Set<String> {
        switch self {
        case .off: return ["poor", "partial", "strong", "exact"]
        case .balanced: return ["partial", "strong", "exact"]
        case .strict: return ["strong", "exact"]
        }
    }
}

public enum JevEndpointMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case direct = "direct"
    case proxy = "proxy"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .direct: return "Direct (TypeSafe API)"
        case .proxy: return "Custom Proxy"
        }
    }
}

public struct JevEngineConfig: Codable, Equatable, Sendable {
    public var endpointMode: JevEndpointMode
    public var proxyURL: String
    public var model: String

    public init(
        endpointMode: JevEndpointMode = .direct,
        proxyURL: String = "",
        model: String = "jev-latest"
    ) {
        self.endpointMode = endpointMode
        self.proxyURL = proxyURL
        self.model = model
    }

    private enum CodingKeys: String, CodingKey {
        case endpointMode, proxyURL, model
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        endpointMode = try container.decodeIfPresent(JevEndpointMode.self, forKey: .endpointMode) ?? .direct
        proxyURL = try container.decodeIfPresent(String.self, forKey: .proxyURL) ?? ""
        model = try container.decodeIfPresent(String.self, forKey: .model) ?? "jev-latest"
    }

    public func resolvedEndpointURL() -> URL? {
        switch endpointMode {
        case .direct:
            return JevSieveClient.defaultEndpoint
        case .proxy:
            return validatedHTTPURL(proxyURL)
        }
    }
}

// MARK: - Jev Decision Output

public struct JevDecision: Codable, Equatable, Sendable {
    public let itemId: String
    public let isOpportunityProbability: Double
    public let trackChoice: String
    public let trackConfidence: Double
    public let fitScore: String
    public let fitConfidence: Double
    public let passed: Bool
    public let evaluatedAt: Date

    public init(
        itemId: String,
        isOpportunityProbability: Double,
        trackChoice: String,
        trackConfidence: Double,
        fitScore: String,
        fitConfidence: Double,
        passed: Bool,
        evaluatedAt: Date = Date()
    ) {
        self.itemId = itemId
        self.isOpportunityProbability = isOpportunityProbability
        self.trackChoice = trackChoice
        self.trackConfidence = trackConfidence
        self.fitScore = fitScore
        self.fitConfidence = fitConfidence
        self.passed = passed
        self.evaluatedAt = evaluatedAt
    }

    public var badgeText: String {
        let pct = Int((isOpportunityProbability * 100).rounded())
        return "\(trackChoice.replacingOccurrences(of: "_", with: " ")) • \(fitScore) • \(pct)%"
    }
}

// MARK: - Transport Abstraction (Testable)

public protocol JevHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, URLResponse)
}

public struct URLSessionJevTransport: JevHTTPTransport {
    public init() {}

    public func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await URLSession.shared.data(for: request)
    }
}

// MARK: - Wire Models (POST /v1/systemone)

struct JevSystemOneRequest: Encodable {
    let model: String
    let state: String
    let questions: [String: JevQuestion]
}

enum JevQuestion: Encodable {
    case noul(instructions: String)
    case choice(instructions: String, criteria: [String: String])
    case score(instructions: String, criteria: [String])

    private enum CodingKeys: String, CodingKey {
        case type, instructions, criteria
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .noul(let instructions):
            try container.encode("noul", forKey: .type)
            try container.encode(instructions, forKey: .instructions)
        case .choice(let instructions, let criteria):
            try container.encode("choice", forKey: .type)
            try container.encode(instructions, forKey: .instructions)
            try container.encode(criteria, forKey: .criteria)
        case .score(let instructions, let criteria):
            try container.encode("score", forKey: .type)
            try container.encode(instructions, forKey: .instructions)
            try container.encode(criteria, forKey: .criteria)
        }
    }
}

struct JevSystemOneResponse: Decodable {
    let model: String?
    let answers: [String: JevAnswer]
}

struct JevAnswer: Decodable {
    let type: String
    let noul: Double?
    let choice: String?
    let score: String?
    let confidence: Double?
    let probabilities: [String: Double]?
    let legend: [String: String]?

    private enum CodingKeys: String, CodingKey {
        case type, noul, choice, score, confidence, probabilities, legend
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        noul = try container.decodeIfPresent(Double.self, forKey: .noul)
        choice = try container.decodeIfPresent(String.self, forKey: .choice)
        confidence = try container.decodeIfPresent(Double.self, forKey: .confidence)
        probabilities = try container.decodeIfPresent([String: Double].self, forKey: .probabilities)
        legend = try container.decodeIfPresent([String: String].self, forKey: .legend)

        if let strScore = try? container.decodeIfPresent(String.self, forKey: .score) {
            score = strScore
        } else if let numScore = try? container.decodeIfPresent(Double.self, forKey: .score) {
            score = Self.label(forNumericScore: numScore, legend: legend)
        } else {
            score = nil
        }
    }

    static func label(forNumericScore value: Double, legend: [String: String]?) -> String {
        let idx = max(0, min(3, Int(value.rounded())))
        if let mapped = legend?[String(idx)], !mapped.isEmpty {
            return mapped
        }
        let fallback = ["poor", "partial", "strong", "exact"]
        return fallback[idx]
    }
}

// MARK: - Client

public enum JevSieveError: Error, LocalizedError, Equatable, Sendable {
    case missingAPIKey
    case invalidEndpoint
    case httpError(Int)
    case malformedResponse

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Missing TypeSafe API key"
        case .invalidEndpoint:
            return "Invalid Jev proxy endpoint URL"
        case .httpError(let code):
            return "Jev API HTTP \(code)"
        case .malformedResponse:
            return "Unexpected Jev API response"
        }
    }
}

public struct JevSieveClient: Sendable {
    public static let defaultEndpoint = URL(string: "https://api.typesafe.ai/v1/systemone")!

    private let endpoint: URL
    private let transport: any JevHTTPTransport

    public init(
        endpoint: URL = JevSieveClient.defaultEndpoint,
        transport: any JevHTTPTransport = URLSessionJevTransport()
    ) {
        self.endpoint = endpoint
        self.transport = transport
    }

    public func evaluate(
        item: FeedItem,
        channel: SieveChannel,
        engineConfig: JevEngineConfig = JevEngineConfig(),
        apiKey: String = "",
        proxyToken: String = ""
    ) async throws -> JevDecision {
        let targetURL: URL
        var bearerToken: String?

        switch engineConfig.endpointMode {
        case .direct:
            let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedKey.isEmpty else {
                throw JevSieveError.missingAPIKey
            }
            targetURL = endpoint
            bearerToken = trimmedKey
        case .proxy:
            guard let resolved = engineConfig.resolvedEndpointURL() else {
                throw JevSieveError.invalidEndpoint
            }
            targetURL = resolved
            let trimmedToken = proxyToken.trimmingCharacters(in: .whitespacesAndNewlines)
            bearerToken = trimmedToken.isEmpty ? nil : trimmedToken
        }

        let summarySnippet = String(item.summary.prefix(600))
        let state = """
        Channel: \(channel.name)
        Feed: \(item.feedTitle)
        Title: \(item.title)
        Summary: \(summarySnippet)
        Link: \(item.link)
        """

        let focusClause: String = {
            var parts: [String] = []
            if channel.targetTrack != "any" && !channel.targetTrack.isEmpty {
                let trackDesc = channel.tracks[channel.targetTrack] ?? channel.targetTrack
                parts.append("target track: \(channel.targetTrack) (\(trackDesc))")
            }
            let extra = channel.selectionCriteria.trimmingCharacters(in: .whitespacesAndNewlines)
            if !extra.isEmpty {
                parts.append("user criteria: \(extra)")
            }
            return parts.isEmpty ? "general \(channel.name.lowercased())" : parts.joined(separator: "; ")
        }()

        var tracksWithOther = channel.tracks
        if tracksWithOther.keys.filter({ $0 != "other" }).isEmpty {
            tracksWithOther["opportunity"] = "Actionable announcement matching \(channel.name)"
        }
        if tracksWithOther["other"] == nil {
            tracksWithOther["other"] = "Advice article, unrelated news, or non-matching announcement"
        }

        let promptText = channel.sievePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let opportunityInstructions = promptText.isEmpty ? channel.kind.defaultSievePrompt : promptText

        let questions: [String: JevQuestion] = [
            "is_opportunity": .noul(instructions: opportunityInstructions),
            "track": .choice(
                instructions: "Which track best fits this \(channel.name.lowercased()) announcement?",
                criteria: tracksWithOther
            ),
            "fit": .score(
                instructions: "Rate how well this item matches the user's selection profile (\(focusClause)).",
                criteria: ["poor", "partial", "strong", "exact"]
            )
        ]

        let trimmedModel = engineConfig.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = JevSystemOneRequest(
            model: trimmedModel.isEmpty ? "jev-latest" : trimmedModel,
            state: state,
            questions: questions
        )

        var request = URLRequest(url: targetURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        if let bearerToken {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await transport.send(request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw JevSieveError.httpError(http.statusCode)
        }

        let decoded = try JSONDecoder().decode(JevSystemOneResponse.self, from: data)
        guard let oppAnswer = decoded.answers["is_opportunity"],
              let oppProb = oppAnswer.noul,
              let trackAnswer = decoded.answers["track"],
              let trackChoice = trackAnswer.choice,
              let fitAnswer = decoded.answers["fit"],
              let fitScore = fitAnswer.score
        else {
            throw JevSieveError.malformedResponse
        }

        let passed = Self.shouldPass(
            isOpportunityProbability: oppProb,
            trackChoice: trackChoice,
            fitScore: fitScore,
            mode: channel.mode,
            targetTrack: channel.targetTrack,
            minProbabilityOverride: channel.minProbabilityOverride
        )

        return JevDecision(
            itemId: item.id,
            isOpportunityProbability: oppProb,
            trackChoice: trackChoice,
            trackConfidence: trackAnswer.confidence ?? (trackAnswer.probabilities?[trackChoice] ?? oppProb),
            fitScore: fitScore,
            fitConfidence: fitAnswer.confidence ?? (fitAnswer.probabilities?[fitScore] ?? oppProb),
            passed: passed
        )
    }

    public static func shouldPass(
        isOpportunityProbability: Double,
        trackChoice: String,
        fitScore: String,
        mode: SieveMode,
        targetTrack: String,
        minProbabilityOverride: Double? = nil
    ) -> Bool {
        if mode == .off { return true }
        let threshold = minProbabilityOverride ?? mode.minOpportunityProbability
        guard isOpportunityProbability >= threshold else {
            return false
        }
        guard trackChoice != "other" else {
            return false
        }
        if targetTrack != "any" && !targetTrack.isEmpty && trackChoice != targetTrack {
            // Allow "exact" or "strong" interdisciplinary calls in balanced mode
            if mode == .strict || (fitScore != "exact" && fitScore != "strong") {
                return false
            }
        }
        return mode.allowedScores.contains(fitScore)
    }
}

// MARK: - Keychain Helper

public enum KeychainStore {
    public static func save(service: String, account: String, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        SecItemDelete(query as CFDictionary)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }

        var attributes = query
        attributes[kSecValueData as String] = data
        SecItemAdd(attributes as CFDictionary, nil)
    }

    public static func load(service: String, account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let string = String(data: data, encoding: .utf8)
        else { return "" }
        return string
    }
}

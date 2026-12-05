import Foundation

public enum NoiseCategory: String, Codable, Equatable, Sendable {
    case adviceOrListicle = "Advice / listicle"
    case pastWinnersOrRecap = "Past winners / recap"
    case expiredDeadline = "Expired deadline"
    case policyOrMarketNoise = "Policy / market noise"
    case promoOrSpam = "Promo / spam"
}

public struct LocalSieveAssessment: Equatable, Sendable {
    public let isNoise: Bool
    public let noiseCategory: NoiseCategory?
    public let reason: String?
    public let extractedDeadline: Date?
    public let deadlineLabel: String?
    public let isUrgentDeadline: Bool

    public init(
        isNoise: Bool = false,
        noiseCategory: NoiseCategory? = nil,
        reason: String? = nil,
        extractedDeadline: Date? = nil,
        deadlineLabel: String? = nil,
        isUrgentDeadline: Bool = false
    ) {
        self.isNoise = isNoise
        self.noiseCategory = noiseCategory
        self.reason = reason
        self.extractedDeadline = extractedDeadline
        self.deadlineLabel = deadlineLabel
        self.isUrgentDeadline = isUrgentDeadline
    }
}

public enum NoisePreSieve {
    private static let advicePatterns: [String] = [
        "how to write",
        "how to win",
        "how to get a",
        "how to apply for any",
        "tips for writing",
        "tips to win",
        "mistakes to avoid",
        "personal statement guide",
        "ultimate guide to",
        "step-by-step guide",
        "top 5 ",
        "top 10 ",
        "top 15 ",
        "top 20 ",
        "best websites for",
        "essay examples",
        "sample cover letter",
        "resume template",
        "interview questions"
    ]

    private static let recapPatterns: [String] = [
        "congratulations to",
        "meet the 202",
        "meet our 202",
        "fellows announced",
        "scholars announced",
        "winners announced",
        "recipients announced",
        "cohort announced",
        "webinar recording",
        "watch the recording",
        "event recap",
        "conference recap"
    ]

    private static let promoPatterns: [String] = [
        "sponsored post",
        "affiliate disclosure",
        "subscribe to our newsletter"
    ]

    private static let closedPhrasePatterns: [String] = [
        "deadline has passed",
        "deadline passed",
        "applications are now closed",
        "applications closed",
        "submissions are closed",
        "call is closed",
        "position has been filled"
    ]

    /// Runs zero-cost, task-aware deadline extraction and noise detection on a feed item.
    public static func assess(
        item: FeedItem,
        channel: SieveChannel,
        referenceDate: Date = Date()
    ) -> LocalSieveAssessment {
        let combined = "\(item.title)\n\(item.summary)"
        let lower = combined.lowercased()

        let deadline = DeadlineExtractor.extract(from: combined, referenceDate: referenceDate)
        let expiryCutoff = referenceDate.addingTimeInterval(-48 * 3600)
        let urgentCutoff = referenceDate.addingTimeInterval(14 * 24 * 3600)

        let deadlineLabel: String?
        let isExpiredDate: Bool
        let isUrgent: Bool

        if let deadline {
            if deadline < expiryCutoff {
                deadlineLabel = "Expired"
                isExpiredDate = true
                isUrgent = false
            } else {
                deadlineLabel = "Due \(DeadlineExtractor.displayFormatter.string(from: deadline))"
                isExpiredDate = false
                isUrgent = deadline <= urgentCutoff
            }
        } else {
            deadlineLabel = nil
            isExpiredDate = false
            isUrgent = false
        }

        guard channel.autoFilterNoise else {
            return LocalSieveAssessment(
                isNoise: false,
                extractedDeadline: deadline,
                deadlineLabel: deadlineLabel,
                isUrgentDeadline: isUrgent
            )
        }

        if isExpiredDate || closedPhrasePatterns.contains(where: { lower.contains($0) }) {
            return LocalSieveAssessment(
                isNoise: true,
                noiseCategory: .expiredDeadline,
                reason: NoiseCategory.expiredDeadline.rawValue,
                extractedDeadline: deadline,
                deadlineLabel: "Expired",
                isUrgentDeadline: false
            )
        }

        if advicePatterns.contains(where: { lower.contains($0) }) {
            return LocalSieveAssessment(
                isNoise: true,
                noiseCategory: .adviceOrListicle,
                reason: NoiseCategory.adviceOrListicle.rawValue,
                extractedDeadline: deadline,
                deadlineLabel: deadlineLabel,
                isUrgentDeadline: isUrgent
            )
        }

        if recapPatterns.contains(where: { lower.contains($0) }) {
            return LocalSieveAssessment(
                isNoise: true,
                noiseCategory: .pastWinnersOrRecap,
                reason: NoiseCategory.pastWinnersOrRecap.rawValue,
                extractedDeadline: deadline,
                deadlineLabel: deadlineLabel,
                isUrgentDeadline: isUrgent
            )
        }

        if promoPatterns.contains(where: { lower.contains($0) }) {
            return LocalSieveAssessment(
                isNoise: true,
                noiseCategory: .promoOrSpam,
                reason: NoiseCategory.promoOrSpam.rawValue,
                extractedDeadline: deadline,
                deadlineLabel: deadlineLabel,
                isUrgentDeadline: isUrgent
            )
        }

        if let taskPattern = taskSpecificNoisePatterns(for: channel.kind).first(where: { lower.contains($0) }) {
            _ = taskPattern
            return LocalSieveAssessment(
                isNoise: true,
                noiseCategory: .policyOrMarketNoise,
                reason: NoiseCategory.policyOrMarketNoise.rawValue,
                extractedDeadline: deadline,
                deadlineLabel: deadlineLabel,
                isUrgentDeadline: isUrgent
            )
        }

        return LocalSieveAssessment(
            isNoise: false,
            extractedDeadline: deadline,
            deadlineLabel: deadlineLabel,
            isUrgentDeadline: isUrgent
        )
    }

    private static func taskSpecificNoisePatterns(for kind: ChannelKind) -> [String] {
        switch kind {
        case .scholarships:
            return [
                "student loan forgiveness",
                "student debt relief",
                "fafsa simplification",
                "tuition hike",
                "average student loan"
            ]
        case .jobs:
            return [
                "tech layoffs",
                "hiring freeze",
                "state of remote work report",
                "salary survey report",
                "best remote jobs of 20"
            ]
        case .fellowships:
            return [
                "fellowship essay tips",
                "alumni spotlight"
            ]
        case .grants:
            return [
                "fiscal year budget request",
                "administrative notice of correction",
                "annual performance report"
            ]
        case .custom:
            return []
        }
    }
}

public enum DeadlineExtractor {
    private static let cueRegex = try! NSRegularExpression(
        pattern: #"(?:deadline|due(?:\s+date)?|closes(?:\s+on)?|closing\s+date|apply\s+by|submission\s+deadline)\s*[:\-–]?\s*([A-Za-z]{3,9}\s+\d{1,2}(?:st|nd|rd|th)?(?:,\s*\d{4})?|\d{1,2}\s+[A-Za-z]{3,9}(?:\s+\d{4})?|\d{4}-\d{2}-\d{2})"#,
        options: [.caseInsensitive]
    )

    static let displayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM d"
        return f
    }()

    public static func extract(from text: String, referenceDate: Date = Date()) -> Date? {
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        guard let match = cueRegex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 2
        else { return nil }

        let rawDate = nsText.substring(with: match.range(at: 1))
            .replacingOccurrences(of: #"(?<=\d)(st|nd|rd|th)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)

        let fullFormats = [
            "yyyy-MM-dd",
            "MMMM d, yyyy",
            "MMM d, yyyy",
            "d MMMM yyyy",
            "d MMM yyyy",
            "MMMM d yyyy",
            "MMM d yyyy"
        ]
        for fmt in fullFormats {
            formatter.dateFormat = fmt
            if let date = formatter.date(from: rawDate) {
                return date
            }
        }

        // Yearless dates (e.g. "Dec 20", "15 January") resolved in referenceDate's year
        let year = Calendar(identifier: .gregorian).component(.year, from: referenceDate)
        let yearlessFormats = ["MMMM d", "MMM d", "d MMMM", "d MMM"]
        for fmt in yearlessFormats {
            formatter.dateFormat = "\(fmt) yyyy"
            if let date = formatter.date(from: "\(rawDate) \(year)") {
                return date
            }
        }
        return nil
    }
}

public enum FeedDeduplicator {
    private static let trackingParams: Set<String> = [
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content",
        "fbclid", "gclid", "mc_cid", "mc_eid", "ref", "source"
    ]

    public static func canonicalURLKey(_ urlString: String) -> String {
        guard var components = URLComponents(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return urlString.lowercased()
        }
        components.scheme = components.scheme?.lowercased()
        components.host = components.host?.lowercased()
        components.fragment = nil
        if let items = components.queryItems {
            let filtered = items.filter { !trackingParams.contains($0.name.lowercased()) }
            components.queryItems = filtered.isEmpty ? nil : filtered
        }
        var path = components.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        components.path = path
        return components.string ?? urlString.lowercased()
    }

    public static func normalizedTitleKey(_ title: String) -> String {
        let lower = title.lowercased()
        let cleaned = lower.replacingOccurrences(of: #"[^a-z0-9\s]"#, with: " ", options: .regularExpression)
        let tokens = cleaned.split(whereSeparator: \.isWhitespace).map(String.init)
        return tokens.joined(separator: " ")
    }

    /// Identifies duplicate items within each channel that enables cross-feed deduplication.
    /// Returns map of duplicate `FeedItem.id` -> human-readable reason (`"Duplicate of <feedTitle>"`).
    public static func findDuplicates(
        in items: [FeedItem],
        channelsById: [UUID: SieveChannel]
    ) -> [String: String] {
        var seenByChannelURL: [UUID: [String: String]] = [:]
        var seenByChannelTitle: [UUID: [String: String]] = [:]
        var duplicates: [String: String] = [:]

        for item in items {
            guard let channel = channelsById[item.channelId], channel.deduplicateAcrossFeeds else {
                continue
            }

            let urlKey = canonicalURLKey(item.link)
            let titleKey = normalizedTitleKey(item.title)

            if !urlKey.isEmpty, let primaryFeed = seenByChannelURL[item.channelId]?[urlKey] {
                duplicates[item.id] = "Duplicate of \(primaryFeed)"
                continue
            }
            if titleKey.count >= 16, let primaryFeed = seenByChannelTitle[item.channelId]?[titleKey] {
                duplicates[item.id] = "Duplicate of \(primaryFeed)"
                continue
            }

            if !urlKey.isEmpty {
                seenByChannelURL[item.channelId, default: [:]][urlKey] = item.feedTitle
            }
            if titleKey.count >= 16 {
                seenByChannelTitle[item.channelId, default: [:]][titleKey] = item.feedTitle
            }
        }

        return duplicates
    }
}

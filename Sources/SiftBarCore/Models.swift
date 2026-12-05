import AppKit
import Foundation

public enum KeywordFilter {
    /// Returns true if the item satisfies optional comma-separated include and exclude keywords.
    /// Prefix an include term with `+` (e.g., `+genomics, postdoc, fellowship`) to require it unconditionally.
    public static func matches(
        title itemTitle: String,
        summary: String,
        includeKeywords: String,
        excludeKeywords: String
    ) -> Bool {
        let haystack = (itemTitle + " " + summary).lowercased()
        let rawIncludes = parseKeywords(includeKeywords)
        let requiredIncludes = rawIncludes.filter { $0.hasPrefix("+") }.map { String($0.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let optionalIncludes = rawIncludes.filter { !$0.hasPrefix("+") }

        if !requiredIncludes.allSatisfy({ haystack.contains($0) }) {
            return false
        }
        if !optionalIncludes.isEmpty && !optionalIncludes.contains(where: { haystack.contains($0) }) {
            return false
        }
        let excludes = parseKeywords(excludeKeywords).map { $0.hasPrefix("-") ? String($0.dropFirst()) : $0 }
        if excludes.contains(where: { !$0.isEmpty && haystack.contains($0) }) {
            return false
        }
        return true
    }

    public static func parseKeywords(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    /// Evaluates a space-separated search bar query supporting quoted phrases and `-exclude` terms.
    public static func matchesSearchQuery(_ query: String, in fields: [String]) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }

        let tokens = tokenizeSearchQuery(trimmed)
        let haystack = fields.joined(separator: " ").lowercased()

        for token in tokens {
            if token.hasPrefix("-") && token.count > 1 {
                let excluded = String(token.dropFirst())
                if haystack.contains(excluded) { return false }
            } else {
                let positive = token.hasPrefix("+") && token.count > 1 ? String(token.dropFirst()) : token
                if !positive.isEmpty && !haystack.contains(positive) { return false }
            }
        }
        return true
    }

    /// Extracts positive search keywords suitable for generating an RSS topic query.
    public static func positiveSearchTopic(from query: String) -> String {
        tokenizeSearchQuery(query)
            .filter { !($0.hasPrefix("-") && $0.count > 1) }
            .map { $0.hasPrefix("+") && $0.count > 1 ? String($0.dropFirst()) : $0 }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func tokenizeSearchQuery(_ raw: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false

        for ch in raw.lowercased() {
            if ch == "\"" {
                inQuotes.toggle()
                continue
            }
            if ch.isWhitespace && !inQuotes {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }
}

public struct Feed: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var url: String
    public var isEnabled: Bool
    public var includeKeywords: String
    public var excludeKeywords: String

    public init(
        id: UUID = UUID(),
        title: String,
        url: String,
        isEnabled: Bool = true,
        includeKeywords: String = "",
        excludeKeywords: String = ""
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.isEnabled = isEnabled
        self.includeKeywords = includeKeywords
        self.excludeKeywords = excludeKeywords
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, url, isEnabled, includeKeywords, excludeKeywords
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        url = try container.decode(String.self, forKey: .url)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        includeKeywords = try container.decodeIfPresent(String.self, forKey: .includeKeywords) ?? ""
        excludeKeywords = try container.decodeIfPresent(String.self, forKey: .excludeKeywords) ?? ""
    }

    /// Returns true if the item matches optional include/exclude keyword filters.
    public func matches(title itemTitle: String, summary: String) -> Bool {
        KeywordFilter.matches(
            title: itemTitle,
            summary: summary,
            includeKeywords: includeKeywords,
            excludeKeywords: excludeKeywords
        )
    }

    public static func parseKeywords(_ raw: String) -> [String] {
        KeywordFilter.parseKeywords(raw)
    }
}

public struct FeedPreset: Identifiable, Equatable, Sendable {
    public var id: String { url }
    public let title: String
    public let url: String
    public let includeKeywords: String
    public let excludeKeywords: String

    public init(
        title: String,
        url: String,
        includeKeywords: String = "",
        excludeKeywords: String = ""
    ) {
        self.title = title
        self.url = url
        self.includeKeywords = includeKeywords
        self.excludeKeywords = excludeKeywords
    }
}

public enum ChannelKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case fellowships = "fellowships"
    case scholarships = "scholarships"
    case jobs = "jobs"
    case grants = "grants"
    case custom = "custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fellowships: return "Fellowships"
        case .scholarships: return "Scholarships"
        case .jobs: return "Remote & AI Jobs"
        case .grants: return "Research Grants"
        case .custom: return "Custom"
        }
    }

    public var defaultIcon: String {
        switch self {
        case .fellowships: return "rosette"
        case .scholarships: return "graduationcap"
        case .jobs: return "briefcase"
        case .grants: return "building.columns"
        case .custom: return "tray.full"
        }
    }

    public var defaultSievePrompt: String {
        switch self {
        case .fellowships:
            return "This announcement describes a real, actionable fellowship, training award, or funded research fellowship call (not a generic career-advice blog post, opinion essay, or unrelated news article)."
        case .scholarships:
            return "This announcement describes an actionable scholarship, tuition award, or funded degree opportunity (not student-loan policy news, general study tips, or unrelated articles)."
        case .jobs:
            return "This announcement describes an actionable job opening or funded technical/research role (not a generic career guide, hiring market commentary, or spam)."
        case .grants:
            return "This announcement describes an actionable research grant, funding opportunity announcement (FOA/RFA), or request for proposals (not general agency news or administrative notices)."
        case .custom:
            return "This announcement describes a real, actionable opportunity matching this channel's topic (not generic commentary, news roundups, or unrelated articles)."
        }
    }

    public var defaultAntiNoisePrompt: String {
        switch self {
        case .fellowships:
            return "This item announces an active, open fellowship application call (NOT past-winner congratulations, essay-writing tips, a listicle, or a webinar recap)."
        case .scholarships:
            return "This item announces an active, open scholarship award (NOT student-loan policy news, 'top 10' ranking listicles, or study-advice articles)."
        case .jobs:
            return "This item announces a specific open role or funded position (NOT career advice, layoffs/hiring commentary, or a generic job-market roundup)."
        case .grants:
            return "This item announces an open grant/FOA/RFP accepting proposals (NOT routine policy notices, past-awardee profiles, or event recaps)."
        case .custom:
            return "This item is a concrete, current opportunity or target update (NOT a generic listicle, promotional fluff, recap, or expired notice)."
        }
    }

    public var defaultTracks: [String: String] {
        switch self {
        case .fellowships:
            return [
                "predoctoral": "Graduate student, PhD, or predoctoral fellowship",
                "postdoctoral": "Postdoctoral fellowship or post-PhD research fellowship",
                "early_career": "Early-career faculty, transition award (e.g., K99/R00, K01, K08, K23), or junior group leader",
                "visiting_policy": "Visiting scholar, policy, journalism, industry, or non-academic fellowship",
                "other": "Advice article, general notice, or non-fellowship announcement"
            ]
        case .scholarships:
            return [
                "undergraduate": "Bachelor's, college, or undergraduate scholarship",
                "masters": "Master's or taught graduate scholarship",
                "phd": "PhD or doctoral scholarship",
                "exchange_summer": "Short-term exchange, summer school, or language program scholarship",
                "other": "Student loan news, general advice article, or non-scholarship item"
            ]
        case .jobs:
            return [
                "ai_ml": "AI, machine learning, data science, or LLM engineering role",
                "software": "Software engineering, backend, frontend, full-stack, or systems role",
                "research_science": "Research scientist, bioinformatician, or R&D role",
                "product_ops": "Product, design, developer relations, or operations role",
                "other": "Career advice post, webinar, or non-job announcement"
            ]
        case .grants:
            return [
                "r01_major": "Major independent research project grant (e.g., R01, standard NSF research award)",
                "exploratory": "Exploratory, pilot, seed, or small grant (e.g., R21, R03, EAGER)",
                "training_career": "Training, institutional capacity, or career development grant",
                "collaborative": "Multi-investigator, center, consortium, or international collaborative grant",
                "other": "Policy notice, webinar, or non-grant announcement"
            ]
        case .custom:
            return [
                "primary": "Direct, high-value actionable opportunity",
                "secondary": "Related or adjacent call",
                "other": "Advice article, general notice, or unrelated item"
            ]
        }
    }

    public var presets: [FeedPreset] {
        switch self {
        case .fellowships:
            return [
                FeedPreset(
                    title: "ProFellow",
                    url: "https://www.profellow.com/feed/"
                ),
                FeedPreset(
                    title: "Opportunity Desk — Fellowships",
                    url: "https://opportunitydesk.org/category/fellowships/feed/"
                ),
                FeedPreset(
                    title: "Opportunities For Africans — Fellowships",
                    url: "https://www.opportunitiesforafricans.com/category/fellowships/feed/"
                ),
                FeedPreset(
                    title: "EURAXESS Research & MSCA",
                    url: "https://euraxess.ec.europa.eu/job-feed"
                ),
                FeedPreset(
                    title: "NSF Upcoming Due Dates (Fellowships)",
                    url: "https://www.nsf.gov/rss/rss_www_funding-upcoming/rss.xml",
                    includeKeywords: "fellowship, postdoc, graduate research"
                ),
                FeedPreset(
                    title: "NIH Guide Funding Opportunities (F/K Awards)",
                    url: "https://grants.nih.gov/grants/guide/newsfeed/fundingopps.xml",
                    includeKeywords: "fellowship, F30, F31, F32, F99, K01, K08, K23, K99"
                ),
                FeedPreset(
                    title: "Google News: Postdoctoral Fellowships",
                    url: "https://news.google.com/rss/search?q=postdoctoral+fellowship+application+deadline&hl=en-US&gl=US&ceid=US:en"
                )
            ]
        case .scholarships:
            return [
                FeedPreset(
                    title: "Scholars4Dev",
                    url: "https://www.scholars4dev.com/feed/"
                ),
                FeedPreset(
                    title: "Opportunities For Africans — Scholarships",
                    url: "https://www.opportunitiesforafricans.com/category/scholarships/feed/"
                ),
                FeedPreset(
                    title: "IOScholarships",
                    url: "https://ioscholarships.com/feed/"
                ),
                FeedPreset(
                    title: "Opportunities Corners",
                    url: "https://opportunitiescorners.com/feed/"
                ),
                FeedPreset(
                    title: "ScholarshipOwl Blog",
                    url: "https://www.scholarshipowl.com/blog/feed"
                ),
                FeedPreset(
                    title: "Google News: Fully Funded Masters / PhD Scholarships",
                    url: "https://news.google.com/rss/search?q=fully+funded+masters+PhD+scholarship&hl=en-US&gl=US&ceid=US:en"
                ),
                FeedPreset(
                    title: "Google News: Chevening / Fulbright / DAAD",
                    url: "https://news.google.com/rss/search?q=Chevening+OR+Fulbright+OR+DAAD+scholarship+applications&hl=en-US&gl=US&ceid=US:en"
                )
            ]
        case .jobs:
            return [
                FeedPreset(
                    title: "Himalayas Remote Jobs",
                    url: "https://himalayas.app/jobs/rss"
                ),
                FeedPreset(
                    title: "We Work Remotely — Programming",
                    url: "https://weworkremotely.com/categories/remote-programming-jobs.rss"
                ),
                FeedPreset(
                    title: "We Work Remotely — DevOps & Sysadmin",
                    url: "https://weworkremotely.com/categories/remote-devops-sysadmin-jobs.rss"
                ),
                FeedPreset(
                    title: "Jobicy — Data Science & AI",
                    url: "https://jobicy.com/?feed=job_feed&job_categories=data-science"
                ),
                FeedPreset(
                    title: "Remotive — All Remote Jobs",
                    url: "https://remotive.com/remote-jobs/feed"
                )
            ]
        case .grants:
            return [
                FeedPreset(
                    title: "UKRI Funding Opportunities",
                    url: "https://www.ukri.org/opportunity/feed/"
                ),
                FeedPreset(
                    title: "NSF Funding Announcements",
                    url: "https://www.nsf.gov/rss/rss_www_funding_pgm_annc_inf.xml"
                ),
                FeedPreset(
                    title: "NSF Upcoming Due Dates",
                    url: "https://www.nsf.gov/rss/rss_www_funding-upcoming/rss.xml"
                )
            ]
        case .custom:
            return [
                FeedPreset(
                    title: "Hacker News Mentions (SiftBar)",
                    url: "https://hnrss.org/newest?q=SiftBar"
                ),
                FeedPreset(
                    title: "Google News Mentions (SiftBar)",
                    url: "https://news.google.com/rss/search?q=SiftBar+macOS&hl=en-US&gl=US&ceid=US:en"
                ),
                FeedPreset(
                    title: "Product Hunt (New Launches)",
                    url: "https://www.producthunt.com/feed",
                    includeKeywords: "SiftBar, menu bar, macOS, fellowship, scholarship, grant"
                ),
                FeedPreset(
                    title: "Lobsters (macOS)",
                    url: "https://lobste.rs/t/mac.rss",
                    includeKeywords: "SiftBar, menu bar, RSS, macOS"
                )
            ]
        }
    }
}

public enum SearchQuerySource: String, CaseIterable, Identifiable, Sendable {
    case googleNews = "Google News RSS"
    case hackerNews = "Hacker News (hnrss)"

    public var id: String { rawValue }

    /// Builds a valid HTTPS RSS search feed URL for a plain-text topic query.
    public func buildURL(query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        else { return nil }

        switch self {
        case .googleNews:
            return "https://news.google.com/rss/search?q=\(encoded)&hl=en-US&gl=US&ceid=US:en"
        case .hackerNews:
            return "https://hnrss.org/newest?q=\(encoded)"
        }
    }
}

public enum SearchCaseTemplate: String, CaseIterable, Identifiable, Sendable {
    case blank
    case fellowships
    case scholarships
    case jobs
    case grants
    case climateImpact
    case conferencesCFPs
    case brandMentions

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .blank: return "Blank Custom Search"
        case .fellowships: return "Fellowships"
        case .scholarships: return "Scholarships"
        case .jobs: return "Remote & AI Jobs"
        case .grants: return "Research Grants"
        case .climateImpact: return "Climate & Impact Funding"
        case .conferencesCFPs: return "Conferences & CFPs"
        case .brandMentions: return "Product & Brand Mentions"
        }
    }

    public var defaultChannelName: String {
        switch self {
        case .blank: return "Custom Search"
        case .fellowships: return "Fellowships"
        case .scholarships: return "Scholarships"
        case .jobs: return "Jobs"
        case .grants: return "Grants"
        case .climateImpact: return "Climate Funding"
        case .conferencesCFPs: return "CFPs"
        case .brandMentions: return "Mentions"
        }
    }

    public var kind: ChannelKind {
        switch self {
        case .fellowships: return .fellowships
        case .scholarships: return .scholarships
        case .jobs: return .jobs
        case .grants: return .grants
        case .blank, .climateImpact, .conferencesCFPs, .brandMentions: return .custom
        }
    }

    public var icon: String {
        switch self {
        case .blank: return "magnifyingglass"
        case .fellowships: return "rosette"
        case .scholarships: return "graduationcap"
        case .jobs: return "briefcase"
        case .grants: return "building.columns"
        case .climateImpact: return "leaf"
        case .conferencesCFPs: return "megaphone"
        case .brandMentions: return "sparkles"
        }
    }

    public var sievePrompt: String {
        switch self {
        case .climateImpact:
            return "This announcement describes an actionable climate tech grant, clean-energy accelerator, impact fellowship, or sustainability RFP (not general climate opinion news)."
        case .conferencesCFPs:
            return "This announcement describes an open Call for Papers (CFP), workshop submission, speaker invitation, or research symposium deadline."
        case .brandMentions:
            return "This post is a real discussion, launch mention, review, or user question about the tracked product or topic (not unrelated keyword spam)."
        default:
            return kind.defaultSievePrompt
        }
    }

    public var tracks: [String: String] {
        switch self {
        case .climateImpact:
            return [
                "non_dilutive_grant": "Non-dilutive climate or clean-energy research grant",
                "accelerator": "Climate startup accelerator or venture fellowship",
                "policy_fellowship": "Climate policy or environmental leadership fellowship",
                "other": "General climate news, opinion piece, or unrelated item"
            ]
        case .conferencesCFPs:
            return [
                "journal_special_issue": "Journal special issue or paper call",
                "conference_track": "Conference main track or symposium CFP",
                "workshop_poster": "Workshop, tutorial, or poster submission call",
                "other": "Event recap, travel blog, or non-CFP notice"
            ]
        case .brandMentions:
            return [
                "feature_feedback": "User question, bug report, or feature request",
                "launch_review": "Launch discussion, review, or recommendation",
                "competitor_news": "Related product or ecosystem news",
                "other": "Unrelated keyword match or spam"
            ]
        default:
            return kind.defaultTracks
        }
    }

    public var starterFeeds: [Feed] {
        switch self {
        case .climateImpact:
            return [
                Feed(
                    title: "Google News — Climate Tech Grants",
                    url: SearchQuerySource.googleNews.buildURL(query: "climate tech grant OR clean energy fellowship application")!
                )
            ]
        case .conferencesCFPs:
            return [
                Feed(
                    title: "Google News — Call for Papers",
                    url: SearchQuerySource.googleNews.buildURL(query: "\"call for papers\" AI OR bioinformatics OR sustainability 2026")!
                )
            ]
        case .brandMentions:
            return ChannelKind.custom.presets.map {
                Feed(
                    title: $0.title,
                    url: $0.url,
                    includeKeywords: $0.includeKeywords,
                    excludeKeywords: $0.excludeKeywords
                )
            }
        default:
            return []
        }
    }
}

public struct SieveChannel: Codable, Identifiable, Equatable, Sendable {
    public static let curatedIcons: [String] = [
        "rosette",
        "graduationcap",
        "briefcase",
        "building.columns",
        "magnifyingglass",
        "sparkles",
        "globe",
        "cpu",
        "leaf",
        "heart.text.square",
        "megaphone",
        "tray.full"
    ]

    public var id: UUID
    public var name: String
    public var icon: String
    public var kind: ChannelKind
    public var isEnabled: Bool
    public var feeds: [Feed]
    public var mode: SieveMode
    public var sievePrompt: String
    public var tracks: [String: String]
    public var targetTrack: String
    public var selectionCriteria: String
    public var includeKeywords: String
    public var excludeKeywords: String
    public var minProbabilityOverride: Double?
    public var autoFilterNoise: Bool
    public var deduplicateAcrossFeeds: Bool
    public var antiNoisePrompt: String

    public init(
        id: UUID = UUID(),
        name: String,
        icon: String? = nil,
        kind: ChannelKind = .custom,
        isEnabled: Bool = true,
        feeds: [Feed] = [],
        mode: SieveMode = .balanced,
        sievePrompt: String? = nil,
        tracks: [String: String]? = nil,
        targetTrack: String = "any",
        selectionCriteria: String = "",
        includeKeywords: String = "",
        excludeKeywords: String = "",
        minProbabilityOverride: Double? = nil,
        autoFilterNoise: Bool = true,
        deduplicateAcrossFeeds: Bool = true,
        antiNoisePrompt: String? = nil
    ) {
        self.id = id
        self.name = name
        self.icon = icon ?? kind.defaultIcon
        self.kind = kind
        self.isEnabled = isEnabled
        self.feeds = feeds
        self.mode = mode
        self.sievePrompt = sievePrompt ?? kind.defaultSievePrompt
        self.tracks = tracks ?? kind.defaultTracks
        self.targetTrack = targetTrack
        self.selectionCriteria = selectionCriteria
        self.includeKeywords = includeKeywords
        self.excludeKeywords = excludeKeywords
        self.minProbabilityOverride = minProbabilityOverride
        self.autoFilterNoise = autoFilterNoise
        self.deduplicateAcrossFeeds = deduplicateAcrossFeeds
        self.antiNoisePrompt = antiNoisePrompt ?? kind.defaultAntiNoisePrompt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, icon, kind, isEnabled, feeds, mode, sievePrompt, tracks, targetTrack, selectionCriteria
        case includeKeywords, excludeKeywords, minProbabilityOverride
        case autoFilterNoise, deduplicateAcrossFeeds, antiNoisePrompt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedKind = try container.decodeIfPresent(ChannelKind.self, forKey: .kind) ?? .custom
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = decodedKind
        icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? decodedKind.defaultIcon
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        feeds = try container.decodeIfPresent([Feed].self, forKey: .feeds) ?? []
        mode = try container.decodeIfPresent(SieveMode.self, forKey: .mode) ?? .balanced
        sievePrompt = try container.decodeIfPresent(String.self, forKey: .sievePrompt) ?? decodedKind.defaultSievePrompt
        tracks = try container.decodeIfPresent([String: String].self, forKey: .tracks) ?? decodedKind.defaultTracks
        targetTrack = try container.decodeIfPresent(String.self, forKey: .targetTrack) ?? "any"
        selectionCriteria = try container.decodeIfPresent(String.self, forKey: .selectionCriteria) ?? ""
        includeKeywords = try container.decodeIfPresent(String.self, forKey: .includeKeywords) ?? ""
        excludeKeywords = try container.decodeIfPresent(String.self, forKey: .excludeKeywords) ?? ""
        minProbabilityOverride = try container.decodeIfPresent(Double.self, forKey: .minProbabilityOverride)
        autoFilterNoise = try container.decodeIfPresent(Bool.self, forKey: .autoFilterNoise) ?? true
        deduplicateAcrossFeeds = try container.decodeIfPresent(Bool.self, forKey: .deduplicateAcrossFeeds) ?? true
        antiNoisePrompt = try container.decodeIfPresent(String.self, forKey: .antiNoisePrompt) ?? decodedKind.defaultAntiNoisePrompt
    }

    public var orderedTrackKeys: [String] {
        tracks.keys.filter { $0 != "other" }.sorted()
    }

    public func matches(title itemTitle: String, summary: String) -> Bool {
        KeywordFilter.matches(
            title: itemTitle,
            summary: summary,
            includeKeywords: includeKeywords,
            excludeKeywords: excludeKeywords
        )
    }
}

public struct SieveChannelExport: Codable, Equatable, Sendable {
    public struct FeedExport: Codable, Equatable, Sendable {
        public var title: String
        public var url: String
        public var isEnabled: Bool
        public var includeKeywords: String
        public var excludeKeywords: String

        public init(feed: Feed) {
            self.title = feed.title
            self.url = feed.url
            self.isEnabled = feed.isEnabled
            self.includeKeywords = feed.includeKeywords
            self.excludeKeywords = feed.excludeKeywords
        }
    }

    public var name: String
    public var icon: String
    public var kind: ChannelKind
    public var mode: SieveMode
    public var sievePrompt: String
    public var tracks: [String: String]
    public var targetTrack: String
    public var selectionCriteria: String
    public var includeKeywords: String
    public var excludeKeywords: String
    public var minProbabilityOverride: Double?
    public var autoFilterNoise: Bool?
    public var deduplicateAcrossFeeds: Bool?
    public var antiNoisePrompt: String?
    public var feeds: [FeedExport]

    public init(channel: SieveChannel) {
        self.name = channel.name
        self.icon = channel.icon
        self.kind = channel.kind
        self.mode = channel.mode
        self.sievePrompt = channel.sievePrompt
        self.tracks = channel.tracks
        self.targetTrack = channel.targetTrack
        self.selectionCriteria = channel.selectionCriteria
        self.includeKeywords = channel.includeKeywords
        self.excludeKeywords = channel.excludeKeywords
        self.minProbabilityOverride = channel.minProbabilityOverride
        self.autoFilterNoise = channel.autoFilterNoise
        self.deduplicateAcrossFeeds = channel.deduplicateAcrossFeeds
        self.antiNoisePrompt = channel.antiNoisePrompt
        self.feeds = channel.feeds.map(FeedExport.init)
    }
}

public struct FeedItem: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var link: String
    public var summary: String
    public var pubDate: Date?
    public var feedTitle: String
    public var feedId: UUID
    public var channelId: UUID
    public var channelName: String
    public var channelIcon: String

    public init(
        id: String,
        title: String,
        link: String,
        summary: String,
        pubDate: Date?,
        feedTitle: String,
        feedId: UUID,
        channelId: UUID,
        channelName: String,
        channelIcon: String
    ) {
        self.id = id
        self.title = title
        self.link = link
        self.summary = summary
        self.pubDate = pubDate
        self.feedTitle = feedTitle
        self.feedId = feedId
        self.channelId = channelId
        self.channelName = channelName
        self.channelIcon = channelIcon
    }

    public static func == (lhs: FeedItem, rhs: FeedItem) -> Bool {
        lhs.id == rhs.id
    }
}

public struct FeedStatus: Equatable, Sendable {
    public var lastError: String?
    public var lastItemCount: Int
    public var lastChecked: Date

    public init(lastError: String? = nil, lastItemCount: Int = 0, lastChecked: Date = Date()) {
        self.lastError = lastError
        self.lastItemCount = lastItemCount
        self.lastChecked = lastChecked
    }
}

/// Validates that a URL string uses http or https and has a non-empty host.
public func validatedHTTPURL(_ urlString: String) -> URL? {
    let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: trimmed),
          let scheme = url.scheme?.lowercased(),
          (scheme == "https" || scheme == "http"),
          let host = url.host,
          !host.isEmpty
    else { return nil }
    return url
}

/// Only opens URLs with http or https schemes. Rejects file://, applescript://, javascript:, etc.
public func openFeedURL(_ urlString: String) {
    guard let url = validatedHTTPURL(urlString) else { return }
    NSWorkspace.shared.open(url)
}

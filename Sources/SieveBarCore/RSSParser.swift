import Foundation

// @unchecked Sendable is safe here: RSSParser instances are created fresh per-fetch
// and never shared across concurrent tasks.
public final class RSSParser: NSObject, XMLParserDelegate, @unchecked Sendable {

    public struct ParsedFeed: Sendable {
        public var title: String = ""
        public var items: [ParsedItem] = []

        public init(title: String = "", items: [ParsedItem] = []) {
            self.title = title
            self.items = items
        }
    }

    public struct ParsedItem: Sendable {
        public var title: String = ""
        public var link: String = ""
        public var description: String = ""
        public var guid: String = ""
        public var pubDate: String = ""

        public init(
            title: String = "",
            link: String = "",
            description: String = "",
            guid: String = "",
            pubDate: String = ""
        ) {
            self.title = title
            self.link = link
            self.description = description
            self.guid = guid
            self.pubDate = pubDate
        }
    }

    private var result = ParsedFeed()
    private var currentItem: ParsedItem?
    private var currentText = ""
    private var feedTitleSet = false

    public override init() {
        super.init()
    }

    public func parse(data: Data) -> ParsedFeed {
        result = ParsedFeed()
        currentItem = nil
        currentText = ""
        feedTitleSet = false

        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = self
        parser.parse()
        return result
    }

    // MARK: - XMLParserDelegate

    public func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        currentText = ""

        if elementName == "item" || elementName == "entry" {
            currentItem = ParsedItem()
        }

        // Atom feeds use <link href="..."/> with no text content
        if elementName == "link", currentItem != nil, let href = attributes["href"] {
            let rel = attributes["rel"] ?? "alternate"
            if rel == "alternate" || (currentItem?.link.isEmpty ?? true) {
                currentItem?.link = href.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    public func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let text = String(data: CDATABlock, encoding: .utf8) {
            currentText += text
        }
    }

    public func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?
    ) {
        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        if currentItem != nil {
            switch elementName {
            case "title":
                currentItem?.title = HTMLEntityDecoder.decode(text)
            case "link":
                if currentItem?.link.isEmpty ?? true {
                    currentItem?.link = text
                }
            case "description", "summary", "content:encoded", "content":
                if currentItem?.description.isEmpty ?? true {
                    currentItem?.description = HTMLEntityDecoder.decode(stripHTML(text))
                }
            case "guid", "id":
                currentItem?.guid = text
            case "pubDate", "published", "dc:date", "updated":
                if currentItem?.pubDate.isEmpty ?? true {
                    currentItem?.pubDate = text
                }
            case "item", "entry":
                if let item = currentItem {
                    result.items.append(item)
                }
                currentItem = nil
            default:
                break
            }
        } else if elementName == "title" && !feedTitleSet && !text.isEmpty {
            result.title = HTMLEntityDecoder.decode(text)
            feedTitleSet = true
        }

        currentText = ""
    }

    // MARK: - Helpers

    private func stripHTML(_ input: String) -> String {
        guard input.contains("<") else { return input }
        var stripped = ""
        var inTag = false
        for char in input {
            if char == "<" { inTag = true }
            else if char == ">" { inTag = false }
            else if !inTag { stripped.append(char) }
        }
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - HTML entity decoding

public enum HTMLEntityDecoder {
    private static let namedEntities: [String: String] = [
        "amp": "&",
        "lt": "<",
        "gt": ">",
        "quot": "\"",
        "apos": "'",
        "nbsp": " ",
        "ndash": "–",
        "mdash": "—",
        "lsquo": "‘",
        "rsquo": "’",
        "ldquo": "“",
        "rdquo": "”",
        "hellip": "…",
        "bull": "•",
        "copy": "©",
        "reg": "®",
        "trade": "™",
        "euro": "€",
        "pound": "£"
    ]

    public static func decode(_ input: String) -> String {
        guard input.contains("&") else { return input }
        var output = ""
        output.reserveCapacity(input.count)
        var index = input.startIndex

        while index < input.endIndex {
            let ch = input[index]
            if ch == "&", let semi = input[index...].firstIndex(of: ";") {
                let entityStart = input.index(after: index)
                let entityBody = String(input[entityStart..<semi])
                if entityBody.count <= 12, let decoded = decodeEntity(entityBody) {
                    output.append(decoded)
                    index = input.index(after: semi)
                    continue
                }
            }
            output.append(ch)
            index = input.index(after: index)
        }

        return output
    }

    private static func decodeEntity(_ body: String) -> String? {
        if body.hasPrefix("#x") || body.hasPrefix("#X") {
            let hex = String(body.dropFirst(2))
            if let code = UInt32(hex, radix: 16), let scalar = UnicodeScalar(code) {
                return String(scalar)
            }
            return nil
        }
        if body.hasPrefix("#") {
            let dec = String(body.dropFirst(1))
            if let code = UInt32(dec, radix: 10), let scalar = UnicodeScalar(code) {
                return String(scalar)
            }
            return nil
        }
        return namedEntities[body]
    }
}

// MARK: - Date parsing

public struct RSSDateParser {
    private let formatter = DateFormatter()
    private let isoFormatter = ISO8601DateFormatter()
    private let isoFractionalFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    public init() {}

    public func parse(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let date = isoFractionalFormatter.date(from: trimmed) ?? isoFormatter.date(from: trimmed) {
            return date
        }

        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yy HH:mm:ss Z",
            "EEE, d MMM yy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "dd MMM yyyy HH:mm:ss Z",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd HH:mm:ss Z",
            "yyyy-MM-dd"
        ]
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }
}

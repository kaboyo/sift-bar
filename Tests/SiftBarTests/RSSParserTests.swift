import Foundation
import Testing
@testable import SiftBarCore

@Suite("SiftBar RSS & Filter Tests")
struct RSSParserTests {

    @Test("Parses RSS 2.0 with CDATA and HTML entities")
    func parsesRSS20WithCDATAAndHTMLEntities() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>ProFellow &amp; Grants</title>
            <item>
              <title><![CDATA[Postdoctoral Fellowship &#8217;26 &amp; Research Award]]></title>
              <link>https://example.org/fellowships/1</link>
              <guid>guid-1</guid>
              <pubDate>Tue, 24 Nov 2026 18:04:05 +0000</pubDate>
              <description><![CDATA[<p>Fully funded &ldquo;postdoc&rdquo; opportunity.</p>]]></description>
            </item>
          </channel>
        </rss>
        """

        let parsed = RSSParser().parse(data: Data(xml.utf8))
        #expect(parsed.title == "ProFellow & Grants")
        #expect(parsed.items.count == 1)
        #expect(parsed.items[0].title == "Postdoctoral Fellowship ’26 & Research Award")
        #expect(parsed.items[0].link == "https://example.org/fellowships/1")
        #expect(parsed.items[0].description == "Fully funded “postdoc” opportunity.")
    }

    @Test("Parses Atom entry with href link")
    func parsesAtomEntryWithHrefLink() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Research Fellowships</title>
          <entry>
            <title>MSCA Postdoctoral Fellowship Call</title>
            <link rel="alternate" href="https://example.eu/msca"/>
            <id>tag:example.eu,2026:msca</id>
            <published>2026-11-20T12:30:00Z</published>
            <summary>European research fellowship.</summary>
          </entry>
        </feed>
        """

        let parsed = RSSParser().parse(data: Data(xml.utf8))
        #expect(parsed.title == "Research Fellowships")
        #expect(parsed.items.count == 1)
        #expect(parsed.items[0].link == "https://example.eu/msca")
        #expect(parsed.items[0].guid == "tag:example.eu,2026:msca")
    }

    @Test("Parses EURAXESS 2-digit year and ISO-8601 dates")
    func dateParserHandlesEURAXESSTwoDigitYearAndISO8601() {
        let parser = RSSDateParser()

        #expect(parser.parse("Tue, 10 Nov 26 14:37:04 +0100") != nil)
        #expect(parser.parse("Tue, 24 Nov 2026 18:04:05 +0000") != nil)
        #expect(parser.parse("Wed, 5 Nov 2026 09:00:00 +0000") != nil)
        #expect(parser.parse("2026-11-24T18:04:05Z") != nil)
        #expect(parser.parse("2026-11-24T18:04:05.123+01:00") != nil)
        #expect(parser.parse("2026-11-24") != nil)
        #expect(parser.parse("") == nil)
    }

    @Test("Matches include/exclude keywords and rejects unsafe URLs")
    func feedKeywordMatchingAndURLSafety() {
        let feed = Feed(
            title: "NSF",
            url: "https://www.nsf.gov/rss.xml",
            includeKeywords: "fellowship, postdoc",
            excludeKeywords: "webinar, cancelled"
        )

        #expect(feed.matches(title: "NSF Postdoctoral Fellowship", summary: "Apply now"))
        #expect(!feed.matches(title: "NSF Equipment Grant", summary: "Lab tools"))
        #expect(!feed.matches(title: "Fellowship Informational Webinar", summary: "Zoom link"))

        #expect(validatedHTTPURL("https://example.org/feed.xml") != nil)
        #expect(validatedHTTPURL("http://127.0.0.1:8787/v1/systemone") != nil)
        #expect(validatedHTTPURL("file:///etc/passwd") == nil)
        #expect(validatedHTTPURL("javascript:alert(1)") == nil)
        #expect(validatedHTTPURL("applescript://com.apple.scripteditor") == nil)
        #expect(validatedHTTPURL("not a url") == nil)
    }

    @Test("Does not resolve external XML entities (XXE safety)")
    func parserDisablesExternalEntities() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE rss [
          <!ENTITY xxe SYSTEM "file:///etc/passwd">
        ]>
        <rss version="2.0">
          <channel>
            <title>Test Feed</title>
            <item>
              <title>&xxe;Safe Title</title>
              <link>https://example.org/item</link>
            </item>
          </channel>
        </rss>
        """

        let parsed = RSSParser().parse(data: Data(xml.utf8))
        #expect(!parsed.items.contains(where: { $0.title.contains("root:") }))
    }

    @Test("All channel presets (including custom mention presets) use valid HTTP(S) URLs")
    func channelPresetsUseValidHTTPURLs() {
        #expect(!ChannelKind.custom.presets.isEmpty)
        for kind in ChannelKind.allCases {
            for preset in kind.presets {
                #expect(validatedHTTPURL(preset.url) != nil)
            }
        }
    }

    @Test("SearchQuerySource builds valid RSS URLs and SieveChannel matches channel keywords")
    func searchQuerySourceAndChannelKeywordFilter() {
        #expect(SearchQuerySource.googleNews.buildURL(query: "   ") == nil)

        let gNews = SearchQuerySource.googleNews.buildURL(query: "climate tech grant")
        #expect(gNews != nil)
        #expect(validatedHTTPURL(gNews ?? "") != nil)
        #expect(gNews?.contains("news.google.com/rss/search") == true)

        let hn = SearchQuerySource.hackerNews.buildURL(query: "SiftBar")
        #expect(hn != nil)
        #expect(validatedHTTPURL(hn ?? "") != nil)
        #expect(hn?.contains("hnrss.org/newest") == true)

        let channel = SieveChannel(
            name: "Genomics",
            includeKeywords: "genomics, bioinformatics",
            excludeKeywords: "webinar"
        )
        #expect(channel.matches(title: "Postdoc in Genomics", summary: "Apply now"))
        #expect(!channel.matches(title: "Marketing Internship", summary: "Social media"))
        #expect(!channel.matches(title: "Bioinformatics Webinar", summary: "Zoom"))
    }

    @Test("KeywordFilter.matchesSearchQuery supports multi-word, quoted, and -excluded terms")
    func smartSearchQueryMatching() {
        let fields = ["MSCA Postdoctoral Fellowship", "EURAXESS", "Fully funded Europe research"]

        #expect(KeywordFilter.matchesSearchQuery("postdoc europe", in: fields))
        #expect(KeywordFilter.matchesSearchQuery("\"postdoctoral fellowship\" europe", in: fields))
        #expect(!KeywordFilter.matchesSearchQuery("postdoc -europe", in: fields))
        #expect(!KeywordFilter.matchesSearchQuery("postdoc asia", in: fields))
        #expect(KeywordFilter.positiveSearchTopic(from: "climate grant -webinar") == "climate grant")
    }
}

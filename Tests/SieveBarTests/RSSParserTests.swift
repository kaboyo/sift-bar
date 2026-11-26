import Foundation
import Testing
@testable import SieveBarCore

@Suite("SieveBar RSS, Date & Filter Tests")
struct RSSParserTests {

    @Test("Parses RSS 2.0 with CDATA, HTML stripping, and HTML entities")
    func parsesRSS20WithCDATAAndEntities() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>ProFellow &amp; Grants</title>
            <item>
              <title><![CDATA[Postdoctoral Fellowship &#8217;26 &amp; &#x2014; Research Award]]></title>
              <link>https://example.org/fellowships/1</link>
              <guid>guid-1</guid>
              <pubDate>Tue, 24 Nov 2026 18:04:05 +0000</pubDate>
              <description><![CDATA[<p>Fully funded &ldquo;postdoc&rdquo; &ndash; apply now.</p>]]></description>
            </item>
          </channel>
        </rss>
        """

        let parsed = RSSParser().parse(data: Data(xml.utf8))
        #expect(parsed.title == "ProFellow & Grants")
        #expect(parsed.items.count == 1)
        #expect(parsed.items[0].title == "Postdoctoral Fellowship ’26 & — Research Award")
        #expect(parsed.items[0].link == "https://example.org/fellowships/1")
        #expect(parsed.items[0].guid == "guid-1")
        #expect(parsed.items[0].description == "Fully funded “postdoc” – apply now.")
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
        #expect(parsed.items[0].description == "European research fellowship.")
    }

    @Test("Parses EURAXESS 2-digit year, RFC 822, and ISO-8601 dates")
    func dateParserHandlesSupportedFormats() {
        let parser = RSSDateParser()

        #expect(parser.parse("Tue, 10 Nov 26 14:37:04 +0100") != nil)
        #expect(parser.parse("Tue, 24 Nov 2026 18:04:05 +0000") != nil)
        #expect(parser.parse("Wed, 5 Nov 2026 09:00:00 +0000") != nil)
        #expect(parser.parse("2026-11-24T18:04:05Z") != nil)
        #expect(parser.parse("2026-11-24T18:04:05.123+01:00") != nil)
        #expect(parser.parse("2026-11-24") != nil)
        #expect(parser.parse("") == nil)
        #expect(parser.parse("not a date") == nil)
    }

    @Test("Matches include/exclude keywords and validates HTTP(S) URLs")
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
        #expect(validatedHTTPURL("applescript://run") == nil)
        #expect(validatedHTTPURL("not a url") == nil)
    }

    @Test("Disables external XML entity resolution (XXE protection)")
    func disablesExternalXMLEntityResolution() {
        let xxeXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE rss [
          <!ENTITY secret SYSTEM "file:///etc/passwd">
        ]>
        <rss version="2.0">
          <channel>
            <title>Test Feed</title>
            <item>
              <title>&secret;</title>
              <link>https://example.org/1</link>
              <description>&secret;</description>
            </item>
          </channel>
        </rss>
        """

        let parsed = RSSParser().parse(data: Data(xxeXML.utf8))
        for item in parsed.items {
            #expect(!item.title.contains("root:"))
            #expect(!item.description.contains("root:"))
        }
    }
}

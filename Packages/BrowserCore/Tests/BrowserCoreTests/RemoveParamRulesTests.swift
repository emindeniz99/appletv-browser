import Foundation
import Testing

@testable import BrowserCore

/// The lists' `$removeparam` rules for the address of a page. A rule that is read wrong breaks a page the user
/// asked for, so a rule either means what uBlock Origin and AdGuard document or is not used at all.
@Suite struct RemoveParamRulesTests {
    private func clean(_ address: String, _ rules: String...) throws -> String {
        RemoveParamRules(lines: rules).cleaned(try #require(URL(string: address))).absoluteString
    }

    private func refusal(_ line: String) -> RemoveParamRule.Refusal? {
        do {
            _ = try RemoveParamRule(line)
            return nil
        } catch {
            return error
        }
    }

    // MARK: What goes

    @Test("A named parameter goes; the others keep their text, their order and the fragment")
    func names() throws {
        #expect(
            try clean("https://shop.example/a?q=a%20b+c&ysclid=1&&flag&id=5#ysclid=2", "$removeparam=ysclid")
                == "https://shop.example/a?q=a%20b+c&&flag&id=5#ysclid=2")
        #expect(try clean("https://shop.example/a?ysclid=1", "$removeparam=ysclid") == "https://shop.example/a")
        #expect(
            try clean("https://shop.example/a?YSCLID=1", "$removeparam=ysclid") == "https://shop.example/a?YSCLID=1")
        #expect(try clean("https://shop.example/a?include%5BAD%5D=1&b", "$removeparam=include[AD]").hasSuffix("/a?b"))
        #expect(try clean("https://shop.example/a?x=1&b=2", "$queryprune=x") == "https://shop.example/a?b=2")
    }

    @Test("Nothing to remove gives the same address back, byte for byte")
    func untouched() throws {
        let address = "https://shop.example/a?q=%c3%a7ay&x=[1]&&y"
        #expect(try clean(address, "$removeparam=ysclid", "||other.example^$removeparam") == address)
        #expect(try clean("ftp://shop.example/a?x=1", "$removeparam") == "ftp://shop.example/a?x=1")
    }

    @Test("A regular expression is tried on name=value, with the value decoded")
    func regularExpressions() throws {
        #expect(
            try clean("https://shop.example/?utm_a=1&b=2&my_utm_c=3", "$removeparam=/^utm_/")
                == "https://shop.example/?b=2&my_utm_c=3")
        #expect(try clean("https://shop.example/?a=x%20y&b=1", "$removeparam=/=x y$/") == "https://shop.example/?b=1")
        #expect(try clean("https://shop.example/?UTM_a=1&b", "$removeparam=/^utm_/i") == "https://shop.example/?b")
        #expect(try clean("https://shop.example/?aa=1&aaaa=1", #"$removeparam=/^a{1\,2}=/"#).hasSuffix("/?aaaa=1"))
        // A `$` inside the value is not where the options start.
        #expect(
            try clean(
                "https://v.example/m?formats=a&x=1", #"||v.example/m$doc,removeparam=/^((?!formats|profile).)*$/"#)
                == "https://v.example/m?formats=a")
    }

    @Test("No value removes every parameter; ~ removes all but the named")
    func allAndInverted() throws {
        #expect(
            try clean("https://shop.example/a?x=1&y=2#z", "||shop.example^$removeparam") == "https://shop.example/a#z")
        #expect(try clean("https://shop.example/a?x=1&y=2", "$removeparam=~x") == "https://shop.example/a?x=1")
        #expect(try clean("https://shop.example/a?x=1&y=2", "$removeparam=~/^y/") == "https://shop.example/a?y=2")
    }

    // MARK: Where

    @Test(
        "The rule applies to the addresses its pattern names",
        arguments: [
            ("||shop.example^", true), ("||example^", true), ("||hop.example^", false), ("||shop.example/a", true),
            ("||shop.example/A", true), ("||shop.example/b", false), ("|https://www.", true), ("|www.", false),
            ("/b?x=*y=", true), ("/b?*=1|", false), ("y=2|", true), ("*/a/*^y^", true), ("||www.shop.*/a/", true),
            ("||evil.example/", false), ("a/b", true), ("", true), ("*", true), ("y=2^", true), ("y=2^^", true),
        ])
    func patterns(_ pattern: String, applies: Bool) throws {
        let address = "https://www.shop.example/a/b?x=1&u=//evil.example/&y=2"
        #expect(
            try clean(address, "\(pattern)$removeparam=u")
                == (applies ? "https://www.shop.example/a/b?x=1&y=2" : address))
    }

    @Test("A user name in the address does not pass for the host")
    func userInfo() throws {
        let address = "https://shop.example@other.example/?x=1"
        #expect(try clean(address, "||shop.example^$removeparam=x") == address)
        #expect(try clean(address, "||other.example^$removeparam=x") != address)
    }

    @Test("domain=, from= and to= all name the page being opened, below it too, with ~ and name.*")
    func sites() throws {
        let page = "https://www.shop.example/?s=1"
        #expect(try clean(page, "$removeparam=s,domain=a.example|shop.example") != page)
        #expect(try clean(page, "$removeparam=s,from=a.example") == page)
        #expect(try clean(page, "$removeparam=s,to=~shop.example") == page)
        #expect(try clean(page, "$removeparam=s,to=shop.example|~www.shop.example") == page)
        #expect(
            try clean("https://www.amazon.co.uk/dp/1?s=1", "$removeparam=s,to=amazon.*")
                == "https://www.amazon.co.uk/dp/1")
        #expect(try clean("https://amazon.evil.example/?s=1", "$removeparam=s,to=amazon.*").hasSuffix("?s=1"))
        #expect(try clean("https://notamazon.com/?s=1", "$removeparam=s,to=amazon.*").hasSuffix("?s=1"))
    }

    // MARK: Exceptions

    @Test("An exception with no value keeps every parameter; one with a value cancels only that rule")
    func exceptions() throws {
        let address = "https://shop.example/book/?s=1&t=2"
        #expect(try clean(address, "$removeparam=s", "$removeparam=t", "@@||shop.example/*/$removeparam") == address)
        #expect(
            try clean(address, "$removeparam=s", "$removeparam=t", "@@||shop.example^$doc,removeparam=t")
                == "https://shop.example/book/?t=2")
        #expect(try clean(address, "$removeparam=s", "@@||other.example^$removeparam") != address)
        #expect(try clean(address, "$removeparam=/^s/", "@@||shop.example^$removeparam=/^s/") == address)
    }

    @Test("$badfilter cancels the same rule, whatever the order of the options")
    func badfilter() throws {
        let address = "https://shop.example/?s=1"
        #expect(
            try clean(address, "||shop.example^$doc,removeparam=s", "||shop.example^$removeparam=s,badfilter,doc")
                == address)
        #expect(try clean(address, "||shop.example^$removeparam=s", "$removeparam=s,badfilter") != address)
        #expect(RemoveParamRules(lines: ["$removeparam=s", "$removeparam=s", "@@$removeparam=t"]).count == 1)
    }

    // MARK: Refused

    @Test(
        "A rule for the requests a page makes is not one for pages",
        arguments: [
            "||cdn.example^$xhr,removeparam=ad", "||cdn.example^$script,removeparam", "$3p,removeparam=x",
            "$third-party,removeparam=x", "$~1p,removeparam=x", "@@||shop.example^$xhr,removeparam=s",
        ])
    func notForPages(_ line: String) {
        #expect(refusal(line) == .notForPages)
    }

    @Test(
        "An option we cannot honour refuses the whole rule",
        arguments: [
            "$removeparam=x,denyallow=a.example", "$removeparam=x,method=post", "$removeparam=x,important",
            "$~script,removeparam=x", "$~doc,removeparam=x", "$~document,removeparam=x", "$removeparam=x,domain=/shop/",
            "$removeparam=/(/",
            "/^https:.*x/$removeparam=x", "$removeparam=x,unknown", "$removeparam=~", "$removeparam=x,to=",
            "$~removeparam=x",
        ])
    func unsupported(_ line: String) {
        guard case .unsupported = refusal(line) else {
            Issue.record("\(line) gave \(String(describing: refusal(line)))")
            return
        }
    }

    @Test(
        "Other lines are left to the converter",
        arguments: [
            "||shop.example^", "||shop.example/removeparam=x", "shop.example##.removeparam", "! $removeparam=x",
            "shop.example##+js(set, removeparam, 1)", "||shop.example^$csp=removeparam", "",
        ])
    func otherLines(_ line: String) {
        #expect(!RemoveParamRules.isRule(line))
        #expect(refusal(line) == .notRemoveParam)
    }

    // MARK: Limits

    /// A list is a download anybody may have written: one short pattern must not stop the app.
    @Test("A regular expression that would never end is stopped, keeps the parameter, and is not tried again")
    func hostileRegularExpressions() throws {
        let page = "https://shop.example/?q=\(String(repeating: "a", count: 60))!&s=1"
        for pattern in ["(a+)+$", "(a|a)*$", "a*a*a*a*a*a*a*b", #"(a*)*\1b"#] {
            for value in ["/\(pattern)/", "~/\(pattern)/"] {
                let rules = RemoveParamRules(lines: ["$removeparam=\(value)", "$removeparam=s"])
                let start = BoundedRegex.threadTime()
                let cleaned = rules.cleaned(try #require(URL(string: page))).absoluteString
                #expect(BoundedRegex.threadTime() - start < .milliseconds(200))
                #expect(cleaned.contains("q=aaa"), "\(value)")
                if pattern != "a*a*a*a*a*a*a*b" { #expect(rules.stopped == [value]) }
                let again = BoundedRegex.threadTime()
                _ = rules.cleaned(try #require(URL(string: page)))
                #expect(BoundedRegex.threadTime() - again < .milliseconds(100))
            }
        }
    }

    @Test("Many slow rules together are held to one limit, and the address then loads as it is")
    func manySlowRules() throws {
        let page = "https://shop.example/?q=\(String(repeating: "a", count: 60))!&s=1"
        let slow = (0..<200).map { "$removeparam=/(a+)+\($0)$/" }
        let start = BoundedRegex.threadTime()
        #expect(
            RemoveParamRules(lines: slow + ["$removeparam=s"]).cleaned(try #require(URL(string: page))).absoluteString
                == page)
        #expect(BoundedRegex.threadTime() - start < .milliseconds(500))
    }

    @Test("Cleaning a cleaned address changes nothing, so no load can go round")
    func settles() throws {
        let rules = RemoveParamRules(lines: [
            "$removeparam=a", "||shop.example/?b=$removeparam=b", "$removeparam=/^c/",
            "||shop.example/*d=$removeparam=~e",
        ])
        var url = try #require(URL(string: "https://shop.example/?a=1&b=2&cc=3&d=4&e=5"))
        for _ in 0..<5 { url = rules.cleaned(url) }
        #expect(rules.cleaned(url) == url)
    }

    // MARK: A page that clicks by itself

    @Test("A page that clicks itself back to the parameter gets it the second time")
    func clickLoop() throws {
        let page = try #require(URL(string: "https://shop.example/a"))
        let other = try #require(URL(string: "https://shop.example/b"))
        let now = Date(timeIntervalSince1970: 1000)
        var clicks = CleanedClicks()
        #expect(clicks.mayClean(to: page, at: now))
        #expect(!clicks.mayClean(to: page, at: now + 1))
        // Two pages that send the tab to each other end too.
        #expect(clicks.mayClean(to: other, at: now + 2))
        #expect(!clicks.mayClean(to: page, at: now + 3))
        #expect(!clicks.mayClean(to: other, at: now + 4))
        // The user opens the link again later.
        #expect(clicks.mayClean(to: page, at: now + 60))
    }
}

import BrowserCore
import Foundation
import Testing

/// Search engines and keywords (docs/engine.md, Search engines and keywords). A keyword decides
/// where typed words go, so these pin down when the first word is one and when it is a site or a
/// search; an engine's address decides where every search of it is sent, so the ones that could
/// send words somewhere unexpected (another scheme, a user name, the words as the host) are
/// refused; and the list lives in the profile's defaults, so it must stay inside its share.
@Suite struct SearchEnginesTests {
    private func engines(adding presets: [SearchEngines.Preset] = SearchEngines.presets) -> SearchEngines {
        var engines = SearchEngines()
        for preset in presets {
            _ = engines.add(name: preset.name, template: preset.template, keyword: preset.keyword)
        }
        return engines
    }

    private func opened(_ input: String, _ engines: SearchEngines) -> String {
        URLResolver.resolve(input, engines: engines).url.absoluteString
    }

    @Test("The built-in engines keep their stored names: they are the Search Engine setting's values")
    func rawValuesStay() {
        #expect(
            SearchEngine.allCases.map(\.rawValue) == [
                "google", "duckDuckGo", "bing", "brave", "ecosia", "yahoo", "startpage",
            ])
        #expect(
            SearchEngines(defaultID: "bing", stored: nil).defaultEngine.searchURL(for: "a")
                == SearchEngine.bing.searchURL(for: "a"))
    }

    @Test("`yt cats` searches YouTube for cats; the words keep their case and are encoded")
    func keywordSearch() throws {
        let list = engines()
        #expect(opened("yt cats", list) == "https://www.youtube.com/results?search_query=cats")
        #expect(opened("YT Funny  Cats", list) == "https://www.youtube.com/results?search_query=Funny%20%20Cats")
        #expect(opened("w a&b", list) == "https://en.wikipedia.org/w/index.php?search=a%26b")
        #expect(opened("g cats", list) == SearchEngine.google.searchURL(for: "cats").absoluteString)
        #expect(opened("ddg cats", list) == SearchEngine.duckDuckGo.searchURL(for: "cats").absoluteString)
    }

    @Test("A keyword alone, or with only spaces after it, is typed text, not a keyword search")
    func keywordWithoutWords() {
        let list = engines()
        #expect(list.keywordSearch("yt") == nil)
        #expect(list.keywordSearch("  yt   ") == nil)
        #expect(opened("yt", list) == SearchEngine.google.searchURL(for: "yt").absoluteString)
    }

    @Test("A keyword that is also a site's name opens the site, unless words follow it")
    func keywordThatIsASite() throws {
        var list = SearchEngines()
        try list.add(name: "Example", template: "https://example.com/find?q=%s", keyword: "example.com").get()
        #expect(opened("example.com", list) == "https://example.com")
        #expect(opened("example.com/news", list) == "https://example.com/news")
        #expect(opened("example.com rain today", list) == "https://example.com/find?q=rain%20today")
        // Text that is not a keyword keeps going where it went before keywords.
        #expect(opened("cats and dogs", list) == SearchEngine.google.searchURL(for: "cats and dogs").absoluteString)
        #expect(list.keywordSearch("https://example.com/ cats") == nil, "an address is never a keyword")
    }

    @Test("A keyword is matched without case, and a typed one is kept lowercased")
    func keywordCase() throws {
        var list = SearchEngines()
        let id = try list.add(name: "Films", template: "https://films.example/?q=%s", keyword: "  FiLm ").get()
        #expect(list.entry(id: id)?.keyword == "film")
        #expect(list.keywordSearch("FILM noir")?.engine.id == id)
        #expect(list.keywordSearch("film Noir")?.words == "Noir")
    }

    @Test("An edit changes only the fields it names: a phone's older copy cannot undo another change")
    func editKeepsWhatItDoesNotName() throws {
        var list = SearchEngines()
        let id = try list.add(name: "Films", template: "https://films.example/?q=%s", keyword: "f").get()
        // Another phone renamed it after this phone read the list; this phone changes the keyword.
        #expect(list.edit(id: id, name: "Cinema", template: nil, keyword: nil) == nil)
        #expect(list.edit(id: id, name: nil, template: nil, keyword: "fm") == nil)
        let entry = try #require(list.entry(id: id))
        #expect(entry.name == "Cinema" && entry.keyword == "fm" && entry.template == "https://films.example/?q=%s")
        // A new address alone is still checked, and a built-in engine's keyword left out changes nothing.
        #expect(list.edit(id: id, name: nil, template: "ftp://films.example/%s", keyword: nil) == .scheme)
        #expect(list.edit(id: "google", name: nil, template: nil, keyword: nil) == nil)
        #expect(list.entry(id: "google")?.keyword == "g")
        #expect(list.edit(id: "custom-ffffffff", name: "X", template: nil, keyword: nil) == .gone)
    }

    @Test("Built-in engines have keywords the user can change, clear and put back")
    func builtInKeywords() {
        var list = SearchEngines()
        #expect(list.entry(id: "google")?.keyword == "g")
        #expect(list.edit(id: "google", name: nil, template: nil, keyword: "GG") == nil)
        #expect(list.keywordSearch("gg cats")?.engine.id == "google")
        #expect(list.keywordSearch("g cats") == nil, "the old keyword is free again")
        #expect(list.edit(id: "google", name: nil, template: nil, keyword: "") == nil)
        #expect(list.entry(id: "google")?.keyword == nil)
        #expect(list.keywordSearch("gg cats") == nil)
        #expect(list.edit(id: "google", name: nil, template: nil, keyword: "g") == nil)
        #expect(list.records.isEmpty, "the default keyword back again stores nothing")
        #expect(
            list.edit(id: "google", name: "Mine", template: "https://x.example/?q=%s", keyword: "g") == .builtIn,
            "a built-in engine keeps its name and address")
    }

    @Test("Two engines never share a keyword")
    func keywordTaken() {
        var list = engines()
        #expect(list.add(name: "Mine", template: "https://m.example/?q=%s", keyword: "G").failure == .keywordTaken)
        #expect(list.add(name: "Mine", template: "https://m.example/?q=%s", keyword: "yt").failure == .keywordTaken)
        #expect(list.edit(id: "bing", name: nil, template: nil, keyword: "w") == .keywordTaken)
        #expect(list.add(name: "Mine", template: "https://m.example/?q=%s", keyword: "a b").failure == .keyword)
        #expect(list.add(name: "Mine", template: "https://m.example/?q=%s", keyword: "x:y").failure == .keyword)
        #expect(list.add(name: "Mine", template: "https://m.example/?q=%s", keyword: "").failure == nil)
    }

    @Test(
        "An address must be http or https with exactly one %s outside the host and no user name",
        arguments: [
            ("https://search.example/?q=%s", nil),
            ("http://localhost:8080/find/%s", nil),
            ("  https://search.example/?q=%s&lang=en  ", nil),
            ("ftp://search.example/?q=%s", SearchEngines.Refusal.scheme),
            ("javascript:alert(%s)", .scheme),
            ("data:text/html,%s", .scheme),
            ("https://search.example/?q=", .placeholder),
            ("https://search.example/?q=%s&r=%s", .placeholder),
            ("https://user:secret@search.example/?q=%s", .credentials),
            ("https://user@search.example/?q=%s", .credentials),
            ("https://%s.example/", .address),
            ("https://search.example:%s/", .address),
            ("https://search.example/?q=%s and more", .address),
            ("search.example/?q=%s", .scheme),
            ("https:///?q=%s", .address),
        ])
    func templates(template: String, refusal: SearchEngines.Refusal?) {
        #expect(SearchTemplate.refusal(template) == refusal, "\(template)")
    }

    @Test("A too long address or name is refused, not cut")
    func lengths() {
        let long = "https://search.example/?q=%s&x=" + String(repeating: "a", count: SearchTemplate.maxLength)
        #expect(SearchTemplate.refusal(long) == .address)
        var list = SearchEngines()
        #expect(
            list.add(name: String(repeating: "n", count: 41), template: "https://a.example/%s", keyword: "").failure
                == .name)
        #expect(list.add(name: "  \n ", template: "https://a.example/%s", keyword: "").failure == .name)
        #expect(list.records.isEmpty)
    }

    @Test("Twenty engines of typical size fit their share; the twenty-first is refused")
    func twentyFit() throws {
        var list = SearchEngines()
        for n in 1...SearchEngines.maxCustom {
            try list.add(name: "Engine \(n)", template: "https://engine\(n).example/search?query=%s", keyword: "e\(n)")
                .get()
        }
        #expect(list.add(name: "One more", template: "https://more.example/?q=%s", keyword: "").failure == .full)
        for engine in SearchEngine.allCases {
            #expect(list.edit(id: engine.rawValue, name: nil, template: nil, keyword: "k\(engine.rawValue)") == nil)
        }
        #expect(DefaultsBudget.fits(list.records, in: DefaultsBudget.searchEngines))
        #expect(try #require(list.encoded).count <= DefaultsBudget.searchEngines.maxBytes)
    }

    @Test("Engines at their longest are refused once the share is full, and never pass it")
    func longestStayInside() throws {
        var list = SearchEngines()
        let name = String(repeating: "名", count: SearchEngines.maxName)
        let path = String(repeating: "a/", count: (SearchTemplate.maxLength - 40) / 2)
        var refused: SearchEngines.Refusal?
        for n in 0..<SearchEngines.maxCustom {
            let template = "https://e\(n).example/\(path)?q=%s"
            #expect(SearchTemplate.refusal(template) == nil)
            if let refusal = list.add(name: name, template: template, keyword: "longest-keyword-\(n)").failure {
                refused = refusal
                break
            }
        }
        #expect(refused == .full)
        #expect(DefaultsBudget.fits(list.records, in: DefaultsBudget.searchEngines))
        #expect(try #require(list.encoded).count <= DefaultsBudget.searchEngines.maxBytes)
    }

    @Test("What is stored reads back the same; a record another build wrote that does not check is left out")
    func storage() throws {
        var list = engines()
        _ = list.edit(id: "bing", name: nil, template: nil, keyword: "")
        let id = try #require(list.entries.first { $0.name == "IMDb" }?.id)
        list.defaultID = id
        let read = SearchEngines(defaultID: id, stored: list.encoded)
        #expect(read == list)
        #expect(read.defaultEngine.name == "IMDb")

        let bad = """
            [{"i":"custom-00000001","n":"Bad","u":"ftp://x.example/%s"},{"i":"google","n":"Not Google"},
             {"i":"custom-00000002","n":"Good","u":"https://g.example/?q=%s","k":"yt"},
             {"i":"custom-00000003","n":"Same keyword","u":"https://s.example/?q=%s","k":"yt"},
             {"i":"other","n":"No prefix","u":"https://o.example/?q=%s"}]
            """
        let kept = SearchEngines(defaultID: "custom-00000001", stored: Data(bad.utf8))
        #expect(kept.records.map(\.id) == ["custom-00000002"])
        #expect(kept.defaultID == "google", "a default whose engine is gone becomes Google")
    }

    @Test("Any engine can be the default; deleting it makes Google the default again")
    func defaults() throws {
        var list = SearchEngines()
        let id = try list.add(name: "Mine", template: "https://m.example/?q=%s", keyword: "m").get()
        #expect(list.setDefault(id: id) == nil)
        #expect(opened("plain words", list) == "https://m.example/?q=plain%20words")
        #expect(list.delete(id: id) == nil)
        #expect(list.defaultID == "google")
        #expect(list.delete(id: id) == .gone)
        #expect(list.delete(id: "bing") == .builtIn)
        #expect(list.setDefault(id: "custom-ffffffff") == .gone)
    }

    @Test("The presets are valid, one press each, and gone from the offer once added")
    func presets() throws {
        var list = SearchEngines()
        #expect(list.availablePresets.count == SearchEngines.presets.count)
        for preset in SearchEngines.presets {
            #expect(SearchTemplate.refusal(preset.template) == nil)
            #expect(list.add(name: preset.name, template: preset.template, keyword: preset.keyword).failure == nil)
        }
        #expect(list.availablePresets.isEmpty)
    }

    @Test("Suggestions go only to the default engine: for a keyword search of another engine nothing is asked")
    func suggestions() throws {
        let list = engines()
        #expect(SearchSuggestions.request(for: "yt cats", engines: list, enabled: true, isPrivate: false) == nil)
        let own = try #require(SearchSuggestions.request(for: "g cats", engines: list, enabled: true, isPrivate: false))
        #expect(own.url == SearchEngine.google.suggestionURL(for: "cats"))
        let plain = try #require(SearchSuggestions.request(for: "cats", engines: list, enabled: true, isPrivate: false))
        #expect(plain.url == SearchEngine.google.suggestionURL(for: "cats"))
        // A private tab asks too (owner, 2026-12-05), and the keyword rule holds there as well.
        #expect(SearchSuggestions.request(for: "g cats", engines: list, enabled: true, isPrivate: true)?.url == own.url)
        #expect(SearchSuggestions.request(for: "yt cats", engines: list, enabled: true, isPrivate: true) == nil)
        var custom = list
        _ = custom.setDefault(id: try #require(custom.entries.first { $0.name == "YouTube" }?.id))
        #expect(
            SearchSuggestions.request(for: "cats", engines: custom, enabled: true, isPrivate: false) == nil,
            "an engine of the user's has no suggestion endpoint")
    }
}

extension Result {
    fileprivate var failure: Failure? {
        if case .failure(let failure) = self { return failure }
        return nil
    }
}

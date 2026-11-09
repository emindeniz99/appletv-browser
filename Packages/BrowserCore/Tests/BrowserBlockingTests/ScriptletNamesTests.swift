import BrowserBlocking
import BrowserCore
import Testing

/// The engine pairs a scriptlet exception with its rule by text, while uBO and AdGuard pair them by
/// the scriptlet and its arguments (docs/bugs/2026-11-08-scriptlet-exception-alias.md). So every
/// alias, and either syntax's quotes, must come out of the conversion as the same text, and nothing
/// a scriptlet receives may change on the way.
@Suite struct ScriptletNamesTests {
    private func canonical(_ rule: String) throws -> String {
        let library = try #require(AdvancedRulesEngineTests.library)
        let converted = SafariListConverter.convertNow(rule, library: library).advanced
        return converted.trimmingCharacters(in: .newlines)
    }

    @Test("Every alias of set-constant, in either syntax, is written the same way, with AdGuard's name")
    func oneTextPerScriptlet() throws {
        let rules = [
            "example.com##+js(set, a, b)", "example.com##+js(set.js, a, b)", "example.com##+js(set-constant, a, b)",
            "example.com##+js(set-constant.js, a,b)", "example.com#%#//scriptlet('ubo-set.js', 'a', 'b')",
            #"example.com#%#//scriptlet("set-constant", "a", "b")"#,
        ]
        #expect(try Set(rules.map(canonical)) == [#"example.com#%#//scriptlet("set-constant", "a", "b")"#])
        #expect(
            try canonical("example.com#@#+js(aopr, x)")
                == #"example.com#@%#//scriptlet("abort-on-property-read", "x")"#)
    }

    @Test("uBO reads a name without .js as the one with it, so google-ima is google-ima.js")
    func uBONameWithoutJS() throws {
        #expect(try canonical("example.com##+js(google-ima)") == #"example.com#%#//scriptlet("google-ima3")"#)
    }

    @Test("A name the library lacks, and a line that is no scriptlet call, stay as the converter wrote them")
    func unknownLeftAlone() throws {
        let library = try #require(AdvancedRulesEngineTests.library)
        for line in [
            "example.com#%#//scriptlet('ubo-rpnt.js', 'script', 'a')", "example.com#$#.nav { top: 0; }",
            "example.com#%#window.x = 1;", "example.com#@%#//scriptlet()",
        ] {
            #expect(ScriptletNames.canonical(line, library: library) == line)
        }
    }

    @Test("A call whose arguments would not read back the same if quoted again is left as written")
    func noRequoteThatChangesArguments() throws {
        let library = try #require(AdvancedRulesEngineTests.library)
        // `a\"b'c`: both quotes, and a backslash before the double one. Written in double quotes,
        // the parser would end the argument at that quote.
        let line = #"example.com#%#//scriptlet('set-constant', 'a\"b\'c')"#
        #expect(ScriptletNames.canonical(line, library: library) == line)
    }
}

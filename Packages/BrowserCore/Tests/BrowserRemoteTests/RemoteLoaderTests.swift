import Foundation
import Testing

@testable import BrowserRemote

/// The loader is one page in two places (the TV and a public host) that both sides must read the
/// same way: the QR code's fragment, the origin check, protocol v2's messages and framing.
@Suite struct RemoteLoaderTests {
    private static let package = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func read(_ path: String) throws -> String {
        try String(contentsOf: package.appending(path: path), encoding: .utf8)
    }

    private let secret = (1...32).map { UInt8($0) }

    @Test(
        "The QR code's link carries the address, both ports, the certificate hashes and the secret, all in the fragment"
    )
    func pairingLink() {
        let link = PairingLink(
            host: "tv.local", webPort: 47_801, securePort: 47_802, certificates: ["AAA", "BBB"], secret: secret)
        let secretText = Base64URL.encode(secret)
        let full = "v=2&a=tv.local&w=47801&p=47802&c=AAA,BBB&s=\(secretText)"
        #expect(link.fragment(secure: true) == full)
        #expect(link.hosted(at: "https://loader.example/remote/") == "https://loader.example/remote/#\(full)")
        #expect(link.hosted(at: "https://loader.example/#old") == "https://loader.example/#\(full)")
        // The TV's own copy uses the WebSocket: no port or hashes, so the code stays small.
        #expect(link.local == "http://tv.local:47801/#v=2&a=tv.local&w=47801&s=\(secretText)")
        // Without the secure transport running, the public copy gets no hashes to pin (and says so).
        let local = PairingLink(host: "10.0.0.2", webPort: 47_801, securePort: nil, certificates: [], secret: secret)
        #expect(local.fragment(secure: true) == "v=2&a=10.0.0.2&w=47801&s=\(secretText)")
        // A name with other characters is escaped, so it cannot add a field to the fragment.
        let odd = PairingLink(host: "tv&s=x", webPort: 1, securePort: nil, certificates: [], secret: secret)
        #expect(odd.fragment(secure: false).hasPrefix("v=2&a=tv%26s%3Dx&w=1&"))
    }

    @Test("A secure session must come from exactly a configured loader's origin")
    func origins() {
        #expect(LoaderOrigin.of("https://Loader.Example/remote/index.html") == "https://loader.example")
        #expect(LoaderOrigin.of("http://localhost:8790/") == "http://localhost:8790")
        #expect(LoaderOrigin.of("https://loader.example:443/") == "https://loader.example")
        #expect(LoaderOrigin.of("ftp://loader.example/") == nil)
        #expect(LoaderOrigin.of("not a url") == nil)
        let allowed: Set = ["https://loader.example"]
        #expect(LoaderOrigin.accepts("https://loader.example", allowed: allowed))
        for origin in [
            nil, "null", "http://loader.example", "https://loader.example:8443", "https://loader.example.evil.example",
            "https://evil.example", "https://loader.example/path", "https://sub.loader.example",
        ] {
            #expect(!LoaderOrigin.accepts(origin, allowed: allowed), "\(origin ?? "nil")")
        }
    }

    @Test("The first secure message must be protocol v2's auth; a v1 loader's gets no token, so 4401")
    func auth() {
        let token = RemotePairing(secret: secret)?.token ?? ""
        #expect(LoaderProtocol.authToken(["t": "auth", "v": 2, "token": token]) == token)
        #expect(LoaderProtocol.authToken(["t": "auth", "v": 1, "token": token]) == nil)
        #expect(LoaderProtocol.authToken(["t": "auth", "token": token]) == nil)
        #expect(LoaderProtocol.authToken(["t": "c", "v": 2, "token": token]) == nil)
        #expect(LoaderProtocol.authToken(["t": "auth", "v": 2, "token": 5]) == nil)
        #expect(LoaderProtocol.authToken(["t": "auth", "v": 2]) == nil)
    }

    @Test("Messages are a 4-byte length and JSON; a length over 16 KB is refused before its bytes arrive")
    func framing() throws {
        var reader = StreamMessages.Reader()
        let first = StreamMessages.encode(["t": "m", "dx": 3])
        #expect(Array(first[0..<4]) == [0, 0, 0, UInt8(first.count - 4)])
        let both = first + StreamMessages.encode(["t": "k"])
        var got: [[String: Any]] = []
        for byte in both { got += try reader.push([byte]).get() }
        #expect(got.map { $0["t"] as? String } == ["m", "k"])
        #expect(got.first?["dx"] as? Int == 3)

        var large = StreamMessages.Reader()
        #expect(throws: StreamMessages.Failure.tooLarge) { try large.push([0, 0, 0x40, 0x01]).get() }
        var array = StreamMessages.Reader()
        #expect(throws: StreamMessages.Failure.notJSON) { try array.push([0, 0, 0, 2] + Array("[]".utf8)).get() }
    }

    @Test(
        "The bundle holds the panel's three files and the one table the loader asked for, English's for any other; the other messages are what the loader reads"
    )
    func messages() {
        let panel = LoaderProtocol.bundle(
            markup: Array("<nav>".utf8), style: Array("a{}".utf8), script: Array("go()".utf8))
        #expect(panel["v"] as? Int == LoaderProtocol.bundleVersion && LoaderProtocol.bundleVersion == 2)
        let tables = ["en": #"{"back":"Back"}"#, "de": #"{"back":"Zurück"}"#, "fr": #"{"back":"Retour"}"#]
        let bundle = LoaderProtocol.bundle(panel, request: ["t": "bundle", "lang": "de"], tables: tables)
        #expect(bundle["t"] as? String == "bundle" && bundle["html"] as? String == "<nav>")
        #expect(bundle["css"] as? String == "a{}" && bundle["js"] as? String == "go()")
        // Only the table asked for: a phone downloads one language, not twelve.
        #expect(bundle["lang"] as? String == "de" && bundle["strings"] as? String == tables["de"])
        // A language the TV has no table for, a request that names none, or not as text: English,
        // which the loader pins like every other table. The loader names a table exactly as the
        // build does, so a case the build never writes is not one.
        let others: [[String: Any]] = [
            ["t": "bundle", "lang": "fi"], ["t": "bundle"], ["t": "bundle", "lang": 5], ["t": "bundle", "lang": "DE"],
        ]
        for request in others {
            let answer = LoaderProtocol.bundle(panel, request: request, tables: tables)
            #expect(answer["lang"] as? String == "en" && answer["strings"] as? String == tables["en"], "\(request)")
        }
        let hello = LoaderProtocol.hello(certificates: ["A", "B"], enrol: false, mac: "M")
        #expect(hello["certs"] as? [String] == ["A", "B"] && hello["v"] as? Int == 2 && hello["enrol"] == nil)
        #expect(hello["mac"] as? String == "M", "the TV's proof travels in its hello")
        #expect(LoaderProtocol.hello(certificates: [], enrol: true, mac: "M")["enrol"] as? Bool == true)
        let credential = RemotePairing(secret: secret)!
        #expect(LoaderProtocol.enrolled(credential)["secret"] as? String == Base64URL.encode(secret))
        #expect(LoaderProtocol.certificates(["B", "C"])["t"] as? String == "certs")
        #expect(LoaderProtocol.closing(4401)["code"] as? Int == 4401)
    }

    @Test("The loader's source reads what the TV writes: path, version, fragment fields, messages, 4401, 4410, 4429")
    func loaderSpeaksTheProtocol() throws {
        let source = try Self.read("Loader/src/loader.ts")
        #expect(source.contains("const PATH = '\(LoaderProtocol.path)';"))
        #expect(source.contains("const VERSION = \(PairingLink.version);"))
        for field in ["v", "a", "w", "p", "c", "s", "x"] {
            #expect(source.contains("params.get('\(field)')"), "\(field)")
        }
        for kind in ["auth", "bundle", "enrol", "transfer"] { #expect(source.contains("t: '\(kind)'"), "\(kind)") }
        for kind in ["hello", "certs", "close", "bundle"] {
            #expect(source.contains("message.t === '\(kind)'"), "\(kind)")
        }
        for kind in ["pending", "transfer"] { #expect(source.contains("m.t === '\(kind)'"), "\(kind)") }
        #expect(source.contains("m.t !== 'enrolled'"))
        // Enrolment: the hello's flag, the name it sends, the credential it keeps.
        #expect(source.contains("hello.enrol") && source.contains("name: deviceName()"))
        #expect(source.contains("m.secret"))
        #expect(
            source.contains("=== \(RemoteServer.closeForgotten)") && source.contains("=== \(RemoteServer.closeFull)"))
        // A used code and an expired one each get their own message.
        #expect(
            source.contains("=== \(RemoteServer.closeUsed)") && source.contains("'used'")
                && source.contains("'expired'"))
        #expect(
            source.contains("`tvremote.v${VERSION}`")
                && RemotePairing.protocolName == "tvremote.v\(PairingLink.version)")
        #expect(source.contains("'tvremote/v1/token'") && source.contains("'tvremote/v1/key'"))
        #expect(source.contains("serverCertificateHashes"))
    }

    @Test("The loader answers the TV's challenge with the proof, and runs only the panel it was built with")
    func loaderProvesAndPins() throws {
        let source = try Self.read("Loader/src/loader.ts")
        let rules = try Self.read("Loader/src/pairing.ts")
        // The proof (SecureAuth): the challenge the TV sends, the message the loader answers with,
        // over exactly the hashes it pinned, under the key and label the TV uses.
        #expect(
            source.contains("message.t === 'challenge'")
                && source.contains("t: 'proof', certs: pinned, mac, nonce: base64url(nonce)"))
        // The TV's proof (SecureAuth.helloMAC) is checked before the session opens, and before the
        // loader reads anything but a challenge, a hello or a refusal (PRE_PROOF).
        let link = try #require(source.range(of: "function secureLink("))
        let linkBody = source[link.lowerBound...]
        let gate = try #require(linkBody.range(of: "if (!isOpen && !PRE_PROOF.has(String(message.t))) continue;"))
        let verified = try #require(linkBody.range(of: "isTVProof(secret, challenge, nonce, named, message.mac)"))
        let opens = try #require(linkBody.range(of: "isOpen = true;"))
        #expect(gate.lowerBound < verified.lowerBound && verified.lowerBound < opens.lowerBound)
        #expect(
            rules.contains("utf8('tvremote/v2/hello\\n')") && SecureAuth.helloLabel == Array("tvremote/v2/hello\n".utf8)
        )
        #expect(rules.contains("utf8('tvremote/v2/auth')") && rules.contains("utf8('tvremote/v2/proof\\n')"))
        #expect(SecureAuth.label == Array("tvremote/v2/proof\n".utf8))
        #expect(LoaderProtocol.challenge([1])["t"] as? String == "challenge")
        // 4409 keeps the pairing and asks for a new scan.
        #expect(source.contains("=== \(RemoteServer.closeMismatch)") && source.contains("t('mismatch')"))
        // The panel and its table are checked before anything of either reaches the page, on the
        // secure transport; the table is read as data, and only then does the panel's script run.
        let run = try #require(source.range(of: "async function run(bundle: Message"))
        let body = source[run.lowerBound...]
        let checked = try #require(body.range(of: "isPinnedPanel(files, PANEL_SHA512"))
        let tableChecked = try #require(body.range(of: "isPinnedTable(strings, tablePins[language]"))
        let tableRead = try #require(body.range(of: "tableOf(strings)"))
        let inserted = try #require(body.range(of: "insertAdjacentHTML"))
        let script = try #require(body.range(of: "document.body.append(script)"))
        #expect(checked.lowerBound < inserted.lowerBound && tableChecked.lowerBound < inserted.lowerBound)
        #expect(tableRead.lowerBound < script.lowerBound)
        // It asks for its own language's table, among those it holds a pin for.
        #expect(source.contains("const tablePins: Record<string, string> = TABLE_SHA512;"))
        #expect(source.contains("pickLanguage(navigator.language || 'en', Object.keys(tablePins))"))
        #expect(source.components(separatedBy: "send({ t: 'bundle', lang: language })").count - 1 == 2)
        #expect(!source.contains("send({ t: 'bundle' })"), "every request names its language")
        // The page says which language its text is in, for VoiceOver and the round keys' hyphens.
        #expect(source.contains("document.documentElement.lang = lang;"))
        #expect(body.contains("document.documentElement.lang = language;"))
        // The built page carries the hashes, not the names.
        let built = try Self.read("Loader/site/index.html")
        #expect(!built.contains("PANEL_SHA512") && !built.contains("TABLE_SHA512"))
        // Only a TV on the local network.
        #expect(source.contains("onLocalNetwork(host)"))
    }

    @Test(
        "The typed code and the sealed credential are derived as the TV derives them, and a refusal says why (4403)"
    )
    func typedCodeAndSealing() throws {
        let source = try Self.read("Loader/src/loader.ts")
        #expect(source.contains("const SHORT = '\(String(ShortCode.alphabet))';"))
        #expect(source.contains("utf8('tvremote/v2/short')") && source.contains("utf8('tvremote/v2/enrol')"))
        #expect(source.contains("nacl.scalarMult(keyPair.secretKey, tvKey)") && source.contains("pk: base64url"))
        #expect(source.contains("=== \(RemoteServer.closeDenied)") && source.contains("'denied'"))
    }

    @Test("No address or link holds a phone credential: only a code it reads and clears, or a transfer secret")
    func noCredentialInTheAddress() throws {
        let source = try Self.read("Loader/src/loader.ts")
        // One write of the address: clearing a code from it. Add to Home Screen never touches this
        // tab's address: it shares, or opens in a new tab, a separate transfer address.
        #expect(source.components(separatedBy: "history.replaceState(").count - 1 == 1)
        #expect(source.contains("&x=${secret}`") && source.contains("clearFragment()"))
        // The panel's Add to Home Screen shares, or opens, the loader's transfer address, and never
        // writes an address itself.
        let panel = try Self.read("PhonePanel/src/Sheets.tsx")
        #expect(panel.contains("navigator.share({ url: homeAddress })") && panel.contains("window.open(homeAddress"))
        // The calls that change or read back the address, not the word: the panel has its own
        // History page (`lists.history.items`, "the TV's history.").
        let addressWrite = try Regex(
            #"\bhistory\s*\.\s*(pushState|replaceState|go|back|forward)\b|\bwindow\s*\.\s*history\b|\blocation\s*\.\s*(hash|href\s*=|assign|replace)\b"#
        )
        #expect(source.firstMatch(of: addressWrite) != nil, "the pattern finds the loader's own write")
        // Every file of the panel, those in its folders (languages/) too.
        let panelFolder = Self.package.appending(path: "PhonePanel/src")
        let files = try #require(FileManager.default.enumerator(atPath: panelFolder.path()))
        var read = 0
        for case let file as String in files {
            var isFolder: ObjCBool = false
            let url = panelFolder.appending(path: file)
            guard FileManager.default.fileExists(atPath: url.path(), isDirectory: &isFolder), !isFolder.boolValue
            else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(text.firstMatch(of: addressWrite) == nil, "\(file) writes an address")
            read += 1
        }
        #expect(read > 20, "the panel's files were not found")
        // A transfer address in a tab pairs nothing; only the Home Screen copy does.
        #expect(source.contains("if (params.has('x') && !standalone()) return 'transfer';"))
        // Nor does a link: the fallback to the TV's own page carries no secret (the phone pairs there
        // with the typed code, which the TV approves).
        #expect(source.contains("href: `http://${pairing.host}:${pairing.web}/`"))
        #expect(!source.contains("s=${pairing.secret}") && !source.contains("s=${p.secret}"))
        // No manifest: iOS then saves the page's own address as the Home Screen start address.
        let page = try Self.read("Loader/src/loader.html")
        #expect(!page.contains("rel=\"manifest\""))
    }

    @Test("The bundle names the Open on TV Shortcut's link only when the build gives an https one")
    func shortcutLink() {
        let link = "https://www.icloud.com/shortcuts/0123456789abcdef"
        #expect(LoaderProtocol.bundle(markup: [], style: [], script: [], shortcut: link)["shortcut"] as? String == link)
        for bad in [nil, "", "  ", "http://www.icloud.com/shortcuts/x", "javascript:alert(1)", "shortcuts://run"] {
            let bundle = LoaderProtocol.bundle(markup: [], style: [], script: [], shortcut: bad)
            #expect(bundle["shortcut"] == nil, "\(bad ?? "nil")")
        }
    }

    @Test("Open on TV: the loader sends only a link with this browser's key and a fresh time, once, as a share")
    func openOnTV() throws {
        let source = try Self.read("Loader/src/loader.ts")
        // The Shortcut's fields (docs/design/open-on-tv.md), split by hand: URLSearchParams would
        // turn the + of Base64 and of the time's offset into spaces.
        for field in ["k", "t", "open"] { #expect(source.contains("fields.get('\(field)')"), "\(field)") }
        #expect(source.contains("function rawFields(hash: string)"))
        // The key is compared in full against every key this browser holds, and is never sent.
        #expect(
            source.contains("sameText(key, k)") && source.contains("difference |= a.charCodeAt(i) ^ b.charCodeAt(i)"))
        #expect(!source.contains("k: k") && !source.contains("key: k"))
        // Two minutes for the Shortcut's time, three for a link waiting to be sent.
        #expect(source.contains("const LINK_AGE = 120_000;") && source.contains("const PENDING_LIFE = 180_000;"))
        // The fragment is cleared before anything is checked.
        let read = try #require(source.range(of: "function readShare(hash: string)"))
        let body = source[read.lowerBound...]
        let cleared = try #require(body.range(of: "clearFragment();"))
        let checked = try #require(body.range(of: "checkShare(fields)"))
        #expect(cleared.lowerBound < checked.lowerBound, "the fragment is cleared first")
        // The link goes as a share, and the loader reads each notice the TV answers a share with.
        #expect(source.contains("t: 'open', text: link.url, newTab: shareTarget() !== 'tab', share: true"))
        for code in [ShareNotice.opened, ShareNotice.rejected, ShareNotice.timeout, ShareNotice.invalid] {
            #expect(source.contains("'\(code)': '") || source.contains("\(code): '"), "\(code)")
        }
        // Taken out of storage before it is sent, so two tabs never both send it; and not sent while
        // the session waits for a profile's PIN.
        let send = try #require(source.range(of: "function sendShare()"))
        let sendBody = source[send.lowerBound...]
        let taken = try #require(sendBody.range(of: "storeJSON(PENDING, null);"))
        let sent = try #require(sendBody.range(of: "shareSession.send("))
        #expect(taken.lowerBound < sent.lowerBound)
        #expect(source.contains("if (sessionLock !== 'unlocked') return;"))
        #expect(source.contains("sessionLock = m.phoneLocked ? 'locked' : 'unlocked';"))
        // The setup text holds only this page's address and the key.
        #expect(source.contains("return `${location.origin}${location.pathname}#k=${key}`;"))
    }

    @Test("The TV's copy and the public copy are the same file")
    func oneLoader() throws {
        let tv = try Self.read("Sources/BrowserRemote/Panel/loader.html")
        #expect(try Self.read("Loader/site/index.html") == tv)
        #expect(tv.contains("<meta name=\"tvremote-loader\" content=\"v\(PairingLink.version)\">"))
        #expect(!tv.contains("%SCRIPT%") && !tv.contains("%CSP%"), "built, not the template")
    }

    /// Each other language's keys, from `Loader/src/languages/<lang>.ts`: one JSON object from the
    /// `const` line to the last `};` (scripts/l10n/l10n.py writes them).
    private static func loaderLanguages() throws -> [String: Set<String>] {
        let folder = package.appending(path: "Loader/src/languages")
        var tables: [String: Set<String>] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path())
        where name.hasSuffix(".ts") && name != "index.ts" {
            let text = try String(contentsOf: folder.appending(path: name), encoding: .utf8)
            let declaration = try #require(text.range(of: "\nconst "))
            let start = try #require(text.range(of: "= {", range: declaration.upperBound..<text.endIndex))
            let end = try #require(text.range(of: "};", options: .backwards))
            let json = Data(text[text.index(before: start.upperBound)..<text.index(after: end.lowerBound)].utf8)
            let table = try #require(try JSONSerialization.jsonObject(with: json) as? [String: String])
            tables[String(name.dropLast(3))] = Set(table.keys)
        }
        return tables
    }

    @Test("Every language of the loader has English's keys, and every key the loader uses is English's")
    func loaderStrings() throws {
        let source = try Self.read("Loader/src/loader.ts")
        let start = try #require(source.range(of: "\nconst EN = {"))
        let rest = source[start.upperBound...]
        let end = try #require(rest.range(of: "\n};"))
        let english = Set(
            String(rest[..<end.lowerBound]).matches(of: try Regex(#"\n\s+([A-Za-z]+):"#)).compactMap {
                $0.output[1].substring.map(String.init)
            })
        #expect(english.count >= 9)
        let others = try Self.loaderLanguages()
        #expect(others["tr"] != nil, "no Loader/src/languages/tr.ts")
        for (language, keys) in others {
            #expect(english == keys, "\(language): only in one: \(english.symmetricDifference(keys).sorted())")
        }
        let used = Set(
            source.matches(of: try Regex(#"\bt\('([A-Za-z]+)'\)"#)).compactMap {
                $0.output[1].substring.map(String.init)
            })
        #expect(used.subtracting(english).isEmpty, "\(used.subtracting(english))")
    }
}

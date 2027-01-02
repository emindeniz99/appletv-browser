import BrowserCore
import Foundation
import Testing

/// The diagnostics log is device-wide, and a phone may read it (Diagnostics on the phone). A page
/// line names a site of one profile; a phone of another profile, a Guest, or anyone while PINs
/// guard profiles must not learn it from the log. And the phone's filter and its list of unexpected
/// ends must sort each line where the user looks for it.
@Suite struct DiagnosticsReaderTests {
    private let date = Date(timeIntervalSince1970: 1_793_000_000)

    private func line(_ category: DiagnosticsLog.Category, _ message: String, profile: Int? = nil) -> String {
        DiagnosticsLog.line(category, message, at: date, profile: profile)
    }

    private func read(_ lines: [String], place: Int, guest: Bool = false, anyPIN: Bool = false) -> [DiagnosticsEntry] {
        DiagnosticsReader.entries(
            lines.joined(), for: .init(place: place, isGuest: guest, anyPIN: anyPIN))
    }

    @Test("A line that names a page carries its profile's place; one that names none carries nothing")
    func pageLinesAreTagged() {
        let page = line(.navigation, "Load failed on https://a.example/x: NSURLErrorDomain -1004", profile: 2)
        #expect(page.contains(" navigation [profile 2] Load failed on https://a.example/x:"))
        #expect(!line(.remote, "Server listening on port 47801", profile: 2).contains("[profile"))
        #expect(
            !line(.engine, "Web content process ended on (private tab); reloading", profile: 2).contains("[profile"))
        // Without a profile (before one is open) a line stays as it was.
        #expect(!line(.navigation, "Reading on a.example: no answer", profile: nil).contains("[profile"))
    }

    @Test("A phone sees its own profile's addresses, and another profile's become \"(another profile)\"")
    func otherProfilesAreRedacted() {
        let lines = [
            line(.navigation, "Load failed on https://mine.example/page: NSURLErrorDomain -1004", profile: 1),
            line(.engine, "Web content process ended on https://theirs.example/film (jetsam); reloading", profile: 2),
            line(.navigation, "HTTP sign-in asked by login.theirs.example again", profile: 2),
        ]
        let entries = read(lines, place: 1)
        #expect(entries[0].message.contains("https://mine.example/page"))
        #expect(entries[1].message == "Web content process ended on (another profile) (jetsam); reloading")
        #expect(entries[2].message == "HTTP sign-in asked by (another profile) again")
        #expect(!entries.map(\.line).joined().contains("theirs"))
        // The file the phone saves is the lines: the tag stays, the address does not.
        #expect(
            entries[1].line.hasSuffix(
                " engine [profile 2] Web content process ended on (another profile) (jetsam); reloading"))
    }

    /// SponsorBlock's database is public, so a skip's times name the video. A phone of another
    /// profile learned from the log what was watched, though no line held an address.
    @Test("A line that tells the site without an address is hidden as a whole from another profile's phone")
    func linesThatTellTheSiteAreHidden() {
        let skip = "SponsorBlock: skipped sponsor from 61 s to 95 s"
        let app = "Opening the youtube app"
        let lines = [line(.video, skip, profile: 2), line(.navigation, app, profile: 2)]
        #expect(lines.allSatisfy { $0.contains(" [profile 2] ") })

        #expect(read(lines, place: 2, anyPIN: true).map(\.message) == [skip, app])
        for entries in [read(lines, place: 1), read(lines, place: 0, guest: true)] {
            #expect(entries.map(\.message) == ["(another profile)", "(another profile)"])
            #expect(!entries.map(\.line).joined().contains("61"))
            // The line stays under its own filter.
            #expect(entries[0].kind == .video)
        }
        // From before the tag: whose it is cannot be known.
        let old = [line(.video, skip)]
        #expect(read(old, place: 1)[0].message == skip)
        #expect(read(old, place: 1, anyPIN: true)[0].message == "(address hidden)")
    }

    /// A script made for one site names that site, and its error can quote the page: the phone of a child's
    /// profile read which ones a parent's profile runs
    /// (docs/bugs/2027-01-02-log-names-another-profiles-add-ons.md).
    @Test("A line about a userscript or an extension is its own profile's only")
    func addOnLinesAreHidden() {
        let script =
            DiagnosticsLog.addOn(.userscript, "Dating Helper", isPrivate: false)
            + " stopped with an error: no card for Alex"
        let extensionLine = DiagnosticsLog.addOn(.addOnExtension, "Bank Tools", isPrivate: false) + ": popup opened"
        let lines = [line(.engine, script, profile: 2), line(.engine, extensionLine, profile: 2)]
        #expect(read(lines, place: 2, anyPIN: true).map(\.message) == [script, extensionLine])
        for entries in [read(lines, place: 1), read(lines, place: 0, guest: true)] {
            #expect(entries.map(\.message) == ["(another profile)", "(another profile)"])
            #expect(!entries.map(\.line).joined().contains("Dating"))
        }
        // A private tab's line has no name to hide.
        let nameless = DiagnosticsLog.addOn(.userscript, "Dating Helper", isPrivate: true) + " stopped with an error"
        #expect(read([line(.engine, nameless, profile: 2)], place: 1)[0].message == nameless)
    }

    @Test("Lines from before the tags show only while no profile has a PIN")
    func untaggedLinesFollowThePINs() {
        let old = "2026-11-01T10:00:00Z navigation Load failed on http://10.0.0.2:8000/admin: NSURLErrorDomain -1001\n"
        #expect(read([old], place: 1, anyPIN: false)[0].message.contains("10.0.0.2:8000/admin"))
        let hidden = read([old], place: 1, anyPIN: true)[0]
        #expect(hidden.message == "Load failed on (address hidden): NSURLErrorDomain -1001")
    }

    @Test("Guest sees no address at all, not even of untagged lines with no PIN anywhere")
    func guestSeesNoAddresses() {
        let lines = [
            line(.navigation, "Load failed on https://a.example/: x", profile: 1),
            "2026-11-01T10:00:00Z navigation Reading on b.example: no answer\n",
            line(.engine, "Web content process ended on (private tab); reloading", profile: 0),
        ]
        let entries = read(lines, place: 0, guest: true, anyPIN: false)
        let text = entries.map(\.line).joined(separator: "\n")
        #expect(!text.contains("a.example") && !text.contains("b.example"))
        #expect(entries[0].message.contains("(another profile)"))
        #expect(entries[2].message.contains("(private tab)"))
    }

    @Test("Places move up after a deletion: an older line of the viewer's profile is still its own")
    func deletionsMoveThePlaces() {
        // Profiles 1, 2 and 3; the viewer is 3. Profile 2 is deleted, so the viewer becomes 2.
        let lines = [
            line(.navigation, "Load failed on https://viewer.example/old: x", profile: 3),
            line(.navigation, "Load failed on https://deleted.example/: x", profile: 2),
            line(.storage, DiagnosticsLog.deletedProfile(2, now: true), profile: 2),
            line(.navigation, "Load failed on https://viewer.example/new: x", profile: 2),
        ]
        let entries = read(lines, place: 2)
        #expect(entries[0].message.contains("viewer.example/old"))
        #expect(!entries[1].message.contains("deleted.example"))
        #expect(entries[3].message.contains("viewer.example/new"))
        // A profile made after the deletion takes the freed place, but not the deleted one's lines.
        let newcomer = read([lines[1], lines[2]], place: 2)
        #expect(!newcomer[0].message.contains("deleted.example"))
    }

    @Test("A deletion to Recently Deleted moves the places up the same: the profile left the list")
    func keptDeletionMovesThePlaces() {
        let lines = [
            line(.navigation, "Load failed on https://viewer.example/old: x", profile: 3),
            line(.storage, DiagnosticsLog.deletedProfileKept(2), profile: 2),
            line(.navigation, "Load failed on https://viewer.example/new: x", profile: 2),
        ]
        let entries = read(lines, place: 2)
        #expect(entries[0].message.contains("viewer.example/old"), "the viewer's older line, from place 3")
        #expect(entries[2].message.contains("viewer.example/new"))
    }

    @Test("Each line is sorted into the kind the phone filters by")
    func kinds() {
        let cases: [(String, DiagnosticsEntry.Kind)] = [
            (line(.launch, "Launch 1.0 (7), 4f2a9c1, tvOS 27.2, WebKit"), .launch),
            (line(.navigation, "Load failed on https://a.example/: x", profile: 1), .page),
            (line(.engine, "Web content process ended on https://a.example/; reloading", profile: 1), .process),
            (line(.video, "Native player failed: -11800"), .video),
            (line(.storage, "Block list ads-basic: 120 rules in 0.4 s"), .blockLists),
            (line(.engine, "Block lists not compiled: WebKit's content rule list store is missing"), .blockLists),
            (line(.remote, "Server listening on port 47801"), .remote),
            (line(.memory, "Memory warning with 4 tabs; background tabs suspended, thumbnails dropped"), .memory),
            (line(.storage, "Store missing; created an empty one"), .other),
        ]
        for (text, kind) in cases {
            #expect(DiagnosticsReader.parse(String(text.dropLast()))?.kind == kind, "\(text)")
        }
        #expect(DiagnosticsReader.parse("half a line from a cut file") == nil)
        #expect(DiagnosticsReader.parse("2026-11-07T03:12:45Z nonsense message") == nil)
    }

    @Test("Unexpected ends: the crash marker with its own build, process ends and memory warnings with the launch's")
    func unexpectedEnds() {
        let crash = RunMarker.previousRunLine(RunMarker.contents(inFront: date, build: "1.0 (6), 0ld0ld0"))!
        let lines = [
            line(.launch, "Launch 1.0 (6), 0ld0ld0, tvOS 27.2, WebKit"),
            line(.launch, crash),
            line(.launch, "Launch 1.0 (7), 4f2a9c1-dirty, tvOS 27.2, WebKit"),
            line(.engine, "Web content process ended on https://a.example/ (crash); reloading", profile: 1),
            line(.memory, "Memory warning with 4 tabs; background tabs suspended, thumbnails dropped"),
            line(.navigation, "Load failed on https://a.example/: x", profile: 1),
        ]
        let ends = read(lines, place: 1).filter(\.isUnexpectedEnd)
        #expect(ends.count == 3)
        #expect(ends[0].message.hasPrefix("Previous run ended unexpectedly while in front"))
        #expect(ends[0].build == "1.0 (6), 0ld0ld0")
        #expect(ends[1].kind == .process && ends[1].build == "1.0 (7), 4f2a9c1-dirty")
        #expect(ends[2].kind == .memory && ends[2].build == "1.0 (7), 4f2a9c1-dirty")
    }

    @Test("Addresses are found whole, and the punctuation after one stays")
    func addressRecognition() {
        #expect(DiagnosticsReader.namesAddress("Reading on www.example.com: done"))
        #expect(DiagnosticsReader.namesAddress("Probe on 192.168.1.20: 1"))
        #expect(DiagnosticsReader.namesAddress("Playing blob:https://a.example/123"))
        #expect(!DiagnosticsReader.namesAddress("Launch 1.0 (7), tvOS 27.2, WebKit"))
        #expect(!DiagnosticsReader.namesAddress("in front since 2026-11-10T02:59:34Z, 1.0 (6)"))
        #expect(!DiagnosticsReader.namesAddress("Web content process ended on (private tab); reloading"))
        #expect(
            DiagnosticsReader.replacingAddresses(in: "Load failed on (https://a.example/x), then b.example.", with: "X")
                == "Load failed on (X), then X.")
    }
}

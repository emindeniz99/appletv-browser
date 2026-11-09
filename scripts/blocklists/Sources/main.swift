//
//  main.swift
//  blocklist-builder
//
//  Fetches the default filter lists and both catalogs, converts each group of lists into WebKit
//  content rule list JSON with SafariConverterLib (linked through BrowserBlocking, the converter
//  the app runs on the TV), and writes the files the app bundles: blocklist-<group>.json, the
//  advanced rules the JSON cannot hold (blocklist-<group>-advanced.txt), blocklist-catalog-*.json
//  and blocklist-manifest.json. Run it through build.sh.
//
//  usage: blocklist-builder --converter-label <text> --library <scriptlets.corelibs.json> --output <dir>
//         --work <dir>
//

import BrowserBlocking
import BrowserCore
import Foundation

struct Failure: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}

func argument(_ name: String) throws -> String {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else {
        throw Failure("missing \(name)")
    }
    return arguments[index + 1]
}

let session = URLSession(configuration: .ephemeral)

/// The body of `url`, refused past `maxBytes` or on any status but 200.
func fetch(_ url: URL, maxBytes: Int) async throws -> (data: Data, response: HTTPURLResponse) {
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
    request.httpShouldHandleCookies = false
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
        throw Failure("\(url): HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)")
    }
    guard data.count <= maxBytes else { throw Failure("\(url): \(data.count) bytes, over \(maxBytes)") }
    return (data, http)
}

/// Converts `text` as the app does on the TV, and checks the JSON is what WebKit expects: an
/// array with the stated number of rules.
func convert(_ text: String, label: String, library: ScriptletLibrary) async throws -> ConvertedRules {
    let result = try await SafariListConverter(library: library).convert(text)
    guard let array = try JSONSerialization.jsonObject(with: Data(result.json.utf8)) as? [Any],
        array.count == result.rules
    else { throw Failure("the converter's output for \(label) is not an array of \(result.rules) rules") }
    return result
}

func megabytes(_ bytes: Int) -> String { String(format: "%.1f MB", Double(bytes) / 1_048_576) }

let converterLabel = try argument("--converter-label")
// The app's scriptlet library: the advanced rules' scriptlet calls are written with its names.
let libraryData = try Data(contentsOf: URL(fileURLWithPath: try argument("--library")))
guard let library = ScriptletLibrary(corelibsJSON: libraryData) else {
    throw Failure("the scriptlet library is not AdGuard's corelibs JSON")
}
let output = URL(fileURLWithPath: try argument("--output"), isDirectory: true)
let work = URL(fileURLWithPath: try argument("--work"), isDirectory: true)
let fileManager = FileManager.default
try fileManager.createDirectory(at: output, withIntermediateDirectories: true)
try fileManager.createDirectory(at: work, withIntermediateDirectories: true)
let now = Date()

// Catalogs: kept as published, parsed by the app with BlocklistCatalog.
var catalogs: [BlocklistManifest.Catalog] = []
for (url, file) in [
    (BlocklistCatalog.uBlockCatalogURL, "blocklist-catalog-ublock.json"),
    (BlocklistCatalog.adGuardCatalogURL, "blocklist-catalog-adguard.json"),
] {
    let (data, _) = try await fetch(url, maxBytes: BlocklistRefresh.maxCatalogBytes)
    let parsed =
        url == BlocklistCatalog.uBlockCatalogURL
        ? BlocklistCatalog.parseUBlock(data) : BlocklistCatalog.parseAdGuard(data)
    guard !parsed.isEmpty else { throw Failure("\(url) has no lists") }
    try data.write(to: output.appendingPathComponent(file))
    catalogs.append(.init(url: url, file: file, fetched: now, sha256: RuleListIdentifier.sha256(data)))
    print("catalog \(file): \(parsed.count) lists")
}

// Lists: fetched with their includes and conditions applied, then converted one by one for
// their own rule counts. A list of the "hosts" group is converted, alone and in its group,
// without the hosts the other groups' lists already block, as the app does.
var fetched: [(list: Blocklist, raw: String, response: HTTPURLResponse, text: String)] = []
for list in BlocklistCatalog.defaults {
    let (data, response) = try await fetch(list.url, maxBytes: BlocklistRefresh.maxListBytes)
    guard let raw = String(data: data, encoding: .utf8), BlocklistRefresh.looksLikeFilterList(raw) else {
        throw Failure("\(list.url) is not a filter list")
    }
    let expanded = try await FilterListText.expand(raw, base: list.url) { url in
        let (data, _) = try await fetch(url, maxBytes: BlocklistRefresh.maxListBytes)
        guard let text = String(data: data, encoding: .utf8) else { throw Failure("\(url) is not UTF-8") }
        return text
    }
    // As the app does: a list its publisher does not vouch for loses its trusted scriptlets.
    let text = ScriptletTrust.filter(expanded, for: list)
    try text.write(to: work.appendingPathComponent("\(list.id).txt"), atomically: true, encoding: .utf8)
    fetched.append((list, raw, response, text))
}
let covered = fetched.filter { $0.list.group != HostPruning.group }.reduce(into: Set<String>()) {
    $0.formUnion(HostPruning.coveredHosts(in: $1.text))
}
var sources: [BlocklistManifest.Source] = []
var texts: [String: String] = [:]
for (list, raw, response, text) in fetched {
    let converted = list.group == HostPruning.group ? HostPruning.prune(text, covered: covered) : text
    texts[list.id] = converted
    let alone = try await convert(converted, label: list.id, library: library)
    sources.append(
        .init(
            id: list.id, title: list.title, url: list.url, fetched: now,
            sha256: RuleListIdentifier.sha256(Data(text.utf8)),
            version: FilterListText.header("Version", in: raw) ?? FilterListText.header("Last modified", in: raw),
            etag: response.value(forHTTPHeaderField: "ETag"),
            lastModified: response.value(forHTTPHeaderField: "Last-Modified"), expires: FilterListText.expiry(in: raw),
            sourceRules: FilterListText.ruleCount(in: text), convertedRules: alone.rules))
    print("list \(list.id): \(FilterListText.ruleCount(in: text)) rules in, \(alone.rules) out on its own")
}

// Groups: what the app compiles.
let counts = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0.convertedRules) })
let groups = BlocklistGrouping.groups(for: BlocklistCatalog.defaults.map { ($0, counts[$0.id] ?? 0) })
var manifestGroups: [BlocklistManifest.Group] = []
for group in groups {
    let text = group.listIDs.compactMap { texts[$0] }.joined(separator: "\n")
    try text.write(to: work.appendingPathComponent("group-\(group.name).txt"), atomically: true, encoding: .utf8)
    let result = try await convert(text, label: "group \(group.name)", library: library)
    guard result.rules <= BlocklistGrouping.ruleLimit else {
        throw Failure("group \(group.name) has \(result.rules) rules, over WebKit's limit")
    }
    let file = BlocklistManifest.fileName(group: group.name)
    let data = Data(result.json.utf8)
    try data.write(to: output.appendingPathComponent(file))
    var advancedFile: String?
    var advancedSHA256: String?
    if !result.advanced.isEmpty {
        let advanced = Data(result.advanced.utf8)
        advancedFile = BlocklistManifest.advancedFileName(group: group.name)
        advancedSHA256 = RuleListIdentifier.sha256(advanced)
        try advanced.write(to: output.appendingPathComponent(advancedFile!))
    }
    manifestGroups.append(
        .init(
            name: group.name, listIDs: group.listIDs, file: file, sha256: RuleListIdentifier.sha256(data),
            rules: result.rules, bytes: data.count, discarded: result.discarded, advancedFile: advancedFile,
            advancedSHA256: advancedSHA256, advancedRules: advancedFile == nil ? nil : result.advancedRules))
    print(
        "group \(group.name): \(result.rules) rules, \(megabytes(data.count)), \(result.advancedRules) advanced rules, "
            + "\(result.errors) rules not convertible; " + group.listIDs.joined(separator: " + "))
}

// Group files from an earlier run that this one did not write.
let kept = Set(
    manifestGroups.map(\.file) + manifestGroups.compactMap(\.advancedFile) + catalogs.map(\.file)
        + [BlocklistManifest.fileName])
for name in try fileManager.contentsOfDirectory(atPath: output.path)
where name.hasPrefix("blocklist-") && (name.hasSuffix(".json") || name.hasSuffix(".txt")) && !kept.contains(name) {
    try fileManager.removeItem(at: output.appendingPathComponent(name))
}

let manifest = BlocklistManifest(
    generated: now, converter: converterLabel, environment: FilterListText.environment.sorted(), lists: sources,
    groups: manifestGroups, catalogs: catalogs)
try BlocklistManifest.encoder.encode(manifest).write(to: output.appendingPathComponent(BlocklistManifest.fileName))
let total = manifestGroups.reduce(0) { $0 + $1.rules }
let bytes = manifestGroups.reduce(0) { $0 + $1.bytes }
print("wrote \(manifestGroups.count) groups, \(total) rules, \(megabytes(bytes)) to \(output.path)")

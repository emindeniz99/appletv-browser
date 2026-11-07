//
//  main.swift
//  blocklist-builder
//
//  Fetches the default filter lists and both catalogs, converts each group of lists into WebKit
//  content rule list JSON with ConverterTool, and writes the files the app bundles:
//  blocklist-<group>.json, blocklist-catalog-*.json and blocklist-manifest.json. Run it through
//  build.sh, which builds the pinned ConverterTool first.
//
//  usage: blocklist-builder --converter <ConverterTool> --converter-label <text> --output <dir> --work <dir>
//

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

struct Conversion {
    var json: String
    var rules: Int
    var discarded: Int
    var errors: Int
}

/// Runs ConverterTool on `input` and reads its result from standard output.
func convert(_ input: URL, converter: String) throws -> Conversion {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: converter)
    process.arguments = ["convert", "--safari-version", "26", "--input-path", input.path]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0,
        let result = try JSONSerialization.jsonObject(with: data) as? [String: Any],
        let json = result["safariRulesJSON"] as? String, let rules = result["safariRulesCount"] as? Int
    else { throw Failure("ConverterTool failed on \(input.lastPathComponent) (\(process.terminationStatus))") }
    // The JSON must be what WebKit expects: an array with the stated number of rules.
    guard let array = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [Any], array.count == rules else {
        throw Failure("ConverterTool output for \(input.lastPathComponent) is not an array of \(rules) rules")
    }
    return Conversion(
        json: json, rules: rules, discarded: result["discardedSafariRules"] as? Int ?? 0,
        errors: result["errorsCount"] as? Int ?? 0)
}

func megabytes(_ bytes: Int) -> String { String(format: "%.1f MB", Double(bytes) / 1_048_576) }

let converter = try argument("--converter")
let converterLabel = try argument("--converter-label")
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
// their own rule counts.
var sources: [BlocklistManifest.Source] = []
var texts: [String: String] = [:]
for list in BlocklistCatalog.defaults {
    let (data, response) = try await fetch(list.url, maxBytes: BlocklistRefresh.maxListBytes)
    guard let raw = String(data: data, encoding: .utf8), BlocklistRefresh.looksLikeFilterList(raw) else {
        throw Failure("\(list.url) is not a filter list")
    }
    let text = try await FilterListText.expand(raw, base: list.url) { url in
        let (data, _) = try await fetch(url, maxBytes: BlocklistRefresh.maxListBytes)
        guard let text = String(data: data, encoding: .utf8) else { throw Failure("\(url) is not UTF-8") }
        return text
    }
    texts[list.id] = text
    let file = work.appendingPathComponent("\(list.id).txt")
    try text.write(to: file, atomically: true, encoding: .utf8)
    let alone = try convert(file, converter: converter)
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
    let input = work.appendingPathComponent("group-\(group.name).txt")
    try group.listIDs.compactMap { texts[$0] }.joined(separator: "\n").write(
        to: input, atomically: true, encoding: .utf8)
    let result = try convert(input, converter: converter)
    guard result.rules <= BlocklistGrouping.ruleLimit else {
        throw Failure("group \(group.name) has \(result.rules) rules, over WebKit's limit")
    }
    let file = BlocklistManifest.fileName(group: group.name)
    let data = Data(result.json.utf8)
    try data.write(to: output.appendingPathComponent(file))
    manifestGroups.append(
        .init(
            name: group.name, listIDs: group.listIDs, file: file, sha256: RuleListIdentifier.sha256(data),
            rules: result.rules, bytes: data.count, discarded: result.discarded))
    print(
        "group \(group.name): \(result.rules) rules, \(megabytes(data.count)), \(result.errors) rules not convertible; "
            + group.listIDs.joined(separator: " + "))
}

// Group files from an earlier run that this one did not write.
let kept = Set(manifestGroups.map(\.file) + catalogs.map(\.file) + [BlocklistManifest.fileName])
for name in try fileManager.contentsOfDirectory(atPath: output.path)
where name.hasPrefix("blocklist-") && name.hasSuffix(".json") && !kept.contains(name) {
    try fileManager.removeItem(at: output.appendingPathComponent(name))
}

let manifest = BlocklistManifest(
    generated: now, converter: converterLabel, environment: FilterListText.environment.sorted(), lists: sources,
    groups: manifestGroups, catalogs: catalogs)
try BlocklistManifest.encoder.encode(manifest).write(to: output.appendingPathComponent(BlocklistManifest.fileName))
let total = manifestGroups.reduce(0) { $0 + $1.rules }
let bytes = manifestGroups.reduce(0) { $0 + $1.bytes }
print("wrote \(manifestGroups.count) groups, \(total) rules, \(megabytes(bytes)) to \(output.path)")

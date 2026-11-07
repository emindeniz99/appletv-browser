//
//  BlocklistManifest.swift
//  BrowserCore
//
//  What `scripts/blocklists/build.sh` put into the app: each source list with its address, fetch
//  time, digest and rule counts, and each compiled-list input (a group) with its file, digest and
//  rule count. The app names a bundled group's compiled list from the digest here, so a warm
//  launch never reads the JSON at all.
//

import Foundation

public struct BlocklistManifest: Codable, Equatable, Sendable {
    public struct Source: Codable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var url: URL
        public var fetched: Date
        /// SHA-256 of the list as fetched, includes resolved and conditions applied.
        public var sha256: String
        public var version: String?
        public var etag: String?
        public var lastModified: String?
        /// From the list's `! Expires:` line.
        public var expires: TimeInterval?
        /// Rule lines in the list.
        public var sourceRules: Int
        /// WebKit rules the list makes when converted on its own.
        public var convertedRules: Int

        public init(
            id: String, title: String, url: URL, fetched: Date, sha256: String, version: String? = nil,
            etag: String? = nil, lastModified: String? = nil, expires: TimeInterval? = nil, sourceRules: Int,
            convertedRules: Int
        ) {
            self.id = id
            self.title = title
            self.url = url
            self.fetched = fetched
            self.sha256 = sha256
            self.version = version
            self.etag = etag
            self.lastModified = lastModified
            self.expires = expires
            self.sourceRules = sourceRules
            self.convertedRules = convertedRules
        }
    }

    public struct Group: Codable, Equatable, Sendable {
        public var name: String
        public var listIDs: [String]
        /// The JSON's file name in the bundle.
        public var file: String
        /// SHA-256 of that file.
        public var sha256: String
        public var rules: Int
        public var bytes: Int
        /// Rules the converter could not translate (scriptlets, extended CSS and the like).
        public var discarded: Int
        /// The advanced rules' file in the bundle (`blocklist-<group>-advanced.txt`), its
        /// SHA-256 and its rule count; nil when the group has none.
        public var advancedFile: String?
        public var advancedSHA256: String?
        public var advancedRules: Int?

        public init(
            name: String, listIDs: [String], file: String, sha256: String, rules: Int, bytes: Int, discarded: Int,
            advancedFile: String? = nil, advancedSHA256: String? = nil, advancedRules: Int? = nil
        ) {
            self.name = name
            self.listIDs = listIDs
            self.file = file
            self.sha256 = sha256
            self.rules = rules
            self.bytes = bytes
            self.discarded = discarded
            self.advancedFile = advancedFile
            self.advancedSHA256 = advancedSHA256
            self.advancedRules = advancedRules
        }
    }

    public struct Catalog: Codable, Equatable, Sendable {
        public var url: URL
        public var file: String
        public var fetched: Date
        public var sha256: String

        public init(url: URL, file: String, fetched: Date, sha256: String) {
            self.url = url
            self.file = file
            self.fetched = fetched
            self.sha256 = sha256
        }
    }

    public var generated: Date
    /// The converter and how it was run, e.g. "SafariConverterLib 1cfdcaf (v4.3.1), Safari 26".
    public var converter: String
    /// The preprocessor tokens the lists were read with.
    public var environment: [String]
    public var lists: [Source]
    public var groups: [Group]
    public var catalogs: [Catalog]

    public init(
        generated: Date, converter: String, environment: [String], lists: [Source], groups: [Group], catalogs: [Catalog]
    ) {
        self.generated = generated
        self.converter = converter
        self.environment = environment
        self.lists = lists
        self.groups = groups
        self.catalogs = catalogs
    }

    /// The manifest's file name next to the group files.
    public static let fileName = "blocklist-manifest.json"

    /// The file name of a group's JSON.
    public static func fileName(group: String) -> String { "blocklist-\(group).json" }

    /// The file name of a group's advanced rules.
    public static func advancedFileName(group: String) -> String { "blocklist-\(group)-advanced.txt" }

    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

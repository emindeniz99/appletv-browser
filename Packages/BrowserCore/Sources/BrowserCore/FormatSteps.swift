//
//  FormatSteps.swift
//  BrowserCore
//
//  How a versioned JSON document reaches this build's format (docs/storage.md, Migrations): a
//  backup file (`version`), an iCloud value (`v`) and a PIN record (`v`, none in version 1). Each
//  has a `JSONFormat`: the version this build writes, and one step per change from N to N + 1. A
//  document of an older version runs every step from its own, in order, before it is decoded; a
//  newer one is refused, so an older build never half reads, applies or writes over it. The
//  suites' own format numbers are `StoreFormat` in BrowserStore.
//

import Foundation

/// One change of a JSON document's format, from version `from` to `from + 1`. A step that cannot
/// keep a part drops that part on purpose (removes it from the object); there is no step that
/// refuses the whole document.
public struct JSONStep: Sendable {
    public let from: Int
    /// Why the format changed: the commit's reason, in one sentence.
    public let why: String
    let change: @Sendable (inout [String: Any]) throws -> Void

    public init(from: Int, why: String, change: @escaping @Sendable (inout [String: Any]) throws -> Void) {
        self.from = from
        self.why = why
        self.change = change
    }
}

public struct JSONFormat: Sendable {
    /// The top-level key that holds the version.
    public let key: String
    /// The version this build writes and the newest it reads.
    public let current: Int
    /// The version of a document without `key`; nil when the key is required.
    public let missing: Int?
    /// One per change, in order, the last one from `current - 1`.
    public let steps: [JSONStep]

    public init(key: String, current: Int, missing: Int? = nil, steps: [JSONStep] = []) {
        self.key = key
        self.current = current
        self.missing = missing
        self.steps = steps
    }

    /// The oldest version this build reads.
    public var oldest: Int { steps.first?.from ?? current }

    /// Whether the steps run without a gap from `oldest` to `current`. A test holds every format of
    /// the app to it.
    public var isWhole: Bool {
        steps.enumerated().allSatisfy { $0.element.from == oldest + $0.offset } && oldest + steps.count == current
    }

    public enum Problem: Error, Equatable, Sendable {
        /// Not a JSON object, a version that is not a number, or a step that threw.
        case damaged
        /// Written by a newer build.
        case newer(Int)
        /// Older than the oldest version a step starts from.
        case tooOld(Int)
    }

    /// The version `data` says it is, `missing` when it has no `key`; nil when that does not read.
    public func version(of data: Data) -> Int? {
        let decoder = JSONDecoder()
        guard let name = VersionHead.keyName else { return nil }
        decoder.userInfo[name] = key
        guard let head = try? decoder.decode(VersionHead.self, from: data) else { return nil }
        switch head.value {
        case .number(let version): return version
        case .absent: return missing
        case .other: return nil
        }
    }

    /// `data` in this build's format: as it is when it is already (no copy is made), else with
    /// every step from its version run in order, the version written after each.
    public func upgrade(_ data: Data) -> Result<Data, Problem> {
        guard let found = version(of: data) else { return .failure(.damaged) }
        if found == current { return .success(data) }
        if found > current { return .failure(.newer(found)) }
        guard found >= oldest else { return .failure(.tooOld(found)) }
        guard var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure(.damaged)
        }
        for step in steps where step.from >= found {
            do {
                try step.change(&object)
            } catch {
                return .failure(.damaged)
            }
            object[key] = step.from + 1
        }
        guard let upgraded = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return .failure(.damaged)
        }
        return .success(upgraded)
    }
}

/// Reads only the version key of a document (named in `userInfo`), whatever else it holds.
private struct VersionHead: Decodable {
    static let keyName = CodingUserInfoKey(rawValue: "FormatSteps.key")

    enum Value {
        case number(Int)
        case absent, other
    }
    let value: Value

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: any Decoder) throws {
        let name = Self.keyName.flatMap { decoder.userInfo[$0] as? String } ?? "v"
        let container = try decoder.container(keyedBy: Key.self)
        let key = Key(stringValue: name)
        if !container.contains(key) {
            value = .absent
        } else if let number = try? container.decode(Int.self, forKey: key) {
            value = .number(number)
        } else {
            value = .other
        }
    }
}

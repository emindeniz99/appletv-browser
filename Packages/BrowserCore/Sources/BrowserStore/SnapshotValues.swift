//
//  SnapshotValues.swift
//  BrowserStore
//
//  SwiftData hands a data store each record as a `DefaultSnapshot`, whose values are reachable only
//  through Codable. These two read them out as plain values and make a snapshot from plain values,
//  one level deep (a snapshot is a flat keyed container of the model's properties and its
//  `persistentIdentifier`), with no JSON in between: `CompactDataStore` keeps the values in
//  columns and builds snapshots only for the records a fetch returns.
//

import Foundation

/// Captures what a snapshot writes, values as they are; a nil value is left out.
final class SnapshotEncoder: Encoder {
    var codingPath: [any CodingKey] = []
    var userInfo: [CodingUserInfoKey: Any] = [:]
    var values: [String: Any] = [:]

    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        KeyedEncodingContainer(Container<Key>(encoder: self))
    }
    func unkeyedContainer() -> any UnkeyedEncodingContainer { fatalError("A snapshot has no unkeyed container") }
    func singleValueContainer() -> any SingleValueEncodingContainer { fatalError("A snapshot has no single value") }

    struct Container<Key: CodingKey>: KeyedEncodingContainerProtocol {
        let encoder: SnapshotEncoder
        var codingPath: [any CodingKey] { [] }
        mutating func encodeNil(forKey key: Key) throws { encoder.values[key.stringValue] = nil }
        mutating func encode<T: Encodable>(_ value: T, forKey key: Key) throws {
            encoder.values[key.stringValue] = value
        }
        mutating func nestedContainer<NestedKey: CodingKey>(keyedBy keyType: NestedKey.Type, forKey key: Key)
            -> KeyedEncodingContainer<NestedKey>
        { fatalError("A snapshot nests nothing: \(key.stringValue)") }
        mutating func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
            fatalError("A snapshot nests nothing")
        }
        mutating func superEncoder() -> any Encoder { encoder }
        mutating func superEncoder(forKey key: Key) -> any Encoder { encoder }
    }
}

/// Serves a snapshot its values from a dictionary; a missing key reads as nil.
final class SnapshotDecoder: Decoder {
    var codingPath: [any CodingKey] = []
    var userInfo: [CodingUserInfoKey: Any] = [:]
    let values: [String: Any]
    init(_ values: [String: Any]) { self.values = values }

    static let unsupported = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "not a snapshot"))

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        KeyedDecodingContainer(Container<Key>(decoder: self))
    }
    func unkeyedContainer() throws -> any UnkeyedDecodingContainer { throw SnapshotDecoder.unsupported }
    func singleValueContainer() throws -> any SingleValueDecodingContainer { throw SnapshotDecoder.unsupported }

    struct Container<Key: CodingKey>: KeyedDecodingContainerProtocol {
        let decoder: SnapshotDecoder
        var codingPath: [any CodingKey] { [] }
        var allKeys: [Key] { decoder.values.keys.compactMap { Key(stringValue: $0) } }
        func contains(_ key: Key) -> Bool { decoder.values[key.stringValue] != nil }
        func decodeNil(forKey key: Key) throws -> Bool {
            decoder.values[key.stringValue] == nil
        }
        func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
            guard let value = decoder.values[key.stringValue] as? T else {
                throw DecodingError.keyNotFound(key, .init(codingPath: [], debugDescription: "\(T.self)"))
            }
            return value
        }
        func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws
            -> KeyedDecodingContainer<NestedKey>
        { throw SnapshotDecoder.unsupported }
        func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
            throw SnapshotDecoder.unsupported
        }
        func superDecoder() throws -> any Decoder { decoder }
        func superDecoder(forKey key: Key) throws -> any Decoder { decoder }
    }
}

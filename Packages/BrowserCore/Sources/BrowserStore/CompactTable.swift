//
//  CompactTable.swift
//  BrowserStore
//
//  One model type's records in memory, a typed array per property, as `CompactDataStore` keeps
//  them between launches' loads and writes. A fetch filters (`RowPredicate`), sorts, offsets and
//  limits here and builds snapshots only for what it returns; SwiftData's own in-memory fallback
//  (`DataStoreError.preferInMemoryFilter`) was measured on the Mac to ignore `fetchLimit` (a limit
//  of 8 returned 1,111 records) and to take 290 ms a query over 20,000 visits, building a model
//  for every record.
//

import Foundation

/// One property's values, a row each.
protocol TableColumn: AnyObject {
    var count: Int { get }
    func value(at row: Int) -> Any
    /// Sets the row's value; nil, or a value of another type, sets the column's default.
    func set(_ value: Any?, at row: Int)
    func append(_ value: Any?)
    /// Moves the last row's value to `row` and drops the last row.
    func moveLast(to row: Int)
    func removeAll()
    func compare(_ first: Int, _ second: Int) -> ComparisonResult
    /// `rows` sorted by this column, stably, so a sort by several columns can run from the last.
    func stablySorted(_ rows: [Int], ascending: Bool) -> [Int]
}

final class Column<Value>: TableColumn {
    var values: [Value] = []
    private let fallback: Value
    private let order: (Value, Value) -> ComparisonResult
    private let sorter: ([Value], [Int], Bool) -> [Int]

    init(fallback: Value, order: @escaping (Value, Value) -> ComparisonResult) {
        self.fallback = fallback
        self.order = order
        sorter = { values, rows, ascending in
            rows.sorted {
                ascending
                    ? order(values[$0], values[$1]) == .orderedAscending
                    : order(values[$1], values[$0]) == .orderedAscending
            }
        }
    }

    private init(
        fallback: Value, order: @escaping (Value, Value) -> ComparisonResult,
        sorter: @escaping ([Value], [Int], Bool) -> [Int]
    ) {
        self.fallback = fallback
        self.order = order
        self.sorter = sorter
    }

    func stablySorted(_ rows: [Int], ascending: Bool) -> [Int] { sorter(values, rows, ascending) }

    var count: Int { values.count }
    func value(at row: Int) -> Any { values[row] }
    func set(_ value: Any?, at row: Int) { values[row] = (value as? Value) ?? fallback }
    func append(_ value: Any?) { values.append((value as? Value) ?? fallback) }
    func moveLast(to row: Int) {
        let last = values.removeLast()
        if row < values.count { values[row] = last }
    }
    func removeAll() { values.removeAll() }
    func compare(_ first: Int, _ second: Int) -> ComparisonResult { order(values[first], values[second]) }
}

extension Column where Value: Comparable {
    /// A column of comparable values, sorted with the type's own `<` (Swift's sort is stable).
    convenience init(_ fallback: Value) {
        self.init(
            fallback: fallback,
            order: { $0 < $1 ? .orderedAscending : ($0 == $1 ? .orderedSame : .orderedDescending) },
            sorter: { values, rows, ascending in
                ascending ? rows.sorted { values[$0] < values[$1] } : rows.sorted { values[$1] < values[$0] }
            })
    }
}

extension Column {
    /// An optional column: nil sorts first.
    static func optional<Wrapped: Comparable>(_: Wrapped.Type) -> Column<Wrapped?> where Value == Wrapped? {
        Column<Wrapped?>(fallback: nil) { first, second in
            switch (first, second) {
            case (nil, nil): .orderedSame
            case (nil, _): .orderedAscending
            case (_, nil): .orderedDescending
            case (let first?, let second?):
                first < second ? .orderedAscending : first == second ? .orderedSame : .orderedDescending
            }
        }
    }

    /// A column that is never sorted on (data, identifiers).
    static func unordered(_ fallback: Value) -> Column<Value> { Column(fallback: fallback) { _, _ in .orderedSame } }
}

/// The records of one entity.
final class Table {
    let entity: String
    /// Property name to its column.
    let columns: [String: TableColumn]
    /// Key path to property name, for predicates and sort descriptors.
    let keyPaths: [AnyKeyPath: String]
    /// Each row's primary key, given when the row came in (at a load or an insert); it lasts the
    /// run, so it is never stored.
    private(set) var keys: [Int] = []
    private(set) var rowOfKey: [Int: Int] = [:]
    private var nextKey = 1
    /// Bumped at every change, so a cached sort order knows when it is stale.
    private(set) var revision = 0
    private var sortCache: [String: (revision: Int, order: [Int])] = [:]
    /// Folded copies of string columns a search has read, kept up to date row by row.
    private var foldCache: [String: [String]] = [:]

    init(entity: String, columns: [String: TableColumn], keyPaths: [AnyKeyPath: String]) {
        self.entity = entity
        self.columns = columns
        self.keyPaths = keyPaths
    }

    var count: Int { keys.count }

    func column<Value>(_ name: String, _: Value.Type = Value.self) -> Column<Value> {
        // The columns are declared once per entity (`StoreTables`); a wrong name or type is a bug.
        columns[name] as! Column<Value>
    }

    /// Adds a row with `values` (property name to value); returns its key.
    @discardableResult
    func insert(_ values: [String: Any]) -> Int {
        let key = nextKey
        nextKey += 1
        rowOfKey[key] = keys.count
        keys.append(key)
        for (name, column) in columns { column.append(values[name]) }
        refold(row: keys.count - 1)
        changed()
        return key
    }

    /// Gives keys to `count` rows already appended to every column (a load).
    func adoptAppendedRows(_ count: Int) {
        for _ in 0..<count {
            rowOfKey[nextKey] = keys.count
            keys.append(nextKey)
            nextKey += 1
        }
        changed()
    }

    func update(key: Int, _ values: [String: Any]) {
        guard let row = rowOfKey[key] else { return }
        for (name, column) in columns { column.set(values[name], at: row) }
        refold(row: row)
        changed()
    }

    func delete(key: Int) {
        guard let row = rowOfKey.removeValue(forKey: key) else { return }
        let last = keys.count - 1
        for column in columns.values { column.moveLast(to: row) }
        let movedKey = keys.removeLast()
        if row < last {
            keys[row] = movedKey
            rowOfKey[movedKey] = row
        }
        for (name, var folded) in foldCache where !folded.isEmpty {
            let moved = folded.removeLast()
            if row < folded.count { folded[row] = moved }
            foldCache[name] = folded
        }
        changed()
    }

    func removeAll() {
        for column in columns.values { column.removeAll() }
        keys.removeAll()
        rowOfKey.removeAll()
        foldCache.removeAll()
        changed()
    }

    func values(at row: Int) -> [String: Any] {
        var values: [String: Any] = [:]
        for (name, column) in columns {
            let value = column.value(at: row)
            // An optional column's nil is left out, as a snapshot leaves it out.
            if let optional = value as? OptionalValue, optional.isNil { continue }
            values[name] = value
        }
        return values
    }

    /// The rows in the order `sortBy` asks (property name, ascending), cached until the next change.
    func sortedRows(_ sortBy: [(name: String, ascending: Bool)]) -> [Int] {
        let cacheKey = sortBy.map { "\($0.name)\($0.ascending ? "+" : "-")" }.joined(separator: ",")
        if let cached = sortCache[cacheKey], cached.revision == revision { return cached.order }
        // From the last key to the first, each a stable sort, starting from the order the rows came
        // in: ties keep it, which for history is the order the pages were first visited.
        var rows = Array(keys.indices).sorted { keys[$0] < keys[$1] }
        for item in sortBy.reversed() {
            guard let column = columns[item.name] else { continue }
            rows = column.stablySorted(rows, ascending: item.ascending)
        }
        sortCache[cacheKey] = (revision, rows)
        return rows
    }

    /// A string column's values folded as `RowFold` folds a query, cached until the next change;
    /// nil for a column that is not text.
    func folded(_ name: String?, row: Int) -> String? {
        guard let name else { return nil }
        if let cached = foldCache[name], cached.count == keys.count { return cached[row] }
        guard let column = columns[name] as? Column<String> else { return nil }
        let values = column.values.map(Self.fold)
        foldCache[name] = values
        return values[row]
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Adds the folded values of rows a load just appended, folded off the main actor.
    func appendFolded(_ name: String, _ values: [String], appended: Int) {
        if (foldCache[name]?.count ?? 0) == keys.count - appended {
            foldCache[name, default: []] += values
        } else {
            foldCache[name] = nil
        }
    }

    private func refold(row: Int) {
        for (name, var folded) in foldCache {
            guard let column = columns[name] as? Column<String> else { continue }
            if row < folded.count {
                folded[row] = Self.fold(column.values[row])
            } else {
                folded.append(Self.fold(column.values[row]))
            }
            foldCache[name] = folded
        }
    }

    private func changed() {
        revision &+= 1
    }
}

/// Lets `Table.values(at:)` tell an optional column's nil from a value.
protocol OptionalValue { var isNil: Bool { get } }
extension Optional: OptionalValue { var isNil: Bool { self == nil } }

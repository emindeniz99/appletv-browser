//
//  RowPredicate.swift
//  BrowserStore
//
//  Evaluates a SwiftData `#Predicate` against a row of a `Table` rather than a model, so a fetch
//  makes no model for a record it does not return. A predicate is a tree of Foundation's
//  `PredicateExpressions`; each kind the store's queries use conforms to `RowExpression` below, and
//  a predicate with any other kind is refused (`DataStoreError.invalidPredicate`), loudly, rather
//  than answered wrong. The store's tests run every query it makes.
//

import Foundation
import SwiftData
import Synchronization

/// One row of a table, as a predicate reads it.
struct RowReader {
    let table: Table
    let row: Int
    let identifier: () throws -> PersistentIdentifier

    func value(_ keyPath: AnyKeyPath) throws -> Any {
        guard let name = table.keyPaths[keyPath] else { throw DataStoreError.invalidPredicate }
        if name == Table.identifierName { return try identifier() }
        guard let column = table.columns[name] else { throw DataStoreError.invalidPredicate }
        return column.value(at: row)
    }
}

extension Table {
    /// The name `keyPaths` gives a model's `persistentModelID`.
    static let identifierName = "#id"
}

protocol RowExpression<Output>: PredicateExpression {
    associatedtype Output
    func evaluate(row: RowReader) throws -> Output
}

/// The predicate's own variable: a key path on it reads the row.
protocol RowVariable {}
extension PredicateExpressions.Variable: RowVariable {}

enum RowPredicate {
    /// A test for rows, or nil for "every row"; throws when the predicate uses a kind of
    /// expression this store does not evaluate.
    static func make<Model>(_ predicate: Predicate<Model>?) throws -> ((RowReader) throws -> Bool)? {
        guard let predicate else { return nil }
        guard let expression = predicate.expression as? any RowExpression<Bool> else {
            throw DataStoreError.invalidPredicate
        }
        return { try expression.evaluate(row: $0) }
    }
}

extension PredicateExpressions.KeyPath: RowExpression where Root: RowVariable {
    func evaluate(row: RowReader) throws -> Output {
        guard let value = try row.value(keyPath) as? Output else { throw DataStoreError.invalidPredicate }
        return value
    }
}

extension PredicateExpressions.Value: RowExpression {
    func evaluate(row: RowReader) throws -> Output { value }
}

extension PredicateExpressions.NilLiteral: RowExpression {
    func evaluate(row: RowReader) throws -> Wrapped? { nil }
}

extension PredicateExpressions.Equal: RowExpression where LHS: RowExpression, RHS: RowExpression {
    func evaluate(row: RowReader) throws -> Bool { try lhs.evaluate(row: row) == rhs.evaluate(row: row) }
}

extension PredicateExpressions.NotEqual: RowExpression where LHS: RowExpression, RHS: RowExpression {
    func evaluate(row: RowReader) throws -> Bool { try lhs.evaluate(row: row) != rhs.evaluate(row: row) }
}

extension PredicateExpressions.Conjunction: RowExpression where LHS: RowExpression, RHS: RowExpression {
    func evaluate(row: RowReader) throws -> Bool { try lhs.evaluate(row: row) && rhs.evaluate(row: row) }
}

extension PredicateExpressions.Disjunction: RowExpression where LHS: RowExpression, RHS: RowExpression {
    func evaluate(row: RowReader) throws -> Bool { try lhs.evaluate(row: row) || rhs.evaluate(row: row) }
}

extension PredicateExpressions.Negation: RowExpression where Wrapped: RowExpression {
    func evaluate(row: RowReader) throws -> Bool { try !wrapped.evaluate(row: row) }
}

extension PredicateExpressions.Comparison: RowExpression where LHS: RowExpression, RHS: RowExpression {
    func evaluate(row: RowReader) throws -> Bool {
        let first = try lhs.evaluate(row: row)
        let second = try rhs.evaluate(row: row)
        switch op {
        case .lessThan: return first < second
        case .lessThanOrEqual: return first <= second
        case .greaterThan: return first > second
        case .greaterThanOrEqual: return first >= second
        @unknown default: throw DataStoreError.invalidPredicate
        }
    }
}

extension PredicateExpressions.StringLocalizedStandardContains: RowExpression
where Root: RowExpression, Other: RowExpression {
    func evaluate(row: RowReader) throws -> Bool {
        // A column against a constant, the address bar's search: both folded once (case and
        // diacritics, as `localizedStandardContains` ignores them), then a plain search. Over
        // 20,000 visits that matched nothing, `localizedStandardContains` took 67 ms on the Mac.
        if let column = root as? any RowColumnPath, let constant = other as? any RowConstant,
            let text = constant.constantValue as? String,
            let folded = row.table.folded(column.name(in: row.table), row: row.row)
        {
            return RowFold.contains(folded, RowFold.fold(text))
        }
        return try root.evaluate(row: row).localizedStandardContains(other.evaluate(row: row))
    }
}

/// A key path straight off the predicate's variable: the column it reads.
protocol RowColumnPath { func name(in table: Table) -> String? }
extension PredicateExpressions.KeyPath: RowColumnPath where Root: RowVariable {
    func name(in table: Table) -> String? { table.keyPaths[keyPath] }
}

protocol RowConstant { var constantValue: Any { get } }
extension PredicateExpressions.Value: RowConstant { var constantValue: Any { value } }

/// Case- and diacritic-folded text, as the store searches it; the last query folded is kept.
enum RowFold {
    private static let last = Mutex<(text: String, folded: String)>(("", ""))

    /// Whether `needle` is in `haystack`, byte for byte in UTF-8: both are folded, so this matches
    /// what `localizedStandardContains` matches, at a fraction of its cost.
    static func contains(_ haystack: String, _ needle: String) -> Bool {
        var haystack = haystack
        var needle = needle
        return haystack.withUTF8 { hay in
            needle.withUTF8 { pin in
                pin.isEmpty
                    || (hay.count >= pin.count && memmem(hay.baseAddress, hay.count, pin.baseAddress, pin.count) != nil)
            }
        }
    }

    static func fold(_ text: String) -> String {
        last.withLock { last in
            if last.text == text { return last.folded }
            let folded = Table.fold(text)
            last = (text, folded)
            return folded
        }
    }
}

extension PredicateExpressions.SequenceContains: RowExpression
where LHS: RowExpression, RHS: RowExpression {
    func evaluate(row: RowReader) throws -> Bool {
        try sequence.evaluate(row: row).contains(element.evaluate(row: row))
    }
}

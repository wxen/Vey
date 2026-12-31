// SPDX-License-Identifier: MIT
// Copyright (c) 2026 wxen and contributors
#if canImport(Darwin)
import Foundation

/// An in-memory view of one reply table. Give it the visible cell labels.
/// Sorting and filtering return original zero-based data row indices.
public struct ReplyTableIndex: Sendable {
    public enum Kind: String, Sendable { case text, number, date }
    public let header: [String]
    public let rows: [[String]]
    public let kinds: [Kind]
    private let numbers: [[Number?]?]
    private let search: [[String]]

    /// Accept the same column and cell limits as the reply parser.
    public init?(header: [String], rows: [[String]]) {
        guard (2...16).contains(header.count), !rows.isEmpty, rows.count < 256 / header.count,
              rows.allSatisfy({ $0.count == header.count }) else { return nil }
        var remaining = 262_144
        for row in [header] + rows {
            for cell in row {
                remaining -= cell.utf8.count
                guard remaining >= 0 else { return nil }
            }
        }
        self.header = header
        self.rows = rows
        search = rows.map { $0.map { $0.lowercased() } }
        var kinds = [Kind]()
        var numbers = [[Number?]?]()
        // Infer a type once from the whole column. A filter cannot change
        // a column of identifiers or mixed units into a column of amounts.
        for column in header.indices {
            let values = rows.map { $0[column] }
            let defined = values.filter { !$0.isEmpty }
            let keys = values.map(Number.init)
            if !defined.isEmpty && keys.compactMap({ $0 }).count == defined.count {
                kinds.append(.number)
                numbers.append(keys)
            } else {
                kinds.append(!defined.isEmpty && defined.allSatisfy(Self.isDate) ? .date : .text)
                numbers.append(nil)
            }
        }
        self.kinds = kinds
        self.numbers = numbers
    }

    /// With no column selected, keep source order. Empty cells sort last
    /// and ties stay in source order in both directions.
    public func indices(matching query: String = "", sortedBy column: Int? = nil,
                        descending: Bool = false) -> [Int] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let selected = rows.indices.filter { index in
            needle.isEmpty || search[index].contains { $0.range(of: needle, options: .literal) != nil }
        }
        guard let column, header.indices.contains(column) else { return selected }
        let keys = numbers[column]
        return selected.sorted { a, b in
            let lhs = rows[a][column], rhs = rows[b][column]
            if lhs.isEmpty != rhs.isEmpty { return rhs.isEmpty }
            if lhs.isEmpty { return a < b }
            if let x = keys?[a], let y = keys?[b] {
                if x == y { return a < b }
                return descending ? y < x : x < y
            }
            // Valid fixed-width Gregorian dates already sort in this order.
            if lhs.utf8.elementsEqual(rhs.utf8) { return a < b }
            return descending ? rhs.utf8.lexicographicallyPrecedes(lhs.utf8)
                              : lhs.utf8.lexicographicallyPrecedes(rhs.utf8)
        }
    }

    /// No floating-point conversion, locale guessing or coercion of units.
    /// Drop fractional zeroes so equal decimal spellings keep their order.
    private struct Number: Comparable, Sendable {
        private let negative: Bool
        private let whole: ArraySlice<UInt8>
        private let fraction: ArraySlice<UInt8>

        init?(_ value: String) {
            var bytes = ArraySlice(value.utf8)
            let sign = bytes.first == 45
            if sign { bytes.removeFirst() }
            let point = bytes.firstIndex(of: 46) ?? bytes.endIndex
            let integral = bytes[..<point]
            guard !integral.isEmpty, integral.count == 1 || integral.first != 48,
                  integral.allSatisfy({ (48...57).contains($0) }) else { return nil }
            var decimal = bytes[point...]
            if !decimal.isEmpty {
                decimal.removeFirst()
                guard !decimal.isEmpty, decimal.allSatisfy({ (48...57).contains($0) }) else { return nil }
                while decimal.last == 48 { decimal.removeLast() }
            }
            whole = integral
            fraction = decimal
            negative = sign && (integral.first != 48 || !decimal.isEmpty)
        }

        static func < (lhs: Self, rhs: Self) -> Bool {
            if lhs.negative != rhs.negative { return lhs.negative }
            let x = lhs.negative ? rhs : lhs, y = lhs.negative ? lhs : rhs
            if x.whole.count != y.whole.count { return x.whole.count < y.whole.count }
            if x.whole != y.whole { return x.whole.lexicographicallyPrecedes(y.whole) }
            return x.fraction.lexicographicallyPrecedes(y.fraction)
        }
    }

    private static func isDate(_ value: String) -> Bool {
        guard value.utf8.count == 10 else { return false }
        let s = Array(value.utf8)
        guard s[4] == 45, s[7] == 45 else { return false }
        func part(_ range: Range<Int>) -> Int {
            var number = 0
            for i in range {
                guard (48...57).contains(s[i]) else { return -1 }
                number = 10 * number + Int(s[i] - 48)
            }
            return number
        }
        let year = part(0..<4), month = part(5..<7), day = part(8..<10)
        guard year > 0, (1...12).contains(month), day > 0 else { return false }
        let leap = year.isMultiple(of: 400) || (year.isMultiple(of: 4) && !year.isMultiple(of: 100))
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day <= lengths[month - 1]
    }
}
#endif

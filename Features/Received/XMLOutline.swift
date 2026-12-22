import Foundation
import PayDayCore

/// An XML file as rows that open and close: every element and attribute once, the children of one row side by side.
///
/// It is flat because a file can hold hundreds of thousands of elements, and a list only ever asks for the rows of the
/// branches a person has opened.
struct XMLOutline: Sendable {
    struct Row: Sendable, Equatable {
        let name: String
        let value: String
        /// Attributes of an element that has a text and nothing else, such as the currency of an amount.
        let remark: String
        let parent: Int
        fileprivate(set) var children: Range<Int>
    }

    private(set) var rows: [Row]

    /// Longer values are pictures and files written as text, which nobody reads.
    static let longestShownValue = 300

    init(_ root: XMLTree) {
        rows = [Self.row(root, parent: -1)]
        var pending = [(element: root, row: 0)][...]
        while let next = pending.popFirst() {
            let start = rows.count
            if !Self.isPlain(next.element) {
                rows += next.element.attributes.sorted { $0.key < $1.key }.map {
                    Row(name: "@\($0.key)", value: $0.value, remark: "", parent: next.row, children: 0..<0)
                }
            }
            for child in next.element.children {
                pending.append((child, rows.count))
                rows.append(Self.row(child, parent: next.row))
            }
            rows[next.row].children = start..<rows.count
        }
    }

    /// A text without anything below it, so its attributes fit behind it.
    private static func isPlain(_ element: XMLTree) -> Bool {
        element.children.isEmpty && !element.text.isEmpty
    }

    private static func row(_ element: XMLTree, parent: Int) -> Row {
        let remark = isPlain(element) ? element.attributes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") : ""
        return Row(name: element.name, value: element.text, remark: remark, parent: parent, children: 0..<0)
    }

    /// The rows open at first: whole levels from the top, for as long as they fit about one screen.
    func openedAtFirst(fitting limit: Int = 40) -> Set<Int> {
        var opened: Set<Int> = []
        var level = [0]
        var visible = 1
        while !level.isEmpty {
            let parents = level.filter { !rows[$0].children.isEmpty }
            let below = parents.flatMap { Array(rows[$0].children) }
            guard !below.isEmpty, opened.isEmpty || visible + below.count <= limit else { break }
            opened.formUnion(parents)
            visible += below.count
            level = below
        }
        return opened
    }

    /// The names of everything `row` stands in, from the outside in.
    func path(of row: Int) -> [String] {
        var names: [String] = []
        var current = rows[row].parent
        while current >= 0 {
            names.append(rows[current].name)
            current = rows[current].parent
        }
        return names.reversed()
    }

    /// The first `limit` rows whose name or value contains `words`, whatever their case and accents.
    func found(_ words: String, limit: Int = 300) -> [Int] {
        var found: [Int] = []
        for (index, row) in rows.enumerated() {
            if index % 2_000 == 0, Task.isCancelled { return [] }
            guard Self.contains(row.name, words) || Self.contains(String(row.value.prefix(Self.longestSearchedValue)), words) else { continue }
            found.append(index)
            if found.count == limit { break }
        }
        return found
    }

    private static let longestSearchedValue = 5_000

    private static func contains(_ text: String, _ words: String) -> Bool {
        text.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

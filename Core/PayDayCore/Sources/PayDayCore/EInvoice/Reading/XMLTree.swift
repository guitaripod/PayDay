import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// One element of a parsed XML file: its local name, its attributes, its own text and its children.
///
/// Names are matched without their namespace. Invoice files pick any prefix they like, and ZUGFeRD 1 files use other
/// namespaces than today's, while no two elements an invoice needs share a local name under one parent.
public struct XMLTree: Sendable, Equatable {
    public let name: String
    public let attributes: [String: String]
    public fileprivate(set) var text = ""
    public fileprivate(set) var children: [XMLTree] = []

    /// Any XML file as it stands, whether or not it is an invoice.
    public static func read(_ data: Data) throws(EInvoiceReader.Failure) -> XMLTree {
        try XMLTreeParser.parse(data)
    }

    /// The first child with one of `names`, tried in the order they are given.
    func child(_ names: String...) -> XMLTree? {
        for name in names {
            if let found = children.first(where: { $0.name == name }) { return found }
        }
        return nil
    }

    func children(_ name: String) -> [XMLTree] {
        children.filter { $0.name == name }
    }

    /// The first element at the end of `path`, following the first matching child at every step but trying the next
    /// one when a branch does not reach the end.
    func descendant(_ path: String...) -> XMLTree? {
        descendant(path[...])
    }

    private func descendant(_ path: ArraySlice<String>) -> XMLTree? {
        guard let step = path.first else { return self }
        for candidate in children where candidate.name == step {
            if let found = candidate.descendant(path.dropFirst()) { return found }
        }
        return nil
    }

    /// The trimmed text at the end of `path`, or nil when it is missing or blank.
    func text(_ path: String...) -> String? {
        guard let found = descendant(path[...])?.text, !found.isEmpty else { return nil }
        return found
    }

    /// ``text(_:)`` on one line: names and addresses arrive with the line breaks and indents of the file around them.
    func words(_ path: String...) -> String? {
        guard let found = descendant(path[...])?.text, !found.isEmpty else { return nil }
        return found.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// Reads XML into an ``XMLTree``, off the network and within fixed limits: a file that nests or repeats beyond what any
/// invoice needs is refused instead of filling the memory of a phone.
final class XMLTreeParser: NSObject, XMLParserDelegate {
    static let maximumDepth = 64
    static let maximumElements = 500_000

    private var open: [XMLTree] = []
    private var root: XMLTree?
    private var elementCount = 0
    private var exceedsLimits = false

    static func parse(_ data: Data) throws(EInvoiceReader.Failure) -> XMLTree {
        let reader = XMLTreeParser()
        let parser = XMLParser(data: withoutLeadingBlanks(data))
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), let root = reader.root else { throw reader.exceedsLimits ? .tooLarge : .unreadable }
        return root
    }

    /// Mail systems like to put blank lines before the XML declaration, which the XML grammar forbids there.
    private static func withoutLeadingBlanks(_ data: Data) -> Data {
        let blanks: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D]
        guard let start = data.firstIndex(where: { !blanks.contains($0) }), start != data.startIndex else { return data }
        return data[start...]
    }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        elementCount += 1
        guard open.count < Self.maximumDepth, elementCount <= Self.maximumElements else {
            exceedsLimits = true
            return parser.abortParsing()
        }
        open.append(XMLTree(name: elementName, attributes: attributes))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !open.isEmpty else { return }
        open[open.count - 1].text += string
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        guard !open.isEmpty, let string = String(data: block, encoding: .utf8) else { return }
        open[open.count - 1].text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        guard var finished = open.popLast() else { return }
        finished.text = finished.text.trimmed
        guard !open.isEmpty else { return root = finished }
        open[open.count - 1].children.append(finished)
    }
}

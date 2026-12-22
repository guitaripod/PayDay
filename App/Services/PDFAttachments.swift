import CoreGraphics
import Foundation

/// The files embedded in a PDF. A ZUGFeRD or Factur-X invoice is a PDF with its data attached as XML.
enum PDFAttachments {
    struct File {
        let name: String
        let data: Data
    }

    /// Every embedded file, from the name tree PDF readers list and from the associated files PDF/A-3 names, each once.
    static func files(in document: CGPDFDocument) -> [File] {
        guard let catalog = document.catalog else { return [] }
        var specifications: [CGPDFDictionaryRef] = []
        if let names = dictionary("Names", in: catalog), let embedded = dictionary("EmbeddedFiles", in: names) {
            collect(embedded, depth: 0, into: &specifications)
        }
        if let associated = array("AF", in: catalog) {
            for index in 0..<CGPDFArrayGetCount(associated) {
                var specification: CGPDFDictionaryRef?
                if CGPDFArrayGetDictionary(associated, index, &specification), let specification { specifications.append(specification) }
            }
        }
        var files: [File] = []
        for case let file? in specifications.map(file) where !files.contains(where: { $0.name == file.name && $0.data == file.data }) {
            files.append(file)
        }
        return files
    }

    private static let deepestTree = 16

    /// Walks a PDF name tree: `Kids` leads to more nodes, `Names` alternates a key with its file specification.
    private static func collect(_ node: CGPDFDictionaryRef, depth: Int, into specifications: inout [CGPDFDictionaryRef]) {
        guard depth < deepestTree else { return }
        if let kids = array("Kids", in: node) {
            for index in 0..<CGPDFArrayGetCount(kids) {
                var kid: CGPDFDictionaryRef?
                if CGPDFArrayGetDictionary(kids, index, &kid), let kid { collect(kid, depth: depth + 1, into: &specifications) }
            }
        }
        if let names = array("Names", in: node) {
            for index in stride(from: 1, to: CGPDFArrayGetCount(names), by: 2) {
                var specification: CGPDFDictionaryRef?
                if CGPDFArrayGetDictionary(names, index, &specification), let specification { specifications.append(specification) }
            }
        }
    }

    private static func file(_ specification: CGPDFDictionaryRef) -> File? {
        guard let name = string("UF", in: specification) ?? string("F", in: specification),
              let embedded = dictionary("EF", in: specification),
              let stream = stream("F", in: embedded) ?? stream("UF", in: embedded) else { return nil }
        var format = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(stream, &format) as Data? else { return nil }
        return File(name: name, data: data)
    }

    private static func dictionary(_ key: String, in parent: CGPDFDictionaryRef) -> CGPDFDictionaryRef? {
        var value: CGPDFDictionaryRef?
        return CGPDFDictionaryGetDictionary(parent, key, &value) ? value : nil
    }

    private static func array(_ key: String, in parent: CGPDFDictionaryRef) -> CGPDFArrayRef? {
        var value: CGPDFArrayRef?
        return CGPDFDictionaryGetArray(parent, key, &value) ? value : nil
    }

    private static func stream(_ key: String, in parent: CGPDFDictionaryRef) -> CGPDFStreamRef? {
        var value: CGPDFStreamRef?
        return CGPDFDictionaryGetStream(parent, key, &value) ? value : nil
    }

    private static func string(_ key: String, in parent: CGPDFDictionaryRef) -> String? {
        var value: CGPDFStringRef?
        guard CGPDFDictionaryGetString(parent, key, &value), let value else { return nil }
        return CGPDFStringCopyTextString(value) as String?
    }
}

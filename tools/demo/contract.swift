import AppKit

/// Draws the contract the store pictures open, as a PDF of one A4 page.
///
/// Usage: swift contract.swift CONTRACT.json OUT.pdf
struct Contract: Decodable {
    let title: String
    let subject: String
    let parties: String
    let clauses: [[String]]
}

let page = CGRect(x: 0, y: 0, width: 595, height: 842)
let margin: CGFloat = 56

func style(_ size: CGFloat, _ weight: NSFont.Weight, after: CGFloat) -> [NSAttributedString.Key: Any] {
    let paragraph = NSMutableParagraphStyle()
    paragraph.paragraphSpacing = after
    paragraph.lineSpacing = 3
    return [.font: NSFont.systemFont(ofSize: size, weight: weight), .paragraphStyle: paragraph, .foregroundColor: NSColor.black]
}

func text(of contract: Contract) -> NSAttributedString {
    let text = NSMutableAttributedString()
    text.append(NSAttributedString(string: contract.title + "\n", attributes: style(30, .bold, after: 2)))
    text.append(NSAttributedString(string: contract.subject + "\n", attributes: style(18, .medium, after: 20)))
    text.append(NSAttributedString(string: contract.parties + "\n", attributes: style(15, .regular, after: 18)))
    for clause in contract.clauses {
        text.append(NSAttributedString(string: clause[0] + "\n", attributes: style(16, .semibold, after: 3)))
        text.append(NSAttributedString(string: clause[1] + "\n", attributes: style(15, .regular, after: 15)))
    }
    return text
}

let arguments = CommandLine.arguments
let contract = try JSONDecoder().decode(Contract.self, from: Data(contentsOf: URL(fileURLWithPath: arguments[1])))
var box = page
let context = CGContext(URL(fileURLWithPath: arguments[2]) as CFURL, mediaBox: &box, [kCGPDFContextTitle: contract.title] as CFDictionary)!
context.beginPDFPage(nil)
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
text(of: contract).draw(in: page.insetBy(dx: margin, dy: 60))
context.endPDFPage()
context.closePDF()

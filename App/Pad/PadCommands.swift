import PayDayCore
import UIKit

/// The iPad's commands for a keyboard, shown by the system in its menu bar: what starts something in File, the rooms
/// in View.
extension PadRootViewController {
    static func install(in builder: any UIMenuBuilder) {
        let kinds = SellerCountry.ofDevice.kinds
        let create = zip(kinds, [UIKeyModifierFlags.command, [.command, .shift], [.command, .alternate]]).map { kind, keys in
            command(Localized.newTitle(kind), "n", keys, #selector(createCommand(_:)), property: kind.rawValue)
        }
        let file = [
            command(String(localized: "New Client"), "k", [.command, .shift], #selector(addClientCommand)),
            command(ReceivedText.openTitle, "o", .command, #selector(openFileCommand)),
        ]
        let rooms = zip(Room.allCases, 1...).map { room, number in
            command(title(of: room), "\(number)", .command, #selector(goCommand(_:)), property: room.rawValue)
        }
        let find = command(String(localized: "Search Documents", comment: "Menu command that puts the cursor in the search field over the documents"), "f", .command, #selector(searchCommand))
        let settings = command(String(localized: "Settings"), ",", .command, #selector(settingsCommand))
        builder.insertChild(UIMenu(options: .displayInline, children: create + file), atStartOfMenu: .file)
        builder.insertChild(UIMenu(options: .displayInline, children: [settings]), atEndOfMenu: .file)
        builder.insertChild(UIMenu(options: .displayInline, children: rooms + [find]), atStartOfMenu: .view)
    }

    private static func title(of room: Room) -> String {
        switch room {
        case .home: return String(localized: "Home")
        case .documents: return String(localized: "Documents", comment: "Tab with the quotes, invoices and receipts a business wrote")
        case .received: return String(localized: "tab.received", defaultValue: "Received", comment: "Sidebar row and tab with the invoices and files the person was sent; keep it short")
        case .clients: return String(localized: "Clients")
        case .settings: return String(localized: "Settings")
        }
    }

    private static func command(
        _ title: String, _ input: String, _ keys: UIKeyModifierFlags, _ action: Selector, property: String? = nil
    ) -> UIKeyCommand {
        UIKeyCommand(title: title, action: action, input: input, modifierFlags: keys, propertyList: property, discoverabilityTitle: title)
    }

    @objc private func createCommand(_ sender: UIKeyCommand) {
        guard let kind = (sender.propertyList as? String).flatMap(DocumentType.init(rawValue:)) else { return }
        start(kind)
    }

    @objc private func goCommand(_ sender: UIKeyCommand) {
        guard let room = (sender.propertyList as? String).flatMap(Room.init(rawValue:)) else { return }
        go(to: room)
    }

    @objc private func addClientCommand() { addClient() }
    @objc private func openFileCommand() { openFile() }
    @objc private func searchCommand() { searchDocuments() }
    @objc private func settingsCommand() { go(to: .settings) }
}

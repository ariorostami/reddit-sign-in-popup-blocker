import CoreTransferable
import Foundation
import SkerryLogic
import SwiftUI

/// Finds links in what people type and copy.
enum LinkText {
    /// The address when `text` is a link and nothing else. "youtu.be/abc" counts; "AC/DC" and "node.js" don't.
    static func link(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        // Podcast sites write "feed://example.org/rss" and "feed:https://example.org/rss".
        for scheme in ["feed:", "podcast:", "pcast:", "itpc:"] where text.lowercased().hasPrefix(scheme) {
            text = String(text.dropFirst(scheme.count))
            if text.hasPrefix("//") { text = "https:" + text }
            break
        }
        if !text.contains("://") {
            let parts = text.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let ending = parts[0].split(separator: ".").last, ending.count >= 2, ending.count < parts[0].count,
                  ending.allSatisfy(\.isLetter) else { return nil }
            text = "https://" + text
        }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.host()?.contains(".") == true else { return nil }
        return url
    }

    /// The first link in copied text, which may be a whole message.
    static func first(in text: String) -> URL? {
        if let url = link(text) { return url }
        for case .link(_, let url) in TextSegment.split(text) { return url }
        return nil
    }
}

/// What the paste button takes: an address, or text with one in it.
struct PastedLink: Transferable {
    var url: URL?

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (url: URL) in PastedLink(url: url) })
        ProxyRepresentation(importing: { (text: String) in PastedLink(url: LinkText.first(in: text)) })
    }
}

/// Opens a copied link. This is the system's own button, so the clipboard is read only when it is tapped.
struct PasteLinkButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        PasteButton(payloadType: PastedLink.self) { pasted in
            if let url = pasted.compactMap(\.url).first {
                app.openLink(url, fallsBackToBrowser: false)
            } else {
                app.show("There is no link in what you copied", symbol: "link")
            }
        }
        .buttonBorderShape(.roundedRectangle(radius: 12))
        .tint(Theme.tide)
        .accessibilityHint("Opens the link you copied")
        .accessibilityIdentifier("explore.paste")
    }
}

import Foundation
import SkerryLogic
import SwiftUI

/// A tab of the panel under the picture.
enum PanelTab: String, CaseIterable, Hashable {
    case description, chapters, segments, comments, related, queue

    /// The setting that hides it. The queue has none, because it is the only way to see what plays next.
    var section: DetailSection? { DetailSection(rawValue: rawValue) }

    var title: String {
        switch self {
        case .description: "About"
        case .chapters: "Chapters"
        case .segments: "Segments"
        case .comments: "Comments"
        case .related: "Related"
        case .queue: "Queue"
        }
    }
}

extension View {
    /// A row of the panel that stands on its own, without a hairline.
    func panelRow() -> some View { plainRow().listRowSeparator(.hidden) }
}

/// A symbol, or a short text, that opens a menu. The counterpart of `IconButton`.
struct PanelMenu<Content: View>: View {
    private let title: String
    private let symbol: String
    private let text: String?
    private let value: String
    private let content: Content

    /// `text` is shown in place of the symbol. VoiceOver reads `title` and `value`.
    init(_ title: String, symbol: String, text: String? = nil, value: String = "", @ViewBuilder content: () -> Content) {
        self.title = title; self.symbol = symbol; self.text = text; self.value = value; self.content = content()
    }

    var body: some View {
        Menu { content } label: {
            Group {
                if let text { Text(text).font(.body.weight(.semibold).monospacedDigit()) } else { Image(systemName: symbol) }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}

/// Times of segments, to a tenth of a second.
enum PanelTime {
    /// "1:20" or "1:20.5"
    static func text(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds < 1e9 else { return Format.duration(seconds) }
        let tenths = Int((max(seconds, 0) * 10).rounded())
        let whole = Format.duration(Double(tenths / 10))
        return tenths % 10 == 0 ? whole : "\(whole).\(tenths % 10)"
    }

    /// Reads "80", "1:20", "1:20.5" or "1:02:03". Nil for anything else.
    static func seconds(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).replacing(",", with: ".").split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count), let last = parts.last else { return nil }
        var total = 0.0
        for part in parts.dropLast() {
            guard let value = Int(part), value >= 0, value < 100_000 else { return nil }
            total = total * 60 + Double(value)
        }
        guard last.allSatisfy({ $0.isNumber || $0 == "." }), let value = Double(last), value < (parts.count == 1 ? 1e8 : 60) else { return nil }
        return total * 60 + value
    }

    /// "1:20 to 1:35, 15 seconds"
    static func range(_ start: Double, _ end: Double) -> String {
        let length = (end - start).formatted(.number.precision(.fractionLength(0...1)))
        return "\(text(start)) to \(text(end)), \(length) \(length == "1" ? "second" : "seconds")"
    }
}

/// "1 view", "204,000 views"
func panelCount(_ count: Int, _ one: String) -> String { "\(count.formatted()) \(one)\(count == 1 ? "" : "s")" }

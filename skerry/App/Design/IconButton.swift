import SwiftUI

/// A symbol that acts as a button. The whole 44-point square reacts, VoiceOver reads `title`, and with very large text a long press shows it big.
/// Size and colour come from `.font` and `.foregroundStyle` around it.
struct IconButton: View {
    var title: String
    var symbol: String
    var size: CGFloat
    var action: () -> Void

    init(_ title: String, symbol: String, size: CGFloat = 44, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.size = size; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: size, minHeight: size)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}

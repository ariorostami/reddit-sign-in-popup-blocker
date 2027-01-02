import SwiftUI

/// A row of choices that scrolls sideways. The chosen one is underlined with the waterline.
struct FilterChips<ID: Hashable>: View {
    struct Chip: Identifiable {
        var id: ID
        var title: String
        var symbol: String?
        init(_ id: ID, _ title: String, symbol: String? = nil) { self.id = id; self.title = title; self.symbol = symbol }
    }

    @Binding var selection: ID
    var chips: [Chip]

    init(selection: Binding<ID>, chips: [Chip]) { _selection = selection; self.chips = chips }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.xl) { ForEach(chips, content: button) }.padding(.horizontal, Spacing.l)
            }
            .onChange(of: selection) { withAnimation { scroll.scrollTo(selection, anchor: .center) } }
        }
    }

    private func button(_ chip: Chip) -> some View {
        let isSelected = chip.id == selection
        return Button { selection = chip.id } label: {
            HStack(spacing: Spacing.xs) {
                if let symbol = chip.symbol { Image(systemName: symbol).imageScale(.small).accessibilityHidden(true) }
                Text(chip.title)
            }
            .font(.subheadline.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? Theme.text : Theme.secondaryText)
            .frame(minHeight: 44)
            .overlay(alignment: .bottom) { if isSelected { Waterline(progress: 1).padding(.bottom, 6) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .id(chip.id)
    }
}

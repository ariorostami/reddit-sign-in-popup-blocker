import SkerryLogic
import SwiftUI

/// Theme, list layout, tabs, and what the page of an item shows.
struct AppearanceSettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        SettingsForm(.appearance) {
            SettingsSection("Theme", note: "Black saves power on screens that switch dark pixels off.") {
                ThemeChooser(selection: $app.settings.appearance).listRowSeparator(.hidden)
            }
            lists($app.settings)
            tabs($app.settings)
            details($app.settings)
        }
    }

    @ViewBuilder private func lists(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("Lists") {
            SettingPicker("Layout", selection: settings.listLayout, options: ListLayout.allCases) { layout in
                switch layout {
                case .list: "List"
                case .grid: "Grid"
                case .cards: "Large cards"
                }
            }
            if settings.wrappedValue.listLayout == .grid {
                SettingPicker("Columns", "Very large text always gets one column", selection: settings.gridColumns, options: Array(0...6)) {
                    $0 == 0 ? "Fit the screen" : "\($0)"
                }
            }
        }
    }

    private func tabs(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("Tabs", note: "Settings always stays, so that hidden tabs can be brought back.") {
            // `startTab` is the default tab, or the first visible one when the default is hidden.
            SettingPicker("Open Skerry on", selection: Binding(get: { settings.wrappedValue.startTab }, set: { settings.wrappedValue.defaultTab = $0 }),
                          options: settings.wrappedValue.visibleTabs) { $0.title }
            ForEach(AppTab.allCases.filter { $0 != .settings }, id: \.self) { tab in
                SettingToggle("Show \(tab.title)", isOn: settings.hiddenTabs.includes(tab).inverted)
            }
        }
    }

    private func details(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("Below the player", note: "Parts of the page about what is playing.") {
            ForEach(DetailSection.allCases, id: \.self) { section in
                SettingToggle(name(section), isOn: settings.hiddenDetailSections.includes(section).inverted)
            }
        }
    }

    private func name(_ section: DetailSection) -> String {
        switch section {
        case .description: "Description"
        case .chapters: "Chapters"
        case .segments: "Skip segments"
        case .comments: "Comments"
        case .related: "Related"
        }
    }
}

extension Appearance {
    var title: String {
        switch self {
        case .system: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        case .black: "Black"
        }
    }
}

/// Four small pictures of the app. The chosen one has a full waterline.
private struct ThemeChooser: View {
    @Binding var selection: Appearance
    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 72

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: Spacing.m, alignment: .top)], spacing: Spacing.l) {
            ForEach(Appearance.allCases, id: \.self, content: tile)
        }
        .padding(.vertical, Spacing.xs)
    }

    private func tile(_ theme: Appearance) -> some View {
        let isSelected = theme == selection
        return Button { selection = theme } label: {
            VStack(spacing: Spacing.s) {
                picture(theme)
                    .frame(height: 64)
                    .overlay(alignment: .bottom) { Waterline(progress: isSelected ? 1 : 0.3) }
                    .clipShape(.rect(cornerRadius: Theme.artworkRadius))
                    .overlay { RoundedRectangle(cornerRadius: Theme.artworkRadius).strokeBorder(Theme.hairline) }
                Text(theme.title).font(.subheadline.weight(isSelected ? .semibold : .regular)).foregroundStyle(isSelected ? Theme.text : Theme.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        // Without a style of its own, a tap anywhere in the row would press every button in it.
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("appearance.\(theme.rawValue)")
    }

    private func picture(_ theme: Appearance) -> some View {
        HStack(spacing: 0) {
            switch theme {
            case .system: page(Theme.paper, Theme.deep); page(Theme.deep, Theme.foam)
            case .light: page(Theme.paper, Theme.deep)
            case .dark: page(Theme.deep, Theme.foam)
            case .black: page(.black, Theme.foam)
            }
        }
        .accessibilityHidden(true)
    }

    private func page(_ ground: Color, _ ink: Color) -> some View {
        ground.overlay { Text("Aa").font(.sectionTitle).foregroundStyle(ink).dynamicTypeSize(.large) }
    }
}

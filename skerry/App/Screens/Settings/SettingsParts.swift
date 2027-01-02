import SkerryLogic
import SkerryModel
import SwiftUI

// What the settings pages are made of: a page, sections with serif headings, and rows for the usual controls.

/// A settings page: title, background and identifier "screen.settings.<page>". Fill it with `SettingsSection`s.
struct SettingsForm<Content: View>: View {
    private let page: SettingsPage
    private let content: Content

    init(_ page: SettingsPage, @ViewBuilder content: () -> Content) { self.page = page; self.content = content() }

    var body: some View {
        List { content }
            .settingsList()
            .screen("settings.\(page.rawValue)", title: page.title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

extension View {
    /// Rows without boxes, and no wider than is comfortable to read on an iPad.
    func settingsList() -> some View { modifier(SettingsList()) }
}

extension View {
    /// For sheets that a settings page presents itself. `app.sheet` sets the same for the shared ones.
    func settingsSheet() -> some View { tint(Theme.accent).presentationBackground(Theme.background) }
}

private struct SettingsList: ViewModifier {
    @State private var margin: CGFloat?
    /// The margins of a wide window come after the first layout. Without a fresh start, the notes keep the height they had at full width and are cut short.
    @State private var startedWide = false

    func body(content: Content) -> some View {
        content
            .listStyle(.grouped)
            .safeAreaPadding(.horizontal, margin ?? 0)
            .id(startedWide)
            .onGeometryChange(for: CGFloat.self) { max(($0.size.width - 720) / 2, 0) } action: { new in
                if margin == nil { startedWide = new > 0 }
                margin = new
            }
    }
}

/// Rows under a serif heading, with an optional explanation below them.
struct SettingsSection<Rows: View>: View {
    private let title: String?
    private let note: String?
    private let rows: Rows

    init(_ title: String? = nil, note: String? = nil, @ViewBuilder rows: () -> Rows) { self.title = title; self.note = note; self.rows = rows() }

    var body: some View {
        Section {
            rows.plainRow()
        } header: {
            if let title {
                Text(title).font(.sectionTitle).foregroundStyle(Theme.text).textCase(nil).accessibilityAddTraits(.isHeader)
                    .listRowInsets(Self.insets)
            }
        } footer: {
            if let note { Text(note).font(.meta).foregroundStyle(Theme.secondaryText).listRowInsets(Self.insets) }
        }
        .listSectionSeparator(.hidden)
    }

    private static var insets: EdgeInsets { EdgeInsets(top: Spacing.s, leading: Spacing.l, bottom: Spacing.s, trailing: Spacing.l) }
}

/// The name of a setting, with a second line where the name is not enough.
struct SettingLabel: View {
    private let title: String
    private let detail: String?

    init(_ title: String, _ detail: String? = nil) { self.title = title; self.detail = detail }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(Theme.text)
            if let detail { Text(detail).font(.meta).foregroundStyle(Theme.secondaryText) }
        }
    }
}

struct SettingToggle: View {
    private let title: String
    private let detail: String?
    @Binding private var isOn: Bool

    init(_ title: String, _ detail: String? = nil, isOn: Binding<Bool>) { self.title = title; self.detail = detail; _isOn = isOn }

    // Not lichen, which is for what is playing or watched.
    var body: some View { Toggle(isOn: $isOn) { SettingLabel(title, detail) }.tint(Theme.tide) }
}

/// A menu of values. A value that is not among `options`, for example from an imported file, is listed too.
struct SettingPicker<Value: Hashable>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var swatch: CGFloat = 14
    private let title: String
    private let detail: String?
    private let color: Color?
    @Binding private var selection: Value
    private let options: [Value]
    private let name: (Value) -> String

    /// - Parameter color: a small square before the name, for settings about something drawn in that colour.
    init(_ title: String, _ detail: String? = nil, color: Color? = nil, selection: Binding<Value>, options: [Value], name: @escaping (Value) -> String) {
        self.title = title; self.detail = detail; self.color = color; _selection = selection; self.name = name
        self.options = options.contains(selection.wrappedValue) ? options : [selection.wrappedValue] + options
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            // Side by side, very large text would leave each half a few letters per line.
            VStack(alignment: .leading) {
                label.accessibilityHidden(true)
                picker.labelsHidden()
            }
        } else {
            picker
        }
    }

    private var picker: some View {
        Picker(selection: $selection) {
            ForEach(options, id: \.self) { Text(name($0)).tag($0) }
        } label: {
            label
        }
        .pickerStyle(.menu)
        .tint(Theme.secondaryText)
    }

    private var label: some View {
        HStack(spacing: Spacing.m) {
            if let color {
                RoundedRectangle(cornerRadius: 3).fill(color)
                    // Some colours are nearly that of the background.
                    .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.hairline) }
                    .frame(width: swatch, height: swatch)
                    .accessibilityHidden(true)
            }
            SettingLabel(title, detail)
        }
    }
}

/// A slider that names its value. It snaps to `step`, and VoiceOver moves it by one step.
struct SettingSlider: View {
    private let title: String
    @Binding private var value: Double
    private let range: ClosedRange<Double>
    private let step: Double
    private let text: (Double) -> String

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, text: @escaping (Double) -> String) {
        self.title = title; _value = value; self.range = range; self.step = step; self.text = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).foregroundStyle(Theme.text)
                Spacer(minLength: Spacing.m)
                Text(text(value)).monospacedDigit().foregroundStyle(Theme.secondaryText)
            }
            .accessibilityHidden(true)
            // Without `step:`, which would draw a mark for every one of up to 75 steps.
            Slider(value: Binding(get: { value }, set: { value = snapped($0) }), in: range) { Text(title) }
                .accessibilityValue(text(value))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: value = snapped(value + step)
                    case .decrement: value = snapped(value - step)
                    @unknown default: break
                    }
                }
        }
    }

    private func snapped(_ new: Double) -> Double {
        let near = ((new / step).rounded() * step * 1000).rounded() / 1000
        return min(max(near, range.lowerBound), range.upperBound)
    }
}

/// A row that opens a web page.
struct SettingLink: View {
    private let title: String
    private let detail: String?
    private let url: URL

    init(_ title: String, _ detail: String? = nil, url: URL) { self.title = title; self.detail = detail; self.url = url }

    var body: some View {
        Link(destination: url) {
            HStack(spacing: Spacing.m) {
                SettingLabel(title, detail).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(Theme.secondaryText).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .accessibilityHint("Opens in the browser")
    }
}

/// A destructive button that asks first.
struct ConfirmButton: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isAsking = false
    private let title: String
    private let question: String
    private let message: String
    private let confirm: String
    private let action: @MainActor () -> Void

    /// - Parameter confirm: names what will happen, such as "Clear history".
    init(_ title: String, question: String, message: String, confirm: String, action: @escaping @MainActor () -> Void) {
        self.title = title; self.question = question; self.message = message; self.confirm = confirm; self.action = action
    }

    var body: some View {
        Button(title) { isAsking = true }
            .foregroundStyle(isEnabled ? Theme.alert : Theme.secondaryText)
            .confirmationDialog(question, isPresented: $isAsking, titleVisibility: .visible) {
                Button(confirm, role: .destructive) { action() }
            } message: {
                Text(message)
            }
    }
}

/// Something about the settings above it that the user should know.
struct SettingWarning: View {
    private let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label {
            Text(text).foregroundStyle(Theme.text)
        } icon: {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.alert)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

enum SettingsText {
    static func name(_ scope: FilterScope) -> String {
        switch scope {
        case .search: "Search"
        case .trending: "Trending"
        case .related: "Related"
        case .channel: "Channel pages"
        case .feed: "Home"
        case .playlist: "Playlists"
        case .comments: "Comments"
        }
    }

    /// Lists of items, which is every scope but comments.
    static let itemScopes = FilterScope.allCases.filter { $0 != .comments }

    /// "Home, Search", or "Everywhere".
    static func names(_ scopes: Set<FilterScope>, none: String) -> String {
        let shown = itemScopes.filter(scopes.contains)
        if shown.isEmpty { return none }
        return shown.count == itemScopes.count ? "Everywhere" : shown.map(name).joined(separator: ", ")
    }

    static func speed(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2))) + "×" }
    static func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
    static func seconds(_ value: Double) -> String {
        Duration.seconds(Int(value.rounded())).formatted(.units(allowed: [.seconds], width: .wide))
    }
    static func minutes(_ value: Int) -> String { Duration.seconds(value * 60).formatted(.units(allowed: [.minutes], width: .wide)) }

    static func describe(_ source: SourceID) -> String {
        switch source {
        case .peertube: "Videos from a reviewed list of independent servers"
        case .ccc: "Talks from Chaos Computer Club events and friends"
        case .podcast: "Shows from Apple's directory, or any feed address"
        case .archive: "Films, recordings and broadcasts kept for the public"
        case .youtube: "Through YouTube's own player. You agree to its terms the first time"
        case .local: "Media you bring in from the Files app"
        }
    }
}

extension Binding {
    /// True while `member` is in the set.
    @MainActor
    func includes<Member: Hashable & Sendable>(_ member: Member) -> Binding<Bool> where Value == Set<Member> {
        Binding<Bool>(get: { wrappedValue.contains(member) }, set: { isIn in
            var new = wrappedValue
            if isIn { new.insert(member) } else { new.remove(member) }
            wrappedValue = new
        })
    }
}

extension Binding where Value == Bool {
    @MainActor
    var inverted: Binding<Bool> { Binding<Bool>(get: { !wrappedValue }, set: { wrappedValue = !$0 }) }
}

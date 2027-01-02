import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// Counts and lengths as the library screens write them.
enum LibraryText {
    static func items(_ count: Int) -> String { count == 1 ? "1 item" : "\(count.formatted()) items" }
    static func channels(_ count: Int) -> String { count == 1 ? "1 channel" : "\(count.formatted()) channels" }

    /// "2 hr, 14 min"
    static func length(_ seconds: Double) -> String {
        let seconds = seconds.isFinite ? min(max(seconds, 0), 1e9) : 0
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds < 60 ? [.seconds] : [.hours, .minutes]
        return Duration.seconds(Int(seconds)).formatted(.units(allowed: units, width: .abbreviated))
    }

    /// "6 items · 2 hr, 14 min". Says "over" when some lengths are unknown.
    static func summary(count: Int, length total: Double, unknown: Int) -> String {
        guard total > 0 else { return items(count) }
        return "\(items(count)) · \(unknown > 0 ? "over " : "")\(length(total))"
    }

    static func summary(_ playlist: Playlist) -> String {
        summary(count: playlist.itemCount, length: playlist.totalDuration, unknown: playlist.unknownDurationCount)
    }
}

extension String {
    var trimmedName: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension DownloadOption.Permission {
    /// For a line in a list.
    var shortText: String {
        switch self {
        case .publisherEnabled: "Publisher allows saving"
        case .feedEnclosure: "File offered by the feed"
        case .openLicense(let name): name.contains("://") ? "Open licence" : "Licence: \(name)"
        }
    }
    var fullText: String {
        switch self {
        case .publisherEnabled: "The publisher has switched on downloads for this item."
        case .feedEnclosure: "The publisher offers this file in the show's feed, for listeners to download."
        case .openLicense(let name): name.contains("://") ? "It has an open licence that allows keeping a copy." : "Its licence, \(name), allows keeping a copy."
        }
    }
}

extension AppModel {
    /// Plays a playlist, from `entry` when given. Not `open(_:in:)`: that starts at the first place of an item that the playlist holds twice.
    func play(_ entries: [PlaylistEntry], from entry: PlaylistEntry? = nil, shuffled: Bool = false) {
        let playable = entries.filter { $0.item.kind != .upcoming }
        guard let first = entry ?? (shuffled ? playable.randomElement() : playable.first) else {
            return show("Nothing here can be played yet", symbol: "calendar")
        }
        guard let index = playable.firstIndex(where: { $0.id == first.id }) else { return open(first.item) }
        afterTerms(for: first.item.ref.source) { [self] in
            player.play(playable.map(\.item), startingAt: index)
            if shuffled { player.setShuffled(true) }
        }
    }
}

// MARK: Views

/// A heading between the rows of a plain list. A row and not a section header, which would stick to the top on a grey ground.
struct LibraryHeader<Trailing: View>: View {
    var title: String
    @ViewBuilder var trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title; self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: Spacing.s) {
            Text(title).font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing
        }
        .libraryHeaderRow()
    }
}

/// Something the user should know about the whole screen, with at most one way to act on it.
struct LibraryNotice: View {
    var text: String
    var symbol: String
    var actionTitle: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Image(systemName: symbol).foregroundStyle(Theme.mark).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(text).font(.subheadline).foregroundStyle(Theme.text)
                if let actionTitle {
                    Button(actionTitle, action: action)
                        .buttonStyle(.plain)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.l)
        .padding(.top, Spacing.m)
        .padding(.bottom, actionTitle == nil ? Spacing.m : 0)
        .background(Theme.surface, in: .rect(cornerRadius: 12))
        .libraryHeaderRow()
    }
}

/// What can be done with the selected rows, docked at the bottom while a list is being edited.
struct LibrarySelectionBar<Actions: View>: View {
    var count: Int
    var total: Int
    /// Selects everything, or nothing when everything is selected.
    var toggleAll: () -> Void
    @ViewBuilder var actions: Actions

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.m) { words; Spacer(minLength: 0); buttons }
            VStack(alignment: .leading, spacing: 0) { words; buttons }
        }
        .padding(.horizontal, Spacing.l)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .background(Theme.surface)
        .overlay(alignment: .top) { Theme.hairline.frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("selectionBar")
    }

    private var words: some View {
        HStack(spacing: Spacing.m) {
            Button(count == total && total > 0 ? "Select none" : "Select all", action: toggleAll)
                .buttonStyle(.plain)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 44)
                .contentShape(.rect)
                .disabled(total == 0)
            Text("\(count.formatted()) selected").font(.meta).foregroundStyle(Theme.secondaryText).contentTransition(.numericText())
        }
    }

    private var buttons: some View {
        HStack(spacing: Spacing.xs) { actions }.font(.body.weight(.semibold)).foregroundStyle(count == 0 ? Theme.secondaryText : Theme.text).disabled(count == 0)
    }
}

/// A saved playlist in a list: picture, name, and how much is in it.
struct PlaylistRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var playlist: Playlist
    /// Nil shows the number of items and their length.
    var detail: String?

    var body: some View {
        HStack(spacing: Spacing.m) {
            if !typeSize.isAccessibilitySize {
                RemoteImage(url: playlist.thumbnailURL) {
                    ZStack {
                        Theme.surface
                        Image(systemName: "list.bullet").foregroundStyle(Theme.secondaryText)
                    }
                }
                .frame(width: 80, height: 45)
                .clipShape(.rect(cornerRadius: 6))
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name).font(.itemTitle).foregroundStyle(Theme.text).lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                Text(detail ?? LibraryText.summary(playlist)).font(.meta).foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Spacing.xs)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// A row that is not an item: a heading, a notice, chips. Cannot be selected and has no hairline.
    func libraryHeaderRow() -> some View {
        listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: Spacing.m, leading: Spacing.l, bottom: Spacing.xs, trailing: Spacing.l))
            .listRowSeparator(.hidden)
            .selectionDisabled()
    }

    /// The same for something that scrolls sideways and brings its own margins.
    func libraryWideRow() -> some View {
        listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden).selectionDisabled()
    }
}

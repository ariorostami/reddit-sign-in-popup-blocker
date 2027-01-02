import SkerryLogic
import SkerryModel
import SwiftUI

/// An image from the network, a file or the demo, loaded at the size it is shown. Fills its frame.
struct RemoteImage<Placeholder: View>: View {
    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var scale
    var url: URL?
    @ViewBuilder var placeholder: Placeholder
    @State private var loaded: (url: URL, image: UIImage)?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if let loaded, loaded.url == url {
                    Image(uiImage: loaded.image).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
                } else {
                    placeholder
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .task(id: url) {
                guard let url else { return }
                let longest = max(geometry.size.width, geometry.size.height)
                // Before the first layout there is no size yet; rows are the usual case.
                guard let image = await app.images.image(url, pixels: (longest > 0 ? longest : 160) * scale), !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.15)) { loaded = (url, image) }
            }
        }
    }
}

/// Artwork of an item: 16:9 for video, square for sound. With the waterline, the length and a "live" or "soon" label.
/// Give it a width; the height follows. VoiceOver reads the row it is in, not the picture.
struct Artwork: View {
    @Environment(AppModel.self) private var app
    var item: MediaItem
    var showsLength = true
    /// Nil takes the saved progress. Pass a value for the item that is playing.
    var progress: Double?

    private var isSquare: Bool { item.kind == .audio }

    var body: some View {
        RemoteImage(url: item.thumbnailURL) {
            ZStack {
                Theme.surface
                Image(systemName: isSquare ? "waveform" : "play").font(.title3).foregroundStyle(Theme.secondaryText)
            }
        }
        .aspectRatio(isSquare ? 1 : 16 / 9, contentMode: .fit)
        .overlay(alignment: .bottomTrailing) { if showsLength { label.padding(6) } }
        .overlay(alignment: .bottom) {
            if let fraction = progress ?? app.progress(of: item.ref)?.fraction, fraction > 0 { Waterline(progress: fraction, showsTrack: false) }
        }
        .clipShape(.rect(cornerRadius: Theme.artworkRadius))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var label: some View {
        switch item.kind {
        case .live: tag("Live", Theme.kelp)
        case .upcoming: tag("Soon", Theme.tide)
        default: if let duration = item.duration { tag(Format.duration(duration), Theme.deep.opacity(0.82)) }
        }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color, in: .rect(cornerRadius: 4))
            // Kept small: the row's text already says it in the user's text size.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// The round picture of a channel, with its initial while there is none. Hidden from VoiceOver, because the name is next to it.
struct Avatar: View {
    var channel: ChannelSummary
    var size: CGFloat = 40

    var body: some View {
        RemoteImage(url: channel.avatarURL) {
            ZStack {
                Theme.surface
                Text(channel.name.prefix(1).uppercased())
                    .font(.system(size: size * 0.45, weight: .semibold, design: .serif))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

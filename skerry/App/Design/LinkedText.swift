import SkerryLogic
import SwiftUI

/// A description or comment. Times jump in the player, addresses open in Skerry when it knows them and in the browser otherwise.
struct LinkedText: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    private let text: AttributedString
    private static var timeScheme: String { "skerry-time" }

    /// `duration` of the item keeps times past its end from becoming links. With `linksTimes` false, times stay plain text.
    init(_ string: String, duration: Double? = nil, linksTimes: Bool = true) {
        var text = AttributedString()
        for segment in TextSegment.split(string, duration: duration) {
            var piece = AttributedString(segment.string)
            switch segment {
            case .text: break
            case .link(_, let url): piece.link = url
            case .timestamp(_, let seconds): if linksTimes { piece.link = URL(string: "\(Self.timeScheme):\(seconds)") }
            }
            text += piece
        }
        self.text = text
    }

    var body: some View {
        Text(text)
            .tint(Theme.accent)
            .environment(\.openURL, OpenURLAction { url in
                if url.scheme == Self.timeScheme, let seconds = Double(url.absoluteString.dropFirst(Self.timeScheme.count + 1)) {
                    player.seek(to: seconds)
                } else {
                    app.openLink(url)
                }
                return .handled
            })
    }
}

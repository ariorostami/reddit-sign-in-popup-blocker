import AVKit
import SwiftUI

/// The moving picture of whatever plays, in either tier. Only one can show it at a time: the last to appear gets it.
/// Native tier: show `Artwork` instead while `player.showsVideo` is false.
/// YouTube tier: at least 200 x 200 points, with nothing in front of it, or YouTube's terms are broken.
struct PlayerSurface: View {
    @Environment(PlayerModel.self) private var player
    var body: some View {
        if let surface = player.surface {
            SurfaceHolder(surface: surface) { player.surfaceDisappeared() }
                // A new view per engine, so that the old picture never lingers.
                .id(ObjectIdentifier(surface))
                .accessibilityIdentifier("playerSurface")
        } else {
            Color.black
        }
    }
}

private struct SurfaceHolder: UIViewRepresentable {
    var surface: UIView
    var onDisappear: () -> Void

    final class Host: UIView {
        var surface: UIView?
        var onDisappear: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let surface else { return }
            if window != nil {
                addSubview(surface)
                setNeedsLayout()
            } else if surface.superview === self {
                surface.removeFromSuperview()
                onDisappear?()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if surface?.superview === self { surface?.frame = bounds }
        }
    }

    func makeUIView(context: Context) -> Host {
        let host = Host()
        host.backgroundColor = .black
        host.surface = surface
        host.onDisappear = onDisappear
        return host
    }

    func updateUIView(_ host: Host, context: Context) {}
}

/// The system's AirPlay button. Give it a 44-point frame. Native tier only.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = true
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.tintColor = UIColor(Theme.text)
        view.activeTintColor = UIColor(Theme.accent)
    }
}

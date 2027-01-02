import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Takes a link from another app's share sheet and leaves it for Skerry, which opens it the next time it is in front.
/// An extension may not open its app, so this says what to do next.
final class ShareViewController: UIViewController {
    private let state = ShareState()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareView(state: state) { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        findLink()
    }

    private func findLink() {
        let providers = (extensionContext?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }.flatMap { $0.attachments ?? [] }
        if let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }) {
            _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in Task { @MainActor in self?.found(url) } }
        } else if let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) }) {
            _ = provider.loadObject(ofClass: String.self) { [weak self] text, _ in
                let url = text.flatMap(LinkInbox.firstLink)
                Task { @MainActor in self?.found(url) }
            }
        } else {
            found(nil)
        }
    }

    private func found(_ url: URL?) {
        guard let url, url.scheme == "https" || url.scheme == "http" else { state.phase = .noLink; return }
        state.phase = LinkInbox.add(url) ? .saved(url) : .failed
    }
}

@MainActor @Observable
final class ShareState {
    enum Phase: Equatable { case loading, saved(URL), noLink, failed }
    var phase = Phase.loading
}

struct ShareView: View {
    var state: ShareState
    var done: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                switch state.phase {
                case .loading: ProgressView().controlSize(.large)
                case .saved(let url):
                    message("checkmark.circle", "Saved for Skerry", "Open Skerry to go to this link.")
                    Text(url.host() ?? url.absoluteString).font(.footnote).foregroundStyle(.secondary)
                case .noLink: message("link", "No link here", "Skerry can take web addresses only.")
                case .failed: message("exclamationmark.triangle", "That couldn't be saved", "Copy the link and paste it into Skerry's search instead.")
                }
                Button("Done", action: done).buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 12)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(32)
        }
        // The extension has no colour catalogue of its own: lichen, in its text-safe shade.
        .tint(Color(red: 0x8A / 255, green: 0x65 / 255, blue: 0))
        .background(Color(uiColor: .systemBackground))
    }

    @ViewBuilder private func message(_ symbol: String, _ title: String, _ text: String) -> some View {
        Image(systemName: symbol).font(.largeTitle).foregroundStyle(.tint).accessibilityHidden(true)
        Text(title).font(.system(.title3, design: .serif, weight: .semibold)).accessibilityAddTraits(.isHeader)
        Text(text).font(.subheadline).foregroundStyle(.secondary)
    }
}

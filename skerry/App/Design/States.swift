import SwiftUI

/// Shown where a list has nothing in it. Say what belongs here and how to get it.
struct EmptyState: View {
    var title: String
    var message: String
    var symbol: String
    var actionTitle: String?
    var action: (() -> Void)?

    init(_ title: String, message: String, symbol: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title; self.message = message; self.symbol = symbol; self.actionTitle = actionTitle; self.action = action
    }

    var body: some View {
        VStack(spacing: Spacing.m) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(Theme.mark).accessibilityHidden(true)
            Text(title).font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text(message).font(.subheadline).foregroundStyle(Theme.secondaryText)
            if let actionTitle, let action { Button(actionTitle, action: action).buttonStyle(.secondary).padding(.top, Spacing.s) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 420)
        .padding(Spacing.xl)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("emptyState")
    }
}

/// Shown where something could not be loaded.
struct ErrorState: View {
    @Environment(AppModel.self) private var app
    var text: ErrorText
    var retry: (() -> Void)?

    init(_ text: ErrorText, retry: (() -> Void)? = nil) { self.text = text; self.retry = retry }
    init(_ error: any Error, retry: (() -> Void)? = nil) { self.init(ErrorText(error), retry: retry) }

    var body: some View {
        EmptyState(text.title, message: text.message, symbol: text.symbol, actionTitle: actionTitle) {
            if text.fix == .apiKey { app.go(to: .settings(.youTube), in: .settings) } else { retry?() }
        }
        .accessibilityIdentifier("errorState")
    }

    private var actionTitle: String? {
        switch text.fix {
        case .apiKey: "Add a key"
        case .retry: retry == nil ? nil : "Try again"
        case .none: nil
        }
    }
}

/// A quiet spinner with room around it.
struct LoadingState: View {
    var label = "Loading"
    var body: some View {
        ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(Spacing.xxl).accessibilityLabel(label)
    }
}

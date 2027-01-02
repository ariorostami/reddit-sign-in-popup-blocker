import SkerryModel
import SkerryStore
import SwiftUI

/// Notifications, trims, speed and groups of a followed channel. Every change is saved at once.
struct ChannelOptionsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var ref: ChannelRef
    /// Nil until read, and when the channel is not followed.
    @State private var subscription: ChannelSubscription?
    @State private var isLoaded = false
    @State private var trim = Trim()
    @State private var groups: [ChannelGroup] = []
    @State private var memberOf: Set<UUID> = []
    @State private var notificationsAreRefused = false
    @State private var isAddingGroup = false
    @State private var groupName = ""

    private struct Trim: Hashable { var start = 0.0; var end = 0.0 }

    var body: some View {
        NavigationStack {
            content
                .screen("channelOptions", title: "Channel options")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task(id: app.revision(.subscriptions)) { await load() }
        .task(id: trim) {
            // Typing "90" shouldn't first save 9.
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { saveTrim() }
        }
        .onDisappear(perform: saveTrim)
        .alert("New group", isPresented: $isAddingGroup) {
            TextField("Name", text: $groupName)
            Button("Create", action: addGroup)
            Button("Cancel", role: .cancel) {}
        } message: { Text("The channel is added to it. Groups filter your feed.") }
    }

    @ViewBuilder private var content: some View {
        if let subscription {
            Form {
                Section { ChannelRow(channel: subscription.channel) }.listRowBackground(Color.clear)
                notifications(subscription)
                playback(subscription)
                grouping
                Section {
                    Button("Stop following", role: .destructive) {
                        app.unsubscribe(from: subscription.channel)
                        dismiss()
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollDismissesKeyboard(.interactively)
        } else if isLoaded {
            ScrollView {
                EmptyState("You don't follow this channel", message: "Follow it to choose notifications, speed, skips and groups.", symbol: "person.crop.circle.badge.plus")
            }
        } else {
            LoadingState()
        }
    }

    // MARK: Notifications

    private func notifications(_ subscription: ChannelSubscription) -> some View {
        Section {
            Toggle("Tell me about new items", isOn: Binding { subscription.notify } set: { setNotify($0) })
                .accessibilityIdentifier("channelOptions.notify")
            if notificationsAreRefused {
                Button("Allow notifications in Settings", systemImage: "arrow.up.forward.app", action: app.openNotificationSettings)
            } else if subscription.notify, app.settings.refreshInterval == .manual {
                Button("Feed and notifications") { app.go(to: .settings(.feed)) }
            }
        } footer: {
            Text(notificationNote)
        }
        .listRowBackground(Theme.surface)
    }

    private var notificationNote: String {
        if notificationsAreRefused { return "Notifications are off for Skerry." }
        if app.settings.refreshInterval == .manual { return "Skerry only checks when you refresh, because automatic checks are off." }
        return "Skerry checks by itself, so news can arrive some time after it is published. iOS decides when apps may check."
    }

    private func setNotify(_ on: Bool) {
        subscription?.notify = on
        Task {
            let result = await app.setNotifications(on, for: ref)
            notificationsAreRefused = result == .refused
            if result != .done { subscription?.notify = !on }
        }
    }

    // MARK: Playback

    private func playback(_ subscription: ChannelSubscription) -> some View {
        Section {
            Picker("Speed", selection: Binding { subscription.playbackSpeed } set: { setSpeed($0) }) {
                Text("Same as the app (\(Self.speed(app.settings.defaultSpeed)))").tag(Double?.none)
                ForEach(speeds(including: subscription.playbackSpeed), id: \.self) { Text(Self.speed($0)).tag(Double?.some($0)) }
            }
            .accessibilityIdentifier("channelOptions.speed")
            SecondsRow(title: "Skip at the start", seconds: $trim.start)
            SecondsRow(title: "Skip at the end", seconds: $trim.end)
        } header: {
            Text("Playback")
        } footer: {
            Text("For intros and endings that are the same every time. Applies to everything from this channel.")
        }
        .listRowBackground(Theme.surface)
    }

    /// YouTube's player stops at double speed.
    private func speeds(including current: Double?) -> [Double] {
        let all = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3].filter { ref.source != .youtube || $0 <= 2 }
        guard let current, !all.contains(current) else { return all }
        return (all + [current]).sorted()
    }

    private static func speed(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(0...2))))×" }

    private func setSpeed(_ speed: Double?) {
        subscription?.playbackSpeed = speed
        let ref = ref
        Task { await app.withStore { try await $0.setPlaybackSpeed(speed, for: ref) } }
    }

    private func saveTrim() {
        guard let old = subscription, old.trimStart != trim.start || old.trimEnd != trim.end else { return }
        subscription?.trimStart = trim.start
        subscription?.trimEnd = trim.end
        let trim = trim, ref = ref
        Task {
            await app.withStore { store in
                // The channel may have been unfollowed from this very sheet.
                guard try await store.subscription(for: ref) != nil else { return }
                try await store.setTrim(start: trim.start, end: trim.end, for: ref)
            }
        }
    }

    // MARK: Groups

    private var grouping: some View {
        Section {
            GroupToggles(channel: ref, groups: groups, memberOf: $memberOf)
            Button("New group", systemImage: "plus") {
                groupName = ""
                isAddingGroup = true
            }
            .accessibilityIdentifier("channelOptions.newGroup")
        } header: {
            Text("Groups")
        } footer: {
            Text("Each group has its own button above your feed.")
        }
        .listRowBackground(Theme.surface)
    }

    private func addGroup() {
        let name = groupName.trimmingCharacters(in: .whitespacesAndNewlines), ref = ref
        guard !name.isEmpty else { return }
        Task {
            await app.withStore { store in
                let group = try await store.createGroup(name: name, symbol: "square.stack")
                try await store.addToGroup(group.id, channels: [ref])
            }
        }
    }

    // MARK: Loading

    private func load() async {
        let ref = ref
        let found = await app.withStore { store in
            (subscription: try await store.subscription(for: ref), groups: try await store.groups(), memberOf: try await store.groupIDs(containing: ref))
        }
        guard let found, !Task.isCancelled else { return }
        // What is being typed stays.
        if !isLoaded, let saved = found.subscription { trim = Trim(start: saved.trimStart, end: saved.trimEnd) }
        subscription = found.subscription
        groups = found.groups
        memberOf = found.memberOf
        isLoaded = true
    }
}

/// A number of seconds to type or to step through.
private struct SecondsRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var title: String
    @Binding var seconds: Double
    private static let limit = 3600

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.s))
        layout {
            Text(title).foregroundStyle(Theme.text)
            if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.s) }
            HStack(spacing: Spacing.xs) {
                TextField("0", text: digits)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(minWidth: 44, maxWidth: 72, minHeight: 44)
                    .accessibilityLabel("\(title), seconds")
                Text("sec").foregroundStyle(Theme.secondaryText).accessibilityHidden(true)
                Stepper(title, value: $seconds, in: 0...Double(Self.limit), step: 5)
                    .labelsHidden()
                    .accessibilityValue("\(Int(seconds)) seconds")
            }
        }
    }

    /// Text instead of a number format, because that would only report the value once the keyboard closes.
    private var digits: Binding<String> {
        Binding { seconds == 0 ? "" : String(Int(seconds)) } set: { text in
            seconds = Double(text.compactMap(\.wholeNumberValue).reduce(0) { min($0 * 10 + $1, Self.limit) })
        }
    }
}

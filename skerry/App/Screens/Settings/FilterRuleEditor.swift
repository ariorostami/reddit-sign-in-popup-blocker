import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// Writes or changes one keyword filter and shows at once what it would hide.
struct FilterRuleEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var rule: StoredFilterRule
    @State private var sample = ""
    @State private var check: RuleCheck?
    /// The newest items of the feed, to try the filter on.
    @State private var items: [MediaItem] = []
    @State private var isSaving = false
    @FocusState private var isWriting: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    private let isNew: Bool

    init(rule: StoredFilterRule, isNew: Bool) { _rule = State(initialValue: rule); self.isNew = isNew }

    var body: some View {
        NavigationStack {
            List {
                text
                trial
                places
                if !isNew { removal }
            }
            .settingsList()
            .screen("filterEditor", title: isNew ? "New filter" : "Edit filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!canSave).accessibilityIdentifier("filterEditor.save") }
            }
        }
        .task {
            if isNew { isWriting = true }
            items = ((try? await app.store.feed(FeedQuery(limit: 100)))?.entries ?? []).map(\.item)
        }
        .task(id: Trial(rule: rule, sample: sample, count: items.count)) {
            // Waits for a pause in typing: a slow pattern takes noticeable time.
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { check = RuleCheck(rule, sample: sample, items: items) }
        }
    }

    private struct Trial: Equatable { var rule: StoredFilterRule; var sample: String; var count: Int }

    // MARK: Parts

    private var text: some View {
        SettingsSection(note: rule.isRegex ? "For example, “part \\d+” hides “Part 12”. Capitals make no difference." : nil) {
            TextField(rule.isRegex ? "Regular expression" : "Text to hide", text: $rule.pattern, axis: .vertical)
                .font(rule.isRegex ? .body.monospaced() : .body)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($isWriting)
                .accessibilityIdentifier("filterEditor.pattern")
            if let problem { SettingWarning(problem) }
            SettingToggle("Regular expression", "A pattern instead of plain text", isOn: $rule.isRegex)
        }
    }

    private var problem: String? {
        switch check?.problem {
        case .invalid: "This is not a valid regular expression. Check for brackets that are not closed, or a * with nothing before it."
        case .slow: "This pattern takes too long. Skerry would stop it, and it would hide nothing. Avoid repeats inside repeats, such as (a+)+."
        case .matchesEverything: "This fits any text, so it would hide everything."
        case .empty, nil: nil
        }
    }

    @ViewBuilder private var places: some View {
        SettingsSection("Where") {
            SettingPicker("Look in", selection: $rule.field, options: StoredFilterRule.Field.allCases, name: Self.name)
            if rule.field != .comment {
                ForEach(SettingsText.itemScopes, id: \.self) { scope in
                    if let stored = StoredFilterRule.Scope(rawValue: scope.rawValue) {
                        SettingToggle(SettingsText.name(scope), isOn: $rule.scopes.includes(stored))
                    }
                }
            }
        }
    }

    private var trial: some View {
        SettingsSection("Try it") {
            // In one row, because the keyboard would cover a second one.
            let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.m))
            row {
                TextField("Type an example", text: $sample).autocorrectionDisabled().accessibilityIdentifier("filterEditor.sample")
                if let hides = check?.hidesSample {
                    Label(hides ? "Hidden" : "Shown", systemImage: hides ? "eye.slash" : "eye")
                        .labelStyle(CompactLabelStyle())
                        .foregroundStyle(hides ? Theme.alert : Theme.text)
                        .fixedSize()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(hides ? "Hidden" : "Shown")
                        .accessibilityIdentifier("filterEditor.result")
                }
            }
            if let count = check?.hiddenCount {
                Text("Fits \(count) of the \(items.count) newest items in your feed").font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private var removal: some View {
        SettingsSection {
            ConfirmButton("Delete filter", question: "Delete this filter?", message: "What it hides will show again.", confirm: "Delete filter", action: delete)
        }
    }

    private func delete() {
        let id = rule.id
        Task { if await app.withStore({ try await $0.deleteFilterRule(id) }) != nil { dismiss() } }
    }

    static func name(_ field: StoredFilterRule.Field) -> String {
        switch field {
        case .title: "Titles"
        case .channel: "Channel names"
        case .comment: "Comments and their authors"
        }
    }

    // MARK: Saving

    private var canSave: Bool {
        let new = rule.normalized
        return !isSaving && !new.isBlank && !new.scopes.isEmpty && ContentFilter.isValidPattern(new.corePattern)
    }

    private func save() {
        let new = rule.normalized
        isSaving = true
        Task {
            if await app.withStore({ try await $0.save(new) }) != nil { dismiss() }
            isSaving = false
        }
    }
}

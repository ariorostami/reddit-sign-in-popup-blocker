import Foundation
import SkerryModel
import Synchronization

public enum Appearance: String, Codable, Sendable, CaseIterable { case system, light, dark, black }
public enum ListLayout: String, Codable, Sendable, CaseIterable { case list, grid, cards }
public enum AppTab: String, Codable, Sendable, CaseIterable { case home, explore, library, settings }
public enum DetailSection: String, Codable, Sendable, CaseIterable { case description, chapters, segments, comments, related }
public enum AutoplayOnOpen: String, Codable, Sendable, CaseIterable { case always, wifi, never }
/// What a native-tier video does when the app leaves the screen. YouTube always pauses.
public enum BackgroundBehavior: String, Codable, Sendable, CaseIterable { case pip, audio, stop }
/// What the lock screen and headset previous/next buttons do.
public enum RemoteButtons: String, Codable, Sendable, CaseIterable { case seek, skipItem }

public enum VideoQuality: String, Codable, Sendable, CaseIterable {
    case automatic, p2160, p1440, p1080, p720, p480, p360
    /// Nil for automatic.
    public var maxHeight: Int? { Int(rawValue.dropFirst()) }
}

public enum RefreshInterval: String, Codable, Sendable, CaseIterable {
    case manual, thirtyMinutes, hourly, threeHours, sixHours, twelveHours, daily
    /// Nil for manual.
    public var seconds: Double? {
        switch self {
        case .manual: nil
        case .thirtyMinutes: 1800
        case .hourly: 3600
        case .threeHours: 3 * 3600
        case .sixHours: 6 * 3600
        case .twelveHours: 12 * 3600
        case .daily: 24 * 3600
        }
    }
}

public enum BackupInterval: String, Codable, Sendable, CaseIterable {
    case off, daily, threeDays, weekly
    /// Nil for off.
    public var seconds: Double? {
        switch self {
        case .off: nil
        case .daily: 86_400
        case .threeDays: 3 * 86_400
        case .weekly: 7 * 86_400
        }
    }
}

public struct GestureSettings: Hashable, Codable, Sendable {
    public var volume: Bool
    public var brightness: Bool
    public var swipeToSeek: Bool
    public var doubleTapToSeek: Bool
    /// Seconds, 5–60. Also used by the skip buttons.
    public var seekStep: Int
    public var longPressToSpeedUp: Bool
    /// 1.25–4.
    public var longPressSpeed: Double
    public var pinchToFill: Bool
    public var swipeDownToClose: Bool
    public init(volume: Bool = true, brightness: Bool = true, swipeToSeek: Bool = true, doubleTapToSeek: Bool = true, seekStep: Int = 10,
                longPressToSpeedUp: Bool = true, longPressSpeed: Double = 2, pinchToFill: Bool = true, swipeDownToClose: Bool = true) {
        self.volume = volume; self.brightness = brightness; self.swipeToSeek = swipeToSeek; self.doubleTapToSeek = doubleTapToSeek
        self.seekStep = seekStep; self.longPressToSpeedUp = longPressToSpeedUp; self.longPressSpeed = longPressSpeed
        self.pinchToFill = pinchToFill; self.swipeDownToClose = swipeDownToClose
    }
}

/// Bullet comments are drawn over the native player only, never over YouTube's.
public struct BulletSettings: Hashable, Codable, Sendable {
    public var enabled: Bool
    /// 0.5–2, relative to the standard size.
    public var size: Double
    /// 0.1–1.
    public var opacity: Double
    /// Seconds to cross the screen, 3–20.
    public var duration: Double
    /// 1–20.
    public var lanes: Int
    public init(enabled: Bool = false, size: Double = 1, opacity: Double = 0.8, duration: Double = 8, lanes: Int = 6) {
        self.enabled = enabled; self.size = size; self.opacity = opacity; self.duration = duration; self.lanes = lanes
    }
}

public struct SubtitleStyle: Hashable, Codable, Sendable {
    public enum TextColor: String, Codable, Sendable, CaseIterable { case white, yellow }
    public enum Background: String, Codable, Sendable, CaseIterable { case none, shadow, box }
    /// Show subtitles without being asked, when there are any.
    public var enabled: Bool
    /// Preferred language code. Empty follows the system.
    public var language: String
    /// 0.5–3, relative to the standard size.
    public var size: Double
    public var color: TextColor
    public var background: Background
    public init(enabled: Bool = false, language: String = "", size: Double = 1, color: TextColor = .white, background: Background = .shadow) {
        self.enabled = enabled; self.language = language; self.size = size; self.color = color; self.background = background
    }
}

/// Every user setting. Keywords and block lists live in the library, not here.
/// Decoding never fails on a missing, unknown or invalid value; that setting keeps its default.
public struct AppSettings: Hashable, Codable, Sendable {
    // Look
    public var appearance = Appearance.system
    public var listLayout = ListLayout.list
    /// 0 fits the screen; otherwise 1–6.
    public var gridColumns = 0
    public var defaultTab = AppTab.home
    public var hiddenTabs: Set<AppTab> = []
    public var hiddenDetailSections: Set<DetailSection> = []

    // Playback
    public var qualityOnWiFi = VideoQuality.automatic
    public var qualityOnCellular = VideoQuality.p720
    /// 0.25–4.
    public var defaultSpeed = 1.0
    public var preservePitch = true
    public var autoplayNext = true
    /// Add a related item when the queue runs out.
    public var enqueueRelated = false
    /// Longest related item to add, in minutes. 0 means any length.
    public var relatedMaxMinutes = 0
    public var autoplayOnOpen = AutoplayOnOpen.always
    public var resumePlayback = true
    public var backgroundBehavior = BackgroundBehavior.pip
    public var remoteButtons = RemoteButtons.seek
    public var gestures = GestureSettings()

    // Filters
    public var hide = HideOptions()
    public var commentMinimumLikes = 0

    // Skipping
    public var skipModes = Self.defaultSkipModes
    public var showSkipNotice = true

    // Consent. Each is off until the user turns it on in the app, and is never read from or written to a settings file.
    public var sponsorBlockEnabled = false
    public var dislikesEnabled = false
    public var deArrowEnabled = false
    public var youTubeTermsAccepted = false

    // YouTube
    /// Blocks ads inside YouTube's player. See App/Player/YouTubeAdBlock.swift.
    public var blockYouTubeAds = true

    // Sources
    public var enabledSources = Set(SourceID.allCases)
    /// Nil means every instance on the app's reviewed list, including ones added later.
    public var enabledPeerTubeHosts: Set<String>?

    // Feed and privacy
    public var refreshInterval = RefreshInterval.hourly
    public var notifyNewItems = false
    public var historyPaused = false
    public var searchHistoryPaused = false

    // Storage
    public var downloadOnCellular = false
    public var backupInterval = BackupInterval.off

    public var bullets = BulletSettings()
    public var subtitles = SubtitleStyle()

    public init() {}

    /// Used once the user turns SponsorBlock on. Nothing from the community skips by itself until they choose it.
    public static let defaultSkipModes: [SkipCategory: SkipMode] = [
        .sponsor: .button, .selfpromo: .button, .interaction: .button, .intro: .button, .outro: .button, .preview: .showOnly,
        .hook: .showOnly, .filler: .off, .offTopicMusic: .off, .exclusiveAccess: .showOnly, .highlight: .button, .custom: .automatic]

    /// Tab order is fixed. Settings is always there, or a hidden tab could not be brought back.
    public var visibleTabs: [AppTab] { AppTab.allCases.filter { $0 == .settings || !hiddenTabs.contains($0) } }
    public var startTab: AppTab { visibleTabs.contains(defaultTab) ? defaultTab : visibleTabs.first ?? .settings }
}

// MARK: Tolerant decoding

extension AppSettings {
    public init(from decoder: any Decoder) throws {
        let c = try TolerantContainer<CodingKeys>(decoder)
        self.init()
        c.read(&appearance, .appearance)
        c.read(&listLayout, .listLayout)
        c.read(&gridColumns, .gridColumns, in: 0...6)
        c.read(&defaultTab, .defaultTab)
        c.read(&hiddenTabs, .hiddenTabs)
        c.read(&hiddenDetailSections, .hiddenDetailSections)
        c.read(&qualityOnWiFi, .qualityOnWiFi)
        c.read(&qualityOnCellular, .qualityOnCellular)
        c.read(&defaultSpeed, .defaultSpeed, in: 0.25...4)
        c.read(&preservePitch, .preservePitch)
        c.read(&autoplayNext, .autoplayNext)
        c.read(&enqueueRelated, .enqueueRelated)
        c.read(&relatedMaxMinutes, .relatedMaxMinutes, in: 0...100_000)
        c.read(&autoplayOnOpen, .autoplayOnOpen)
        c.read(&resumePlayback, .resumePlayback)
        c.read(&backgroundBehavior, .backgroundBehavior)
        c.read(&remoteButtons, .remoteButtons)
        c.read(&gestures, .gestures)
        c.nested(.hide, FilterKey.self) { h in
            h.read(&hide.shorts, .shorts)
            h.read(&hide.upcoming, .upcoming)
            h.read(&hide.live, .live)
            h.read(&hide.watched, .watched)
        }
        c.read(&commentMinimumLikes, .commentMinimumLikes, in: 0...1_000_000)
        c.nested(.skipModes, SkipCategoryKey.self) { m in
            for category in SkipCategory.allCases {
                var mode = skipModes[category] ?? .off
                m.read(&mode, SkipCategoryKey(category))
                skipModes[category] = mode
            }
        }
        c.read(&showSkipNotice, .showSkipNotice)
        c.read(&sponsorBlockEnabled, .sponsorBlockEnabled)
        c.read(&dislikesEnabled, .dislikesEnabled)
        c.read(&deArrowEnabled, .deArrowEnabled)
        c.read(&blockYouTubeAds, .blockYouTubeAds)
        c.read(&youTubeTermsAccepted, .youTubeTermsAccepted)
        c.read(&enabledSources, .enabledSources)
        c.read(&enabledPeerTubeHosts, .enabledPeerTubeHosts)
        c.read(&refreshInterval, .refreshInterval)
        c.read(&notifyNewItems, .notifyNewItems)
        c.read(&historyPaused, .historyPaused)
        c.read(&searchHistoryPaused, .searchHistoryPaused)
        c.read(&downloadOnCellular, .downloadOnCellular)
        c.read(&backupInterval, .backupInterval)
        c.read(&bullets, .bullets)
        c.read(&subtitles, .subtitles)
    }

    private enum FilterKey: String, CodingKey { case shorts, upcoming, live, watched }
    private struct SkipCategoryKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ category: SkipCategory) { stringValue = category.rawValue }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}

extension GestureSettings {
    public init(from decoder: any Decoder) throws {
        let c = try TolerantContainer<CodingKeys>(decoder)
        self.init()
        c.read(&volume, .volume)
        c.read(&brightness, .brightness)
        c.read(&swipeToSeek, .swipeToSeek)
        c.read(&doubleTapToSeek, .doubleTapToSeek)
        c.read(&seekStep, .seekStep, in: 5...60)
        c.read(&longPressToSpeedUp, .longPressToSpeedUp)
        c.read(&longPressSpeed, .longPressSpeed, in: 1.25...4)
        c.read(&pinchToFill, .pinchToFill)
        c.read(&swipeDownToClose, .swipeDownToClose)
    }
}

extension BulletSettings {
    public init(from decoder: any Decoder) throws {
        let c = try TolerantContainer<CodingKeys>(decoder)
        self.init()
        c.read(&enabled, .enabled)
        c.read(&size, .size, in: 0.5...2)
        c.read(&opacity, .opacity, in: 0.1...1)
        c.read(&duration, .duration, in: 3...20)
        c.read(&lanes, .lanes, in: 1...20)
    }
}

extension SubtitleStyle {
    public init(from decoder: any Decoder) throws {
        let c = try TolerantContainer<CodingKeys>(decoder)
        self.init()
        c.read(&enabled, .enabled)
        c.read(&language, .language)
        c.read(&size, .size, in: 0.5...3)
        c.read(&color, .color)
        c.read(&background, .background)
    }
}

/// Reads what it can and leaves the rest at its current value. Rejected keys go to the decoder's `RejectedKeys`, if it has one.
private struct TolerantContainer<Key: CodingKey> {
    private let container: KeyedDecodingContainer<Key>
    private let rejected: RejectedKeys?

    init(_ decoder: any Decoder) throws {
        container = try decoder.container(keyedBy: Key.self)
        rejected = decoder.userInfo[RejectedKeys.infoKey] as? RejectedKeys
    }
    private init(_ container: KeyedDecodingContainer<Key>, _ rejected: RejectedKeys?) { self.container = container; self.rejected = rejected }

    func read<T: Decodable>(_ value: inout T, _ key: Key) {
        guard container.contains(key) else { return }
        do { value = try container.decode(T.self, forKey: key) } catch { reject(key) }
    }
    func read<T: Decodable & Comparable>(_ value: inout T, _ key: Key, in range: ClosedRange<T>) {
        var new = value
        read(&new, key)
        if range.contains(new) { value = new } else { reject(key) }
    }
    /// Keeps the members this version knows.
    func read<T: RawRepresentable & Hashable>(_ value: inout Set<T>, _ key: Key) where T.RawValue == String {
        guard container.contains(key) else { return }
        do {
            let raw = try container.decode([String].self, forKey: key)
            value = Set(raw.compactMap(T.init))
            if raw.contains(where: { T(rawValue: $0) == nil }) { reject(key) }
        } catch { reject(key) }
    }
    func nested<Inner: CodingKey>(_ key: Key, _: Inner.Type, _ body: (TolerantContainer<Inner>) -> Void) {
        guard container.contains(key) else { return }
        do { body(TolerantContainer<Inner>(try container.nestedContainer(keyedBy: Inner.self, forKey: key), rejected)) } catch { reject(key) }
    }
    private func reject(_ key: Key) { rejected?.add((container.codingPath + [key]).map(\.stringValue).joined(separator: ".")) }
}

private final class RejectedKeys: Sendable {
    static let infoKey = CodingUserInfoKey(rawValue: "skerry.rejectedKeys").unsafelyUnwrapped // never nil for a constant
    private let list = Mutex<Set<String>>([])
    func add(_ key: String) { list.withLock { _ = $0.insert(key) } }
    var keys: Set<String> { list.withLock { $0 } }
}

// MARK: Settings file

public enum SettingsFileError: Error, Equatable, Sendable { case notSettings }

extension AppSettings {
    public struct ImportResult: Hashable, Sendable {
        public var settings: AppSettings
        /// Keys that were unknown, invalid, or not allowed in a file, sorted.
        public var ignoredKeys: [String]
    }

    private static let format = "skerry-settings"
    private static let consentKeys: Set<String> = ["sponsorBlockEnabled", "dislikesEnabled", "deArrowEnabled", "youTubeTermsAccepted"]

    /// A JSON object without nesting: `"bullets.opacity": 0.8`, `"skipModes.sponsor": "button"`. The same settings always give the same bytes.
    public func exported() throws -> Data {
        var file = try flattened().filter { !Self.consentKeys.contains($0.key) }
        file["format"] = .string(Self.format)
        file["version"] = .number(1)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(file)
    }

    /// Applies a file from `exported()` on top of these settings. Consent is not taken from a file: the user gives it in the app.
    public func importing(_ data: Data) throws -> ImportResult {
        let file: [String: JSONValue]
        do { file = try JSONDecoder().decode([String: JSONValue].self, from: data) } catch { throw SettingsFileError.notSettings }
        guard file["format"] == .string(Self.format) else { throw SettingsFileError.notSettings }

        let current = try flattened()
        var incoming = file.filter { $0.key != "format" && $0.key != "version" }
        var ignored = Set(incoming.keys.filter { Self.consentKeys.contains($0) || current[$0] == nil })
        incoming = incoming.filter { !ignored.contains($0.key) }
        // The first pass finds the invalid values, the second leaves them out so that the current ones stay.
        ignored.formUnion(try Self.decode(current.merging(incoming) { $1 }).rejected)
        incoming = incoming.filter { !ignored.contains($0.key) }
        return ImportResult(settings: try Self.decode(current.merging(incoming) { $1 }).settings, ignoredKeys: ignored.sorted())
    }

    private func flattened() throws -> [String: JSONValue] {
        // JSONEncoder leaves nil out, but a file must be able to say "every instance".
        var out: [String: JSONValue] = ["enabledPeerTubeHosts": .null]
        func add(_ value: JSONValue, _ path: String) {
            switch value {
            case .object(let o): for (k, v) in o { add(v, path.isEmpty ? k : path + "." + k) }
            // Every list here is a set of names.
            case .array(let a): out[path] = .array(a.sorted { ($0.string ?? "") < ($1.string ?? "") })
            default: out[path] = value
            }
        }
        add(try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(self)), "")
        return out
    }

    private static func decode(_ flat: [String: JSONValue]) throws -> (settings: AppSettings, rejected: Set<String>) {
        var root: [String: JSONValue] = [:]
        for (key, value) in flat {
            guard let dot = key.firstIndex(of: ".") else { root[key] = value; continue }
            let outer = String(key[..<dot])
            var inner: [String: JSONValue] = [:]
            if case .object(let o)? = root[outer] { inner = o }
            inner[String(key[key.index(after: dot)...])] = value
            root[outer] = .object(inner)
        }
        let rejected = RejectedKeys()
        let decoder = JSONDecoder()
        decoder.userInfo[RejectedKeys.infoKey] = rejected
        return (try decoder.decode(AppSettings.self, from: JSONEncoder().encode(root)), rejected.keys)
    }
}

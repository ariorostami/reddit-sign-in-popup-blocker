import Foundation
import Testing
import SkerryModel
@testable import SkerryLogic

private func decode(_ json: String) throws -> AppSettings { try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)) }
private func flat(_ data: Data) throws -> [String: Any] { try #require(JSONSerialization.jsonObject(with: data) as? [String: Any]) }

/// Every stored property differs from its default.
private let changed: AppSettings = {
    var s = AppSettings()
    s.appearance = .black; s.listLayout = .cards; s.gridColumns = 4; s.defaultTab = .library
    s.hiddenTabs = [.explore]; s.hiddenDetailSections = [.comments, .related]
    s.qualityOnWiFi = .p2160; s.qualityOnCellular = .p360; s.defaultSpeed = 1.5; s.preservePitch = false
    s.autoplayNext = false; s.enqueueRelated = true; s.relatedMaxMinutes = 20; s.autoplayOnOpen = .never
    s.resumePlayback = false; s.backgroundBehavior = .stop; s.remoteButtons = .skipItem
    s.gestures = GestureSettings(volume: false, brightness: false, swipeToSeek: false, doubleTapToSeek: false, seekStep: 30, longPressToSpeedUp: false,
                                 longPressSpeed: 3, pinchToFill: false, swipeDownToClose: false)
    s.hide = HideOptions(shorts: [.feed, .search], upcoming: [.feed], live: [.trending], watched: [.feed]); s.commentMinimumLikes = 5
    s.skipModes = Dictionary(uniqueKeysWithValues: SkipCategory.allCases.map { ($0, .off) }); s.showSkipNotice = false
    s.sponsorBlockEnabled = true; s.dislikesEnabled = true; s.deArrowEnabled = true; s.youTubeTermsAccepted = true
    s.enabledSources = [.ccc]; s.enabledPeerTubeHosts = ["video.example"]
    s.refreshInterval = .daily; s.notifyNewItems = true; s.historyPaused = true; s.searchHistoryPaused = true
    s.downloadOnCellular = true; s.backupInterval = .weekly
    s.bullets = BulletSettings(enabled: true, size: 1.5, opacity: 0.5, duration: 12, lanes: 3)
    s.subtitles = SubtitleStyle(enabled: true, language: "pt", size: 2, color: .yellow, background: .none)
    return s
}()

@Test func consentAndThirdPartyServicesStartOff() {
    let s = AppSettings()
    #expect(!s.sponsorBlockEnabled && !s.dislikesEnabled && !s.deArrowEnabled && !s.youTubeTermsAccepted && !s.bullets.enabled)
    #expect(s.skipModes.filter { $0.value == .automatic }.map(\.key) == [.custom])
    #expect(s.enabledPeerTubeHosts == nil && s.enabledSources == Set(SourceID.allCases))
}

@Test func settingsRoundTrip() throws {
    #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(changed)) == changed)
    #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(AppSettings())) == AppSettings())
}

@Test func everySettingIsEncodedUnderItsOwnKey() throws {
    let keys = Set(try flat(JSONEncoder().encode(changed)).keys)
    #expect(keys == Set(Mirror(reflecting: changed).children.compactMap(\.label)))
}

@Test func missingKeysUseDefaults() throws {
    #expect(try decode("{}") == AppSettings())
    let s = try decode(#"{"appearance":"dark","bullets":{"lanes":4},"skipModes":{"sponsor":"automatic"}}"#)
    var expected = AppSettings()
    expected.appearance = .dark; expected.bullets.lanes = 4; expected.skipModes[.sponsor] = .automatic
    #expect(s == expected)
}

@Test func invalidValuesUseDefaultsAndKeepTheRest() throws {
    let s = try decode("""
    {"appearance":"neon","gridColumns":99,"defaultSpeed":-1,"autoplayNext":"yes","listLayout":"grid","gestures":{"seekStep":0,"volume":false},
     "bullets":7,"skipModes":{"sponsor":"explode","intro":"button","future":"off"},"enabledSources":["ccc","gopher"],
     "hide":{"shorts":["feed","moon"],"live":3},"subtitles":null}
    """)
    var expected = AppSettings()
    expected.listLayout = .grid; expected.gestures.volume = false; expected.skipModes[.intro] = .button
    expected.enabledSources = [.ccc]; expected.hide.shorts = [.feed]
    #expect(s == expected)
}

@Test func settingsTabCannotBeHidden() {
    var s = AppSettings()
    s.hiddenTabs = Set(AppTab.allCases); s.defaultTab = .explore
    #expect(s.visibleTabs == [.settings] && s.startTab == .settings)
    s.hiddenTabs = [.home]; s.defaultTab = .home
    #expect(s.visibleTabs == [.explore, .library, .settings] && s.startTab == .explore)
    s.defaultTab = .library
    #expect(s.startTab == .library)
}

@Test func exportIsFlatAndHoldsNoConsent() throws {
    let data = try changed.exported()
    let object = try flat(data)
    #expect(object.values.allSatisfy { !($0 is [String: Any]) })
    #expect(object["skipModes.sponsor"] as? String == "off")
    #expect(object["bullets.opacity"] as? Double == 0.5)
    #expect(object["hide.shorts"] as? [String] == ["feed", "search"])
    #expect(object["format"] as? String == "skerry-settings")
    for key in ["sponsorBlockEnabled", "dislikesEnabled", "deArrowEnabled", "youTubeTermsAccepted"] { #expect(object[key] == nil) }
    #expect(try changed.exported() == data) // same settings, same file
}

@Test func importRestoresEverythingButConsent() throws {
    let result = try AppSettings().importing(changed.exported())
    var expected = changed
    expected.sponsorBlockEnabled = false; expected.dislikesEnabled = false; expected.deArrowEnabled = false; expected.youTubeTermsAccepted = false
    #expect(result.settings == expected && result.ignoredKeys.isEmpty)
    let back = try changed.importing(AppSettings().exported())
    #expect(back.settings.youTubeTermsAccepted && back.settings.enabledPeerTubeHosts == nil && back.ignoredKeys.isEmpty)
    #expect(back.settings.appearance == .system && back.settings.hiddenTabs.isEmpty)
}

@Test func importKeepsCurrentValuesForMissingOrBadKeys() throws {
    let file = #"{"format":"skerry-settings","appearance":"light","gridColumns":77,"bullets.lanes":"many","bullets.size":2,"wallpaper":"reef","youTubeTermsAccepted":true,"skipModes.intro":"zap"}"#
    var current = changed
    current.youTubeTermsAccepted = false
    let result = try current.importing(Data(file.utf8))
    var expected = current
    expected.appearance = .light; expected.bullets.size = 2
    #expect(result.settings == expected)
    #expect(result.ignoredKeys == ["bullets.lanes", "gridColumns", "skipModes.intro", "wallpaper", "youTubeTermsAccepted"])
}

@Test func importRefusesOtherFiles() {
    for text in ["", "[]", "{\"theme\":\"dark\"}", "{\"format\":\"other\"}"] {
        #expect(throws: SettingsFileError.notSettings) { try AppSettings().importing(Data(text.utf8)) }
    }
}

@Test func valuesDerivedFromChoices() {
    #expect(VideoQuality.automatic.maxHeight == nil && VideoQuality.p1080.maxHeight == 1080)
    #expect(RefreshInterval.manual.seconds == nil && RefreshInterval.sixHours.seconds == 21_600)
    #expect(BackupInterval.off.seconds == nil && BackupInterval.daily.seconds == 86_400)
}

@Test func adBlockingIsOnUnlessSwitchedOffAndSurvivesExport() throws {
    #expect(AppSettings().blockYouTubeAds)
    var s = AppSettings(); s.blockYouTubeAds = false
    #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)).blockYouTubeAds == false)
    #expect(try AppSettings().importing(s.exported()).settings.blockYouTubeAds == false)
}

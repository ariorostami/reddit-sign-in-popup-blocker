import Foundation

/// Everything that identifies this build in one place.
enum Config {
    static let bundleID = "com.ariorostami.skerry"
    static let appGroup = LinkInbox.appGroup
    static let refreshTaskID = "com.ariorostami.skerry.refresh"
    static let downloadSessionID = "com.ariorostami.skerry.downloads"

    /// Where people reach us about content and bugs (guideline 1.2 asks for published contact details).
    /// NEEDS OWNER: set a monitored address before release. While nil, the app offers the public issue tracker instead.
    static let contactEmail: String? = nil
    static let supportURL = URL(string: "https://github.com/ariorostami/reddit-sign-in-popup-blocker/issues")!
    static let sourceCodeURL = URL(string: "https://github.com/ariorostami/reddit-sign-in-popup-blocker/tree/main/skerry")!
    /// NEEDS OWNER: must point at Skerry's own policy before release.
    static let privacyPolicyURL = URL(string: "https://github.com/ariorostami/reddit-sign-in-popup-blocker/blob/main/skerry/docs/PRIVACY.md")!

    static let youTubeTermsURL = URL(string: "https://www.youtube.com/t/terms")!
    static let googlePrivacyURL = URL(string: "https://policies.google.com/privacy")!

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"

    /// False in builds made with `SKERRY_NO_YOUTUBE`. Hide every YouTube screen and setting when it is false.
    #if SKERRY_NO_YOUTUBE
    static let hasYouTube = false
    #else
    static let hasYouTube = true
    #endif
}

import Foundation
import SkerryModel
import SkerrySources
import SkerryStore
import SkerryTransfer

/// Plain words for an error, and what the user can do about it. `ErrorState` shows one.
struct ErrorText: Equatable {
    enum Fix: Equatable { case retry, apiKey, none }
    var title: String
    var message: String
    var symbol = "exclamationmark.triangle"
    var fix = Fix.retry

    init(title: String, message: String, symbol: String = "exclamationmark.triangle", fix: Fix = .retry) {
        self.title = title; self.message = message; self.symbol = symbol; self.fix = fix
    }

    init(_ error: any Error) {
        switch error {
        case let error as SourceError: self = Self.source(error)
        case let error as LibraryError: self = Self.library(error)
        case let error as SponsorBlockError:
            switch error {
            case .invalidDraft: self.init(title: "Check the times", message: "The segment does not fit this video.", fix: .none)
            case .rejected(let reason): self.init(title: "SponsorBlock said no", message: reason.isEmpty ? "No reason was given." : reason, fix: .none)
            case .duplicate: self.init(title: "Already there", message: "Someone has marked this segment before.", fix: .none)
            }
        case let error as LocalizedError:
            self.init(title: "That didn't work", message: error.errorDescription ?? error.localizedDescription)
        default:
            self.init(title: "That didn't work", message: (error as NSError).localizedDescription)
        }
    }

    private static func source(_ error: SourceError) -> ErrorText {
        switch error {
        case .notFound: ErrorText(title: "Not there any more", message: "The source has removed it, made it private, or the address is wrong.", symbol: "questionmark.circle", fix: .none)
        case .unsupported: ErrorText(title: "Skerry can't show this", message: "It is restricted, or comes from a site Skerry doesn't include.", symbol: "nosign", fix: .none)
        case .needsAPIKey: ErrorText(title: "Needs a YouTube key", message: "Searching and comments on YouTube need your own free API key. Everything else works without one.", symbol: "key", fix: .apiKey)
        case .invalidAPIKey: ErrorText(title: "YouTube refused your key", message: "Check the key, that YouTube Data API v3 is switched on for it, and that it isn't limited to another app.", symbol: "key.slash", fix: .apiKey)
        case .quotaExceeded: ErrorText(title: "Daily limit reached", message: "Your YouTube key has used up today's requests. The limit resets at midnight Pacific time.", symbol: "hourglass", fix: .none)
        case .rateLimited(let wait):
            ErrorText(title: "Too many requests", message: wait.map { "The source asks for a break of \(Duration.seconds(max($0, 1)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 1)))." } ?? "The source asks for a short break. Try again in a few minutes.", symbol: "hourglass")
        case .http(let status): ErrorText(title: "The source has a problem", message: "Its server answered with error \(status). Try again later.")
        case .badData: ErrorText(title: "Unexpected answer", message: "The source sent something Skerry doesn't understand. It may have changed.")
        case .offline: ErrorText(title: "No connection", message: "Skerry can't reach the source. Check your connection and try again.", symbol: "wifi.slash")
        }
    }

    private static func library(_ error: LibraryError) -> ErrorText {
        switch error {
        case .cannotOpen(let reason): ErrorText(title: "The library can't be opened", message: "The file may be damaged (\(reason)).")
        case .newerDatabase, .newerSnapshot: ErrorText(title: "Made by a newer Skerry", message: "Update the app to open this library.", fix: .none)
        case .database(_, let message): ErrorText(title: "The library has a problem", message: "Saving or reading failed (\(message)). The device may be out of space.")
        case .corruptRecord: ErrorText(title: "A damaged entry", message: "One entry in the library can't be read.", fix: .none)
        case .notFound: ErrorText(title: "No longer in your library", message: "It was removed in the meantime.", symbol: "questionmark.circle", fix: .none)
        case .invalidReference, .invalidValue: ErrorText(title: "That can't be saved", message: "Some of the details are missing or out of range.", fix: .none)
        case .downloadNotPermitted: ErrorText(title: "Saving isn't allowed", message: "The publisher hasn't given permission to keep a copy.", symbol: "nosign", fix: .none)
        case .invalidSnapshot: ErrorText(title: "This backup is damaged", message: "Nothing was changed in your library.", fix: .none)
        }
    }
}

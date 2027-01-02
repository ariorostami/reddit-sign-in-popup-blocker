import Foundation

public enum Format {
    /// "1:02:03" or "4:05". A dash pattern when the length is not a usable number.
    public static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds < 1e9 else { return "–:––" }
        let s = Int(max(seconds, 0))
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        return s >= 3600 ? "\(s / 3600):\(two(s / 60 % 60)):\(two(s % 60))" : "\(s / 60):\(two(s % 60))"
    }

    /// "1 hour, 2 minutes, 3 seconds", for VoiceOver. Nil when the length is not a usable number.
    public static func spokenDuration(_ seconds: Double, locale: Locale = .current) -> String? {
        guard seconds.isFinite, seconds < 1e9 else { return nil }
        return Duration.seconds(Int(max(seconds, 0)))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(locale))
    }

    /// "12K"
    public static func count(_ n: Int, locale: Locale = .current) -> String {
        n.formatted(.number.notation(.compactName).locale(locale))
    }

    /// "3 hours ago"
    public static func relative(_ date: Date, now: Date = .now, locale: Locale = .current) -> String {
        var style = Date.AnchoredRelativeFormatStyle(anchor: date, presentation: .named, unitsStyle: .wide)
        style.locale = locale
        return style.format(now)
    }

    public static func fileSize(_ bytes: Int64, locale: Locale = .current) -> String {
        bytes.formatted(.byteCount(style: .file).locale(locale))
    }
}

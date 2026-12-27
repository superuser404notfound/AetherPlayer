import Foundation

/// The language a file starts in, for audio and for subtitles. One pick each, stored as a language code.
enum LanguageSetting {
    static let audioKey = "playback.preferredAudioLanguage"
    static let subtitleKey = "playback.preferredSubtitleLanguage"

    /// Audio: the file's own default track. Subtitles: none.
    static let none = ""
    /// Follows the languages the system is set to.
    static let system = "system"

    /// ISO 639-1 codes offered in the picker, by the name each has in the app's language.
    static let codes = [
        "ar", "bg", "bn", "ca", "cs", "da", "de", "el", "en", "es", "et", "eu", "fa", "fi", "fr", "gl", "he",
        "hi", "hr", "hu", "id", "is", "it", "ja", "ko", "lt", "lv", "ms", "nb", "nl", "pl", "pt", "ro", "ru",
        "sk", "sl", "sr", "sv", "ta", "te", "th", "tr", "uk", "vi", "zh",
    ]

    static func name(_ code: String, locale: Locale = .current) -> String {
        guard let name = locale.localizedString(forLanguageCode: code) else { return code.uppercased() }
        return name.prefix(1).localizedUppercase + name.dropFirst()
    }

    static func sortedCodes(locale: Locale = .current) -> [String] {
        codes.sorted { name($0, locale: locale).localizedStandardCompare(name($1, locale: locale)) == .orderedAscending }
    }

    /// What the engine gets as `preferredAudioLanguages` and `preferredSubtitleLanguages`.
    static func preference(_ stored: String?, systemLanguages: [String] = Locale.preferredLanguages) -> [String] {
        switch stored {
        case nil, none: return []
        case system:
            var seen = Set<String>()
            return systemLanguages
                .compactMap { Locale(identifier: $0).language.languageCode?.identifier }
                .flatMap(variants)
                .filter { seen.insert($0).inserted }
        case let code?: return variants(code)
        }
    }

    /// Norwegian files are mostly tagged `nor`, which the engine tells apart from Bokmål.
    private static func variants(_ code: String) -> [String] {
        ["nb", "nn", "no"].contains(code) ? [code] + ["nb", "no"].filter { $0 != code } : [code]
    }

    static func audio(_ defaults: UserDefaults = .standard) -> [String] {
        preference(defaults.string(forKey: audioKey))
    }

    static func subtitles(_ defaults: UserDefaults = .standard) -> [String] {
        preference(defaults.string(forKey: subtitleKey))
    }
}

import Foundation

struct DownloadPreset: Codable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let options: DownloadOptions
    let conversion: ConversionPreferences

    init(id: UUID = UUID(), name: String, options: DownloadOptions, conversion: ConversionPreferences) {
        self.id = id
        self.name = name
        self.options = options
        self.conversion = conversion
    }

    static func validName(_ proposed: String, saved: [DownloadPreset]) -> String? {
        let name = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        let used = BuiltInDownloadPreset.allCases.map(\.name) + saved.map(\.name)
        guard !name.isEmpty, name.count <= 80,
              !used.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return nil }
        return name
    }
}

enum BuiltInDownloadPreset: CaseIterable, Identifiable {
    case m4bOnly, originalAndM4B, mp3ByChapter

    var id: Self { self }

    var name: String {
        switch self {
        case .m4bOnly: "M4B only"
        case .originalAndM4B: "Original + M4B"
        case .mp3ByChapter: "MP3 by chapter"
        }
    }

    func settings(keeping current: DownloadOptions) -> (DownloadOptions, ConversionPreferences) {
        var options = current
        options.downloadAudio = true
        options.convert = true
        options.keepOriginal = self == .originalAndM4B
        var conversion = ConversionPreferences()
        if self == .mp3ByChapter {
            conversion.format = .mp3
            conversion.chapterMode = .separate
        }
        return (options, conversion)
    }
}

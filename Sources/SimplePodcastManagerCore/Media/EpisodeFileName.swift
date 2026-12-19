import Foundation

public enum EpisodeFileName {
    public struct ParsedFileMetadata: Equatable, Sendable {
        public var fileStem: String
        public var episodeTitle: String
        public var podcastTitle: String?
        public var publicationDate: Date?

        public init(fileStem: String, episodeTitle: String, podcastTitle: String?, publicationDate: Date?) {
            self.fileStem = fileStem
            self.episodeTitle = episodeTitle
            self.podcastTitle = podcastTitle
            self.publicationDate = publicationDate
        }
    }

    public static func fileName(for episode: Episode, fileExtension: String) -> String {
        let normalizedExtension = fileExtension.isEmpty ? "bin" : fileExtension.lowercased()
        return fileStem(for: episode) + "." + normalizedExtension
    }

    public static func fileStem(for episode: Episode) -> String {
        let title = sanitizedComponent(episode.title)
        let podcastTitle = sanitizedComponent(episode.podcastTitle)
        let fallbackStem = episode.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? UUID().uuidString : episode.id

        var stem = ""
        if let publicationDate = episode.publicationDate {
            stem += dateFormatter.string(from: publicationDate) + "-"
        }

        if !title.isEmpty {
            stem += title
        } else if !podcastTitle.isEmpty {
            stem += podcastTitle
        } else {
            stem += fallbackStem
        }

        if !podcastTitle.isEmpty {
            stem += "-(\(podcastTitle))"
        }

        return stem
    }

    public static func directoryName(for subscription: PodcastSubscription) -> String {
        let title = sanitizedComponent(subscription.title)
        return title.isEmpty ? subscription.id.uuidString : title
    }

    public static func publicationDate(from fileURL: URL) -> Date? {
        parsedMetadata(from: fileURL)?.publicationDate
    }

    public static func parsedMetadata(from fileURL: URL) -> ParsedFileMetadata? {
        parsedMetadata(fromFileStem: fileURL.deletingPathExtension().lastPathComponent)
    }

    public static func isMetadataSidecar(_ fileURL: URL) -> Bool {
        fileURL.lastPathComponent.hasPrefix("._")
    }

    public static func isManagedEpisodeFile(_ fileURL: URL, for subscription: PodcastSubscription) -> Bool {
        guard fileURL.hasDirectoryPath == false else {
            return false
        }
        guard fileURL.pathExtension.caseInsensitiveCompare("mp3") == .orderedSame else {
            return false
        }
        guard !isMetadataSidecar(fileURL) else {
            return false
        }

        guard let podcastTitle = parsedMetadata(from: fileURL)?.podcastTitle else {
            return false
        }

        return subscription.currentAndPreviousTitles.contains {
            titlesMatch(podcastTitle, $0)
        }
    }

    static func samePublicationDay(_ lhs: Date, _ rhs: Date) -> Bool {
        dateFormatter.string(from: lhs) == dateFormatter.string(from: rhs)
    }

    public static func isConservativeMatch(
        _ fileURL: URL,
        for episode: Episode,
        subscription: PodcastSubscription,
        knownTitles: [String] = []
    ) -> Bool {
        guard isManagedEpisodeFile(fileURL, for: subscription),
              let metadata = parsedMetadata(from: fileURL),
              let filePublicationDate = metadata.publicationDate,
              let episodePublicationDate = episode.publicationDate else {
            return false
        }

        guard samePublicationDay(filePublicationDate, episodePublicationDate) else {
            return false
        }

        let fileTitle = sanitizedComponent(metadata.episodeTitle)
        return ([episode.title] + knownTitles).contains {
            fileTitle.caseInsensitiveCompare(sanitizedComponent($0)) == .orderedSame
        }
    }

    public static func uniqueConservativeMatches(
        in files: [URL],
        to episodes: [Episode],
        subscription: PodcastSubscription,
        downloadsByEpisodeID: [String: DownloadedEpisodeRecord] = [:]
    ) -> [String: URL] {
        guard !files.isEmpty, !episodes.isEmpty else { return [:] }
        let filesByStem = Dictionary(grouping: files) {
            $0.deletingPathExtension().lastPathComponent
        }
        let exactFiles = Set(episodes.compactMap { episode -> URL? in
            let candidates = filesByStem[fileStem(for: episode)] ?? []
            return candidates.count == 1 ? candidates[0] : nil
        })
        let unmatchedFiles = files.filter { !exactFiles.contains($0) }
        guard !unmatchedFiles.isEmpty else { return [:] }
        let unmatchedEpisodes = episodes.filter {
            filesByStem[fileStem(for: $0)] == nil
        }

        var candidatesByEpisodeID: [String: [URL]] = [:]
        var episodeIDsByCandidateFile: [URL: Set<String>] = [:]
        for episode in unmatchedEpisodes {
            var knownTitles: [String] = []
            if let record = downloadsByEpisodeID[episode.id],
               record.subscriptionID == subscription.id,
               episode.subscriptionID == subscription.id,
               record.episodeID == episode.id,
               !episode.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                knownTitles = record.knownTitles
            }
            let candidates = unmatchedFiles.filter {
                isConservativeMatch($0, for: episode, subscription: subscription, knownTitles: knownTitles)
            }
            candidatesByEpisodeID[episode.id] = candidates
            for candidate in candidates {
                episodeIDsByCandidateFile[candidate, default: []].insert(episode.id)
            }
        }

        var matches: [String: URL] = [:]
        for episode in unmatchedEpisodes {
            guard let candidates = candidatesByEpisodeID[episode.id],
                  candidates.count == 1,
                  let candidate = candidates.first,
                  episodeIDsByCandidateFile[candidate]?.count == 1 else {
                continue
            }
            matches[episode.id] = candidate
        }
        return matches
    }

    public static func parsedMetadata(fromFileStem fileStem: String) -> ParsedFileMetadata {
        var remainingStem = fileStem
        var publicationDate: Date?
        var podcastTitle: String?

        if remainingStem.count >= 11 {
            let prefixEndIndex = remainingStem.index(remainingStem.startIndex, offsetBy: 10)
            if prefixEndIndex < remainingStem.endIndex, remainingStem[prefixEndIndex] == "-" {
                let datePrefix = String(remainingStem[..<prefixEndIndex])
                publicationDate = dateFormatter.date(from: datePrefix)
                if publicationDate != nil {
                    remainingStem = String(remainingStem[remainingStem.index(after: prefixEndIndex)...])
                }
            }
        }

        if
            remainingStem.hasSuffix(")"),
            let openRange = remainingStem.range(of: "-(", options: .backwards)
        {
            podcastTitle = String(remainingStem[openRange.upperBound..<remainingStem.index(before: remainingStem.endIndex)])
            remainingStem = String(remainingStem[..<openRange.lowerBound])
        }

        return ParsedFileMetadata(
            fileStem: fileStem,
            episodeTitle: remainingStem,
            podcastTitle: podcastTitle,
            publicationDate: publicationDate
        )
    }

    private static func sanitizedComponent(_ value: String) -> String {
        var asciiFriendly = value
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{201D}", with: "\"")
            .replacingOccurrences(of: "\u{2013}", with: "-")
            .replacingOccurrences(of: "\u{2014}", with: "-")
            .replacingOccurrences(of: "\u{2026}", with: "...")
        for (source, replacement) in specialLatinReplacements {
            asciiFriendly = asciiFriendly.replacingOccurrences(of: source, with: replacement)
        }
        let trimmed = asciiFriendly
            .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let disallowed = CharacterSet(charactersIn: "/:\\?%*\"<>|")
        let asciiOnly = String(trimmed.unicodeScalars.map { scalar -> Character in
            (32...126).contains(scalar.value) ? Character(scalar) : "-"
        })
        let components = asciiOnly.components(separatedBy: disallowed)
        var collapsed = components
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        while collapsed.contains("--") {
            collapsed = collapsed.replacingOccurrences(of: "--", with: "-")
        }
        collapsed = collapsed.trimmingCharacters(in: CharacterSet(charactersIn: "-").union(.whitespacesAndNewlines))
        return collapsed.isEmpty ? "" : collapsed
    }

    private static let specialLatinReplacements: [(String, String)] = [
        ("ß", "ss"), ("ẞ", "SS"),
        ("Æ", "AE"), ("æ", "ae"),
        ("Œ", "OE"), ("œ", "oe"),
        ("Ø", "O"), ("ø", "o"),
        ("Ł", "L"), ("ł", "l"),
        ("Đ", "D"), ("đ", "d"),
        ("Ð", "D"), ("ð", "d"),
        ("Þ", "Th"), ("þ", "th"),
    ]

    private static func normalizedTitle(_ value: String) -> String {
        let scalars = value.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(scalars)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    static func titlesMatch(_ lhs: String, _ rhs: String) -> Bool {
        let lhsTitles = normalizedTitleVariants(lhs)
        let rhsTitles = normalizedTitleVariants(rhs)
        guard !lhsTitles.isEmpty, !rhsTitles.isEmpty else {
            return false
        }
        if !lhsTitles.isDisjoint(with: rhsTitles) {
            return true
        }

        for lhsTitle in lhsTitles {
            for rhsTitle in rhsTitles {
                let shorterTitle = lhsTitle.count < rhsTitle.count ? lhsTitle : rhsTitle
                let longerTitle = lhsTitle.count < rhsTitle.count ? rhsTitle : lhsTitle
                if shorterTitle.split(separator: " ").count >= 2,
                   longerTitle.contains(shorterTitle) {
                    return true
                }
            }
        }

        return false
    }

    private static func normalizedTitleVariants(_ value: String) -> Set<String> {
        Set([
            normalizedTitle(value),
            normalizedTitle(sanitizedComponent(value)),
        ].filter { !$0.isEmpty })
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter
    }()
}

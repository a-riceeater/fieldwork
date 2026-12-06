import Foundation

/// The choices in the Import Drill dialog, as the user makes them (text fields stay text), shared by
/// the Mac and Windows dialogs. Every file was picked in an open or save panel.
public struct DrillImportChoices: Sendable {
    // The show.
    public var showDestination: URL?
    public var allowApproximations = false
    public var pageMap: URL?
    public var flipX = false
    public var flipY = false
    public var stepsPerUnit = ""

    // The MusicXML count track.
    public var exportMusicXML = false
    public var musicXMLDestination: URL?
    public var audio: URL?
    public var audioOffset = ""
    public var followAudio = false
    public var clickCheck = false
    public var clickCheckDestination: URL?

    public init() {}

    /// The first thing still missing before Convert can run, if any.
    public var missing: String? {
        if showDestination == nil { return "Choose where to save the show." }
        if !stepsPerUnit.trimmingCharacters(in: .whitespaces).isEmpty && DrillImporter.number(stepsPerUnit).map({ $0 > 0 }) != true {
            return "Steps per unit must be a number greater than 0."
        }
        guard exportMusicXML else { return nil }
        if musicXMLDestination == nil { return "Choose where to save the MusicXML file." }
        if !audioOffset.trimmingCharacters(in: .whitespaces).isEmpty && DrillImporter.number(audioOffset) == nil {
            return "The audio offset must be a number of seconds."
        }
        if (followAudio || clickCheck) && audio == nil { return "Choose the recording (.wav)." }
        if clickCheck && clickCheckDestination == nil { return "Choose where to save the click check." }
        return nil
    }

    public var options: ConverterOptions {
        var options = ConverterOptions()
        options.allowApproximations = allowApproximations
        options.pageMap = pageMap
        options.flipX = flipX
        options.flipY = flipY
        options.stepsPerUnit = DrillImporter.number(stepsPerUnit)
        options.audio = audio
        options.audioOffset = DrillImporter.number(audioOffset)
        options.followAudio = followAudio && audio != nil
        options.clickCheck = clickCheck && audio != nil
        return options
    }
}

/// Converts a `.3du` drill with the bundled converter. The converter only sees copies in the
/// temporary folder; finished files are saved after every conversion succeeded, so a failure never
/// leaves a half-finished set of files behind.
public enum DrillImporter {
    /// Accepts "1.6" and "1,6"; empty means "not given".
    public static func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        return Double(trimmed).flatMap { $0.isFinite ? $0 : nil }
    }

    /// Runs the conversions `choices` ask for and saves their files. `progress` receives what is
    /// running ("Converting the drill…"). Throws `ConverterError.cancelled` when the task is cancelled.
    public static func convert(_ source: URL, choices: DrillImportChoices,
                               progress: @Sendable (String) -> Void) async throws -> (show: URL, report: ImportReport) {
        guard choices.missing == nil, let showDestination = choices.showDestination else {
            throw DrillImportFailure(choices.missing ?? "Choose where to save the show.")
        }
        let options = choices.options
        let musicXML = choices.exportMusicXML ? choices.musicXMLDestination : nil
        let click = options.clickCheck ? choices.clickCheckDestination : nil
        let service = ThreeDUConverterService()
        progress("Converting the drill…")
        let show = try await service.convert(source, to: .fieldwork, options: options)
        var score: ConverterResult?
        if musicXML != nil {
            progress(options.audio == nil ? "Writing the MusicXML count track…" : "Aligning the count track with the recording…")
            score = try await service.convert(source, to: .musicxml, options: options)
        }
        progress("Saving…")
        var saved: [ImportReport.SavedFile] = []
        try write(show.data, to: showDestination)
        if let musicXML, let score {
            try write(score.data, to: musicXML)
            saved.append(.init(role: "Count track", name: musicXML.lastPathComponent))
        }
        if let click, let wav = score?.clickCheck {
            try write(wav, to: click)
            saved.append(.init(role: "Click check", name: click.lastPathComponent))
        }
        let warnings = show.warnings + (score?.warnings ?? [])
        // The recording chosen for the count track also becomes the show's audio, and the count
        // track can be aligned again from the report.
        let recording = musicXML == nil ? nil : options.audio
        if let recording { saved.append(.init(role: "Recording, added to the show", name: recording.lastPathComponent)) }
        let realignment = musicXML.flatMap { url in
            recording == nil ? nil : ImportReport.Realignment(source: source, options: options, musicXML: url, clickCheck: click)
        }
        var report = ImportReport(sourceName: source.lastPathComponent, savedFiles: saved, diagnostics: warnings, realignment: realignment)
        report.recording = recording
        report.recordingOffset = score.flatMap { audioOffset(inMusicXML: $0.data) }
        report.alignmentHits = score.flatMap { alignmentHits(inMusicXML: $0.data) }
        return (showDestination, report)
    }

    public static func write(_ data: Data, to url: URL) throws {
        do { try data.write(to: url, options: .atomic) } catch {
            throw DrillImportFailure("“\(url.lastPathComponent)” could not be saved: \(error.localizedDescription)")
        }
    }

    /// Why an import failed, naming the converter build for bug reports.
    public static func explain(_ error: Error) -> String {
        let reason: String
        if let error = error as? ConverterError {
            reason = [error.errorDescription, error.recoverySuggestion].compactMap { $0 }.joined(separator: "\n")
        } else {
            reason = (error as? DrillImportFailure)?.message ?? error.localizedDescription
        }
        return "\(reason)\n\nConverter: \(ConverterLocator.buildInfo()?.summary ?? "build information missing")"
    }

    /// The audio time of count 0 that the converter used for a count track, from the
    /// `audio-offset-seconds` note it writes into the MusicXML identification.
    public static func audioOffset(inMusicXML data: Data) -> Double? {
        musicXMLNote(#"name="audio-offset-seconds">\s*([+-]?[0-9.]+)"#, in: data).first.flatMap(Double.init)
    }

    /// The converter's beat-hit rate and the rate chance gives, from its `alignment-beat-hits`
    /// note, such as "0.31 (chance 0.28)".
    public static func alignmentHits(inMusicXML data: Data) -> (rate: Double, chance: Double)? {
        let values = musicXMLNote(#"name="alignment-beat-hits">\s*([0-9.]+)\s*\(chance\s*([0-9.]+)\)"#, in: data).compactMap(Double.init)
        return values.count == 2 ? (values[0], values[1]) : nil
    }

    /// "Only 31% of beats landed on a sound in the recording, about what chance gives (28%)."
    public static func matchQuality(_ hits: (rate: Double, chance: Double)) -> String {
        let rate = hits.rate.formatted(.percent.precision(.fractionLength(0)))
        let chance = hits.chance.formatted(.percent.precision(.fractionLength(0)))
        let margin = hits.rate - hits.chance
        if margin >= 0.2 {
            // Beats hit well, but other offsets nearby fit almost as well.
            return "\(rate) of beats landed on a sound in the recording (chance gives \(chance)), but nearby offsets fit almost as well. Treat this guess with care."
        }
        return "Only \(rate) of beats landed on a sound in the recording, \(margin < 0.1 ? "about what" : "not much better than what") chance gives (\(chance)). Treat this guess with care."
    }

    /// The capture groups of `pattern` in the MusicXML header.
    private static func musicXMLNote(_ pattern: String, in data: Data) -> [String] {
        let text = String(decoding: data.prefix(64 * 1024), as: UTF8.self)
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return [] }
        return (1..<match.numberOfRanges).compactMap { group in Range(match.range(at: group), in: text).map { range in String(text[range]) } }
    }
}

/// A plain-language import failure that is not the converter's own.
public struct DrillImportFailure: Error, LocalizedError, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

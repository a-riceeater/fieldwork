import XCTest
@testable import DrillConvert

/// The Import Drill dialog's rules and the report's wording, shared by the Mac and Windows dialogs.
final class DrillImporterTests: XCTestCase {
    func testChoicesNeedTheirFilesAndMapToConverterOptions() {
        var choices = DrillImportChoices()
        XCTAssertEqual(choices.missing, "Choose where to save the show.")
        choices.showDestination = URL(fileURLWithPath: "/tmp/show.fieldwork")
        XCTAssertNil(choices.missing)
        XCTAssertEqual(choices.options, ConverterOptions())

        choices.stepsPerUnit = "1,6"
        XCTAssertEqual(choices.options.stepsPerUnit, 1.6)
        choices.stepsPerUnit = "0"
        XCTAssertEqual(choices.missing, "Steps per unit must be a number greater than 0.")
        choices.stepsPerUnit = ""

        choices.exportMusicXML = true
        XCTAssertEqual(choices.missing, "Choose where to save the MusicXML file.")
        choices.musicXMLDestination = URL(fileURLWithPath: "/tmp/show.musicxml")
        choices.audioOffset = "soon"
        XCTAssertEqual(choices.missing, "The audio offset must be a number of seconds.")
        choices.audioOffset = "-0.25"
        XCTAssertEqual(choices.options.audioOffset, -0.25)
        choices.clickCheck = true
        XCTAssertEqual(choices.missing, "Choose the recording (.wav).")
        XCTAssertFalse(choices.options.clickCheck, "never asks for a click check without a recording")
        choices.audio = URL(fileURLWithPath: "/tmp/show.wav")
        XCTAssertEqual(choices.missing, "Choose where to save the click check.")
    }

    func testReadsTheCountTrackNotes() {
        let xml = Data("<miscellaneous-field name=\"audio-offset-seconds\">0.5270 (automatic)</miscellaneous-field><miscellaneous-field name=\"alignment-beat-hits\">0.31 (chance 0.28)</miscellaneous-field>".utf8)
        XCTAssertEqual(DrillImporter.audioOffset(inMusicXML: xml), 0.527)
        let hits = DrillImporter.alignmentHits(inMusicXML: xml)
        XCTAssertEqual(hits?.rate, 0.31)
        XCTAssertEqual(DrillImporter.matchQuality(hits!), "Only 31% of beats landed on a sound in the recording, about what chance gives (28%). Treat this guess with care.")
    }

    func testReportListsSavedFilesAndRetellsWarnings() {
        let diagnostics = [
            ConverterDiagnostic(severity: "warning", code: "alignment_not_confident",
                                message: "automatic alignment is not confident (best offset +0.527 s); count 0 is placed at the start of the audio. Check with --click-check, then pass --audio-offset or --follow-audio"),
            ConverterDiagnostic(severity: "warning", code: "measure_numbers_filled",
                                message: "measure(s) 228 were missing from every set and were inferred so the counts divide evenly"),
            ConverterDiagnostic(severity: "warning", code: "bar_lines_estimated",
                                message: "measures 254-259, 260-262 do not divide evenly into their counts; bar lines inside them are estimated"),
            ConverterDiagnostic(severity: "lossy", code: "set_beyond_timeline", message: "2 set(s) start after the last stored count and were dropped"),
            ConverterDiagnostic(severity: "info", code: "notes_moved_to_next_set", message: "1 text note(s) between sets were attached to the next set"),
            ConverterDiagnostic(severity: "warning", code: "something_new", message: "a future warning"),
        ]
        let report = ImportReport(sourceName: "show.3du",
                                  savedFiles: [.init(role: "Count track", name: "show.musicxml")], diagnostics: diagnostics)
        XCTAssertEqual(report.sourceName, "show.3du")
        XCTAssertEqual(report.savedFiles.map(\.name), ["show.musicxml"])

        let notes = Dictionary(uniqueKeysWithValues: report.notes.map { ($0.code, $0) })
        XCTAssertTrue(notes["alignment_not_confident"]!.detail.contains("seconds into the recording"))
        XCTAssertFalse(notes["alignment_not_confident"]!.detail.contains("--"), "no command-line advice")
        XCTAssertEqual(notes["alignment_not_confident"]!.suggestedOffset, 0.527, "the guess can be applied from the report")
        XCTAssertNil(notes["measure_numbers_filled"]!.suggestedOffset)
        XCTAssertNil(report.realignment, "nothing to realign without a recording")
        XCTAssertTrue(notes["measure_numbers_filled"]!.detail.hasPrefix("Measure 228 wasn't"))
        XCTAssertTrue(notes["bar_lines_estimated"]!.detail.hasPrefix("Measures 254–259 and 260–262 don't"))
        XCTAssertEqual(notes["set_beyond_timeline"]!.detail, "2 sets start after the drill's last count, so they couldn't be imported.")
        XCTAssertTrue(notes["notes_moved_to_next_set"]!.detail.hasPrefix("1 text note sat"))
        XCTAssertEqual(notes["something_new"]!.detail, "A future warning.")
        XCTAssertTrue(report.technicalText.contains("[measure_numbers_filled] measure(s) 228"))

        XCTAssertEqual(report.needsAttention.first?.code, "set_beyond_timeline", "lost work comes first")
        XCTAssertEqual(report.forYourInformation.map(\.code), ["notes_moved_to_next_set"])
    }
}

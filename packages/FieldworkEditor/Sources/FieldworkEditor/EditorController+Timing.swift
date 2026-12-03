import Foundation
import DrillTiming
import DrillCore
import DrillDocument
import DrillMedia
import DrillExport
import FieldworkTour

extension EditorController {
    // MARK: Timing

    public func configureTimeline(numerator: Int, denominator: Int, bpm: Double, pulse: Rational?, measures: Int) {
        perform { try self.show.makeConfigureTimeline(movementID: self.movementID, meter: Meter(numerator, denominator), bpm: bpm, pulseUnit: pulse, measures: measures) }
    }

    public func setTempo(firstMeasure: Int, lastMeasure: Int, bpm: Double) {
        let indices = movement.timing.measures.enumerated().filter { $0.element.number >= firstMeasure && $0.element.number <= lastMeasure }.map(\.offset)
        guard let lo = indices.first, let hi = indices.last else {
            report(DrillError("Those measures are not in the timeline."))
            return
        }
        let movementID = self.movementID
        performTiming { resolution in try self.show.makeTempo(movementID: movementID, measures: lo...hi, bpm: bpm, resolution: resolution) }
    }

    /// Counts-only tempo: applies to the whole measures that the move into the
    /// current set spans, so designers never have to think in measure numbers.
    public func setTempoForCurrentMove(bpm: Double) {
        guard let map, let set = currentSet, let previous = show.previousSet(before: set.id) else {
            report(DrillError("Choose a set after the opening set to change the tempo of its move."))
            return
        }
        do {
            let start = try map.musicalPosition(at: previous.cursor)
            let end = try map.musicalPosition(at: set.cursor)
            let endsOnDownbeat = end.beat == 1 && end.beatFraction.isZero && end.holdOffsetSeconds == nil
            let lo = start.measureIndex, hi = max(lo, endsOnDownbeat ? end.measureIndex - 1 : end.measureIndex)
            let movementID = self.movementID
            performTiming { resolution in try self.show.makeTempo(movementID: movementID, measures: lo...hi, bpm: bpm, resolution: resolution) }
        } catch {
            report(error)
        }
    }

    /// The notated tempo of the move into `set` (the current set by default), read from the beats
    /// it spans: one value when steady, the slowest and fastest when it changes.
    /// For the opening set, the tempo of the beat it arrives on.
    public func moveTempo(into set: ArrivalSet? = nil) -> ClosedRange<Double>? {
        guard let set = set ?? currentSet else { return nil }
        let timing = movement.timing
        guard let end = timing.eventIndex(of: set.cursor.eventID) else { return nil }
        let start = show.previousSet(before: set.id).flatMap { timing.eventIndex(of: $0.cursor.eventID) }
        let tempos: [Double]
        if let start, start < end {
            tempos = timing.events[start..<end].compactMap { timing.baselineTempo(of: $0) }
        } else {
            tempos = timing.events[end...].lazy.compactMap { timing.baselineTempo(of: $0) }.first.map { [$0] } ?? []
        }
        let rounded = tempos.filter(\.isFinite).map { ($0 * 10).rounded() / 10 }
        guard let low = rounded.min(), let high = rounded.max() else { return nil }
        return low...high
    }

    public var currentMoveTempo: ClosedRange<Double>? { moveTempo() }

    public func setCurrentSetMarkers(rehearsalMark: String, measureMarker: String) {
        guard let set = currentSet, set.rehearsalMark != rehearsalMark || set.measureMarker != measureMarker else { return }
        perform(.updateSetMarkers(set.id, rehearsalMark: rehearsalMark, measureMarker: measureMarker))
    }

    public func setCountingMode(_ mode: CountingMode) {
        guard show.countingMode != mode else { return }
        perform(.setCountingMode(mode))
    }

    public func setFitMode(_ mode: FitMode) {
        var track = movement.timing
        guard track.fitMode != mode else { return }
        track.fitMode = mode
        perform(.batch(mode == .preserveAudioPins ? "Preserve Audio Pins" : "Preserve Notated Tempo", [.replaceTiming(movementID, track)]))
    }

    private func playheadFrame() throws -> Int64 {
        guard let asset = audioAsset else { throw DrillError("Import audio before aligning music.") }
        guard playheadSeconds >= 0 else { throw DrillError("Move the playhead into the audio before aligning.") }
        return Int64((playheadSeconds * asset.sampleRate).rounded())
    }

    /// "Align measure/beat here".
    public func alignHere(measure: Int, beat: Int) {
        do {
            let frame = try playheadFrame()
            guard let cursor = try map?.cursor(measureNumber: measure, beat: beat) else { return }
            let movementID = self.movementID
            performTiming { resolution in try self.show.makeAlignHere(movementID: movementID, cursor: cursor, sampleFrame: frame, resolution: resolution) }
        } catch { report(error) }
    }

    /// "Align selected set arrival here": pins the set the user chose, not the one
    /// the old timing happened to place at the playhead.
    public func alignSelectedSetHere() {
        do {
            let frame = try playheadFrame()
            let setID = alignSetID
            performTiming({ resolution in try self.show.makeAlignSetArrival(setID, sampleFrame: frame, resolution: resolution) }) {
                // The set now arrives at the playhead, so show it and keep it editable.
                self.currentSetID = setID
                self.isBetweenSets = false
            }
        } catch { report(error) }
    }

    /// Pins the opening set's arrival (count 0) to a time in the recording, as a
    /// drill import's count track does. An offset of 0 needs no pin, and a negative
    /// one (music before the recording starts) cannot be pinned.
    public func alignOpeningSet(atSeconds seconds: Double) {
        guard seconds > 0.0005, let asset = audioAsset, let opening = setsInMovement.first else { return }
        let frame = Int64((seconds * asset.sampleRate).rounded())
        performTiming { resolution in try self.show.makeAlignSetArrival(opening.id, sampleFrame: frame, resolution: resolution) }
    }

    public func moveAnchor(_ id: AnchorID, toSeconds seconds: Double) {
        guard let asset = audioAsset else { return }
        let frame = Int64((max(0, seconds) * asset.sampleRate).rounded())
        let movementID = self.movementID
        performTiming { _ in try self.show.makeMoveAnchor(movementID: movementID, anchorID: id, sampleFrame: frame) }
    }

    public func removeAnchor(_ id: AnchorID) {
        perform { try self.show.makeRemoveAnchor(movementID: self.movementID, anchorID: id) }
    }

    public func countsOnly() {
        handleTour(TourEvent.countsOnly)
        statusMessage = "No music: playback follows the tempo."
    }

    // MARK: Audio

    /// Embeds decoded audio in the document and sets it as the movement's music.
    public func importAudio(_ data: Data, fileExtension: String, originalFilename: String,
                            sampleRate: Double, frameCount: Int64, channelCount: Int) {
        var document = ShowDocument(show: show, assets: assets)
        let info = document.embed(data, fileExtension: fileExtension, originalFilename: originalFilename,
                                  sampleRate: sampleRate, frameCount: frameCount, channelCount: channelCount)
        assets[info.archivePath] = data
        host?.recordAsset(path: info.archivePath, data: data)
        perform { try self.show.makeImportAudio(info, movementID: self.movementID) }
    }

    /// Imports a WAV file with the portable decoder. Other formats need the platform's decoder
    /// and `importAudio(_:fileExtension:originalFilename:sampleRate:frameCount:channelCount:)`.
    public func importAudio(_ data: Data, originalFilename: String) {
        do {
            guard let container = AudioSniffer.detect(data) else {
                throw DrillError("\(originalFilename) is not a WAV or MP3 file.")
            }
            guard container == .wav else {
                throw DrillError("\(originalFilename) is an MP3; this build imports WAV files only.")
            }
            let pcm = try WAVDecoder.decode(data)
            importAudio(data, fileExtension: container.rawValue, originalFilename: originalFilename,
                        sampleRate: pcm.sampleRate, frameCount: pcm.frameCount, channelCount: pcm.channelCount)
        } catch {
            report(error)
        }
    }

    /// Stops playback audio and asks the platform's `audioLoader` to load the movement's audio.
    public func loadAudioForCurrentMovement() {
        audioGeneration += 1
        transport.stop()
        peaks = nil
        guard let asset = audioAsset, let data = assets[asset.archivePath] else {
            audioStatus = hasAudio ? "Audio missing" : "No audio"
            return
        }
        guard let audioLoader else {
            audioStatus = "\(asset.originalFilename) · \(TimeFormat.clock(asset.durationSeconds)) · \(Int(asset.sampleRate)) Hz"
            return
        }
        audioStatus = "Decoding \(asset.originalFilename)…"
        audioLoader(asset, data, audioGeneration)
    }

    /// The platform's audio loader reports the decoded audio (or why it failed). Stale generations are ignored.
    public func audioLoaded(_ result: Result<(peaks: WaveformPeaks, duration: Double, sampleRate: Double), Error>, generation: Int) {
        guard generation == audioGeneration, let asset = audioAsset else { return }
        switch result {
        case .success(let audio):
            peaks = audio.peaks
            audioStatus = "\(asset.originalFilename) · \(TimeFormat.clock(audio.duration)) · \(Int(audio.sampleRate)) Hz"
        case .failure(let error):
            audioStatus = "Could not decode \(asset.originalFilename): \(error.localizedDescription)"
        }
    }

    /// Reports that the platform could not open the audio for playback.
    public func audioFailed(_ message: String) {
        audioStatus = message
    }

    // MARK: Playback

    public func togglePlay() { isPlaying ? pause() : play() }

    /// Starts playback. The frontend calls `tick()` once per display frame while `isPlaying`.
    public func play() {
        guard !deferDraftExit({ [weak self] in self?.play() }) else { return }
        isBetweenSets = true
        transport.play(from: playheadSeconds)
        isPlaying = true
        lastPlaybackSetIndex = evaluator?.setIndex(atPulse: currentPulse)
    }

    public func pause() {
        transport.pause()
        isPlaying = false
        playheadSeconds = transport.currentTime
        if wholeCountsOnly, let map {
            let location = map.locate(audioTime: playheadSeconds)
            // Keep pre-roll and elapsed holds intact when already on a whole count.
            if !location.isPreRoll, !location.isPastEnd,
               abs(location.pulse - location.pulse.rounded()) > 1e-6 {
                let count = min(location.pulse.rounded(), floor(map.totalPulses.doubleValue))
                if let time = try? map.audioTime(atPulse: Rational(Int64(count))) {
                    playheadSeconds = time
                    transport.seek(to: time)
                }
            }
        }
        snapToSetIfAtArrival()
    }

    public func seek(to seconds: Double) {
        guard !deferDraftExit({ [weak self] in self?.seek(to: seconds) }) else { return }
        playheadSeconds = seconds
        transport.seek(to: seconds)
        if !isPlaying { snapToSetIfAtArrival() }
    }

    /// Samples the playback clock; call once per display frame while playing.
    public func tick() {
        guard isPlaying else { return }
        playheadSeconds = transport.currentTime
        if playheadSeconds > timelineDuration + 1 { pause(); return }
        guard let evaluator else { return }
        let index = evaluator.setIndex(atPulse: currentPulse)
        if let last = lastPlaybackSetIndex, index != last,
           tour.currentStep?.requirements.contains(where: { $0.contains(TourEvent.playbackCrossedSet) }) == true {
            handleTour(TourEvent.playbackCrossedSet)
        }
        lastPlaybackSetIndex = index
    }

    /// When the playhead rests on an arrival, that set becomes editable again.
    public func snapToSetIfAtArrival() {
        guard let evaluator else { return }
        let pulse = currentPulse
        let index = evaluator.setIndex(atPulse: pulse)
        currentSetID = evaluator.sets[index].id
        isBetweenSets = abs(evaluator.pulses[index] - pulse) > 1e-6
    }

    // MARK: Export

    public func coordinatePDF(options: CoordinateExportOptions) throws -> Data {
        let data = try CoordinateSheet.render(show, movementID: movementID, options: options)
        handleTour(TourEvent.pdfPreviewed)
        return data
    }

    /// Analysis results, recomputed once per revision.
    public var analysisIssues: [DrillIssue] {
        if let cached = analysisCache, cached.revision == session.revision { return cached.issues }
        let issues = (try? DrillAnalyzer.analyze(show, movementID: movementID, map: map)) ?? []
        analysisCache = (session.revision, issues)
        return issues
    }

    // MARK: Readouts

    /// Shows one-based marching counts within the move, using cached set pulses.
    public func moveCountLabel(atPulse pulse: Double, places: Int) -> String {
        guard let evaluator, !evaluator.sets.isEmpty else { return "" }
        let index = evaluator.setIndex(atPulse: pulse)
        let from = evaluator.sets[index].label
        guard index + 1 < evaluator.sets.count,
              pulse > evaluator.pulses[index] + 1e-9 else {
            return "Set \(from)"
        }
        let elapsed = max(0, pulse - evaluator.pulses[index])
        let duration = evaluator.pulses[index + 1] - evaluator.pulses[index]
        let marchingCount = min(elapsed + 1, duration)
        let count = wholeCountsOnly
            ? TimeFormat.decimal(max(1, floor(marchingCount + 1e-6)), places: 0)
            : TimeFormat.decimal(marchingCount, places: places)
        let unit = count == "1" || Double(count) == 1 ? "count" : "counts"
        return "\(count) \(unit) · Set \(from) → \(evaluator.sets[index + 1].label)"
    }

    /// The navigator's second line for a set. Measures mode: "Arrival m17 b1 · move 16 counts".
    /// Counts mode: "Count 208 · 16 counts · m. 222-223".
    public static func setDetail(isPreset: Bool, counts: Rational, music: String, arrivalCount: Rational?, countsOnly: Bool) -> String {
        let move = "\(TimeFormat.decimal(counts.doubleValue, places: counts.isInteger ? 0 : 2)) counts"
        if countsOnly {
            let count = arrivalCount.map { "Count \(TimeFormat.decimal($0.doubleValue, places: $0.isInteger ? 0 : 2))" } ?? ""
            let parts = isPreset ? ["Preset", music] : [count, move, music]
            return parts.filter { !$0.isEmpty }.joined(separator: " · ")
        }
        if isPreset { return ["Preset · count 0", music].filter { !$0.isEmpty }.joined(separator: " · ") }
        return music.isEmpty ? "Move \(move)" : "Arrival \(music) · move \(move)"
    }
}

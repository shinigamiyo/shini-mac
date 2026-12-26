import AppKit
import AVFoundation
import ScreenCaptureKit
import ShiniCore

extension Workspace {
    func begin(title: String, project: String, pid: pid_t?, source: String, occurrence: String? = nil, microphoneOnly: Bool = false) {
        guard !busy else { return }
        guard microphoneOnly ? AVCaptureDevice.authorizationStatus(for: .audio) == .authorized : CaptureAccess().ready else {
            showWindow()
            sheet = .start
            return
        }
        mode = .opening
        Task {
            do {
                let filter = microphoneOnly ? nil : try await CaptureSession.source(pid: pid)
                startCapture(title: title, project: project, source: source, occurrence: occurrence, filter: filter)
            } catch {
                mode = .idle
                notice = CaptureAccess.message(error)
                showWindow()
                if CaptureAccess.isAccessWarning(notice ?? "") { sheet = .start }
            }
        }
    }

    private func startCapture(title: String, project: String, source: String, occurrence: String?, filter: SCContentFilter?) {
        playback.stop(reset: true)
        notice = nil
        finishedID = nil
        panelRequested = false
        showCaptions = prefs.layout.showText
        draft.reset(prefs)
        stopReason = nil
        gapStarts.removeAll()
        gaps.removeAll()
        var page = Meeting(title: title, project: project, source: source)
        page.occurrence = occurrence
        let meeting = page
        do {
            try library.checkSpace()
            try library.prepare(meeting.id)
            try library.save(meeting)
        } catch { mode = .idle; notice = error.localizedDescription; showWindow(); return }
        meetings.insert(meeting, at: 0)
        selected = meeting.id
        recordingID = meeting.id
        live.value = Readout()
        live.markText = ""
        let input = CaptureSession(folder: library.audio(meeting.id), microphoneOnly: filter == nil) { [weak self] clip in
            guard let self, self.recordingID == meeting.id else { return }
            do {
                try self.change(meeting.id) { $0.add(clip) }
                self.draft.update(self)
            } catch {
                // Preserve the playable part even when the metadata write failed.
                if let index = self.meetings.firstIndex(where: { $0.id == meeting.id }) {
                    self.meetings[index].add(clip)
                }
                self.stopReason = CaptureAccess.message(error)
                self.finish()
            }
        } failed: { [weak self] error in
            guard let self, self.recordingID == meeting.id else { return }
            self.stopReason = CaptureAccess.message(error)
            self.finish()
        }
        micMuted = !input.microphoneOnly && muteNext
        muteNext = false
        input.muteMic(micMuted)
        capture = input
        Task {
            do {
                try await input.start(filter: filter)
                mode = .running
                if stopReason != nil { finish(); return }
                startClock()
                if prefs.speech.route == .device, prefs.speech.offline == draft.choice, draft.choice != nil {
                    draft.start(self)
                }
            } catch {
                stopReason = CaptureAccess.message(error)
                mode = .running
                finish()
            }
        }
    }

    private func startClock() {
        var nextSpaceCheck = 15.0
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.mode == .running, let capture = self.capture else { return }
                let reading = capture.snapshot()
                self.live.value = reading
                self.trackMissingAudio(reading)
                if reading.elapsed >= nextSpaceCheck {
                    nextSpaceCheck = reading.elapsed + 15
                    do { try self.library.checkSpace() }
                    catch { self.stopReason = CaptureAccess.message(error); self.finish() }
                }
            }
        }
        timer.tolerance = 0.035
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    // Missing buffers are different from a quiet conversation. Only the former
    // are recorded in the page history. Silence is a transient visual hint.
    private func trackMissingAudio(_ reading: Readout, closing: Bool = false) {
        for side in Side.allCases {
            if !reading.expects(side) { continue }
            let last = reading.signals[side]?.receivedAt ?? 0
            if !closing && reading.elapsed - last > 8 {
                if gapStarts[side] == nil { gapStarts[side] = last }
            } else if let start = gapStarts.removeValue(forKey: side) {
                gaps.append("\(side.rawValue) · нет данных \(stamp(start)) – \(stamp(reading.elapsed))")
            }
        }
    }

    func pause() {
        guard recording, let capture else { return }
        let pausing = mode == .running
        capture.pause(pausing)
        live.value = capture.snapshot()
        if pausing { trackMissingAudio(live.value, closing: true) }
        clock?.fireDate = pausing ? .distantFuture : Date()
        mode = pausing ? .paused : .running
        if !pausing { draft.update(self) }
    }

    func mark(_ kind: String = "") {
        guard recording, let id = recordingID, let capture else { return }
        let seconds = capture.snapshot().elapsed
        let label = [kind, live.markText.clean].filter { !$0.isEmpty }.joined(separator: " · ")
        do {
            try change(id) { m in
                let name = label.clean.isEmpty ? "Метка \(m.flags.count + 1)" : label.clean
                m.flags.append(Flag(at: seconds, label: name))
                m.duration = max(m.duration, seconds)
            }
            live.markText = ""
            if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
        } catch {
            notice = error.localizedDescription
        }
    }

    func finish() {
        guard recording, let id = recordingID, let capture else { return }
        mode = .closing
        let completeSession = draft.enabled && stopReason == nil && (draft.cloud || (prefs.speech.route == .device && draft.choice == prefs.speech.offline))
        panelRequested = false
        showCaptions = false
        let finalMark = live.markText.clean
        clock?.invalidate()
        clock = nil
        Task {
            let (duration, error) = await capture.stop()
            let localLines = draft.lines
            let localDone = draft.finishedClips
            await draft.finishPending()
            if completeSession && !draft.cloud {
                do {
                    try change(id) { page in
                        for clip in page.clips where localDone.contains(clip.id) && clip.engine == nil {
                            try page.apply(localLines.filter { $0.clip == clip.id }, to: clip, engine: prefs.speech.caption)
                        }
                    }
                } catch { stopReason = error.localizedDescription }
            }
            let issue = stopReason ?? error.map(CaptureAccess.message)
            let finalReading = capture.snapshot()
            trackMissingAudio(finalReading, closing: true)
            var warnings = gaps
            if let message = draft.cloudWarning { warnings.append(message) }
            if let issue { warnings.append(issue) }
            if let m = meetings.first(where: { $0.id == id }) {
                for side in Side.allCases where finalReading.expects(side) && !m.clips.contains(where: { $0.side == side }) {
                    warnings.append("\(side.rawValue) · нет записанной дорожки")
                }
            }
            do {
                try change(id) { m in
                    m.duration = max(m.duration, duration)
                    if !finalMark.isEmpty { m.flags.append(Flag(at: duration, label: finalMark)) }
                    m.phase = issue == nil && !m.clips.isEmpty ? .saved : .interrupted
                    m.warnings = warnings
                }
                live.markText = ""
            } catch {
                warnings.append(error.localizedDescription)
                if !finalMark.isEmpty { warnings.append("Не удалось сохранить последнюю метку. " + finalMark) }
            }
            notice = meetings.first(where: { $0.id == id })?.phase == .writing ? warnings.joined(separator: "\n") : nil
            self.capture = nil
            recordingID = nil
            selected = id
            finishedID = id
            mode = .idle
            if !warnings.isEmpty { showWindow() }
            if completeSession, draft.cloudWarning == nil, issue == nil,
               let page = finishedPage, page.phase == .saved, page.hasAudio, !page.complete {
                process(page, .speech, continueLocally: warnings.isEmpty)
            } else if issue == nil && warnings.isEmpty {
                continueLocalReview(id)
            }
        }
    }
}

import AVFoundation
import ScreenCaptureKit
import ShiniCore

struct Signal {
    var peak: Float = 0
    var audibleAt = 0.0
    var receivedAt = 0.0

    func problem(at t: Double) -> String? {
        if t - receivedAt > 8 { return "нет данных" }
        if t - audibleAt > 35 { return "тишина" }
        return nil
    }
}

struct Readout {
    var elapsed = 0.0
    var micMuted = false
    var signals: [Side: Signal] = [:]
    var microphoneOnly = false

    func expects(_ side: Side) -> Bool {
        side == .microphone ? !micMuted : !microphoneOnly
    }

    var warning: String? {
        Side.allCases.filter(expects).compactMap { side in
            (signals[side] ?? Signal()).problem(at: elapsed).map { "\(side.rawValue) · \($0)" }
        }.first
    }
}

/// All mutable recording data lives on one queue. SCStream and the UI communicate
/// through snapshots, never through unbounded arrays of sample buffers.
final class CaptureSession: NSObject, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "com.shini.audio", qos: .userInitiated)
    private let finishing = DispatchGroup()
    private let folder: URL
    private let limit: Double?
    private let onFailure: (Error) -> Void
    private let onPart: (Clip) -> Void
    private var stream: SCStream?
    let microphoneOnly: Bool
    private let room = RoomInput()

    private var writers: [Side: ChannelWriter] = [:]
    private var state = Readout()
    private let meter = EchoMeter()
    private var started: Double?
    private var accumulated = 0.0
    private var closed = false
    private var failure: Error?

    init(folder: URL, limit: Double? = nil, microphoneOnly: Bool = false, part: @escaping (Clip) -> Void, failed: @escaping (Error) -> Void) {
        self.folder = folder
        self.limit = limit
        self.microphoneOnly = microphoneOnly
        self.state.microphoneOnly = microphoneOnly
        onPart = part
        onFailure = failed
    }

    @MainActor
    static func source(pid: pid_t?) async throws -> SCContentFilter {
        guard CaptureAccess().ready else { throw Problem(CaptureAccess.denied) }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first
        else { throw Problem("Нет доступного дисплея для захвата системного звука.") }
        let filter: SCContentFilter
        if let pid {
            guard let app = content.applications.first(where: { $0.processID == pid }) else {
                throw Problem("Источник закрыт или недоступен. Выберите приложение заново.")
            }
            filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
        } else {
            filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        }
        return filter
    }

    @MainActor
    func start(filter: SCContentFilter?) async throws {
        if microphoneOnly {
            try await room.start(self)
            return
        }
        guard let filter else { throw Problem("Выберите приложение или звук Mac.") }
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.captureMicrophone = true
        config.channelCount = 1
        config.sampleRate = 48_000
        config.width = 16
        config.height = 16
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: queue)
        self.stream = stream
        queue.sync { started = ProcessInfo.processInfo.systemUptime }
        try await stream.startCapture()
    }

    /// Room conversations never create a screen filter. Blocking session work
    /// runs on its own serial executor, separate from the sample queue and UI.
    private actor RoomInput {
        private let executor = DispatchSerialQueue(label: "com.shini.microphone")
        nonisolated var unownedExecutor: UnownedSerialExecutor { executor.asUnownedSerialExecutor() }

        private var session: AVCaptureSession?

        func start(_ owner: CaptureSession) throws {
            guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
                  let device = AVCaptureDevice.default(for: .audio) else {
                throw Problem("Микрофон недоступен. Проверьте подключение и разрешение в macOS.")
            }
            let mic = try AVCaptureDeviceInput(device: device)
            let output = AVCaptureAudioDataOutput()
            let session = AVCaptureSession()
            guard session.canAddInput(mic) else { throw Problem("Не удалось подключить микрофон.") }
            session.addInput(mic)
            guard session.canAddOutput(output) else { throw Problem("Не удалось создать дорожку микрофона.") }
            output.setSampleBufferDelegate(owner, queue: owner.queue)
            session.addOutput(output)
            self.session = session
            NotificationCenter.default.addObserver(owner, selector: #selector(CaptureSession.microphoneFailed(_:)),
                                                   name: AVCaptureSession.runtimeErrorNotification, object: session)
            owner.queue.sync { owner.started = ProcessInfo.processInfo.systemUptime }
            session.startRunning()
            guard session.isRunning else { throw Problem("Не удалось начать запись микрофона.") }
        }

        func stop(_ owner: CaptureSession) {
            guard let input = session else { return }
            NotificationCenter.default.removeObserver(owner, name: AVCaptureSession.runtimeErrorNotification, object: input)
            input.stopRunning()
            session = nil
        }
    }

    private var elapsed: Double {
        guard let started else { return accumulated }
        return accumulated + ProcessInfo.processInfo.systemUptime - started
    }

    func snapshot() -> Readout {
        queue.sync {
            var result = state
            result.elapsed = elapsed
            if !microphoneOnly, !result.micMuted, limit == nil, started != nil,
               result.elapsed - (state.signals[.system]?.receivedAt ?? -1) < 0.25,
               let value = meter.peak(at: result.elapsed) {
                result.signals[.microphone]?.peak = value
            }
            return result
        }
    }

    // A hard gate on the serial output queue, before metering, encoding or upload.
    func muteMic(_ value: Bool) {
        queue.sync {
            guard !microphoneOnly, !closed, state.micMuted != value else { return }
            meter.reset()
            state.micMuted = value
            if value { seal(.microphone) }
            state.signals[.microphone] = Signal(audibleAt: elapsed, receivedAt: elapsed)
        }
    }

    func pause(_ value: Bool) {
        queue.sync {
            guard !closed else { return }
            if value {
                meter.reset()
                accumulated = elapsed
                started = nil
                flush()
            } else {
                started = ProcessInfo.processInfo.systemUptime
                for side in Side.allCases {
                    state.signals[side] = Signal(audibleAt: accumulated, receivedAt: accumulated)
                }
            }
        }
    }

    @MainActor
    func stop() async -> (Double, Error?) {
        queue.sync {
            closed = true
            accumulated = elapsed
            started = nil
            flush()
        }
        if microphoneOnly { await room.stop(self) }
        var stopError: Error?
        do { try await stream?.stopCapture() } catch { stopError = error }
        stream = nil
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            finishing.notify(queue: .main) { continuation.resume() }
        }
        return queue.sync { (accumulated, failure ?? stopError) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        sourceFailed(error)
    }

    @objc private func microphoneFailed(_ note: Notification) {
        sourceFailed(note.userInfo?[AVCaptureSessionErrorKey] as? Error ?? Problem("Сбой микрофона."))
    }

    private func sourceFailed(_ error: Error) {
        queue.async { [weak self] in
            guard let self, !self.closed else { return }
            self.fail(error)
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !microphoneOnly, type == .microphone || type == .audio else { return }
        ingest(sample, side: type == .microphone ? .microphone : .system)
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard microphoneOnly else { return }
        ingest(sample, side: .microphone)
    }

    private func ingest(_ sample: CMSampleBuffer, side: Side) {
        guard !closed, started != nil, failure == nil, sample.isValid, sample.dataReadiness == .ready,
              sample.numSamples > 0, sample.presentationTimeStamp.isNumeric, state.expects(side) else { return }
        let now = elapsed
        if let limit, now >= limit { return }
        if !microphoneOnly && limit == nil && !state.micMuted {
            if let last = state.signals[side]?.receivedAt, now - last > 0.25 { meter.reset() }
            meter.append(sample, side: side)
        }
        let peak = Level.peak(sample)
        var signal = state.signals[side] ?? Signal()
        signal.peak = max(peak, 0.94 * signal.peak)
        signal.receivedAt = now
        if peak > 0.004 { signal.audibleAt = now }
        state.signals[side] = signal

        do {
            if writers[side]?.needsRotation(sample, quiet: peak < 0.003) == true {
                // Close the reference at the same boundary, independent of which
                // channel reaches a quiet point first.
                flush()
            }
            if writers[side] == nil {
                writers[side] = try ChannelWriter(side: side, start: now, folder: folder, sample: sample)
            }
            try writers[side]?.append(sample)
        } catch { fail(error) }
    }

    private func fail(_ error: Error) {
        guard failure == nil else { return }
        failure = error
        DispatchQueue.main.async { self.onFailure(error) }
    }

    private func flush() { for side in Side.allCases { seal(side) } }

    private func seal(_ side: Side) {
        guard let writer = writers.removeValue(forKey: side) else { return }
        finishing.enter()
        writer.finish { result in
            self.queue.async {
                switch result {
                case .success(let clip):
                    DispatchQueue.main.async {
                        self.onPart(clip)
                        self.finishing.leave()
                    }
                case .failure(let error):
                    self.fail(error)
                    self.finishing.leave()
                }
            }
        }
    }
}

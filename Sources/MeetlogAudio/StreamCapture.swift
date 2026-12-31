import CoreAudio
import Foundation
import MeetlogCore
import Synchronization

/// Records a meeting app's microphone or output sound to a PCM file aligned to a shared start time.
/// Follows device, process, and audio service changes automatically until stopped, and reports whether
/// sound was heard or capture failed.
public final class StreamCapture: @unchecked Sendable {
    public enum Source: Sendable {
        case microphone(of: MeetingApp)
        case app(MeetingApp)
    }

    struct Status {
        var deviceError: (any Error)?
        var recordingError: (any Error)?
        var heardSound = false
        var gotBuffer = false
        var isMuted = false
    }

    private static let checkInterval = 5.0
    private static let settleDelay = 0.2
    private static let rebuildSpacing = 1.0
    private static let stalledTapSpacing = 30.0

    private let source: Source
    private let file: URL
    private let startHostTime: UInt64
    let status = Mutex(Status())

    private let control = DispatchQueue(label: "io.github.anhcao142.meetlog.capture.control", qos: .userInitiated)
    private var watchdog: (any DispatchSourceTimer)?
    private var systemListeners: [PropertyListener] = []
    private var deviceListeners: [PropertyListener] = []
    private var processListeners: [AudioObjectID: [PropertyListener]] = [:]
    private var tap: ProcessTap?
    private var reader: DeviceReader?
    private var isRebuildScheduled = false
    private var lastRebuildTime = DispatchTime.now()

    /// Separate from control because stopping a CoreAudio device waits for the callback running on this queue.
    private let io = DispatchQueue(label: "io.github.anhcao142.meetlog.capture.io", qos: .userInteractive)
    private(set) var recorder: SampleRecorder?

    public init(source: Source, file: URL, startHostTime: UInt64) {
        self.source = source
        self.file = file
        self.startHostTime = startHostTime
    }

    public var failure: (any Error)? {
        status.withLock { $0.recordingError ?? $0.deviceError }
    }

    public var heardSound: Bool {
        status.withLock { $0.heardSound }
    }

    public func setMuted(_ isMuted: Bool) {
        status.withLock { $0.isMuted = isMuted }
    }

    public func start() throws {
        try control.sync {
            guard watchdog == nil else { return }
            let recorder = try makeRecorder()
            io.sync { self.recorder = recorder }
            startWatchdog()
            listenToSystem()
        }
        control.async { self.rebuild() }
    }

    public func stop() {
        control.sync {
            watchdog?.cancel()
            watchdog = nil
            systemListeners = []
            processListeners = [:]
            closeDevice()
        }
        io.sync {
            guard let recorder else { return }
            recorder.finish()
            publish(recorder)
            self.recorder = nil
        }
    }

    private func makeRecorder() throws -> SampleRecorder {
        do {
            let recorder = try SampleRecorder(file: file, startHostTime: startHostTime)
            status.withLock { $0.recordingError = nil }
            return recorder
        } catch {
            status.withLock { $0.recordingError = error }
            throw error
        }
    }

    private func startWatchdog() {
        let timer = DispatchSource.makeTimerSource(queue: control)
        timer.schedule(deadline: .now() + Self.checkInterval, repeating: Self.checkInterval)
        timer.setEventHandler { self.checkDevice() }
        timer.resume()
        watchdog = timer
    }

    private func listenToSystem() {
        let restartListener = PropertyListener(.system, kAudioHardwarePropertyServiceRestarted, queue: control) {
            self.reconnect()
        }
        switch source {
        case .microphone(let app):
            let selectors = [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyProcessObjectList]
            systemListeners =
                [restartListener]
                + selectors.map { selector in
                    PropertyListener(.system, selector, queue: control) { self.checkMicrophone(of: app) }
                }
        case .app(let app):
            systemListeners = [
                restartListener,
                PropertyListener(.system, kAudioHardwarePropertyDefaultOutputDevice, queue: control) {
                    self.scheduleRebuild()
                },
                PropertyListener(.system, kAudioHardwarePropertyProcessObjectList, queue: control) {
                    self.checkProcesses(of: app)
                },
            ]
        }
    }

    private func listenToMicrophoneUse(by processes: [AudioProcess], of app: MeetingApp) {
        let objectIDs = Set(processes.map(\.objectID))
        processListeners = processListeners.filter { objectIDs.contains($0.key) }
        for objectID in objectIDs where processListeners[objectID] == nil {
            processListeners[objectID] = [
                PropertyListener(
                    objectID,
                    kAudioProcessPropertyDevices,
                    scope: kAudioObjectPropertyScopeInput,
                    queue: control
                ) {
                    self.checkMicrophone(of: app)
                }
            ]
        }
    }

    private func listenToDevice(_ deviceID: AudioObjectID) {
        deviceListeners = [
            PropertyListener(deviceID, kAudioDevicePropertyNominalSampleRate, queue: control) {
                self.checkSampleRate(of: deviceID)
            },
            PropertyListener(deviceID, kAudioDevicePropertyDeviceIsAlive, queue: control) {
                self.checkIsAlive(deviceID)
            },
        ]
    }

    private func checkSampleRate(of deviceID: AudioObjectID) {
        guard let reader, reader.deviceID == deviceID else { return }
        let sampleRate = try? deviceID.value(of: kAudioDevicePropertyNominalSampleRate, initial: 0.0)
        if sampleRate != reader.sampleRate {
            scheduleRebuild()
        }
    }

    private func checkIsAlive(_ deviceID: AudioObjectID) {
        guard reader?.deviceID == deviceID else { return }
        let isAlive = (try? deviceID.flag(kAudioDevicePropertyDeviceIsAlive)) ?? false
        if !isAlive {
            scheduleRebuild()
        }
    }

    private func checkMicrophone(of app: MeetingApp) {
        guard watchdog != nil else { return }
        do {
            guard let deviceID = try microphoneInUse(by: app) else {
                closeDevice()
                setDeviceError(nil)
                return
            }
            if deviceID != reader?.deviceID {
                scheduleRebuild()
            }
        } catch {
            audioLog.error("Could not find the microphone of the app: \(error.localizedDescription)")
        }
    }

    private func microphoneInUse(by app: MeetingApp) throws -> AudioObjectID? {
        let processes = try processes(of: app)
        listenToMicrophoneUse(by: processes, of: app)
        let users = processes.filter(\.usesMic)
        guard !users.isEmpty else { return nil }
        let defaultID = try AudioObjectID.system.value(
            of: kAudioHardwarePropertyDefaultInputDevice,
            initial: AudioObjectID(kAudioObjectUnknown)
        )
        return InputDevice.microphoneID(among: users.flatMap(\.inputDevices), defaultID: defaultID)
    }

    private func checkProcesses(of app: MeetingApp) {
        do {
            let processObjectIDs = Set(try processes(of: app).map(\.objectID))
            if processObjectIDs != tap?.processObjectIDs ?? [] {
                scheduleRebuild()
            }
        } catch {
            audioLog.error("Could not list the audio processes: \(error.localizedDescription)")
        }
    }

    private func checkDevice() {
        let gotBuffer = status.withLock {
            defer { $0.gotBuffer = false }
            return $0.gotBuffer
        }
        switch source {
        case .microphone(let app):
            checkMicrophone(of: app)
            guard reader != nil, !gotBuffer else { return }
            rebuild(afterError: .noSoundArriving)
        case .app(let app):
            checkProcesses(of: app)
            guard tap != nil, !gotBuffer else { return }
            let isRebuildDue = DispatchTime.now() > lastRebuildTime + Self.stalledTapSpacing
            guard isRebuildDue, isPlaying(app) else { return }
            rebuild(afterError: .noSoundArriving)
        }
    }

    private func isPlaying(_ app: MeetingApp) -> Bool {
        guard let processes = try? processes(of: app) else { return false }
        return processes.contains(where: \.playsSound)
    }

    private func processes(of app: MeetingApp) throws -> [AudioProcess] {
        try AudioProcess.meetingAppProcesses().filter { $0.app == app }
    }

    private func scheduleRebuild() {
        guard !isRebuildScheduled else { return }
        isRebuildScheduled = true
        let deadline = max(.now() + Self.settleDelay, lastRebuildTime + Self.rebuildSpacing)
        control.asyncAfter(deadline: deadline) {
            self.isRebuildScheduled = false
            self.rebuild()
        }
    }

    /// Rebuilds capture after the audio service restarts, dropping the old tap without destroying it.
    /// The restarted service forgets prior taps and aggregate devices and may reuse their IDs for other objects.
    private func reconnect() {
        guard watchdog != nil else { return }
        reader?.stop()
        reader = nil
        tap = nil
        deviceListeners = []
        processListeners = [:]
        listenToSystem()
        scheduleRebuild()
    }

    /// Reopens the audio device while keeping any triggering error until the first buffer arrives, so
    /// the failure stays reported if reopening did not restore sound.
    private func rebuild(afterError error: AudioCaptureError? = nil) {
        guard watchdog != nil else { return }
        closeDevice()
        lastRebuildTime = .now()
        // Give the reopened device one full check interval before treating silence as a stall.
        status.withLock { $0.gotBuffer = true }
        do {
            try openDevice()
            setDeviceError(reader == nil ? nil : error)
        } catch {
            closeDevice()
            setDeviceError(error)
        }
    }

    private func openDevice() throws {
        let deviceID: AudioObjectID
        switch source {
        case .microphone(let app):
            guard let microphoneID = try microphoneInUse(by: app) else { return }
            guard microphoneID != kAudioObjectUnknown else { throw AudioCaptureError.noMicrophone }
            deviceID = microphoneID
        case .app(let app):
            let processObjectIDs = Set(try processes(of: app).map(\.objectID))
            guard !processObjectIDs.isEmpty else { return }
            let tap = try ProcessTap(processObjectIDs: processObjectIDs)
            self.tap = tap
            deviceID = tap.deviceID
        }
        listenToDevice(deviceID)
        try checkFormat(of: deviceID)
        let sampleRate = try deviceID.value(of: kAudioDevicePropertyNominalSampleRate, initial: 0.0)
        try io.sync { try recorder?.use(sampleRate: sampleRate) }
        reader = try DeviceReader(deviceID: deviceID, sampleRate: sampleRate, queue: io) { buffers, hostTime in
            self.record(buffers, hostTime: hostTime)
        }
    }

    private func checkFormat(of deviceID: AudioObjectID) throws {
        let streamIDs = try deviceID.objectIDs(of: kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
        for streamID in streamIDs {
            let format = try streamID.value(
                of: kAudioStreamPropertyVirtualFormat,
                initial: AudioStreamBasicDescription()
            )
            let isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0
            guard isFloat, format.mBitsPerChannel == 32 else { throw AudioCaptureError.unsupportedFormat }
        }
    }

    private func closeDevice() {
        deviceListeners = []
        reader?.stop()
        reader = nil
        tap?.destroy()
        tap = nil
    }

    private func setDeviceError(_ error: (any Error)?) {
        let previous = status.withLock {
            defer { $0.deviceError = error }
            return $0.deviceError
        }
        if let error, previous == nil {
            audioLog.error("Capture stopped: \(error.localizedDescription)")
        }
    }

    func record(_ buffers: UnsafeMutableAudioBufferListPointer, hostTime: UInt64) {
        guard let recorder else { return }
        let isMuted = status.withLock {
            $0.gotBuffer = true
            $0.deviceError = nil
            return $0.isMuted
        }
        guard !isMuted else { return }
        autoreleasepool { recorder.record(buffers, hostTime: hostTime) }
        publish(recorder)
    }

    private func publish(_ recorder: SampleRecorder) {
        let failure = recorder.failure
        let previous = status.withLock {
            defer {
                $0.recordingError = failure
                $0.heardSound = recorder.heardSound
            }
            return $0.recordingError
        }
        if let failure, previous == nil {
            audioLog.error("Could not save the sound: \(failure.localizedDescription)")
        }
    }
}

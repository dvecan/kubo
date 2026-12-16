import AppKit
import AVFoundation
import Foundation

/// Records voice notes as AAC (.m4a) files in the app's data folder.
@MainActor
final class AudioRecorder: ObservableObject {
    static let maxDuration: TimeInterval = 5 * 60
    /// True while macOS shows the microphone permission dialog: a click on it must not close the panel.
    static private(set) var askingPermission = false

    @Published private(set) var isRecording = false
    @Published private(set) var elapsed: TimeInterval = 0
    /// Recent input levels (0…1) for the live waveform.
    @Published private(set) var levels: [CGFloat] = []
    /// Set when the recording stops by itself at `maxDuration`, so the form can keep it.
    @Published private(set) var autoStopped: AudioNote?

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var allLevels: [Float] = []
    private var url: URL?

    /// Returns false when the microphone cannot be used: permission denied, or recording failed to start.
    func start(in directory: URL) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            Self.askingPermission = true
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            Self.askingPermission = false
            // The dialog took the focus: give it back to the panel.
            NSApp.activate(ignoringOtherApps: true)
            guard granted else { return false }
        default:
            return false
        }

        let url = directory.appendingPathComponent("\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.record() else { return false }
            self.recorder = recorder
            self.url = url
        } catch {
            NSLog("Kubo: could not record: \(error)")
            return false
        }
        allLevels = []
        levels = []
        elapsed = 0
        isRecording = true
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        return true
    }

    private func tick() {
        guard let recorder else { return }
        recorder.updateMeters()
        // dB (-160…0) to 0…1, emphasising speech levels.
        let db = recorder.averagePower(forChannel: 0)
        let level = Float(max(0, min(1, (db + 50) / 50)))
        allLevels.append(level)
        levels.append(CGFloat(level))
        if levels.count > 60 { levels.removeFirst(levels.count - 60) }
        elapsed = recorder.currentTime
        if elapsed >= Self.maxDuration { autoStopped = stop() }
    }

    /// Stops and returns the finished note.
    func stop() -> AudioNote? {
        guard let recorder, let url else { return nil }
        let duration = recorder.currentTime
        recorder.stop()
        cleanUp()
        guard duration > 0.3 else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return AudioNote(fileName: url.lastPathComponent, duration: duration, waveform: summarise(allLevels, into: 48))
    }

    func cancel() {
        guard let recorder, let url else { return }
        recorder.stop()
        try? FileManager.default.removeItem(at: url)
        cleanUp()
    }

    private func cleanUp() {
        timer?.invalidate()
        timer = nil
        recorder = nil
        url = nil
        isRecording = false
    }

    private func summarise(_ values: [Float], into count: Int) -> [Float] {
        guard !values.isEmpty else { return [] }
        return (0..<count).map { i in
            let lo = i * values.count / count
            let hi = max(lo + 1, (i + 1) * values.count / count)
            let slice = values[lo..<min(hi, values.count)]
            return slice.max() ?? 0
        }
    }
}

/// Plays one voice note at a time.
@MainActor
final class AudioPlayback: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = AudioPlayback()

    @Published private(set) var playingURL: URL?
    @Published private(set) var elapsed: TimeInterval = 0

    private var player: AVAudioPlayer?
    private var timer: Timer?

    func toggle(_ url: URL) {
        if playingURL == url {
            stop()
            return
        }
        stop()
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.play()
            self.player = player
            playingURL = url
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.elapsed = self?.player?.currentTime ?? 0 }
            }
        } catch {
            NSLog("Kubo: could not play \(url.lastPathComponent): \(error)")
        }
    }

    func stop() {
        player?.stop()
        player = nil
        timer?.invalidate()
        timer = nil
        playingURL = nil
        elapsed = 0
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}

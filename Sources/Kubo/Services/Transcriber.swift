import Foundation
import Speech

/// Turns voice notes into text with macOS speech recognition, on the Mac only,
/// so Claude can read them through kubo-mcp. Asks for permission only once there is a note to transcribe.
@MainActor
final class Transcriber {
    static let shared = Transcriber()
    private weak var store: Store?
    private var busy = Set<UUID>()

    func setUp(store: Store) {
        self.store = store
        transcribeAll()
    }

    /// Every voice note not transcribed yet.
    func transcribeAll() {
        store?.tasks.filter { $0.audio != nil && $0.audio?.transcript == nil }.forEach { transcribe($0.id) }
    }

    func taskChanged(_ id: UUID, _ task: TodoTask?) {
        if let audio = task?.audio, audio.transcript == nil { transcribe(id) }
    }

    private func transcribe(_ id: UUID) {
        guard let store, let audio = store.task(id)?.audio, !busy.contains(id) else { return }
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: break
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { status in
                Task { @MainActor in if status == .authorized { self.transcribeAll() } }
            }
            return
        default: return
        }
        // On the Mac only, as the permission text promises: no audio leaves it.
        guard let recognizer = SFSpeechRecognizer(locale: Cal.locale) ?? SFSpeechRecognizer(),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else { return }
        busy.insert(id)
        let request = SFSpeechURLRecognitionRequest(url: store.audioURL(audio))
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = true
        recognizer.recognitionTask(with: request) { result, error in
            guard error != nil || result?.isFinal == true else { return }
            let text = result?.bestTranscription.formattedString ?? ""
            Task { @MainActor in
                self.busy.remove(id)
                // The note may have changed or gone while it was being heard.
                guard var task = store.task(id), task.audio?.fileName == audio.fileName else { return }
                task.audio?.transcript = text  // empty: nothing heard; it is not tried again
                store.upsert(task)
            }
        }
    }
}

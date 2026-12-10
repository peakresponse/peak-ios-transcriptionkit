import SwiftUI
import TranscriptionKit

@main
struct TranscriptionTestApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

@MainActor
@Observable
final class TranscriptionModel {
    var transcript = ""
    var isRecording = false
    var isPlaying = false
    var canPlay = false
    var isBusy = false
    var timeText = "00:00"
    var errorMessage: String?
    var log: [String] = []

    private let transcriber = Transcriber()

    init() {
        transcriber.recognizer = AppleRecognizer()
        transcriber.delegate = self
    }

    func toggleRecording() {
        if isRecording {
            isRecording = false
            isBusy = true
            transcriber.stopRecording()
            append("stop recording")
            return
        }
        transcript = ""
        errorMessage = nil
        canPlay = false
        isRecording = true
        append("start recording")
        do {
            try transcriber.startRecording()
        } catch {
            isRecording = false
            report(error)
        }
    }

    func togglePlayback() {
        if isPlaying {
            transcriber.stopPlayback()
            isPlaying = false
            append("stop playback")
            return
        }
        Task {
            do {
                try await transcriber.startPlayback()
                isPlaying = true
                append("start playback")
            } catch {
                report(error)
            }
        }
    }

    private func report(_ error: Error) {
        errorMessage = String(describing: error)
        append("error: \(error)")
    }

    private func append(_ line: String) {
        log.append(line)
    }
}

extension TranscriptionModel: @preconcurrency TranscriberDelegate {
    func transcriberDidPlay(_ transcriber: Transcriber, seconds: TimeInterval) {
        timeText = seconds.asTimeIntervalString()
    }

    func transcriberDidFinishPlaying(_ transcriber: Transcriber, successfully: Bool, error: Error?) {
        isPlaying = false
        if let error { report(error) }
        append("finished playback (success: \(successfully))")
    }

    func transcriberDidFailToRecord(_ transcriber: Transcriber, error: Error) {
        isRecording = false
        isBusy = false
        report(error)
    }

    func transcriberDidRequestRecordAuthorization(_ transcriber: Transcriber, status: TranscriberAuthorizationStatus) {
        isRecording = false
        report(TranscriberError.recordNotAuthorized)
    }

    func transcriberDidRecord(_ transcriber: Transcriber, seconds: TimeInterval, data: [Float]) {
        timeText = seconds.asTimeIntervalString()
    }

    func transcriberDidFinishRecording(_ transcriber: Transcriber, duration seconds: TimeInterval) {
        timeText = seconds.asTimeIntervalString()
        canPlay = true
        append("recorded \(seconds.asTimeIntervalString())")
    }

    func transcriberDidRequestSpeechAuthorization(_ transcriber: Transcriber, status: TranscriberAuthorizationStatus) {
        isRecording = false
        switch status {
        case .denied: report(TranscriberError.speechRecognitionNotAuthorized)
        case .restricted: report(TranscriberError.speechRecognitionRestricted)
        default: report(TranscriberError.unexpected)
        }
    }

    func transcriberDidRecognize(_ transcriber: Transcriber, text: String, fileId: String,
                                 transcriptId: String, metadata: [String: Any], isFinal: Bool) {
        transcript = text
        if isFinal { append("final transcript: \(text)") }
    }

    func transcriberDidFinishRecognition(_ transcriber: Transcriber, error: Error?) {
        isBusy = false
        if let error { report(error) }
        append("recognition finished")
    }
}

struct ContentView: View {
    @State private var model = TranscriptionModel()

    var body: some View {
        VStack(spacing: 20) {
            Text(model.timeText)
                .font(.system(size: 48, weight: .light, design: .monospaced))

            ScrollView {
                Text(model.transcript.isEmpty ? "Tap Record and speak" : model.transcript)
                    .foregroundStyle(model.transcript.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 180)
            .padding()
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))

            if let error = model.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            HStack(spacing: 16) {
                Button(model.isRecording ? "Stop" : "Record", systemImage: model.isRecording ? "stop.circle.fill" : "mic.circle.fill") {
                    model.toggleRecording()
                }
                .buttonStyle(.borderedProminent)
                .tint(model.isRecording ? .red : .blue)
                .disabled(model.isBusy || model.isPlaying)

                Button(model.isPlaying ? "Stop" : "Play", systemImage: model.isPlaying ? "stop.fill" : "play.fill") {
                    model.togglePlayback()
                }
                .buttonStyle(.bordered)
                .disabled(!model.canPlay || model.isRecording || model.isBusy)
            }
            .controlSize(.large)

            List(Array(model.log.enumerated()), id: \.offset) { _, line in
                Text(line).font(.caption.monospaced())
            }
            .listStyle(.plain)
        }
        .padding()
    }
}

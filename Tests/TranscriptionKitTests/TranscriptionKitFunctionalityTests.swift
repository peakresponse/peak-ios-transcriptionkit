import AVFoundation
import Foundation
import Testing
@testable import TranscriptionKit

actor MockRecognizer: Recognizer {
    @MainActor weak var delegate: RecognizerDelegate?
    @MainActor var isAuthorized = false
    @MainActor var authorizationResult: TranscriberAuthorizationStatus = .denied
    @MainActor private(set) var authorizationRequests = 0

    @MainActor func requestAuthorization() {
        authorizationRequests += 1
        delegate?.recognizerDidRequestAuthorization(self, status: authorizationResult)
    }

    @MainActor func startTranscribing() {}
    @MainActor func stopTranscribing() {}
    func append(wrappedBuffer: SendableAVAudioPCMBuffer) {}
}

final class SpyTranscriberDelegate: TranscriberDelegate {
    var speechAuthorizationStatuses: [TranscriberAuthorizationStatus] = []
    var recognizedTexts: [String] = []
    var recognizedFileIds: [String] = []
    var finalFlags: [Bool] = []
    var finishedRecognitionErrors: [Error?] = []

    func transcriberDidPlay(_ transcriber: Transcriber, seconds: TimeInterval) {}
    func transcriberDidFinishPlaying(_ transcriber: Transcriber, successfully: Bool, error: Error?) {}
    func transcriberDidFailToRecord(_ transcriber: Transcriber, error: Error) {}
    func transcriberDidRequestRecordAuthorization(_ transcriber: Transcriber, status: TranscriberAuthorizationStatus) {}
    func transcriberDidRecord(_ transcriber: Transcriber, seconds: TimeInterval, data: [Float]) {}
    func transcriberDidFinishRecording(_ transcriber: Transcriber, duration seconds: TimeInterval) {}

    func transcriberDidRequestSpeechAuthorization(_ transcriber: Transcriber, status: TranscriberAuthorizationStatus) {
        speechAuthorizationStatuses.append(status)
    }

    func transcriberDidRecognize(_ transcriber: Transcriber, text: String, fileId: String,
                                 transcriptId: String, metadata: [String: Any], isFinal: Bool) {
        recognizedTexts.append(text)
        recognizedFileIds.append(fileId)
        finalFlags.append(isFinal)
    }

    func transcriberDidFinishRecognition(_ transcriber: Transcriber, error: Error?) {
        finishedRecognitionErrors.append(error)
    }
}

@Suite("Time interval formatting")
struct TimeIntervalStringTests {
    @Test(arguments: [
        (0.0, "00:00"),
        (5.0, "00:05"),
        (65.0, "01:05"),
        (600.0, "10:00"),
        (3599.0, "59:59"),
    ])
    func underOneHour(seconds: Double, expected: String) {
        #expect(seconds.asTimeIntervalString() == expected)
    }

    @Test(arguments: [
        (3601.0, "01:00:01"),
        (3661.0, "01:01:01"),
        (7325.0, "02:02:05"),
    ])
    func overOneHour(seconds: Double, expected: String) {
        #expect(seconds.asTimeIntervalString() == expected)
    }

    @Test func fractionalSecondsNearMinuteRollOver() {
        // 59.6s should read as one minute, not "00:60"
        #expect(59.6.asTimeIntervalString() == "01:00")
    }
}

@Suite("Date distance")
struct DateDistanceTests {
    @Test func positiveAndNegative() {
        let start = Date(timeIntervalSinceReferenceDate: 100)
        let end = Date(timeIntervalSinceReferenceDate: 160)
        #expect(start.dist(to: end) == 60)
        #expect(end.dist(to: start) == -60)
        #expect(start.dist(to: start) == 0)
    }
}

@Suite("PCM buffer copy")
struct PCMBufferCopyTests {
    @Test func copiesFloatSamples() throws {
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100,
                                                channels: 1, interleaved: false))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8))
        buffer.frameLength = 8
        let samples: [Float] = [0, 0.1, 0.2, 0.3, -0.1, -0.2, -0.3, 1]
        for (index, sample) in samples.enumerated() {
            buffer.floatChannelData?[0][index] = sample
        }

        let copy = try #require(buffer.makeCopy())
        #expect(copy !== buffer)
        #expect(copy.frameLength == 8)
        #expect(Array(UnsafeBufferPointer(start: copy.floatChannelData?[0], count: 8)) == samples)

        // the copy must be independent of the original
        buffer.floatChannelData?[0][0] = 0.9
        #expect(copy.floatChannelData?[0][0] == 0)
    }

    @Test func copiesInt16Samples() throws {
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000,
                                                channels: 1, interleaved: false))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
        buffer.frameLength = 4
        let samples: [Int16] = [0, 1000, -1000, Int16.max]
        for (index, sample) in samples.enumerated() {
            buffer.int16ChannelData?[0][index] = sample
        }

        let copy = try #require(buffer.makeCopy())
        #expect(Array(UnsafeBufferPointer(start: copy.int16ChannelData?[0], count: 4)) == samples)
    }
}

@MainActor
@Suite("Transcriber control flow")
struct TranscriberFlowTests {
    @Test func resetCreatesFreshMp4InTempDirectory() {
        let transcriber = Transcriber()
        let firstId = transcriber.fileId
        transcriber.reset()

        #expect(transcriber.fileId != firstId)
        #expect(transcriber.fileURL.pathExtension == "mp4")
        #expect(transcriber.fileURL.lastPathComponent == "\(transcriber.fileId!).mp4")
    }

    @Test func startRecordingWithoutRecognizerThrows() {
        let transcriber = Transcriber()
        #expect(throws: TranscriberError.self) {
            try transcriber.startRecording()
        }
    }

    @Test func unauthorizedRecognizerRequestsAuthorizationAndReportsDenial() throws {
        let transcriber = Transcriber()
        let recognizer = MockRecognizer()
        let delegate = SpyTranscriberDelegate()
        transcriber.recognizer = recognizer
        transcriber.delegate = delegate
        recognizer.authorizationResult = .denied

        try transcriber.startRecording()

        #expect(recognizer.authorizationRequests == 1)
        #expect(delegate.speechAuthorizationStatuses == [.denied])
    }

    @Test func recognizerResultsAreForwardedWithFileId() {
        let transcriber = Transcriber()
        let recognizer = MockRecognizer()
        let delegate = SpyTranscriberDelegate()
        transcriber.recognizer = recognizer
        transcriber.delegate = delegate

        transcriber.recognizerDidRecognize(recognizer, text: "hello world", transcriptId: "t1",
                                           metadata: [:], isFinal: false)
        transcriber.recognizerDidRecognize(recognizer, text: "hello world again", transcriptId: "t2",
                                           metadata: [:], isFinal: true)

        #expect(delegate.recognizedTexts == ["hello world", "hello world again"])
        #expect(delegate.recognizedFileIds == [transcriber.fileId, transcriber.fileId])
        #expect(delegate.finalFlags == [false, true])
    }

    @Test func recognizerFinishIsForwarded() {
        let transcriber = Transcriber()
        let recognizer = MockRecognizer()
        let delegate = SpyTranscriberDelegate()
        transcriber.recognizer = recognizer
        transcriber.delegate = delegate

        transcriber.recognizerDidFinish(recognizer, error: nil)

        #expect(delegate.finishedRecognitionErrors.count == 1)
        #expect(delegate.finishedRecognitionErrors.first.map { $0 == nil } == true)
    }

    @Test func playbackWithoutRecordingFails() {
        let transcriber = Transcriber()
        #expect(throws: (any Error).self) {
            try transcriber.preparePlayback()
        }
    }
}

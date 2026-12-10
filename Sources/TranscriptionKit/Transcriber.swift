//
//  Transcriber.swift
//  TranscriptionKit
//
//  Created by Francis Li on 11/14/19.
//  Copyright © 2019 Francis Li. All rights reserved.
//

import Accelerate
import AVFoundation
import Speech

public enum TranscriberAuthorizationStatus: Int {
    case granted, denied, restricted, unknown
}

public enum TranscriberError: Error {
    case recordNotAuthorized
    case speechRecognitionNotAuthorized
    case speechRecognitionRestricted
    case unexpected
}

public protocol TranscriberDelegate: AnyObject {
    func transcriberDidPlay(_ transcriber: Transcriber, seconds: TimeInterval)
    func transcriberDidFinishPlaying(_ transcriber: Transcriber, successfully: Bool, error: Error?)

    func transcriberDidFailToRecord(_ transcriber: Transcriber, error: Error)
    func transcriberDidRequestRecordAuthorization(_ transcriber: Transcriber, status: TranscriberAuthorizationStatus)
    func transcriberDidRecord(_ transcriber: Transcriber, seconds: TimeInterval, data: [Float])
    func transcriberDidFinishRecording(_ transcriber: Transcriber, duration seconds: TimeInterval)

    func transcriberDidRequestSpeechAuthorization(_ transcriber: Transcriber, status: TranscriberAuthorizationStatus)
    func transcriberDidRecognize(_ transcriber: Transcriber, text: String, fileId: String,
                                 transcriptId: String, metadata: [String: Any], isFinal: Bool)
    func transcriberDidFinishRecognition(_ transcriber: Transcriber, error: Error?)
}

@MainActor
public class Transcriber: NSObject, AVAudioPlayerDelegate, RecognizerDelegate, RecorderDelegate {
    public var fileId: String!
    public var fileURL: URL!
    public private(set) var recordingLength: TimeInterval = 0

    private var timer: Timer?

    public var recognizer: Recognizer? {
        didSet { recognizer?.delegate = self }
    }

    private var recorder = Recorder()

    private var player: AVAudioPlayer?
    public var isPlaying: Bool {
        return player?.isPlaying ?? false
    }

    public var audioInputPortUID: String?
    public weak var delegate: TranscriberDelegate?

    public static var bluetoothHFPInputs: [AVAudioSessionPortDescription] {
        get throws {
            return try Recorder.bluetoothHFPInputs
        }
    }

    // keeps buffers in order on their way to the recognizer
    private let bufferContinuation: AsyncStream<SendableAVAudioPCMBuffer>.Continuation

    public override init() {
        let (stream, continuation) = AsyncStream.makeStream(of: SendableAVAudioPCMBuffer.self)
        bufferContinuation = continuation
        super.init()
        Task { [weak self] in
            for await buffer in stream {
                await self?.recognizer?.append(wrappedBuffer: buffer)
            }
        }
        recorder.delegate = self
        reset()
    }

    deinit {
        bufferContinuation.finish()
    }

    public func reset() {
        player = nil
        let tempDirURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        fileId = UUID().uuidString
        fileURL = tempDirURL.appendingPathComponent(fileId).appendingPathExtension("mp4")
    }

    // MARK: - Playback

    public func preparePlayback() throws {
        player = try AVAudioPlayer(contentsOf: fileURL)
        recordingLength = player?.duration ?? 0
        player?.delegate = self
        player?.prepareToPlay()
        player?.volume = 1
    }

    public func startPlayback() async throws {
        // setCategory can block, so keep it off the main thread
        try await Task.detached {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        }.value
        if player == nil {
            try preparePlayback()
        }
        player?.play()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { (_) in
            Task { @MainActor in
                if let seconds = self.player?.currentTime {
                    self.delegate?.transcriberDidPlay(self, seconds: seconds)
                }
            }
        }
    }

    public func stopPlayback() {
        player?.stop()
        player = nil
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Recording

    public func startRecording() throws {
        guard let recognizer else { throw TranscriberError.unexpected }
        if !recognizer.isAuthorized {
            recognizer.requestAuthorization()
        } else if !recorder.isAuthorized {
            recorder.requestAuthorization()
        } else {
            recognizer.startTranscribing()
            recorder.startRecording(fileURL: fileURL)
        }
    }

    public func stopRecording() {
        recorder.stopRecording()
        recognizer?.stopTranscribing()
    }

    // MARK: - AVAudioPlayerDelegate

    public func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        delegate?.transcriberDidFinishPlaying(self, successfully: false, error: error)
    }

    public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        delegate?.transcriberDidFinishPlaying(self, successfully: flag, error: nil)
    }

    // MARK: - RecognizerDelegate

    public func recognizerDidRecognize(_ recognizer: Recognizer, text: String,
                                       transcriptId: String, metadata: [String: Any], isFinal: Bool) {
        delegate?.transcriberDidRecognize(self, text: text, fileId: fileId, transcriptId: transcriptId,
                                          metadata: metadata, isFinal: isFinal)
    }

    public func recognizerDidFinish(_ recognizer: Recognizer, error: Error?) {
        delegate?.transcriberDidFinishRecognition(self, error: error)
    }

    public func recognizerDidRequestAuthorization(_ recognizer: any Recognizer, status: TranscriberAuthorizationStatus) {
        switch status {
        case .granted:
            do {
                try startRecording()
            } catch {
                delegate?.transcriberDidFinishRecognition(self, error: error)
            }
        default:
            delegate?.transcriberDidRequestSpeechAuthorization(self, status: status)
        }
    }

    // MARK: - RecorderDelegate

    public func recorderDidRecord(_ recorder: Recorder, wrappedBuffer: SendableAVAudioPCMBuffer, normalizedData: [Float], seconds: TimeInterval) {
        delegate?.transcriberDidRecord(self, seconds: seconds, data: normalizedData)
        bufferContinuation.yield(wrappedBuffer)
    }

    public func recorderDidFailToRecord(_ recorder: Recorder, error: any Error) {
        delegate?.transcriberDidFailToRecord(self, error: error)
    }

    public func recorderDidFinishRecording(_ recorder: Recorder, duration: TimeInterval) {
        delegate?.transcriberDidFinishRecording(self, duration: duration)
    }

    public func recorderDidRequestRecordPermission(_ recorder: Recorder, granted: Bool) {
        if granted {
            do {
                try startRecording()
            } catch {
                delegate?.transcriberDidFailToRecord(self, error: error)
            }
        } else {
            delegate?.transcriberDidRequestRecordAuthorization(self, status: .unknown)
        }
    }
}

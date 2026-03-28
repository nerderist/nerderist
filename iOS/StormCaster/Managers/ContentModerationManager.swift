import Foundation
import SoundAnalysis
import Speech
import AVFoundation
import Combine
import Vision

// MARK: - Content Flag
enum ContentFlag {
    case music(confidence: Float)
    case speech(confidence: Float)
    case profanity(word: String)
    case hateSpeech(word: String)
    case nudity(confidence: Float)
    case violence(confidence: Float)
}

// MARK: - Content Moderation Manager
final class ContentModerationManager: NSObject, ObservableObject {
    @Published var isStreamMuted = false
    @Published var mutedReason: String = ""
    @Published var recentFlags: [ContentFlag] = []

    // MARK: - Sound Analysis
    private var audioEngine: AVAudioEngine?
    private var streamAnalyzer: SNAudioStreamAnalyzer?
    private let analysisQueue = DispatchQueue(label: "live.stormcaster.soundAnalysis", qos: .userInitiated)

    private var musicDetectionRequest: SNClassifySoundRequest?
    private var musicStartTime: Date?
    private var isMusicConfirmed = false
    private var isSpeechDetected = false

    // MARK: - Speech Recognition (profanity filter)
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognitionRequest: SFSpeechAudioEngineRecognitionRequest?
    private var recognitionAudioEngine: AVAudioEngine?
    private var speechBuffer = ""

    // MARK: - Vision (nudity/violence detection)
    private lazy var contentFilter: VNSequenceRequestHandler = VNSequenceRequestHandler()
    private var frameAnalysisCounter = 0
    private let frameAnalysisInterval = 15  // Analyze every 15th frame

    // MARK: - Settings
    var isMusicMuteEnabled = true
    var isProfanityFilterEnabled = true
    var isNudityFilterEnabled = true
    var isViolenceFilterEnabled = true

    var onMuteChanged: ((Bool, String) -> Void)?
    var onFlagDetected: ((ContentFlag) -> Void)?

    // MARK: - Setup
    func setup() {
        setupSoundAnalysis()
        requestSpeechPermissions()
    }

    private func setupSoundAnalysis() {
        do {
            musicDetectionRequest = try SNClassifySoundRequest(classifierIdentifier: .version1)
            musicDetectionRequest?.windowDuration = CMTime(seconds: 1.0, preferredTimescale: 44100)
            musicDetectionRequest?.overlapFactor = 0.5
        } catch {
            print("Sound analysis setup failed: \(error)")
        }
    }

    private func requestSpeechPermissions() {
        SFSpeechRecognizer.requestAuthorization { _ in }
    }

    // MARK: - Audio Buffer Processing
    func processAudioBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let request = musicDetectionRequest else { return }

        if streamAnalyzer == nil {
            guard let format = sampleBuffer.formatDescription.map({
                AVAudioFormat(cmAudioFormatDescription: $0)
            }) else { return }
            streamAnalyzer = SNAudioStreamAnalyzer(format: format)
            try? streamAnalyzer?.add(request, withObserver: self)
        }

        analysisQueue.async { [weak self] in
            guard let self = self else { return }
            self.streamAnalyzer?.analyze(sampleBuffer, atAudioFramePosition: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).value)
        }
    }

    // MARK: - Video Frame Moderation (nudity/violence)
    func processVideoFrame(_ pixelBuffer: CVPixelBuffer) {
        frameAnalysisCounter += 1
        guard frameAnalysisCounter % frameAnalysisInterval == 0 else { return }
        guard isNudityFilterEnabled || isViolenceFilterEnabled else { return }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)

        // Use Vision's built-in image classification
        let classifyRequest = VNClassifyImageRequest { [weak self] request, error in
            guard let self = self, error == nil else { return }
            guard let results = request.results as? [VNClassificationObservation] else { return }

            for observation in results where observation.confidence > Constants.ContentModeration.nudityConfidenceThreshold {
                let id = observation.identifier.lowercased()
                if self.isNudityFilterEnabled && (id.contains("nude") || id.contains("nudity") || id.contains("explicit") || id.contains("nsfw")) {
                    DispatchQueue.main.async {
                        self.handleFlag(.nudity(confidence: observation.confidence))
                    }
                }
                if self.isViolenceFilterEnabled && (id.contains("violence") || id.contains("blood") || id.contains("gore") || id.contains("weapon")) {
                    DispatchQueue.main.async {
                        self.handleFlag(.violence(confidence: observation.confidence))
                    }
                }
            }
        }

        try? contentFilter.perform([classifyRequest], on: ciImage)
    }

    // MARK: - Profanity Detection via Speech
    func startSpeechRecognition(on node: AVAudioNode) {
        guard isProfanityFilterEnabled,
              speechRecognizer?.isAvailable == true else { return }

        recognitionRequest = SFSpeechAudioEngineRecognitionRequest()
        recognitionRequest?.shouldReportPartialResults = true
        recognitionRequest?.requiresOnDeviceRecognition = false  // More accurate
        recognitionRequest?.contextualStrings = []

        recognitionTask = speechRecognizer?.recognitionTask(with: recognitionRequest!) { [weak self] result, error in
            guard let self = self else { return }
            if let transcript = result?.bestTranscription.formattedString {
                self.processSpeechTranscript(transcript)
            }
            if error != nil || result?.isFinal == true {
                self.recognitionTask = nil
                // Restart after a short pause for continuous monitoring
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.startSpeechRecognition(on: node)
                }
            }
        }
    }

    private func processSpeechTranscript(_ transcript: String) {
        // Check for profanity
        if transcript.containsProfanity {
            // Find the offending word
            let words = transcript.lowercased().split(separator: " ").map(String.init)
            for word in words {
                if Constants.ProfanityFilter.blockedWords.contains(word) {
                    DispatchQueue.main.async {
                        self.handleFlag(.profanity(word: word))
                    }
                    break
                }
            }
        }
        // Check for hate speech
        if transcript.containsHateSpeech {
            let words = transcript.lowercased().split(separator: " ").map(String.init)
            for word in words {
                if Constants.ProfanityFilter.hateTerms.contains(word) {
                    DispatchQueue.main.async {
                        self.handleFlag(.hateSpeech(word: word))
                    }
                    break
                }
            }
        }
    }

    // MARK: - Flag Handling
    private func handleFlag(_ flag: ContentFlag) {
        recentFlags.append(flag)
        if recentFlags.count > 20 { recentFlags.removeFirst() }
        onFlagDetected?(flag)

        switch flag {
        case .nudity, .violence:
            // For nudity/violence: cut the stream
            NotificationCenter.default.post(name: .contentFlagRaised, object: flag)
        case .profanity, .hateSpeech:
            // Mute audio temporarily
            if !isStreamMuted {
                setMuted(true, reason: "Content policy violation detected")
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                    self?.setMuted(false, reason: "")
                }
            }
        case .music, .speech:
            break
        }
    }

    // MARK: - Mute Control
    private func setMuted(_ muted: Bool, reason: String) {
        isStreamMuted = muted
        mutedReason = reason
        onMuteChanged?(muted, reason)
    }

    func teardown() {
        streamAnalyzer = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
    }
}

// MARK: - SNResultsObserving
extension ContentModerationManager: SNResultsObserving {
    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard isMusicMuteEnabled,
              let classificationResult = result as? SNClassificationResult else { return }

        let musicConfidence = classificationResult.classification(forIdentifier: "music")?.confidence ?? 0
        let speechConfidence = classificationResult.classification(forIdentifier: "speech")?.confidence ?? 0
        let voiceConfidence = classificationResult.classification(forIdentifier: "singing")?.confidence ?? 0

        let isMusicNow = musicConfidence >= Constants.ContentModeration.musicDetectionConfidenceThreshold
        let isSpeechNow = speechConfidence >= Constants.ContentModeration.speechDetectionConfidenceThreshold
        let isVoiceNow = voiceConfidence >= 0.5

        isSpeechDetected = isSpeechNow || isVoiceNow

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            if isMusicNow && !self.isSpeechDetected {
                // Music without speech
                if self.musicStartTime == nil {
                    self.musicStartTime = Date()
                } else if let start = self.musicStartTime,
                          Date().timeIntervalSince(start) >= Constants.ContentModeration.musicDurationThresholdSeconds {
                    if !self.isStreamMuted {
                        self.setMuted(true, reason: "Music detected — muted to prevent copyright infringement")
                        self.isMusicConfirmed = true
                        self.onFlagDetected?(.music(confidence: musicConfidence))
                    }
                }
            } else {
                // No music, or speech is happening
                self.musicStartTime = nil
                if self.isMusicConfirmed && self.isStreamMuted {
                    // Delay unmute slightly to avoid rapid toggling
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                        guard let self = self else { return }
                        if !self.isMusicConfirmed || self.isSpeechDetected {
                            self.setMuted(false, reason: "")
                            self.isMusicConfirmed = false
                        }
                    }
                }
            }

            if isSpeechNow && self.isStreamMuted && self.isMusicConfirmed {
                // Reporter is speaking — unmute even if background music detected
                self.setMuted(false, reason: "")
                self.isMusicConfirmed = false
                self.musicStartTime = nil
            }
        }
    }

    func request(_ request: SNRequest, didFailWithError error: Error) {
        print("Sound analysis error: \(error.localizedDescription)")
    }
}

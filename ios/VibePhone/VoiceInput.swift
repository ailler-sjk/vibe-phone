import SwiftUI
import AVFoundation
import Speech

@MainActor
final class VoiceInput: ObservableObject {
    @Published var text = ""
    @Published var status = "按住中央说话"
    @Published var recording = false
    @Published var processing = false
    @Published var audioLevel: Float = 0
    private var peakLevel: Float = 0
    private var bufferCount = 0
    var onFinal: (() -> Void)?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var held = false
    private var generation = UUID()
    private var base = ""
    private var finalWhileHeld = false
    private(set) var suppressAutomaticInput = false

    func press() {
        guard !recording && !processing else { return }
        held = true
        finalWhileHeld = false; suppressAutomaticInput = false
        let id = UUID(); generation = id
        status = "正在检查语音权限…"
        SFSpeechRecognizer.requestAuthorization { [weak self] speech in
            AVAudioSession.sharedInstance().requestRecordPermission { microphone in
                Task { @MainActor in
                    guard let self, self.held, self.generation == id else { return }
                    guard speech == .authorized, microphone else { self.status = "请在设置中允许麦克风和语音识别"; return }
                    self.start(id: id)
                }
            }
        }
    }

    private func start(id: UUID) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")), recognizer.isAvailable else {
            status = "语音识别不可用，请检查网络和语言设置"; return
        }
        let audioEngine = AVAudioEngine()
        let audioRequest = SFSpeechAudioBufferRecognitionRequest()
        audioRequest.shouldReportPartialResults = true
        // Prefer on-device recognition when the current language and device support it.
        if recognizer.supportsOnDeviceRecognition { audioRequest.requiresOnDeviceRecognition = true }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            audioLevel = 0; peakLevel = 0; bufferCount = 0
            let node = audioEngine.inputNode
            let format = node.outputFormat(forBus: 0)
            var lastUpdate = 0.0
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                audioRequest.append(buffer)
                let now = CFAbsoluteTimeGetCurrent()
                guard now - lastUpdate >= 0.12 else { return }
                lastUpdate = now
                let count = Int(buffer.frameLength)
                var level: Float = 0
                if let samples = buffer.floatChannelData?[0], count > 0 {
                    var sum: Float = 0
                    for index in 0..<count { sum += samples[index] * samples[index] }
                    level = sqrt(sum / Float(count))
                }
                let measured = level
                Task { @MainActor [weak self] in
                    guard let self, self.generation == id, self.recording else { return }
                    self.audioLevel = measured
                    self.peakLevel = max(self.peakLevel, measured)
                    self.bufferCount += 1
                }
            }
            audioEngine.prepare()
            try audioEngine.start()
            base = text
            engine = audioEngine; request = audioRequest
            recording = true; status = "正在听…松开结束"
            task = recognizer.recognitionTask(with: audioRequest) { [weak self] result, error in
                Task { @MainActor in
                    guard let self, self.generation == id else { return }
                    if let result {
                        let separator = self.base.isEmpty ? "" : "\n"
                        self.text = self.base + separator + result.bestTranscription.formattedString
                        if result.isFinal {
                            self.cleanup()
                            self.status = "识别完成，请确认内容"
                            if self.held { self.finalWhileHeld = true }
                            else { self.onFinal?() }
                            return
                        }
                    }
                    if let error {
                        let detail = error as NSError
                        self.cleanup()
                        self.status = "识别失败（\(detail.domain) \(detail.code)）；音频采样 \(self.bufferCount) 次，最大电平 \(String(format: "%.4f", self.peakLevel))。文字已保留"
                    }
                }
            }
        } catch {
            audioEngine.inputNode.removeTap(onBus: 0)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            status = "无法启动录音：\(error.localizedDescription)"
        }
    }

    func release(suppressAuto: Bool = false) {
        held = false
        suppressAutomaticInput = suppressAuto
        if finalWhileHeld {
            finalWhileHeld = false
            onFinal?()
            return
        }
        guard recording else { return }
        recording = false; processing = true; status = "正在完成识别…"
        engine?.stop(); engine?.inputNode.removeTap(onBus: 0); request?.endAudio()
        let id = generation
        Task {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard generation == id, processing else { return }
            generation = UUID(); task?.cancel(); cleanup()
            status = "识别超时，已保留已有文字，请检查后手动输入"
        }
    }

    func cancel() {
        held = false; finalWhileHeld = false; suppressAutomaticInput = true
        generation = UUID(); task?.cancel(); cleanup()
        status = "已停止录音，请检查内容"
    }

    private func cleanup() {
        if engine?.isRunning == true { engine?.stop(); engine?.inputNode.removeTap(onBus: 0) }
        engine = nil; request = nil; task = nil
        recording = false; processing = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}


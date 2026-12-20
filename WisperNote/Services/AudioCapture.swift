import AVFoundation

final class AudioCapture {
    static let maximumSeconds = 300
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var samples: [Float] = []
    private var capturing = false
    private var installed = false
    private var meteredAt = Date.distantPast
    var onMeter: ((Float, TimeInterval) -> Void)?
    var onLimit: (() -> Void)?

    func begin() throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw WisperError.message("Allow Microphone access in Settings before dictating.")
        }
        let input = engine.inputNode
        let source = input.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0,
              let destination = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: source, to: destination) else {
            throw WisperError.message("The microphone is unavailable. Check your audio input in System Settings.")
        }
        lock.lock()
        samples.removeAll(keepingCapacity: true)
        capturing = true
        lock.unlock()
        input.installTap(onBus: 0, bufferSize: 2048, format: source) { [weak self] buffer, _ in
            guard let self else { return }
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16_000 / source.sampleRate)) + 64
            guard let output = AVAudioPCMBuffer(pcmFormat: destination, frameCapacity: capacity) else { return }
            var consumed = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                if consumed { status.pointee = .noDataNow; return nil }
                consumed = true; status.pointee = .haveData; return buffer
            }
            guard error == nil, let data = output.floatChannelData?[0], output.frameLength > 0 else { return }
            let count = Int(output.frameLength)
            var energy: Float = 0
            for i in 0..<count { energy += data[i] * data[i] }
            let level = min(1, sqrt(energy / Float(count)) * 10)
            self.lock.lock()
            guard self.capturing else { self.lock.unlock(); return }
            let available = Self.maximumSeconds * 16_000 - self.samples.count
            self.samples.append(contentsOf: UnsafeBufferPointer(start: data, count: min(count, max(0, available))))
            let limit = self.samples.count >= Self.maximumSeconds * 16_000
            if limit { self.capturing = false }
            let duration = Double(self.samples.count) / 16_000
            let meter = Date().timeIntervalSince(self.meteredAt) > 0.08
            if meter { self.meteredAt = Date() }
            self.lock.unlock()
            if meter { DispatchQueue.main.async { [weak self] in self?.onMeter?(level, duration) } }
            if limit { DispatchQueue.main.async { [weak self] in self?.onLimit?() } }
        }
        installed = true
        do { engine.prepare(); try engine.start() }
        catch { _ = finish(); throw error }
    }

    func finish() -> [Float] {
        lock.lock()
        capturing = false
        let result = samples
        samples.removeAll(keepingCapacity: false)
        lock.unlock()
        engine.stop()
        if installed { engine.inputNode.removeTap(onBus: 0); installed = false }
        return result
    }
}

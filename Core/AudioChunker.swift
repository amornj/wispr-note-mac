import Foundation

enum AudioChunker {
    static let sampleRate = 16_000
    /// Cut at the quietest 200 ms window in the last 4 seconds before 28 seconds.
    /// Every input sample appears exactly once, including quiet and short tails.
    static func ranges(samples: [Float]) -> [Range<Int>] {
        let maximum = 28 * sampleRate
        var start = 0
        var chunks: [Range<Int>] = []
        while samples.count - start > maximum {
            let end = start + maximum
            var cut = end
            var best = Float.greatestFiniteMagnitude
            let window = sampleRate / 5
            for position in stride(from: end - 4 * sampleRate, through: end - window, by: window) {
                var energy: Float = 0
                for sample in samples[position..<(position + window)] { energy += sample * sample }
                if energy < best { best = energy; cut = position + window / 2 }
            }
            chunks.append(start..<cut); start = cut
        }
        if start < samples.count { chunks.append(start..<samples.count) }
        return chunks
    }
    static func hasSpeechEnergy(_ samples: ArraySlice<Float>) -> Bool {
        guard !samples.isEmpty else { return false }
        let square = samples.reduce(Float(0)) { $0 + $1 * $1 } / Float(samples.count)
        return square.squareRoot() > 0.0015
    }
}

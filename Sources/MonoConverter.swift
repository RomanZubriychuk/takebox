@preconcurrency import AVFoundation

enum MonoConverter {
    private static let chunk: AVAudioFrameCount = 65_536

    /// Rewrites a recording as mono 24-bit WAV. Channels more than 40 dB quieter than the loudest
    /// one are left out, so a receiver in stereo mode with a single transmitter keeps its level.
    static func convertToMono24(_ url: URL) throws {
        let source = try AVAudioFile(forReading: url)
        let format = source.processingFormat
        let channels = Int(format.channelCount)
        let bitDepth = source.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int
        if channels == 1 && bitDepth == 24 { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk),
              let monoFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate, channels: 1, interleaved: false),
              let mono = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: chunk) else { return }

        var peaks = [Float](repeating: 0, count: channels)
        while source.framePosition < source.length {
            try source.read(into: buffer, frameCount: chunk)
            for channel in 0..<channels {
                let samples = buffer.floatChannelData![channel]
                for frame in 0..<Int(buffer.frameLength) {
                    peaks[channel] = max(peaks[channel], abs(samples[frame]))
                }
            }
        }
        let loudest = peaks.max() ?? 0
        let used = (0..<channels).filter { peaks[$0] >= loudest * 0.01 }

        let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).mono.wav")
        try? FileManager.default.removeItem(at: temporary)
        source.framePosition = 0
        try writeMono(from: source, into: temporary, channels: used, buffer: buffer, mono: mono)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
    }

    private static func writeMono(from source: AVAudioFile, into url: URL, channels: [Int], buffer: AVAudioPCMBuffer, mono: AVAudioPCMBuffer) throws {
        let output = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: source.processingFormat.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 24,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
            ],
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        let scale = 1 / Float(channels.count)
        while source.framePosition < source.length {
            try source.read(into: buffer, frameCount: chunk)
            let out = mono.floatChannelData![0]
            for frame in 0..<Int(buffer.frameLength) {
                var sum: Float = 0
                for channel in channels { sum += buffer.floatChannelData![channel][frame] }
                out[frame] = sum * scale
            }
            mono.frameLength = buffer.frameLength
            try output.write(from: mono)
        }
    }
}

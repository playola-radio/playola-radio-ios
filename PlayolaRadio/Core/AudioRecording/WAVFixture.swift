//
//  WAVFixture.swift
//  PlayolaRadioTests
//

import AVFoundation
import Foundation

/// Builds small WAV files on disk for audio tests, in the same format the recorder writes
/// (44.1 kHz, mono, 16-bit linear PCM).
enum WAVFixture {
  struct Segment {
    let seconds: Double
    /// Peak amplitude of a 440 Hz sine, 0 for digital silence.
    let amplitude: Float

    static func silence(_ seconds: Double) -> Segment { Segment(seconds: seconds, amplitude: 0) }
    static func tone(_ seconds: Double, amplitude: Float = 0.5) -> Segment {
      Segment(seconds: seconds, amplitude: amplitude)
    }
  }

  static let sampleRate: Double = 44_100

  static func write(_ segments: [Segment]) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("fixture_\(UUID().uuidString).wav")
    let settings: [String: Any] = [
      AVFormatIDKey: Int(kAudioFormatLinearPCM),
      AVSampleRateKey: sampleRate,
      AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false,
      AVLinearPCMIsBigEndianKey: false,
    ]
    let file = try AVAudioFile(
      forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)

    let totalFrames = segments.reduce(0) { $0 + Int(($1.seconds * sampleRate).rounded()) }
    guard
      let buffer = AVAudioPCMBuffer(
        pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(max(totalFrames, 1)))
    else { throw FixtureError.bufferAllocationFailed }
    buffer.frameLength = AVAudioFrameCount(totalFrames)

    let channel = buffer.floatChannelData![0]
    var index = 0
    for segment in segments {
      let frames = Int((segment.seconds * sampleRate).rounded())
      for frame in 0..<frames {
        let phase = 2 * Double.pi * 440 * Double(frame) / sampleRate
        channel[index] = segment.amplitude * Float(sin(phase))
        index += 1
      }
    }
    try file.write(from: buffer)
    return url
  }

  enum FixtureError: Error {
    case bufferAllocationFailed
  }
}

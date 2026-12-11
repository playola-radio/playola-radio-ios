//
//  RecordingAnalyzer.swift
//  PlayolaRadio
//

import AVFoundation
import Dependencies
import DependenciesMacros
import Foundation

/// What a finished recording looks like: its length, where the speech starts and ends, and a
/// fixed-size waveform for drawing it.
struct RecordingAnalysis: Equatable, Sendable {
  var duration: TimeInterval
  /// Suggested cut point: just before the first window louder than the silence threshold.
  var trimStart: TimeInterval
  /// Suggested cut point: just after the last window louder than the silence threshold.
  var trimEnd: TimeInterval
  /// Exactly `RecordingAnalyzer.barCount` loudness values, normalized to 0…1.
  var bars: [Float]
}

/// Finds the silence at either end of a recorded take and draws its waveform.
@DependencyClient
struct RecordingAnalyzer: Sendable {
  var analyze: @Sendable (_ url: URL) async throws -> RecordingAnalysis

  static let barCount = 60
  static let windowDuration: TimeInterval = 0.02
  static let silenceThresholdDBFS: Float = -45
  static let padding: TimeInterval = 0.15
  /// Bars map loudness from this floor (0) to full scale (1) before normalizing.
  static let barFloorDBFS: Float = -60
}

// MARK: - Live Implementation

extension RecordingAnalyzer: DependencyKey {
  static let liveValue = RecordingAnalyzer(
    analyze: { url in
      let windowLevels = try readWindowLevels(url)
      return RecordingAnalysisMath.analysis(
        windowRMS: windowLevels.rms,
        windowDuration: windowLevels.windowDuration,
        duration: windowLevels.duration
      )
    }
  )

  private struct WindowLevels {
    var rms: [Float]
    var windowDuration: TimeInterval
    var duration: TimeInterval
  }

  /// Reads the file once, in chunks, returning the RMS of each 20 ms window.
  private static func readWindowLevels(
    _ url: URL
  ) throws -> WindowLevels {
    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    let sampleRate = format.sampleRate
    let totalFrames = file.length
    let duration = sampleRate > 0 ? Double(totalFrames) / sampleRate : 0
    let windowFrames = max(1, Int((sampleRate * windowDuration).rounded()))

    let chunkFrames = AVAudioFrameCount(windowFrames * 50)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkFrames) else {
      throw RecordingAnalyzerError.bufferAllocationFailed
    }

    var rms: [Float] = []
    rms.reserveCapacity(Int(totalFrames) / windowFrames + 1)
    var sumOfSquares: Float = 0
    var framesInWindow = 0

    while file.framePosition < totalFrames {
      try file.read(into: buffer, frameCount: chunkFrames)
      let frameCount = Int(buffer.frameLength)
      guard frameCount > 0, let channels = buffer.floatChannelData else { break }
      let samples = channels[0]
      for index in 0..<frameCount {
        let sample = samples[index]
        sumOfSquares += sample * sample
        framesInWindow += 1
        if framesInWindow == windowFrames {
          rms.append((sumOfSquares / Float(framesInWindow)).squareRoot())
          sumOfSquares = 0
          framesInWindow = 0
        }
      }
    }
    if framesInWindow > 0 {
      rms.append((sumOfSquares / Float(framesInWindow)).squareRoot())
    }

    return WindowLevels(
      rms: rms, windowDuration: Double(windowFrames) / max(sampleRate, 1), duration: duration)
  }
}

// MARK: - Test Implementation

extension RecordingAnalyzer: TestDependencyKey {
  static let testValue = RecordingAnalyzer()
}

// MARK: - Dependency Values

extension DependencyValues {
  var recordingAnalyzer: RecordingAnalyzer {
    get { self[RecordingAnalyzer.self] }
    set { self[RecordingAnalyzer.self] = newValue }
  }
}

// MARK: - Math

/// Pure decisions from per-window loudness, separated from file reading.
enum RecordingAnalysisMath {
  static func analysis(
    windowRMS: [Float],
    windowDuration: TimeInterval,
    duration: TimeInterval
  ) -> RecordingAnalysis {
    let threshold = powf(10, RecordingAnalyzer.silenceThresholdDBFS / 20)
    let first = windowRMS.firstIndex { $0 > threshold }
    let last = windowRMS.lastIndex { $0 > threshold }

    var trimStart: TimeInterval = 0
    var trimEnd: TimeInterval = duration
    if let first, let last {
      trimStart = max(0, Double(first) * windowDuration - RecordingAnalyzer.padding)
      trimEnd = min(duration, Double(last + 1) * windowDuration + RecordingAnalyzer.padding)
    }

    return RecordingAnalysis(
      duration: duration,
      trimStart: trimStart,
      trimEnd: trimEnd,
      bars: bars(windowRMS: windowRMS)
    )
  }

  static func bars(windowRMS: [Float]) -> [Float] {
    let count = RecordingAnalyzer.barCount
    guard !windowRMS.isEmpty else { return Array(repeating: 0, count: count) }

    let floor = RecordingAnalyzer.barFloorDBFS
    let raw: [Float] = (0..<count).map { bar in
      let lower = bar * windowRMS.count / count
      let upper = max(lower + 1, (bar + 1) * windowRMS.count / count)
      let peak = windowRMS[lower..<min(upper, windowRMS.count)].max() ?? 0
      guard peak > 0 else { return 0 }
      let dbfs = 20 * log10f(peak)
      return min(1, max(0, (dbfs - floor) / -floor))
    }

    guard let loudest = raw.max(), loudest > 0 else { return raw }
    return raw.map { $0 / loudest }
  }
}

enum RecordingAnalyzerError: Error, LocalizedError {
  case bufferAllocationFailed

  var errorDescription: String? {
    switch self {
    case .bufferAllocationFailed:
      return "Couldn't read the recording"
    }
  }
}

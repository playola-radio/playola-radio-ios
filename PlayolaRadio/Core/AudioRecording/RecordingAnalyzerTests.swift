//
//  RecordingAnalyzerTests.swift
//  PlayolaRadio
//

import Foundation
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
struct RecordingAnalyzerTests {
  /// One 20 ms analysis window: the detected edges can land anywhere inside it.
  private let windowTolerance = 0.021

  @Test
  func testTrimsToTheToneBoundsWithPadding() async throws {
    let url = try WAVFixture.write([.silence(1), .tone(2), .silence(1)])
    defer { try? FileManager.default.removeItem(at: url) }

    let analysis = try await RecordingAnalyzer.liveValue.analyze(url)

    #expect(abs(analysis.duration - 4) < 0.001)
    #expect(abs(analysis.trimStart - 0.85) <= windowTolerance)
    #expect(abs(analysis.trimEnd - 3.15) <= windowTolerance)
  }

  @Test
  func testAllSilenceIsLeftUntrimmed() async throws {
    let url = try WAVFixture.write([.silence(2.5)])
    defer { try? FileManager.default.removeItem(at: url) }

    let analysis = try await RecordingAnalyzer.liveValue.analyze(url)

    #expect(analysis.trimStart == 0)
    #expect(analysis.trimEnd == analysis.duration)
    #expect(abs(analysis.duration - 2.5) < 0.001)
  }

  @Test
  func testPaddingIsClampedToTheFile() async throws {
    let url = try WAVFixture.write([.tone(1)])
    defer { try? FileManager.default.removeItem(at: url) }

    let analysis = try await RecordingAnalyzer.liveValue.analyze(url)

    #expect(analysis.trimStart == 0)
    #expect(analysis.trimEnd == analysis.duration)
  }

  @Test(arguments: [0.3, 1.0, 4.0, 37.0])
  func testAlwaysProducesSixtyNormalizedBars(seconds: Double) async throws {
    let url = try WAVFixture.write([
      .silence(seconds / 4), .tone(seconds / 2), .silence(seconds / 4),
    ])
    defer { try? FileManager.default.removeItem(at: url) }

    let analysis = try await RecordingAnalyzer.liveValue.analyze(url)

    #expect(analysis.bars.count == 60)
    #expect(analysis.bars.allSatisfy { (0...1).contains($0) })
    #expect(analysis.bars.max() == 1)
  }

  @Test
  func testSilentTakeStillProducesSixtyBars() async throws {
    let url = try WAVFixture.write([.silence(1)])
    defer { try? FileManager.default.removeItem(at: url) }

    let analysis = try await RecordingAnalyzer.liveValue.analyze(url)

    #expect(analysis.bars == Array(repeating: 0, count: 60))
  }

  @Test
  func testQuietToneBelowThresholdCountsAsSilence() async throws {
    // −50 dBFS peak is below the −45 dBFS RMS threshold.
    let url = try WAVFixture.write([.silence(1), .tone(1, amplitude: 0.003), .silence(1)])
    defer { try? FileManager.default.removeItem(at: url) }

    let analysis = try await RecordingAnalyzer.liveValue.analyze(url)

    #expect(analysis.trimStart == 0)
    #expect(analysis.trimEnd == analysis.duration)
  }
}

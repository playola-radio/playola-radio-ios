//
//  AudioConverterClientTests.swift
//  PlayolaRadio
//

import AVFoundation
import Dependencies
import Foundation
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
struct AudioConverterClientTests {
  /// AAC encodes in 1024-sample frames (~23 ms at 44.1 kHz) and adds priming at the edges.
  private let aacFrameTolerance = 0.05

  @Test
  func testExportTrimmedM4AExportsOnlyTheSelectedRange() async throws {
    let source = try WAVFixture.write([.tone(3)])
    defer { try? FileManager.default.removeItem(at: source) }

    let converter = withDependencies {
      $0.uuid = .incrementing
    } operation: {
      AudioConverterClient.liveValue
    }

    let exported = try await converter.exportTrimmedM4A(source, 1, 2)
    defer { try? FileManager.default.removeItem(at: exported) }

    #expect(exported.pathExtension == "m4a")
    let duration = try await AVURLAsset(url: exported).load(.duration)
    #expect(abs(CMTimeGetSeconds(duration) - 1) <= aacFrameTolerance)
  }
}

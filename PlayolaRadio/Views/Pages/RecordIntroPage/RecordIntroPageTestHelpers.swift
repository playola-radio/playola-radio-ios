//
//  RecordIntroPageTestHelpers.swift
//  PlayolaRadio
//

import ConcurrencyExtras
import CustomDump
import Dependencies
import Foundation
import Sharing
import Testing

@testable import PlayolaRadio

// MARK: - Helpers

func makeAnalysis(
  duration: TimeInterval, trimStart: TimeInterval, trimEnd: TimeInterval
) -> RecordingAnalysis {
  RecordingAnalysis(
    duration: duration,
    trimStart: trimStart,
    trimEnd: trimEnd,
    bars: (0..<RecordingAnalyzer.barCount).map { Float($0 % 7) / 6 }
  )
}

@MainActor
func makeReviewModel(
  duration: TimeInterval, trimStart: TimeInterval, trimEnd: TimeInterval
) -> RecordIntroPageModel {
  let model = RecordIntroPageModel(
    songTitle: "Test", songArtist: "Artist", songImageUrl: nil,
    stationId: "station-1", audioBlockId: "block-1")
  model.recordingPhase = .review
  model.recordingURL = URL(fileURLWithPath: "/tmp/test.wav")
  model.recordingDuration = duration
  model.trimStart = trimStart
  model.trimEnd = trimEnd
  model.playbackPosition = trimStart
  model.bars = makeAnalysis(duration: duration, trimStart: trimStart, trimEnd: trimEnd).bars
  return model
}

/// An audio player whose position only moves when the test says so.
final class FakePlayer: Sendable {
  enum Event: Equatable {
    case seek(TimeInterval)
    case play
    case pause
    case stop
  }

  let currentTime = LockIsolated<TimeInterval>(0)
  let isPlaying = LockIsolated(false)
  let events = LockIsolated<[Event]>([])

  var client: AudioPlayerClient {
    var client = AudioPlayerClient.testValue
    client.seek = { time in
      self.events.withValue { $0.append(.seek(time)) }
      self.currentTime.setValue(time)
    }
    client.play = {
      self.events.withValue { $0.append(.play) }
      self.isPlaying.setValue(true)
    }
    client.pause = {
      self.events.withValue { $0.append(.pause) }
      self.isPlaying.setValue(false)
    }
    client.stop = {
      self.events.withValue { $0.append(.stop) }
      self.isPlaying.setValue(false)
    }
    client.currentTime = { self.currentTime.value }
    client.isPlaying = { self.isPlaying.value }
    return client
  }
}

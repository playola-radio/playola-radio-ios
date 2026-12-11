//
//  RecordIntroPageReviewTests.swift
//  PlayolaRadio
//

import ConcurrencyExtras
import CustomDump
import Dependencies
import Foundation
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
@MainActor
struct RecordIntroPageReviewTests {
  // MARK: - Trim Handles

  @Test
  func testDraggingLeadingHandlePastTrailingClampsToItAndClampsThePlayhead() async {
    let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
    model.playbackPosition = 3

    await model.leadingHandleDragged(toFraction: 0.95)

    #expect(model.trimStart == 8)
    #expect(model.trimEnd == 8)
    #expect(model.playbackPosition == 8)
  }

  @Test
  func testDraggingTrailingHandlePastLeadingClampsToItAndClampsThePlayhead() async {
    let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
    model.playbackPosition = 7

    await model.trailingHandleDragged(toFraction: 0.05)

    #expect(model.trimStart == 2)
    #expect(model.trimEnd == 2)
    #expect(model.playbackPosition == 2)
  }

  @Test
  func testHandlesCanMoveOutwardToRecoverTrimmedAudio() async {
    let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)

    await model.leadingHandleDragged(toFraction: -0.2)
    await model.trailingHandleDragged(toFraction: 1.3)

    #expect(model.trimStart == 0)
    #expect(model.trimEnd == 10)
  }

  @Test
  func testDraggingLeadingHandleOutwardKeepsAPlayheadAtTheStartOnTheHandle() async {
    let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
    model.playbackPosition = 2

    await model.leadingHandleDragged(toFraction: 0.05)

    #expect(model.trimStart == 0.5)
    #expect(model.playbackPosition == 0.5)
  }

  @Test
  func testAccessibilityAdjustmentsNudgeEachHandleAndStopAtTheEdges() async {
    let model = makeReviewModel(duration: 10, trimStart: 0.05, trimEnd: 9.95)

    await model.leadingHandleDecremented()
    await model.trailingHandleIncremented()
    #expect(model.trimStart == 0)
    #expect(model.trimEnd == 10)
    #expect(model.leadingHandleAccessibilityValue == "0.0 seconds")
    #expect(model.trailingHandleAccessibilityValue == "10.0 seconds")

    await model.leadingHandleIncremented()
    await model.trailingHandleDecremented()
    #expect(abs(model.trimStart - 0.1) < 0.0001)
    #expect(abs(model.trimEnd - 9.9) < 0.0001)
  }

  @Test
  func testAccessibilityAdjustmentsAreIgnoredOutsideReview() async {
    let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
    model.uploadStatus = .uploading(progress: 0.5)

    await model.leadingHandleDecremented()
    await model.trailingHandleIncremented()

    #expect(model.trimStart == 2)
    #expect(model.trimEnd == 8)
  }

  @Test
  func testWaveformDragMovesTheNearerHandle() async {
    let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)

    await model.trimDragChanged(startFraction: 0.75, currentFraction: 0.7)
    await model.trimDragChanged(startFraction: 0.75, currentFraction: 0.1)
    model.trimDragEnded()

    #expect(model.trimStart == 2)
    #expect(model.trimEnd == 2)
  }

  @Test
  func testCancelledDragDoesNotLockTheNextDragToTheSameHandle() async {
    let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)

    // A leading-handle drag the system cancels: `trimDragEnded` never arrives.
    await model.trimDragChanged(startFraction: 0.2, currentFraction: 0.1)
    // The next drag starts on the trailing handle.
    await model.trimDragChanged(startFraction: 0.8, currentFraction: 0.9)

    #expect(model.trimStart == 1)
    #expect(model.trimEnd == 9)
  }

  @Test
  func testWaveformDragOnTouchingHandlesPicksByDirection() async {
    let model = makeReviewModel(duration: 10, trimStart: 10, trimEnd: 10)

    await model.trimDragChanged(startFraction: 1, currentFraction: 0.6)
    model.trimDragEnded()

    #expect(model.trimStart == 6)
    #expect(model.trimEnd == 10)

    let atStart = makeReviewModel(duration: 10, trimStart: 0, trimEnd: 0)
    await atStart.trimDragChanged(startFraction: 0, currentFraction: 0.3)
    atStart.trimDragEnded()

    #expect(atStart.trimStart == 0)
    #expect(atStart.trimEnd == 3)
  }

  @Test
  func testHandleDragDuringPlaybackPausesPlaybackBeforeTheClamp() async {
    await withMainSerialExecutor {
      let clock = TestClock()
      let player = FakePlayer()

      await withDependencies {
        $0.audioPlayer = player.client
        $0.continuousClock = clock
      } operation: {
        let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
        model.playbackPosition = 3
        await model.onPlayPauseTapped()
        #expect(model.isPlaying)

        await model.leadingHandleDragged(toFraction: 0.5)

        #expect(!model.isPlaying)
        #expect(player.events.value.last == .pause)
        #expect(model.playbackPosition == 5)

        // The player still reports the stale pre-drag time; no poll may pull the playhead back.
        await clock.advance(by: .milliseconds(90))
        await Task.megaYield()
        #expect(model.playbackPosition == 5)
        #expect(!model.isPlaying)
      }
    }
  }

  // MARK: - Playback

  @Test
  func testPlaybackPausesAndResetsAtTrimEnd() async {
    await withMainSerialExecutor {
      let clock = TestClock()
      let player = FakePlayer()

      await withDependencies {
        $0.audioPlayer = player.client
        $0.continuousClock = clock
      } operation: {
        let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
        model.playbackPosition = 3

        await model.onPlayPauseTapped()

        expectNoDifference(player.events.value, [.seek(3), .play])
        #expect(model.isPlaying)

        player.currentTime.setValue(5)
        await clock.advance(by: .milliseconds(30))
        await Task.megaYield()
        #expect(model.playbackPosition == 5)
        #expect(model.playbackElapsedLabel == "0:03")

        player.currentTime.setValue(8.01)
        await clock.advance(by: .milliseconds(30))
        await Task.megaYield()

        #expect(!model.isPlaying)
        #expect(model.playbackPosition == 2)
        expectNoDifference(player.events.value, [.seek(3), .play, .pause])
      }
    }
  }

  @Test
  func testPlayWithPlayheadAtOrPastTrimEndSeeksBackToTrimStart() async {
    let player = FakePlayer()

    await withDependencies {
      $0.audioPlayer = player.client
      $0.continuousClock = TestClock()
    } operation: {
      let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
      model.playbackPosition = 6
      await model.trailingHandleDragged(toFraction: 0.5)
      #expect(model.playbackPosition == 5)

      await model.onPlayPauseTapped()
      #expect(player.events.value.suffix(2) == [.seek(2), .play])
      #expect(model.playbackPosition == 2)

      await model.onPlayPauseTapped()
      model.playbackPosition = 9
      await model.onPlayPauseTapped()
      #expect(player.events.value.suffix(2) == [.seek(2), .play])
    }
  }

  @Test
  func testPlayWithEmptySelectionDoesNothing() async {
    let player = FakePlayer()

    await withDependencies {
      $0.audioPlayer = player.client
    } operation: {
      let model = makeReviewModel(duration: 10, trimStart: 4, trimEnd: 4)

      await model.onPlayPauseTapped()

      #expect(!model.isPlaying)
      #expect(player.events.value.isEmpty)
    }
  }

  @Test
  func testPlayerStoppingOnItsOwnResetsThePlayheadToTrimStart() async {
    await withMainSerialExecutor {
      let clock = TestClock()
      let player = FakePlayer()

      await withDependencies {
        $0.audioPlayer = player.client
        $0.continuousClock = clock
      } operation: {
        let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 10)
        await model.onPlayPauseTapped()

        player.isPlaying.setValue(false)
        player.currentTime.setValue(0)
        await clock.advance(by: .milliseconds(30))
        await Task.megaYield()

        #expect(!model.isPlaying)
        #expect(model.playbackPosition == 2)
      }
    }
  }

  @Test
  func testSeekToMapsSelectionTimeToFileTimeClampedToTheSelection() async {
    let player = FakePlayer()

    await withDependencies {
      $0.audioPlayer = player.client
    } operation: {
      let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)

      await model.seekTo(1.5)
      #expect(model.playbackPosition == 3.5)
      #expect(model.playbackElapsedLabel == "0:01")
      #expect(model.playbackTotalLabel == "0:06")

      await model.seekTo(20)
      #expect(model.playbackPosition == 8)

      await model.seekTo(-3)
      #expect(model.playbackPosition == 2)

      expectNoDifference(player.events.value, [.seek(3.5), .seek(8), .seek(2)])
    }
  }

  @Test
  func testViewDisappearedCancelsPlayback() async {
    await withMainSerialExecutor {
      let clock = TestClock()
      let player = FakePlayer()

      await withDependencies {
        $0.audioPlayer = player.client
        $0.continuousClock = clock
      } operation: {
        let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
        await model.onPlayPauseTapped()
        #expect(model.isPlaying)

        await model.viewDisappeared()

        #expect(!model.isPlaying)
        #expect(player.events.value.last == .stop)

        player.currentTime.setValue(5)
        await clock.advance(by: .milliseconds(90))
        await Task.megaYield()
        #expect(model.playbackPosition == 2)
      }
    }
  }

}

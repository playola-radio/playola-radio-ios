//
//  RecordIntroPageTests.swift
//  PlayolaRadio
//

import ConcurrencyExtras
import CustomDump
import Dependencies
import Foundation
import Sharing
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
@MainActor
struct RecordIntroPageTests {
  private func makeModel() -> RecordIntroPageModel {
    RecordIntroPageModel(
      songTitle: "Test", songArtist: "Artist", songImageUrl: nil,
      stationId: "station-1", audioBlockId: "block-1")
  }

  // MARK: - Initial Properties

  @Test
  func testInitialProperties() {
    let model = RecordIntroPageModel(
      songTitle: "Bohemian Rhapsody",
      songArtist: "Queen",
      songImageUrl: URL(string: "https://example.com/image.jpg"),
      stationId: "station-1",
      audioBlockId: "block-1"
    )

    #expect(model.songTitle == "Bohemian Rhapsody")
    #expect(model.songArtist == "Queen")
    #expect(model.songImageUrl == URL(string: "https://example.com/image.jpg"))
    #expect(model.navigationTitle == "Record Intro")
    #expect(model.instructionItems.count == 2)
    #expect(model.recordingPhase == .idle)
    #expect(model.uploadStatus == nil)
  }

  // MARK: - Lifecycle

  @Test
  func testViewAppearedPreparesForRecording() async {
    let prepareCalled = LockIsolated(false)

    await withDependencies {
      $0.audioRecorder.prepareForRecording = {
        prepareCalled.setValue(true)
      }
    } operation: {
      let model = makeModel()

      await model.viewAppeared()

      #expect(prepareCalled.value)
    }
  }

  // MARK: - Done Button

  @Test
  func testShouldShowDoneButtonTrueOnlyInIdlePhase() {
    let model = makeModel()

    model.recordingPhase = .idle
    #expect(model.shouldShowDoneButton)

    model.recordingPhase = .recording
    #expect(!model.shouldShowDoneButton)

    model.recordingPhase = .review
    #expect(!model.shouldShowDoneButton)
  }

  @Test
  func testShouldShowDoneButtonFalseWhenUploading() {
    let model = makeModel()
    model.recordingPhase = .idle
    model.uploadStatus = .converting
    #expect(!model.shouldShowDoneButton)
  }

  @Test
  func testOnDoneTappedDismissesSheet() {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()

    let model = makeModel()
    coordinator.presentedSheet = .recordIntroPage(model)

    #expect(coordinator.presentedSheet != nil)

    model.onDoneTapped()

    #expect(coordinator.presentedSheet == nil)
  }

  // MARK: - Recording

  @Test
  func testOnRecordTappedRequestsPermissionBeforeRecording() async {
    let requestPermissionCalled = LockIsolated(false)
    let startRecordingCalled = LockIsolated(false)

    await withDependencies {
      $0.audioRecorder.requestPermission = {
        requestPermissionCalled.setValue(true)
        return true
      }
      $0.audioRecorder.startRecording = {
        #expect(
          requestPermissionCalled.value, "Permission should be requested before recording starts")
        startRecordingCalled.setValue(true)
      }
    } operation: {
      let model = makeModel()
      #expect(model.recordingPhase == .idle)

      await model.onRecordTapped()

      #expect(requestPermissionCalled.value)
      #expect(startRecordingCalled.value)
      #expect(model.recordingPhase == .recording)
    }
  }

  @Test
  func testOnRecordTappedDoesNotRecordWhenPermissionDenied() async {
    let startRecordingCalled = LockIsolated(false)

    await withDependencies {
      $0.audioRecorder.requestPermission = { false }
      $0.audioRecorder.startRecording = {
        startRecordingCalled.setValue(true)
      }
    } operation: {
      let model = makeModel()

      await model.onRecordTapped()

      #expect(
        !startRecordingCalled.value, "Recording should not start when permission is denied")
      #expect(model.recordingPhase == .idle)
      #expect(model.presentedAlert != nil)
      #expect(model.presentedAlert?.title == "Microphone Access Required")
    }
  }

  @Test
  func testOnRecordTappedWithBuiltInMicAsksToFlipInsteadOfRecording() async {
    let startRecordingCalled = LockIsolated(false)

    await withMainSerialExecutor {
      await withDependencies {
        $0.audioRecorder.requestPermission = { true }
        $0.audioRecorder.usesExternalMicrophone = { false }
        $0.audioRecorder.startRecording = { startRecordingCalled.setValue(true) }
        $0.devicePose.updates = { AsyncStream { $0.yield(.upright) } }
      } operation: {
        let model = makeModel()

        await model.onRecordTapped()
        await Task.megaYield()

        expectNoDifference(model.flipToRecord.phase, .prompting)
        #expect(!startRecordingCalled.value)
        #expect(model.recordingPhase == .idle)
      }
    }
  }

  // MARK: - Stop Recording

  @Test
  func testOnStopTappedRunsTheAnalyzerAndEntersReviewWithItsCutPoints() async {
    let expectedURL = URL(fileURLWithPath: "/tmp/test-recording.wav")
    let analyzedURL = LockIsolated<URL?>(nil)
    let analysis = makeAnalysis(duration: 5, trimStart: 0.85, trimEnd: 4.2)

    await withDependencies {
      $0.audioRecorder.currentTime = { 5.0 }
      $0.audioRecorder.stopRecording = { expectedURL }
      $0.audioPlayer.loadFile = { _ in }
      $0.audioPlayer.duration = { 99 }
      $0.audioRecorder.requestPermission = { true }
      $0.audioRecorder.startRecording = {}
      $0.recordingAnalyzer.analyze = { url in
        analyzedURL.setValue(url)
        return analysis
      }
    } operation: {
      let model = makeModel()
      await model.onRecordTapped()

      await model.onStopTapped()

      #expect(analyzedURL.value == expectedURL)
      #expect(model.recordingPhase == .review)
      #expect(model.recordingURL == expectedURL)
      #expect(model.recordingDuration == 5.0)
      #expect(model.trimStart == 0.85)
      #expect(model.trimEnd == 4.2)
      #expect(model.playbackPosition == 0.85)
      expectNoDifference(model.bars, analysis.bars)
      #expect(model.isReviewActive)
    }
  }

  @Test
  func testAnalyzerFailureOnStopDeletesThePartialFileAndResetsToIdle() async {
    struct AnalyzeFailed: Error {}
    let recordedURL = URL(fileURLWithPath: "/tmp/partial.wav")
    let deletedURLs = LockIsolated<[URL]>([])

    await withDependencies {
      $0.audioRecorder.requestPermission = { true }
      $0.audioRecorder.startRecording = {}
      $0.audioRecorder.currentTime = { 1 }
      $0.audioRecorder.stopRecording = { recordedURL }
      $0.audioRecorder.deleteRecording = { url in deletedURLs.withValue { $0.append(url) } }
      $0.recordingAnalyzer.analyze = { _ in throw AnalyzeFailed() }
    } operation: {
      let model = makeModel()
      await model.onRecordTapped()

      await model.onStopTapped()

      expectNoDifference(deletedURLs.value, [recordedURL])
      #expect(model.recordingPhase == .idle)
      #expect(model.recordingURL == nil)
      #expect(model.bars.isEmpty)
      #expect(model.shouldShowDoneButton)
      #expect(model.shouldShowMainButton)
      #expect(model.presentedAlert?.title == "Recording Error")
    }
  }

  @Test
  func testSecondStopDoesNotStopTheRecorderAgain() async {
    let stopCount = LockIsolated(0)

    await withDependencies {
      $0.audioRecorder.requestPermission = { true }
      $0.audioRecorder.startRecording = {}
      $0.audioRecorder.currentTime = { 1 }
      $0.audioRecorder.stopRecording = {
        stopCount.withValue { $0 += 1 }
        return URL(fileURLWithPath: "/tmp/test-recording.wav")
      }
      $0.audioPlayer.loadFile = { _ in }
      $0.recordingAnalyzer.analyze = { _ in
        makeAnalysis(duration: 1, trimStart: 0, trimEnd: 1)
      }
    } operation: {
      let model = makeModel()
      await model.onRecordTapped()

      await model.onStopTapped()
      await model.onStopTapped()

      #expect(stopCount.value == 1)
      #expect(model.presentedAlert == nil)
    }
  }

  // MARK: - Re-record

  @Test
  func testOnReRecordTappedResetsToIdleState() async {
    let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
    model.playbackPosition = 5.0
    model.isPlaying = true

    await model.onReRecordTapped()

    #expect(model.recordingPhase == .idle)
    #expect(model.recordingURL == nil)
    #expect(model.recordingDuration == 0)
    #expect(model.playbackPosition == 0)
    #expect(model.trimStart == 0)
    #expect(model.trimEnd == 0)
    #expect(model.bars.isEmpty)
    #expect(!model.isPlaying)
  }

  // MARK: - Discard

  @Test
  func testOnDiscardTappedShowsConfirmationAlert() async {
    let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)

    #expect(model.presentedAlert == nil)

    await model.onDiscardTapped()

    #expect(model.presentedAlert != nil)
    #expect(model.presentedAlert?.title == "Discard Recording?")
  }

  @Test
  func testDismissingDiscardConfirmationMidPreviewLeavesPlaybackPaused() async {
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

        await model.onDiscardTapped()
        model.presentedAlert = nil  // Cancel

        #expect(!model.isPlaying)
        #expect(player.events.value.last == .pause)
        #expect(!player.isPlaying.value)

        await clock.advance(by: .milliseconds(90))
        await Task.megaYield()
        #expect(!model.isPlaying)
        #expect(model.recordingPhase == .review)
      }
    }
  }

  @Test
  func testConfirmDiscardDismissesSheet() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()

    let model = makeModel()
    coordinator.presentedSheet = .recordIntroPage(model)

    await model.confirmDiscard()

    #expect(coordinator.presentedSheet == nil)
  }

  // MARK: - Accept Recording (Upload)

  @Test
  func testOnAcceptRecordingTappedStartsUpload() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let uploadCalled = LockIsolated(false)

    await withMainSerialExecutor {
      await withDependencies {
        $0.audioPlayer.stop = {}
        $0.continuousClock = ImmediateClock()
        $0.introUploadService.uploadIntro = { _, _, _, _, _, _, _, onStatus in
          uploadCalled.setValue(true)
          await onStatus(.registering)
        }
      } operation: {
        let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)

        await model.onAcceptRecordingTapped()

        #expect(model.uploadStatus == .completed)
        #expect(uploadCalled.value)
      }
    }
  }

  @Test
  func testOnAcceptRecordingTappedDoesNothingWithoutURL() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
    model.recordingURL = nil

    await model.onAcceptRecordingTapped()

    #expect(model.uploadStatus == nil)
  }

  @Test
  func testOnAcceptRecordingTappedWithoutJwtUploadsNothingAndKeepsReviewUsable() async {
    @Shared(.auth) var auth = Auth()

    await withDependencies {
      $0.introUploadService.uploadIntro = { _, _, _, _, _, _, _, _ in
        Issue.record("Nothing should upload without a jwt")
      }
    } operation: {
      let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)

      await model.onAcceptRecordingTapped()

      #expect(model.uploadStatus == nil)
      #expect(model.shouldShowUseRecordingButton)
      #expect(model.shouldShowTryAgainButton)
      #expect(model.shouldShowPlaybackControls)
    }
  }

  @Test
  func testAdjustedTrimBoundsArePassedToTheUpload() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let uploaded = LockIsolated<[TimeInterval]?>(nil)
    let uploadedURL = LockIsolated<URL?>(nil)
    let player = FakePlayer()

    await withMainSerialExecutor {
      await withDependencies {
        $0.audioPlayer = player.client
        $0.continuousClock = ImmediateClock()
        $0.introUploadService.uploadIntro = { jwt, url, start, end, stationId, _, _, _ in
          #expect(jwt == "test-jwt")
          #expect(stationId == "station-1")
          uploadedURL.setValue(url)
          uploaded.setValue([start, end])
        }
      } operation: {
        let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)

        await model.leadingHandleDragged(toFraction: 0.1)
        await model.trailingHandleDragged(toFraction: 0.9)
        await model.onAcceptRecordingTapped()

        expectNoDifference(uploaded.value, [1, 9])
        #expect(uploadedURL.value == URL(fileURLWithPath: "/tmp/test.wav"))
      }
    }
  }

  @Test(arguments: [0.4, 0.599])
  func testAcceptWithTooShortSelectionShowsAlertAndUploadsNothing(selection: TimeInterval) async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    await withDependencies {
      $0.introUploadService.uploadIntro = { _, _, _, _, _, _, _, _ in
        Issue.record("A selection under 600 ms must not upload")
      }
    } operation: {
      let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 2 + selection)

      await model.onAcceptRecordingTapped()

      #expect(model.uploadStatus == nil)
      expectNoDifference(
        model.presentedAlert, .recordingFailedAlert(model.selectionTooShortMessage))
      #expect(model.isReviewActive)
    }
  }

  @Test
  func testAcceptWithSelectionOverFiveMinutesShowsAlertAndUploadsNothing() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    await withDependencies {
      $0.introUploadService.uploadIntro = { _, _, _, _, _, _, _, _ in
        Issue.record("A selection over 300 s must not upload")
      }
    } operation: {
      let model = makeReviewModel(duration: 400, trimStart: 0, trimEnd: 300.5)

      await model.onAcceptRecordingTapped()

      #expect(model.uploadStatus == nil)
      expectNoDifference(
        model.presentedAlert, .recordingFailedAlert(model.selectionTooLongMessage))
    }
  }

  @Test
  func testDoubleTapOfUseRecordingStartsExactlyOneUpload() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let uploadCount = LockIsolated(0)

    await withMainSerialExecutor {
      await withDependencies {
        $0.audioPlayer.stop = {}
        $0.continuousClock = ImmediateClock()
        $0.introUploadService.uploadIntro = { _, _, _, _, _, _, _, _ in
          uploadCount.withValue { $0 += 1 }
          await Task.yield()
        }
      } operation: {
        let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)

        let first = Task { await model.onAcceptRecordingTapped() }
        let second = Task { await model.onAcceptRecordingTapped() }
        await first.value
        await second.value

        #expect(uploadCount.value == 1)
      }
    }
  }

  @Test(arguments: [
    IntroUploadStatus.converting, .uploading(progress: 0.4), .registering, .completed,
  ])
  func testUploadingAndCompletedLockTheReview(status: IntroUploadStatus) async {
    let player = FakePlayer()

    await withDependencies {
      $0.audioPlayer = player.client
      $0.audioRecorder.deleteRecording = { _ in
        Issue.record("The recording must not be deleted while locked")
      }
    } operation: {
      let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
      model.uploadStatus = status

      #expect(!model.shouldShowTryAgainButton)
      #expect(!model.shouldShowDiscardButton)
      #expect(!model.shouldShowUseRecordingButton)
      #expect(!model.areTrimHandlesEnabled)
      #expect(!model.shouldShowPlaybackControls)
      #expect(!model.shouldShowTrimHint)
      #expect(!model.shouldShowMainButton)
      #expect(!model.shouldShowInstructions)
      #expect(model.shouldShowTrimWaveform)
      #expect(model.shouldShowUploadStatus)

      await model.onReRecordTapped()
      await model.leadingHandleDragged(toFraction: 0.5)
      await model.seekTo(3)
      await model.onPlayPauseTapped()
      await model.onDiscardTapped()

      #expect(model.recordingURL == URL(fileURLWithPath: "/tmp/test.wav"))
      #expect(model.recordingPhase == .review)
      #expect(model.trimStart == 2)
      #expect(model.playbackPosition == 2)
      #expect(model.presentedAlert == nil)
      #expect(player.events.value.isEmpty)
    }
  }

  @Test
  func testUploadFailureRestoresReviewAndUseRecordingRetries() async {
    struct UploadFailed: LocalizedError {
      var errorDescription: String? { "The network went away" }
    }
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let attempts = LockIsolated(0)

    await withMainSerialExecutor {
      await withDependencies {
        $0.audioPlayer.stop = {}
        $0.continuousClock = ImmediateClock()
        $0.introUploadService.uploadIntro = { _, _, _, _, _, _, _, onStatus in
          let attempt = attempts.withValue {
            $0 += 1
            return $0
          }
          await onStatus(.uploading(progress: 0.5))
          if attempt == 1 { throw UploadFailed() }
        }
      } operation: {
        let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)

        await model.onAcceptRecordingTapped()

        #expect(model.uploadStatus == nil)
        expectNoDifference(
          model.presentedAlert, .recordingFailedAlert("The network went away"))
        #expect(model.isReviewActive)
        #expect(model.shouldShowUseRecordingButton)
        #expect(model.shouldShowTryAgainButton)
        #expect(model.shouldShowDiscardButton)
        #expect(model.areTrimHandlesEnabled)
        #expect(model.shouldShowPlaybackControls)
        #expect(model.recordingURL != nil)

        model.presentedAlert = nil
        await model.onAcceptRecordingTapped()

        #expect(attempts.value == 2)
        #expect(model.uploadStatus == .completed)
      }
    }
  }

  @Test
  func testUploadStatusTransitionsReflectedInProperties() {
    let model = makeModel()

    #expect(!model.isUploading)
    #expect(!model.shouldShowUploadStatus)
    #expect(model.uploadProgress == nil)

    model.uploadStatus = .converting
    #expect(model.isUploading)
    #expect(model.shouldShowUploadStatus)
    #expect(model.shouldShowUploadSpinner)
    #expect(model.uploadStatusLabel == "Converting...")
    #expect(model.uploadProgress == nil)

    model.uploadStatus = .uploading(progress: 0.5)
    #expect(model.isUploading)
    #expect(!model.shouldShowUploadSpinner)
    #expect(model.uploadStatusLabel == "Uploading...")
    #expect(model.uploadProgress == 0.5)

    model.uploadStatus = .registering
    #expect(model.isUploading)
    #expect(model.uploadStatusLabel == "Registering...")
    #expect(model.uploadProgress == nil)

    model.uploadStatus = .completed
    #expect(!model.isUploading)
    #expect(model.isUploadComplete)
    #expect(model.shouldShowUploadStatus)
    #expect(model.uploadStatusLabel == "Upload Complete!")
  }

  @Test
  func testUploadSuccessCallsOnUploadCompleted() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let completedCalled = LockIsolated(false)

    await withMainSerialExecutor {
      await withDependencies {
        $0.audioPlayer.stop = {}
        $0.continuousClock = ImmediateClock()
        $0.introUploadService.uploadIntro = { _, _, _, _, _, _, _, onStatus in
          await onStatus(.registering)
        }
      } operation: {
        let model = makeReviewModel(duration: 10, trimStart: 2, trimEnd: 8)
        model.onUploadCompleted = {
          completedCalled.setValue(true)
        }

        await model.onAcceptRecordingTapped()

        #expect(completedCalled.value)
        #expect(model.uploadStatus == .completed)
      }
    }
  }

  // MARK: - Review Layout

  @Test
  func testReviewShowsTheTrimControlsInsteadOfInstructions() {
    let model = makeModel()
    #expect(model.shouldShowInstructions)
    #expect(!model.shouldShowTrimWaveform)
    #expect(!model.shouldShowPlaybackControls)

    let review = makeReviewModel(duration: 10, trimStart: 2.5, trimEnd: 7.5)
    #expect(!review.shouldShowInstructions)
    #expect(review.shouldShowTrimWaveform)
    #expect(review.shouldShowPlaybackControls)
    #expect(review.shouldShowTrimHint)
    #expect(review.shouldShowMainButton)
    #expect(review.trimStartFraction == 0.25)
    #expect(review.trimEndFraction == 0.75)
    #expect(review.playbackTotalLabel == "0:05")
    #expect(review.playbackElapsedLabel == "0:00")
    #expect(
      review.trimHint
        == "Silence was trimmed automatically. Drag the handles if it cut too much.")
  }
}

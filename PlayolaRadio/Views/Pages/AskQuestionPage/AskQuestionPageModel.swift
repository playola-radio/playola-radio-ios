//
//  AskQuestionPageModel.swift
//  PlayolaRadio
//

import Dependencies
import PlayolaPlayer
import Sharing
import SwiftUI

enum AskQuestionRecordingPhase: Equatable {
  case idle
  case recording
  case review
}

enum AskQuestionUploadPhase: Equatable {
  case notStarted
  case converting
  case uploading(progress: Double)
  case normalizing
  case finalizing
  case completed
  case failed(error: String)
}

@MainActor
@Observable
class AskQuestionPageModel: ViewModel {
  // MARK: - State

  let station: Station
  let flipToRecord = FlipToRecordModel()

  var recordingPhase: AskQuestionRecordingPhase = .idle
  var uploadPhase: AskQuestionUploadPhase = .notStarted
  var recordingDuration: TimeInterval = 0
  var playbackPosition: TimeInterval = 0
  var isPlaying: Bool = false
  var presentedAlert: PlayolaAlert?
  var recordingURL: URL?
  var waveformSamples: [Float] = []
  private var recordingTask: Task<Void, Never>?
  private var recordingStartID = 0
  private var playbackTask: Task<Void, Never>?
  private var stationToResume: AnyStation?

  // MARK: - Dependencies

  @ObservationIgnored @Dependency(\.audioRecorder) var audioRecorder
  @ObservationIgnored @Dependency(\.audioPlayer) var audioPlayer
  @ObservationIgnored @Dependency(\.audioConverter) var audioConverter
  @ObservationIgnored @Dependency(\.api) var api
  @ObservationIgnored @Dependency(\.continuousClock) var clock
  @ObservationIgnored @Dependency(\.date.now) var now
  @ObservationIgnored @Dependency(\.stationPlayer) var stationPlayer
  @ObservationIgnored @Dependency(\.analytics) var analytics
  @ObservationIgnored @Dependency(\.errorReporting) var errorReporting

  // MARK: - Shared State

  @ObservationIgnored @Shared(.auth) var auth
  @ObservationIgnored @Shared(.mainContainerNavigationCoordinator)
  var mainContainerNavigationCoordinator

  // MARK: - Computed Properties

  var curatorName: String {
    station.curatorName
  }

  var navigationTitle: String {
    "Message \(curatorName)"
  }

  var instructionsText: String {
    "Start with your name and where you’re listening from, then say or ask "
      + "whatever you want: a question, a shout-out, a story. "
      + "If they choose yours, your message and their response will air on the station."
  }

  let cancelButtonTitle = "Cancel"
  let waveformPlaceholderText = "Your recording will appear here"
  let recordingIndicatorText = "Recording"
  let recordButtonLabelIdle = "Tap to Record"
  let recordButtonLabelRecording = "Tap to Stop"
  let recordButtonLabelReview = "Try Again"
  let sendButtonTitle = "Send Message"

  var recordButtonLabel: String {
    switch recordingPhase {
    case .idle: return recordButtonLabelIdle
    case .recording: return recordButtonLabelRecording
    case .review: return recordButtonLabelReview
    }
  }

  var displayTime: String {
    formatTime(recordingDuration)
  }

  var playbackProgress: Double {
    guard recordingDuration > 0 else { return 0 }
    return playbackPosition / recordingDuration
  }

  var isUploading: Bool {
    switch uploadPhase {
    case .notStarted, .completed, .failed:
      return false
    case .converting, .uploading, .normalizing, .finalizing:
      return true
    }
  }

  var isReRecordButtonDisabled: Bool {
    isUploading
  }

  var uploadStatusText: String {
    switch uploadPhase {
    case .notStarted:
      return ""
    case .converting:
      return "Converting audio..."
    case .uploading(let progress):
      return "Uploading \(Int(progress * 100))%"
    case .normalizing:
      return "Processing..."
    case .finalizing:
      return "Finalizing..."
    case .completed:
      return "Complete!"
    case .failed(let error):
      return "Failed: \(error)"
    }
  }

  // MARK: - Init

  init(station: Station) {
    self.station = station
    super.init()
    flipToRecord.start = { [weak self] in await self?.startRecording() ?? false }
    flipToRecord.stop = { [weak self] in await self?.stopTapped() }
  }

  // MARK: - Lifecycle

  func viewAppeared() async {
    await analytics.track(.viewedScreen(screen: .askArtist, stationId: station.id))
    pauseStationIfPlaying()
    do {
      try await audioRecorder.prepareForRecording()
    } catch {
      // Preparation failed - recording will still work but may have latency
    }
  }

  // MARK: - Recording Actions

  func viewDisappeared() async {
    await flipToRecord.recordingStopped()
    _ = await discardRecordingInProgress()
  }

  func recordTapped() async {
    await flipToRecord.recordTapped()
  }

  func stopTapped() async {
    await flipToRecord.recordingStopped()
    guard recordingTask != nil else { return }
    let recordingID = recordingStartID
    stopRecordingUpdates()
    do {
      let url = try await audioRecorder.stopRecording()
      guard recordingID == recordingStartID else {
        await audioRecorder.deleteRecording(url)
        return
      }
      recordingURL = url
      try await audioPlayer.loadFile(url)
      recordingDuration = await audioPlayer.duration()
      recordingPhase = .review
    } catch {
      presentedAlert = .recordingFailedAlert(error.localizedDescription)
      await reportUnexpectedError(error, operation: "stopAskQuestionRecording")
    }
  }

  private func startRecording() async -> Bool {
    let startID = recordingStartID
    let hasPermission = await audioRecorder.requestPermission()
    guard startID == recordingStartID else { return false }
    guard hasPermission else {
      presentedAlert = .microphonePermissionDeniedAlert
      return false
    }

    do {
      waveformSamples = []
      try await audioRecorder.startRecording()
      guard startID == recordingStartID else {
        _ = await stopAndDiscardRecording()
        return false
      }
      recordingPhase = .recording
      startRecordingUpdates()
      return true
    } catch {
      presentedAlert = .recordingFailedAlert(error.localizedDescription)
      await reportUnexpectedError(error, operation: "startAskQuestionRecording")
      return false
    }
  }

  private func discardRecordingInProgress() async -> Bool {
    recordingStartID &+= 1
    guard recordingTask != nil else { return true }
    return await stopAndDiscardRecording()
  }

  private func stopAndDiscardRecording() async -> Bool {
    stopRecordingUpdates()
    do {
      let url = try await audioRecorder.stopRecording()
      await audioRecorder.deleteRecording(url)
    } catch {
      await errorReporting.reportError(error, ["operation": "discardAskQuestionRecording"])
      return false
    }
    recordingDuration = 0
    waveformSamples = []
    recordingPhase = .idle
    return true
  }

  private func startRecordingUpdates() {
    recordingTask = Task {
      while !Task.isCancelled {
        recordingDuration = await audioRecorder.currentTime()
        let level = await audioRecorder.getAudioLevel()
        waveformSamples.append(level)
        try? await Task.sleep(for: .milliseconds(100))
      }
    }
  }

  private func stopRecordingUpdates() {
    recordingTask?.cancel()
    recordingTask = nil
  }

  // MARK: - Playback Actions

  func playPauseTapped() async {
    if isPlaying {
      await audioPlayer.pause()
      stopPlaybackUpdates()
      isPlaying = false
    } else {
      await audioPlayer.play()
      startPlaybackUpdates()
      isPlaying = true
    }
  }

  func rewindTapped() async {
    await audioPlayer.seek(0)
    playbackPosition = 0
  }

  func seekTo(_ time: TimeInterval) async {
    await audioPlayer.seek(time)
    playbackPosition = time
  }

  private func startPlaybackUpdates() {
    playbackTask = Task {
      while !Task.isCancelled {
        playbackPosition = await audioPlayer.currentTime()
        let playing = await audioPlayer.isPlaying()
        if !playing {
          isPlaying = false
          stopPlaybackUpdates()
          break
        }
        try? await Task.sleep(for: .milliseconds(100))
      }
    }
  }

  private func stopPlaybackUpdates() {
    playbackTask?.cancel()
    playbackTask = nil
  }

  // MARK: - Review Actions

  func reRecordTapped() async {
    guard !isUploading else { return }
    stopPlaybackUpdates()
    await audioPlayer.stop()
    guard !isUploading else { return }
    if let url = recordingURL {
      recordingURL = nil
      await audioRecorder.deleteRecording(url)
    }
    recordingDuration = 0
    playbackPosition = 0
    isPlaying = false
    waveformSamples = []
    recordingPhase = .idle
  }

  func cancelTapped() async {
    if recordingPhase == .review {
      presentedAlert = .discardRecordingConfirmation { [weak self] in
        Task { await self?.confirmCancel() }
      }
    } else {
      await confirmCancel()
    }
  }

  func confirmCancel() async {
    await flipToRecord.recordingStopped()
    guard await discardRecordingInProgress() else {
      presentedAlert = .recordingFailedAlert("We couldn't stop your recording. Please try again.")
      return
    }
    stopPlaybackUpdates()
    await audioPlayer.stop()
    if let url = recordingURL {
      await audioRecorder.deleteRecording(url)
    }
    await resumeStationIfNeeded()
    mainContainerNavigationCoordinator.pop()
  }

  func submitTapped() async {
    guard let url = recordingURL, let jwt = auth.jwt else { return }

    uploadPhase = .converting
    stopPlaybackUpdates()
    await audioPlayer.stop()

    do {
      // Step 1: Convert to m4a
      let m4aURL = try await audioConverter.convertToM4A(url)
      let durationMS = try await audioConverter.getDuration(m4aURL)

      // Step 2: Get presigned URL for listener question
      uploadPhase = .uploading(progress: 0)
      let presignedResponse = try await api.getListenerQuestionPresignedURL(jwt, station.id)

      // Step 3: Upload to S3
      try await api.uploadToS3(
        presignedResponse.presignedUrl,
        m4aURL,
        "audio/mp4"
      ) { [weak self] progress in
        Task { @MainActor in
          self?.uploadPhase = .uploading(progress: progress)
        }
      }

      // Step 4: Wait for normalization
      uploadPhase = .normalizing
      try await waitForNormalization(jwt: jwt, s3Key: presignedResponse.s3Key)

      // Step 5: Create voicetrack AudioBlock
      uploadPhase = .finalizing
      let audioBlock = try await api.createVoicetrack(
        jwt, station.id, presignedResponse.s3Key, durationMS)

      // Step 6: Create listener question with the audioBlock
      _ = try await api.createListenerQuestion(jwt, station.id, audioBlock.id)
      await analytics.track(.listenerQuestionSubmitted(stationId: station.id))

      // Step 7: Cleanup temp files
      try? FileManager.default.removeItem(at: m4aURL)

      // Step 8: Show success and dismiss
      uploadPhase = .completed
      presentedAlert = .questionSentSuccess(curatorName: station.curatorName) { [weak self] in
        Task { @MainActor in
          await self?.resumeStationIfNeeded()
          self?.mainContainerNavigationCoordinator.popToRoot()
        }
      }

    } catch {
      uploadPhase = .failed(error: error.localizedDescription)
      await reportUnexpectedError(error, operation: "submitAskQuestion")
    }
  }

  private func waitForNormalization(jwt: String, s3Key: String) async throws {
    let maxWaitTime: TimeInterval = 120
    let pollInterval: Duration = .seconds(2)
    let startTime = now

    while now.timeIntervalSince(startTime) < maxWaitTime {
      let status = try await api.getVoicetrackStatus(jwt, station.id, s3Key)
      if status.ready {
        return
      }
      try await clock.sleep(for: pollInterval)
    }

    throw AskQuestionError.normalizationTimeout
  }

  // MARK: - Private Helpers

  private func reportUnexpectedError(_ error: Error, operation: String) async {
    guard !Task.isCancelled, !(error is CancellationError),
      !NetworkErrorClassifier.isNetworkError(error)
    else { return }
    var tags = NetworkErrorClassifier.errorTags(for: error)
    tags["operation"] = operation
    await errorReporting.reportError(error, tags)
  }

  private func pauseStationIfPlaying() {
    if case .playing(let station) = stationPlayer.state.playbackStatus {
      stationToResume = station
      stationPlayer.stop()
    }
  }

  private func resumeStationIfNeeded() async {
    if let station = stationToResume {
      await stationPlayer.play(station: station)
      stationToResume = nil
    }
  }

  private func formatTime(_ seconds: TimeInterval) -> String {
    let totalSeconds = Int(seconds)
    let hours = totalSeconds / 3600
    let minutes = (totalSeconds % 3600) / 60
    let secs = totalSeconds % 60
    if hours > 0 {
      return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
    return String(format: "%d:%02d", minutes, secs)
  }
}

// MARK: - Errors

enum AskQuestionError: LocalizedError {
  case normalizationTimeout

  var errorDescription: String? {
    switch self {
    case .normalizationTimeout:
      return "Audio processing timed out. Please try again."
    }
  }
}

// MARK: - Alerts

extension PlayolaAlert {
  static func questionSentSuccess(
    curatorName: String,
    onDismiss: @escaping () -> Void
  ) -> PlayolaAlert {
    PlayolaAlert(
      title: "Message Sent!",
      message:
        "If \(curatorName) replies, your message and their reply will air on the station.",
      dismissButton: .default(Text("OK"), action: onDismiss)
    )
  }
}

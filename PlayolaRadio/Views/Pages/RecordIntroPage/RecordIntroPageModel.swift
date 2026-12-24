//
//  RecordIntroPageModel.swift
//  PlayolaRadio
//

import Dependencies
import Sharing
import SwiftUI

@MainActor
@Observable
class RecordIntroPageModel: ViewModel {

  // MARK: - Dependencies

  @ObservationIgnored @Dependency(\.audioRecorder) var audioRecorder
  @ObservationIgnored @Dependency(\.audioPlayer) var audioPlayer
  @ObservationIgnored @Dependency(\.introUploadService) var introUploadService
  @ObservationIgnored @Dependency(\.continuousClock) var clock
  @ObservationIgnored @Dependency(\.recordingAnalyzer) var recordingAnalyzer
  @ObservationIgnored @Dependency(\.errorReporting) var errorReporting
  @ObservationIgnored @Dependency(\.stationPlayer) var stationPlayer

  // MARK: - Shared State

  @ObservationIgnored @Shared(.auth) var auth
  @ObservationIgnored @Shared(.mainContainerNavigationCoordinator)
  var mainContainerNavigationCoordinator

  // MARK: - Initialization

  let songTitle: String
  let songArtist: String
  let songImageUrl: URL?
  let stationId: String
  let audioBlockId: String

  init(
    songTitle: String,
    songArtist: String,
    songImageUrl: URL?,
    stationId: String,
    audioBlockId: String
  ) {
    self.songTitle = songTitle
    self.songArtist = songArtist
    self.songImageUrl = songImageUrl
    self.stationId = stationId
    self.audioBlockId = audioBlockId
    super.init()
    flipToRecord.start = { [weak self] in await self?.startRecording() ?? false }
    flipToRecord.stop = { [weak self] in await self?.onStopTapped() }
  }

  // MARK: - Properties

  let navigationTitle = "Record Intro"
  let doneButtonLabel = "Done"

  let instructionItems = [
    "Please use a good external microphone for this.",
    "What you record is what airs — re-record until you're happy with it.",
  ]

  /// Shortest selection we upload. The server rejects intros under 500 ms; AAC frame rounding
  /// at export can shave 25–50 ms, so the client keeps a safety margin.
  static let minimumSelectionDuration: TimeInterval = 0.6
  /// Longest selection we upload (the server's 5-minute cap).
  static let maximumSelectionDuration: TimeInterval = 300
  static let playbackPollInterval: Duration = .milliseconds(30)

  let flipToRecord = FlipToRecordModel()
  var recordingPhase: RecordingPhase = .idle
  var recordingDuration: TimeInterval = 0
  /// Absolute position in the recorded file, in seconds.
  var playbackPosition: TimeInterval = 0
  var isPlaying: Bool = false
  var presentedAlert: PlayolaAlert?
  var recordingURL: URL?
  var waveformSamples: [Float] = []
  /// Start of the selection that will upload, in seconds from the start of the file.
  var trimStart: TimeInterval = 0
  /// End of the selection that will upload, in seconds from the start of the file.
  var trimEnd: TimeInterval = 0
  /// The whole take's waveform, `RecordingAnalyzer.barCount` values in 0…1.
  var bars: [Float] = []
  var uploadStatus: IntroUploadStatus?
  /// The handle the current waveform drag moves, keyed by where that drag started. A cancelled
  /// drag never reaches `trimDragEnded`, so a drag with a new start point picks again.
  @ObservationIgnored private var activeTrimDrag: (startFraction: Double, handle: TrimHandle)?
  private var recordingTask: Task<Void, Never>?
  private var playbackTask: Task<Void, Never>?
  private var uploadAttempt = 0

  // MARK: - Callbacks

  var onUploadCompleted: (() -> Void)?

  // MARK: - View Helpers

  var displayTime: String {
    formatTime(recordingDuration)
  }

  /// Length of the selection that will upload.
  var selectionDuration: TimeInterval {
    max(0, trimEnd - trimStart)
  }

  /// Playhead position measured from the start of the selection.
  var selectionElapsed: TimeInterval {
    min(max(0, playbackPosition - trimStart), selectionDuration)
  }

  var playbackElapsedLabel: String {
    formatTime(selectionElapsed)
  }

  var playbackTotalLabel: String {
    formatTime(selectionDuration)
  }

  var playbackProgress: Double {
    guard selectionDuration > 0 else { return 0 }
    return selectionElapsed / selectionDuration
  }

  var playPauseIconName: String {
    isPlaying ? "pause" : "play"
  }

  var trimStartFraction: Double {
    guard recordingDuration > 0 else { return 0 }
    return trimStart / recordingDuration
  }

  var trimEndFraction: Double {
    guard recordingDuration > 0 else { return 1 }
    return trimEnd / recordingDuration
  }

  /// Parallel to `bars`: whether each bar's center falls inside the selection.
  var barsInSelection: [Bool] {
    bars.indices.map { index in
      let center = (Double(index) + 0.5) / Double(bars.count)
      return center >= trimStartFraction && center <= trimEndFraction
    }
  }

  let trimHint = "Silence was trimmed automatically. Drag the handles if it cut too much."

  /// How far one VoiceOver adjustment moves a cut point.
  static let accessibilityTrimStep: TimeInterval = 0.1

  let leadingHandleAccessibilityLabel = "Intro start"
  let trailingHandleAccessibilityLabel = "Intro end"

  var leadingHandleAccessibilityValue: String { accessibilitySeconds(trimStart) }
  var trailingHandleAccessibilityValue: String { accessibilitySeconds(trimEnd) }

  /// Review & trim is live: a take is on screen and nothing is uploading or uploaded.
  var isReviewActive: Bool {
    recordingPhase == .review && uploadStatus == nil
  }

  var shouldShowInstructions: Bool { recordingPhase != .review }
  /// The record / stop / try-again button and its label. Replaced by the upload status.
  var shouldShowMainButton: Bool { uploadStatus == nil }

  /// Done is the only exit: shown in idle and on success, hidden while recording, reviewing or
  /// uploading.
  var shouldShowDoneButton: Bool {
    isUploadComplete || (recordingPhase == .idle && !isUploading)
  }

  var isUploading: Bool {
    guard let uploadStatus else { return false }
    switch uploadStatus {
    case .completed: return false
    default: return true
    }
  }

  var shouldShowUploadSpinner: Bool {
    isUploading && uploadProgress == nil
  }

  var isUploadComplete: Bool { uploadStatus == .completed }

  var uploadStatusLabel: String {
    switch uploadStatus {
    case .trimming: return "Trimming…"
    case .uploading: return "Uploading…"
    case .processing: return "Processing…"
    case .saving: return "Saving…"
    case .completed: return "Upload Complete!"
    case .none: return ""
    }
  }

  let uploadSuccessSubtitle = "Your intro will start airing soon."

  var uploadProgress: Double? {
    if case .uploading(let progress) = uploadStatus {
      return progress
    }
    return nil
  }

  let idleWaveformPlaceholder = "Your recording will appear here"
  let tapToRecordLabel = "Tap to Record"
  let tapToStopLabel = "Tap to Stop"
  let tryAgainLabel = "Try Again"
  let recordingStatusLabel = "Recording"
  let discardButtonLabel = "Discard"
  let useRecordingButtonLabel = "Use Recording"
  let selectionTooShortMessage =
    "That's too short to use. Drag the handles to keep more of the take, or try again."
  let selectionTooLongMessage =
    "Intros can be up to 5 minutes long. Drag the handles to shorten it, or try again."

  // MARK: - User Actions

  func viewAppeared() async {
    stationPlayer.stop()
    do {
      try await audioRecorder.prepareForRecording()
    } catch {
      // Preparation failed - recording will still work but may have latency
    }
  }

  func viewDisappeared() async {
    stopRecordingUpdates()
    haltPlayback()
    await flipToRecord.recordingStopped()
    await audioPlayer.stop()
  }

  func onRecordTapped() async {
    await flipToRecord.recordTapped()
  }

  func onStopTapped() async {
    await flipToRecord.recordingStopped()
    guard recordingTask != nil else { return }
    stopRecordingUpdates()
    var stoppedURL: URL?
    do {
      let url = try await audioRecorder.stopRecording()
      stoppedURL = url
      let analysis = try await recordingAnalyzer.analyze(url)
      try await audioPlayer.loadFile(url)
      recordingURL = url
      recordingDuration = analysis.duration
      trimStart = analysis.trimStart
      trimEnd = analysis.trimEnd
      bars = analysis.bars
      playbackPosition = analysis.trimStart
      recordingPhase = .review
    } catch {
      if let stoppedURL {
        await audioRecorder.deleteRecording(stoppedURL)
      }
      resetTake()
      presentedAlert = .recordingFailedAlert(error.localizedDescription)
      await reportUnexpectedError(error, operation: "stopIntroRecording")
    }
  }

  func onPlayPauseTapped() async {
    guard isReviewActive else { return }
    if isPlaying {
      haltPlayback()
      await audioPlayer.pause()
      return
    }
    guard trimEnd > trimStart else { return }
    let start =
      (playbackPosition < trimStart || playbackPosition >= trimEnd) ? trimStart : playbackPosition
    playbackPosition = start
    isPlaying = true
    await audioPlayer.seek(start)
    // A handle drag or discard during the awaits halts playback; honor it.
    guard isPlaying else { return }
    await audioPlayer.play()
    guard isPlaying else {
      await audioPlayer.pause()
      return
    }
    startPlaybackUpdates()
  }

  /// The scrubber was dragged to `fraction` (0…1) of the selection.
  func scrubberDragged(toFraction fraction: Double) async {
    await seekTo(fraction * selectionDuration)
  }

  /// Moves the playhead within the selection. `selectionTime` is measured from `trimStart`.
  func seekTo(_ selectionTime: TimeInterval) async {
    guard isReviewActive else { return }
    let target = min(max(trimStart + selectionTime, trimStart), trimEnd)
    playbackPosition = target
    await audioPlayer.seek(target)
  }

  /// A drag on the waveform moved to `currentFraction` (0…1 of the whole take) after starting at
  /// `startFraction`. The handle nearer the start point follows it for the rest of the drag.
  func trimDragChanged(startFraction: Double, currentFraction: Double) async {
    guard isReviewActive else { return }
    if activeTrimDrag?.startFraction != startFraction {
      activeTrimDrag = nearestTrimHandle(
        toFraction: startFraction, movingLeft: currentFraction < startFraction,
        movingRight: currentFraction > startFraction
      ).map { (startFraction, $0) }
    }
    switch activeTrimDrag?.handle {
    case .leading: await leadingHandleDragged(toFraction: currentFraction)
    case .trailing: await trailingHandleDragged(toFraction: currentFraction)
    case .none: return
    }
  }

  func trimDragEnded() {
    activeTrimDrag = nil
  }

  func leadingHandleDragged(toFraction fraction: Double) async {
    await moveLeadingHandle(to: time(atFraction: fraction))
  }

  func trailingHandleDragged(toFraction fraction: Double) async {
    await moveTrailingHandle(to: time(atFraction: fraction))
  }

  /// VoiceOver swipe up / down on a handle moves it by `accessibilityTrimStep`.
  func leadingHandleIncremented() async {
    await moveLeadingHandle(to: trimStart + Self.accessibilityTrimStep)
  }

  func leadingHandleDecremented() async {
    await moveLeadingHandle(to: trimStart - Self.accessibilityTrimStep)
  }

  func trailingHandleIncremented() async {
    await moveTrailingHandle(to: trimEnd + Self.accessibilityTrimStep)
  }

  func trailingHandleDecremented() async {
    await moveTrailingHandle(to: trimEnd - Self.accessibilityTrimStep)
  }

  func onReRecordTapped() async {
    guard isReviewActive else { return }
    // Reset before the first await so Use Recording can't start uploading this take meanwhile.
    let url = recordingURL
    resetTake()
    await audioPlayer.stop()
    if let url {
      await audioRecorder.deleteRecording(url)
    }
  }

  func onDiscardTapped() async {
    guard isReviewActive else { return }
    haltPlayback()
    presentedAlert = .discardRecordingConfirmation { [weak self] in
      Task { await self?.confirmDiscard() }
    }
    await audioPlayer.pause()
  }

  func confirmDiscard() async {
    guard uploadStatus == nil else { return }
    await audioPlayer.stop()
    if let url = recordingURL {
      await audioRecorder.deleteRecording(url)
    }
    mainContainerNavigationCoordinator.presentedSheet = nil
  }

  func onAcceptRecordingTapped() async {
    guard uploadStatus == nil, let url = recordingURL, let jwt = auth.jwt else { return }
    guard selectionDuration >= Self.minimumSelectionDuration else {
      presentedAlert = .recordingFailedAlert(selectionTooShortMessage)
      return
    }
    guard selectionDuration <= Self.maximumSelectionDuration else {
      presentedAlert = .recordingFailedAlert(selectionTooLongMessage)
      return
    }
    // Set synchronously, before any await, so a second tap can't start a second upload.
    uploadStatus = .trimming
    haltPlayback()
    await audioPlayer.stop()
    await startUpload(url: url, jwt: jwt, trimStart: trimStart, trimEnd: trimEnd)
  }

  func onDoneTapped() {
    mainContainerNavigationCoordinator.presentedSheet = nil
  }

  // MARK: - Private Helpers

  private func startRecording() async -> Bool {
    let hasPermission = await audioRecorder.requestPermission()
    guard hasPermission else {
      presentedAlert = .microphonePermissionDeniedAlert
      return false
    }

    do {
      waveformSamples = []
      try await audioRecorder.startRecording()
      recordingPhase = .recording
      startRecordingUpdates()
      return true
    } catch {
      presentedAlert = .recordingFailedAlert(error.localizedDescription)
      return false
    }
  }

  private func startUpload(
    url: URL, jwt: String, trimStart: TimeInterval, trimEnd: TimeInterval
  ) async {
    uploadAttempt += 1
    let attempt = uploadAttempt
    do {
      try await introUploadService.uploadIntro(
        jwt,
        url,
        trimStart,
        trimEnd,
        stationId,
        audioBlockId
      ) { [weak self] status in
        // Progress can arrive late from an earlier attempt; never let it re-lock the page.
        guard let self, self.uploadAttempt == attempt, self.isUploading else { return }
        // Nor may the last progress of this attempt undo the steps after the upload.
        if case .uploading = status,
          self.uploadStatus == .processing || self.uploadStatus == .saving
        {
          return
        }
        self.uploadStatus = status
      }
      uploadStatus = .completed
      onUploadCompleted?()
    } catch {
      uploadStatus = nil
      guard !isCancellation(error) else { return }
      presentedAlert = .recordingFailedAlert(error.localizedDescription)
      await reportUnexpectedError(error, operation: "uploadIntro")
    }
  }

  private func nearestTrimHandle(
    toFraction fraction: Double, movingLeft: Bool, movingRight: Bool
  ) -> TrimHandle? {
    let toLeading = abs(fraction - trimStartFraction)
    let toTrailing = abs(fraction - trimEndFraction)
    if toLeading < toTrailing { return .leading }
    if toTrailing < toLeading { return .trailing }
    // Equidistant (e.g. both handles on the same spot): the drag direction decides.
    if movingLeft { return .leading }
    if movingRight { return .trailing }
    return nil
  }

  private func moveLeadingHandle(to time: TimeInterval) async {
    guard isReviewActive else { return }
    haltPlayback()
    // A playhead parked at the selection start follows the handle, so Play covers recovered audio.
    let playheadAtStart = playbackPosition <= trimStart
    trimStart = min(max(time, 0), trimEnd)
    if playheadAtStart { playbackPosition = trimStart }
    clampPlayheadIntoSelection()
    await audioPlayer.pause()
  }

  private func moveTrailingHandle(to time: TimeInterval) async {
    guard isReviewActive else { return }
    haltPlayback()
    trimEnd = min(max(time, trimStart), recordingDuration)
    clampPlayheadIntoSelection()
    await audioPlayer.pause()
  }

  private func time(atFraction fraction: Double) -> TimeInterval {
    min(max(fraction, 0), 1) * recordingDuration
  }

  private func clampPlayheadIntoSelection() {
    playbackPosition = min(max(playbackPosition, trimStart), trimEnd)
  }

  /// Stops the playback poll and marks playback stopped, synchronously, so no in-flight tick can
  /// move the playhead afterward. Callers pause or stop the player themselves.
  private func haltPlayback() {
    stopPlaybackUpdates()
    isPlaying = false
  }

  private func resetTake() {
    haltPlayback()
    recordingURL = nil
    recordingDuration = 0
    playbackPosition = 0
    waveformSamples = []
    trimStart = 0
    trimEnd = 0
    bars = []
    activeTrimDrag = nil
    recordingPhase = .idle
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

  private func startPlaybackUpdates() {
    stopPlaybackUpdates()
    playbackTask = Task { [weak self, clock] in
      while !Task.isCancelled {
        do {
          try await clock.sleep(for: Self.playbackPollInterval)
        } catch {
          return
        }
        guard let self, await self.playbackTick() else { return }
      }
    }
  }

  /// One poll of the player during review playback. Returns false once playback has ended.
  private func playbackTick() async -> Bool {
    let playing = await audioPlayer.isPlaying()
    guard !Task.isCancelled else { return false }
    guard playing else {
      // Natural end of file (AVAudioPlayer rewinds to 0) — back to the start of the selection.
      isPlaying = false
      playbackPosition = trimStart
      playbackTask = nil
      return false
    }
    let time = await audioPlayer.currentTime()
    guard !Task.isCancelled else { return false }
    guard time < trimEnd else {
      isPlaying = false
      playbackPosition = trimStart
      playbackTask = nil
      await audioPlayer.pause()
      return false
    }
    playbackPosition = time
    return true
  }

  private func stopPlaybackUpdates() {
    playbackTask?.cancel()
    playbackTask = nil
  }

  private func isCancellation(_ error: Error) -> Bool {
    Task.isCancelled || error is CancellationError
  }

  private func reportUnexpectedError(_ error: Error, operation: String) async {
    guard !isCancellation(error), !NetworkErrorClassifier.isNetworkError(error) else { return }
    var tags = NetworkErrorClassifier.errorTags(for: error)
    tags["operation"] = operation
    await errorReporting.reportError(error, tags)
  }

  private func accessibilitySeconds(_ seconds: TimeInterval) -> String {
    String(format: "%.1f seconds", seconds)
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

/// One of the two cut points on the review waveform.
private enum TrimHandle: Equatable {
  case leading
  case trailing
}

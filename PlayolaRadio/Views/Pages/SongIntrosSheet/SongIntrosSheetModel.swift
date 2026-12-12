//
//  SongIntrosSheetModel.swift
//  PlayolaRadio
//

import Dependencies
import Foundation
import IdentifiedCollections
import PlayolaPlayer
import Sharing
import SwiftUI

@MainActor
@Observable
class SongIntrosSheetModel: ViewModel {

  // MARK: - Dependencies

  @ObservationIgnored @Dependency(\.api) var api
  @ObservationIgnored @Dependency(\.errorReporting) var errorReporting
  @ObservationIgnored @Dependency(\.stationPlayer) var stationPlayer

  // MARK: - Shared State

  @ObservationIgnored @Shared(.auth) var auth
  @ObservationIgnored @Shared(.mainContainerNavigationCoordinator)
  var mainContainerNavigationCoordinator

  // MARK: - Initialization

  init(stationId: String, song: LibrarySong) {
    self.stationId = stationId
    self.song = song
    let preview = SongPreviewPlayer()
    self.preview = preview
    super.init()
    preview.onPlaybackError = { [weak self] message in
      self?.presentedAlert = .audioPlaybackError(message)
    }
  }

  // MARK: - Properties

  enum LoadState: Equatable {
    case loading
    case loaded
    case failed
  }

  let stationId: String
  let song: LibrarySong
  let preview: SongPreviewPlayer

  var intros: IdentifiedArrayOf<AudioBlock> = []
  var loadState: LoadState = .loading
  var presentedAlert: PlayolaAlert?

  /// Set by the presenter: opens the recorder once this sheet has finished dismissing.
  @ObservationIgnored var onRecordNewIntro: @MainActor () -> Void = {}
  @ObservationIgnored private var isRecordNewIntroPending = false

  let navigationTitle = "Song Intros"
  let closeButtonAccessibilityLabel = "Close"
  let loadErrorMessage = "Couldn't load intros"
  let retryButtonLabel = "Retry"
  let emptyStateTitle = "No intros yet"
  let emptyStateMessage = "Record one and it goes on the air by itself."
  let recordNewIntroButtonLabel = "Record New Intro"

  var songTitle: String { song.title }
  var songArtist: String { song.artist }
  var songImageUrl: URL? { song.imageUrl }

  var isLoading: Bool { loadState == .loading }
  var showsLoadError: Bool { loadState == .failed }
  var showsEmptyState: Bool { loadState == .loaded && intros.isEmpty }

  var introCountHeader: String {
    intros.count == 1 ? "1 INTRO" : "\(intros.count) INTROS"
  }

  // MARK: - User Actions

  func viewAppeared() async {
    await loadIntros()
  }

  func retryButtonTapped() async {
    await loadIntros()
  }

  func playButtonTapped(_ intro: AudioBlock) async {
    stationPlayer.stop()
    await preview.toggle(intro)
  }

  func scrubberDragged(_ intro: AudioBlock, locationX: CGFloat, trackWidth: CGFloat) async {
    await preview.scrubberDragged(intro, locationX: locationX, trackWidth: trackWidth)
  }

  func scrubberAdjusted(_ intro: AudioBlock, increment: Bool) async {
    await preview.scrubberAdjusted(intro, increment: increment)
  }

  func closeButtonTapped() {
    mainContainerNavigationCoordinator.presentedSheet = nil
  }

  func recordNewIntroButtonTapped() async {
    guard !isRecordNewIntroPending else { return }
    isRecordNewIntroPending = true
    await preview.stop()
    guard mainContainerNavigationCoordinator.presentedSheet == .songIntrosSheet(self) else {
      return
    }
    mainContainerNavigationCoordinator.presentedSheet = nil
  }

  func viewDisappeared() async {
    await preview.stop()
  }

  /// Called by `MainContainerModel` once SwiftUI has finished dismissing this sheet, so the
  /// full-screen recorder never swaps in while the sheet is still on screen.
  func dismissed() {
    guard isRecordNewIntroPending else { return }
    isRecordNewIntroPending = false
    onRecordNewIntro()
  }

  // MARK: - View Helpers

  func introTitle(for intro: AudioBlock) -> String {
    "Recorded \(Self.recordedDateFormatter.string(from: intro.createdAt))"
  }

  func isActive(_ intro: AudioBlock) -> Bool {
    preview.isActive(intro)
  }

  func playButtonIcon(for intro: AudioBlock) -> String {
    isActive(intro) ? "pause" : "play"
  }

  func playButtonBackgroundColor(for intro: AudioBlock) -> Color {
    isActive(intro) ? .playolaRed : Color(hex: "#3A3A3A")
  }

  func playButtonAccessibilityLabel(for intro: AudioBlock) -> String {
    "\(isActive(intro) ? "Pause" : "Play") intro \(introTitle(for: intro))"
  }

  func isPlayButtonEnabled(for intro: AudioBlock) -> Bool {
    preview.isPlayButtonEnabled(for: intro)
  }

  func bufferingSpinnerOpacity(for intro: AudioBlock) -> Double {
    preview.bufferingSpinnerOpacity(for: intro)
  }

  func playIconOpacity(for intro: AudioBlock) -> Double {
    preview.playIconOpacity(for: intro)
  }

  func durationText(for intro: AudioBlock) -> String {
    preview.durationText(for: intro)
  }

  func elapsedText(for intro: AudioBlock) -> String {
    preview.elapsedText(for: intro)
  }

  func progress(for intro: AudioBlock) -> Double {
    preview.progress(for: intro)
  }

  func scrubberAccessibilityLabel(for intro: AudioBlock) -> String {
    "\(introTitle(for: intro)) scrubber"
  }

  func scrubberAccessibilityValue(for intro: AudioBlock) -> String {
    "\(elapsedText(for: intro)) of \(durationText(for: intro))"
  }

  // MARK: - Private Helpers

  private static let recordedDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "MMM d, yyyy"
    return formatter
  }()

  private func loadIntros() async {
    loadState = .loading
    guard let jwt = auth.jwt else {
      loadState = .failed
      return
    }
    do {
      let fetched = try await api.getSongIntros(jwt, stationId, song.id)
      intros = IdentifiedArray(
        fetched.sorted { $0.createdAt > $1.createdAt },
        uniquingIDsWith: { first, _ in first }
      )
      loadState = .loaded
    } catch {
      guard !isCancellation(error) else { return }
      loadState = .failed
      guard !NetworkErrorClassifier.isNetworkError(error) else { return }
      var tags = NetworkErrorClassifier.errorTags(for: error)
      tags["operation"] = "getSongIntros"
      await errorReporting.reportError(error, tags)
    }
  }

  /// Alamofire surfaces a cancelled `.task` as `AFError.explicitlyCancelled`, which only
  /// `Task.isCancelled` catches.
  private func isCancellation(_ error: Error) -> Bool {
    Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled
  }
}

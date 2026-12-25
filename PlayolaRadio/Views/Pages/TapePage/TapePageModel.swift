import AVFoundation
import Dependencies
import Foundation
import Observation
import Sharing
import SwiftUI

@MainActor
@Observable
final class TapePageModel: ViewModel {

  // MARK: - Dependencies
  @ObservationIgnored @Dependency(\.api) private var api
  @ObservationIgnored @Dependency(\.audioSessionCoordinator) private var audioSessionCoordinator
  @ObservationIgnored @Dependency(\.errorReporting) private var errorReporting
  @ObservationIgnored @Dependency(\.stationPlayer) private var stationPlayer
  @ObservationIgnored @Dependency(\.tapeVideoDownloader) private var tapeVideoDownloader

  // MARK: - Shared State
  @ObservationIgnored @Shared(.auth) private var auth
  @ObservationIgnored @Shared(.stationLists) private var stationLists
  @ObservationIgnored @Shared(.mainContainerNavigationCoordinator)
  private var mainContainerNavigationCoordinator

  // MARK: - Initialization
  init(tape: Tape, player: AVPlayer? = nil) {
    self.tape = tape
    self.player = player ?? tape.videoUrl.map { AVPlayer(url: $0) } ?? AVPlayer()
    super.init()
  }

  deinit {
    downloadTask?.cancel()
  }

  // MARK: - Properties
  let tape: Tape
  @ObservationIgnored let player: AVPlayer
  private(set) var isPreparingShare = false
  var presentedAlert: PlayolaAlert?
  @ObservationIgnored private var downloadTask: Task<URL, Error>?
  @ObservationIgnored private var isVisible = false
  @ObservationIgnored private var hasMarkedSeen = false

  // MARK: - User Actions
  func viewAppeared() async {
    isVisible = true
    stationPlayer.stop()
    try? await audioSessionCoordinator.configureForPlayback()
    guard isVisible, !Task.isCancelled else { return }
    player.play()
    startDownloadIfNeeded()
    await markSeenIfNeeded()
  }

  func viewDisappeared() {
    player.pause()
    isVisible = false
    // A share tap waiting on the download keeps this model alive, so `deinit` can't stop it.
    if !mainContainerNavigationCoordinator.yourLibraryPath.contains(.tapePage(self)) {
      downloadTask?.cancel()
    }
  }

  func backButtonTapped() {
    mainContainerNavigationCoordinator.pop()
  }

  func shareButtonTapped() async {
    guard !isPreparingShare else { return }
    startDownloadIfNeeded()
    guard let downloadTask else { return }

    isPreparingShare = true
    do {
      let fileURL = try await downloadTask.value
      isPreparingShare = false
      guard isVisible else { return }
      mainContainerNavigationCoordinator.presentedSheet = .share(
        ShareSheetModel(items: [tape.shareUrl.absoluteString], fileURLs: [fileURL]))
    } catch {
      self.downloadTask = nil
      isPreparingShare = false
      guard isVisible, !NetworkErrorClassifier.isCancellation(error) else { return }
      presentedAlert = .tapeDownloadFailed
      await errorReporting.reportUnlessExpected(error, tags: ["endpoint": "tapeVideoDownload"])
    }
  }

  // MARK: - View Helpers
  var navigationTitle: String { displayText.title }
  var metaText: String { displayText.subtitle }
  var backButtonLabel: String { "Back to Your Tapes" }
  var shareButtonTitle: String { isPreparingShare ? "Preparing video…" : "Share this tape" }
  var shareIconOpacity: Double { isPreparingShare ? 0 : 1 }
  var spinnerOpacity: Double { isPreparingShare ? 1 : 0 }
  var shareButtonOpacity: Double { isPreparingShare ? 0.6 : 1 }
  var isShareButtonDisabled: Bool { isPreparingShare }

  // MARK: - Private Helpers
  private var displayText: TapeDisplayText {
    tape.displayText(stations: stationLists.flatMap(\.allPlayolaStations))
  }

  private func startDownloadIfNeeded() {
    guard downloadTask == nil, let videoUrl = tape.videoUrl else { return }
    let downloader = tapeVideoDownloader
    let tapeId = tape.id
    downloadTask = Task { try await downloader.download(videoUrl, tapeId) }
  }

  private func markSeenIfNeeded() async {
    guard tape.seenAt == nil, !hasMarkedSeen, let jwt = auth.jwt else { return }
    hasMarkedSeen = true
    do {
      try await api.markTapeSeen(jwt, tape.id)
    } catch {
      await errorReporting.reportUnlessExpected(error, tags: ["endpoint": "markTapeSeen"])
    }
  }
}

extension PlayolaAlert {
  static var tapeDownloadFailed: PlayolaAlert {
    PlayolaAlert(
      title: "Couldn't prepare this tape",
      message: "Check your connection and try again.",
      dismissButton: .cancel(Text("OK")))
  }
}

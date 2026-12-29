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
  @ObservationIgnored @Dependency(\.analytics) private var analytics
  @ObservationIgnored @Dependency(\.api) private var api
  @ObservationIgnored @Dependency(\.audioSessionCoordinator) private var audioSessionCoordinator
  @ObservationIgnored @Dependency(\.errorReporting) private var errorReporting
  @ObservationIgnored @Dependency(\.photoLibrary) private var photoLibrary
  @ObservationIgnored @Dependency(\.stationPlayer) private var stationPlayer
  @ObservationIgnored @Dependency(\.tapeVideoDownloader) private var tapeVideoDownloader
  @ObservationIgnored @Dependency(\.toast) private var toast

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

  // MARK: - Properties
  let tape: Tape
  @ObservationIgnored let player: AVPlayer
  private(set) var isSavingVideo = false
  var presentedAlert: PlayolaAlert?
  @ObservationIgnored private var isVisible = false
  @ObservationIgnored private var hasMarkedSeen = false

  // MARK: - User Actions
  func viewAppeared() async {
    isVisible = true
    await analytics.track(.tapeViewed(tapeId: tape.id, stationId: tape.stationId))
    stationPlayer.stop()
    try? await audioSessionCoordinator.configureForPlayback()
    guard isVisible, !Task.isCancelled else { return }
    player.play()
    await markSeenIfNeeded()
  }

  func viewDisappeared() {
    player.pause()
    isVisible = false
  }

  func backButtonTapped() {
    mainContainerNavigationCoordinator.pop()
  }

  func shareLinkButtonTapped() async {
    guard mainContainerNavigationCoordinator.presentedSheet == nil else { return }
    mainContainerNavigationCoordinator.presentedSheet = .share(
      ShareSheetModel(
        items: [],
        links: [tape.shareUrl],
        onCompleted: { [weak self] activityType, completed in
          await self?.shareSheetCompleted(activityType: activityType, completed: completed)
        }))
    await analytics.track(.tapeLinkShareTapped(tapeId: tape.id, stationId: tape.stationId))
  }

  func shareSheetCompleted(activityType: String?, completed: Bool) async {
    guard completed else { return }
    await analytics.track(
      .tapeLinkShared(
        tapeId: tape.id, stationId: tape.stationId, destination: activityType ?? "unknown"))
  }

  func saveVideoButtonTapped() async {
    guard !isSavingVideo, let videoUrl = tape.videoUrl else { return }
    isSavingVideo = true
    defer { isSavingVideo = false }

    guard await photoLibrary.requestAddAccess() == .granted else {
      if isVisible { presentedAlert = .photosAccessDenied }
      return
    }
    var downloadedFileURL: URL?
    do {
      let fileURL = try await tapeVideoDownloader.download(videoUrl, tape.id)
      downloadedFileURL = fileURL
      try await photoLibrary.saveVideo(fileURL)
      await removeDownloadedVideo(fileURL)
      await analytics.track(.tapeVideoSaved(tapeId: tape.id, stationId: tape.stationId))
      await toast.show(PlayolaToast(message: "Saved to Photos", buttonTitle: "OK"))
    } catch {
      if let downloadedFileURL {
        await removeDownloadedVideo(downloadedFileURL)
      }
      guard !NetworkErrorClassifier.isCancellation(error) else { return }
      if isVisible { await showSaveFailed() }
      await errorReporting.reportUnlessExpected(error, tags: ["endpoint": "tapeVideoSave"])
    }
  }

  // MARK: - View Helpers
  var navigationTitle: String { displayText.title }
  var metaText: String { displayText.subtitle }
  var backButtonLabel: String { "Back to Your Tapes" }
  var shareLinkButtonTitle: String { "Share link" }
  var saveVideoButtonTitle: String { isSavingVideo ? "Saving video…" : "Save video" }
  var saveIconOpacity: Double { isSavingVideo ? 0 : 1 }
  var saveSpinnerOpacity: Double { isSavingVideo ? 1 : 0 }
  var saveButtonOpacity: Double { isSavingVideo ? 0.6 : 1 }
  var isSaveButtonDisabled: Bool { isSavingVideo }

  // MARK: - Private Helpers
  private var displayText: TapeDisplayText {
    tape.displayText(stations: stationLists.flatMap(\.allPlayolaStations))
  }

  /// An alert can't show while a sheet covers this page, so a toast stands in for it.
  private func showSaveFailed() async {
    guard mainContainerNavigationCoordinator.presentedSheet == nil else {
      await toast.show(PlayolaToast(message: "Couldn't save this tape", buttonTitle: "OK"))
      return
    }
    presentedAlert = .tapeSaveFailed
  }

  private func removeDownloadedVideo(_ fileURL: URL) async {
    do {
      try tapeVideoDownloader.remove(fileURL)
    } catch let error as CocoaError where error.code == .fileNoSuchFile {
      return
    } catch {
      await errorReporting.reportUnlessExpected(error, tags: ["endpoint": "tapeVideoCleanup"])
    }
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
  static var tapeSaveFailed: PlayolaAlert {
    PlayolaAlert(
      title: "Couldn't save this tape",
      message: "Check your connection and try again.",
      dismissButton: .cancel(Text("OK")))
  }

  static var photosAccessDenied: PlayolaAlert {
    PlayolaAlert(
      title: "Allow access to Photos",
      message: "To save tapes, let Playola add to your photos in Settings.",
      primaryButtonText: "Cancel",
      primaryAction: {},
      secondaryButtonText: "Open Settings",
      secondaryAction: {
        guard let settingsUrl = URL(string: UIApplication.openSettingsURLString) else { return }
        await UIApplication.shared.open(settingsUrl)
      })
  }
}

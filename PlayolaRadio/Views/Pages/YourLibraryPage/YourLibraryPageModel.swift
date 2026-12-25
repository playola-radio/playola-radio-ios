//
//  YourLibraryPageModel.swift
//  PlayolaRadio
//

import Dependencies
import Foundation
import IdentifiedCollections
import Observation
import PlayolaPlayer
import Sharing
import SwiftUI

@MainActor
@Observable
class YourLibraryPageModel: ViewModel {

  // MARK: - Dependencies

  @ObservationIgnored @Dependency(\.stationPlayer) var stationPlayer
  @ObservationIgnored @Dependency(\.analytics) var analytics
  @ObservationIgnored @Dependency(\.likesManager) var likesManager: LikesManager
  @ObservationIgnored @Dependency(\.api) private var api
  @ObservationIgnored @Dependency(\.errorReporting) private var errorReporting

  @ObservationIgnored @Shared(.mainContainerNavigationCoordinator)
  var mainContainerNavigationCoordinator

  // MARK: - Shared State

  @ObservationIgnored @Shared(.auth) private var auth
  @ObservationIgnored @Shared(.showSecretStations) var showSecretStations: Bool

  // MARK: - Sub-Models

  let presetsModel: PresetsModel
  let listeningHistoryModel: ListeningHistoryPageModel

  // MARK: - Properties

  var presentedSongActionSheet: SongActionSheet?
  private(set) var tapes: IdentifiedArrayOf<Tape> = []
  private var tapesUserID: String?

  // MARK: - Initialization

  init(
    presetsModel: PresetsModel = PresetsModel(),
    listeningHistoryModel: ListeningHistoryPageModel = ListeningHistoryPageModel()
  ) {
    self.presetsModel = presetsModel
    self.listeningHistoryModel = listeningHistoryModel
    super.init()
  }

  // MARK: - View Helpers

  var navigationTitle: String { "Your Library" }
  var likedSongsSectionTitle: String { "Liked Songs" }
  var songMenuButtonAccessibilityLabel: String { "More" }
  var listeningHistoryTitle: String { "Listening History" }
  var listeningHistorySubtitle: String { "Songs and channels you’ve heard" }

  var isTapesEntryVisible: Bool { !tapes.isEmpty && tapesUserID == auth.currentUser?.id }
  var tapesEntryTitle: String { "Your Tapes" }
  var tapesEntrySubtitle: String {
    "Artists answering you on air · \(tapes.count) \(tapes.count == 1 ? "tape" : "tapes")"
  }
  var tapesEntryPosterUrl: URL? { tapes.first?.posterUrl }

  /// All liked songs, newest first (flat — no date grouping).
  var likedSongs: [(AudioBlock, Date)] {
    likesManager.allLikedAudioBlocksWithTimestamps.sorted { $0.1 > $1.1 }
  }

  func formatTimestamp(for date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "MMMM d, yyyy 'at' h:mm a"
    return formatter.string(from: date)
  }

  // MARK: - User Actions

  func viewAppeared() async {
    async let presets: Void = presetsModel.loadPresetsIfNeeded()
    await loadTapes()
    await presets
  }

  func yourTapesTapped() {
    let isTapesPageOpen = mainContainerNavigationCoordinator.yourLibraryPath.contains {
      if case .yourTapesPage = $0 { return true }
      return false
    }
    guard !isTapesPageOpen else { return }
    mainContainerNavigationCoordinator.push(.yourTapesPage(YourTapesPageModel(tapes: tapes)))
  }

  func listeningHistoryTapped() {
    guard
      !mainContainerNavigationCoordinator.yourLibraryPath.contains(
        .listeningHistoryPage(listeningHistoryModel))
    else { return }
    listeningHistoryModel.detailWillOpen()
    mainContainerNavigationCoordinator.push(.listeningHistoryPage(listeningHistoryModel))
  }

  func presetTileTapped(_ display: PresetDisplayItem) async {
    guard !presetsModel.isEditingPresets else { return }

    let item = display.stationItem
    let station = item.anyStation

    guard item.isPlayable(unlocked: showSecretStations) else { return }

    let position = presetsModel.displayPresets.firstIndex(where: { $0.id == display.id }) ?? 0
    await analytics.track(
      .presetTileTapped(
        station: StationInfo(from: station),
        position: position
      ))
    await stationPlayer.play(station: station)
  }

  func songMenuTapped(for audioBlock: AudioBlock, likedDate: Date) {
    presentedSongActionSheet = SongActionSheet(audioBlock: audioBlock, likedDate: likedDate)
  }

  func removeSong(_ audioBlock: AudioBlock) {
    likesManager.unlike(audioBlock)
  }

  // MARK: - Private Helpers

  private func loadTapes() async {
    if auth.currentUser?.id != tapesUserID {
      tapes = []
      tapesUserID = auth.currentUser?.id
    }
    guard let jwt = auth.jwt else { return }

    do {
      let response = try await api.getTapes(jwt)
      guard auth.jwt == jwt else { return }
      tapes = IdentifiedArray(
        response.filter(\.isWatchable).sorted { $0.recordedAt > $1.recordedAt },
        uniquingIDsWith: { first, _ in first })
    } catch {
      await errorReporting.reportUnlessExpected(error, tags: ["endpoint": "getTapes"])
    }
  }
}

struct SongActionSheet: Identifiable {
  let id = UUID()
  let audioBlock: AudioBlock
  let likedDate: Date
}

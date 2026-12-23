//
//  MusicLibraryPageModel.swift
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
class MusicLibraryPageModel: ViewModel {

  // MARK: - Dependencies

  @ObservationIgnored @Dependency(\.api) var api
  @ObservationIgnored @Dependency(\.analytics) var analytics

  // MARK: - Shared State

  @ObservationIgnored @Shared(.auth) var auth
  @ObservationIgnored @Shared(.mainContainerNavigationCoordinator) var navigationCoordinator

  // MARK: - Initialization

  init(stationId: String) {
    self.stationId = stationId
    super.init()
  }

  // MARK: - Properties

  let stationId: String
  var categories: IdentifiedArrayOf<StationCategory> = []
  var isLoading = false
  var presentedAlert: PlayolaAlert?

  var navigationTitle: String { "Music" }
  var emptyStateMessage: String { "No songs yet." }

  var showsEmptyState: Bool { !isLoading && categories.isEmpty }
  var emptyStateOpacity: Double { showsEmptyState ? 1 : 0 }

  var loadingOpacity: Double { isLoading ? 1 : 0 }

  // MARK: - View Helpers

  var rows: IdentifiedArrayOf<MusicLibraryRow> {
    guard !categories.isEmpty else { return [] }
    let allSongsRow = MusicLibraryRow(
      id: Self.allSongsRowID,
      title: "All Songs",
      songCount: allSongs.count,
      isAllSongs: true)
    let categoryRows = categories.map { category in
      MusicLibraryRow(
        id: category.id,
        title: category.name,
        // Match the detail page, which dedups blocks by id; a category with a repeated id would
        // otherwise show a count higher than the number of rows the detail page renders.
        songCount: Set(category.audioBlocks.map(\.id)).count,
        isAllSongs: false)
    }
    return IdentifiedArray(
      [allSongsRow] + categoryRows, uniquingIDsWith: { first, _ in first })
  }

  func songCountLabel(for row: MusicLibraryRow) -> String {
    row.songCount == 1 ? "1 song" : "\(row.songCount) songs"
  }

  func titleColor(for row: MusicLibraryRow) -> Color {
    row.isAllSongs ? .playolaRed : .white
  }

  // MARK: - User Actions

  func viewAppeared() async {
    await analytics.track(.viewedScreen(screen: .musicLibrary, stationId: stationId))
    await loadCategories()
  }

  func rowTapped(_ row: MusicLibraryRow) {
    let songs = row.isAllSongs ? allSongs : (categories[id: row.id]?.audioBlocks ?? [])
    navigationCoordinator.push(
      .musicCategoryDetailPage(
        MusicCategoryDetailPageModel(stationId: stationId, title: row.title, songs: songs)))
  }

  // MARK: - Private Helpers

  private static let allSongsRowID = "all-songs"

  private var allSongs: [AudioBlock] {
    var seen = Set<String>()
    var result: [AudioBlock] = []
    for category in categories {
      for block in category.audioBlocks where seen.insert(block.id).inserted {
        result.append(block)
      }
    }
    return result
  }

  private func loadCategories() async {
    guard categories.isEmpty, !isLoading, let token = auth.jwt else { return }
    isLoading = true
    defer { isLoading = false }
    do {
      let all = try await api.getStationCategories(token, stationId)
      categories = IdentifiedArray(
        uniqueElements:
          all
          .filter { $0.isSong }
          .filter { !$0.audioBlocks.isEmpty }
          .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
      )
    } catch {
      guard !isCancellation(error) else { return }
      presentedAlert = .errorLoadingSongs(error.localizedDescription)
    }
  }

  /// A cancelled `.task` auto-cancels the in-flight request (Alamofire surfaces
  /// `AFError.explicitlyCancelled`, so `Task.isCancelled` is already set). Treat that as a
  /// non-event: don't alert for a navigation away.
  private func isCancellation(_ error: any Error) -> Bool {
    Task.isCancelled || error is CancellationError
  }
}

struct MusicLibraryRow: Identifiable, Equatable {
  let id: String
  let title: String
  let songCount: Int
  let isAllSongs: Bool
}

extension PlayolaAlert {
  static func errorLoadingSongs(_ message: String) -> PlayolaAlert {
    PlayolaAlert(
      title: "Error",
      message: message,
      dismissButton: .cancel(Text("OK"))
    )
  }
}

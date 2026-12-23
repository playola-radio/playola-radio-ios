//
//  BreakersLibraryPageModel.swift
//  PlayolaRadio
//

import Dependencies
import Foundation
import IdentifiedCollections
import Sharing
import SwiftUI

@MainActor
@Observable
class BreakersLibraryPageModel: ViewModel {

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

  var navigationTitle: String { "Breakers" }
  var emptyStateMessage: String { "No breakers yet." }

  var showsEmptyState: Bool { !isLoading && categories.isEmpty }
  var emptyStateOpacity: Double { showsEmptyState ? 1 : 0 }

  // MARK: - User Actions

  func viewAppeared() async {
    await analytics.track(.viewedScreen(screen: .breakersLibrary, stationId: stationId))
    await loadCategories()
  }

  func categoryRowTapped(_ category: StationCategory) {
    navigationCoordinator.push(
      .breakerCategoryDetailPage(
        BreakerCategoryDetailPageModel(stationId: stationId, category: category)))
  }

  // MARK: - View Helpers

  func blockCountLabel(for category: StationCategory) -> String {
    let count = category.audioBlocks.count
    return count == 1 ? "1 clip" : "\(count) clips"
  }

  // MARK: - Private Helpers

  private func loadCategories() async {
    guard categories.isEmpty, !isLoading, let token = auth.jwt else { return }
    isLoading = true
    defer { isLoading = false }
    do {
      let all = try await api.getStationCategories(token, stationId)
      categories = IdentifiedArray(
        uniqueElements:
          all
          .filter { !$0.isSong }
          .filter { !$0.audioBlocks.isEmpty }
          .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
      )
    } catch {
      guard !isCancellation(error) else { return }
      presentedAlert = .errorLoadingBreakers(error.localizedDescription)
    }
  }

  /// A cancelled `.task` auto-cancels the in-flight request (Alamofire surfaces
  /// `AFError.explicitlyCancelled`, so `Task.isCancelled` is already set). Treat that as a
  /// non-event: don't alert for a navigation away.
  private func isCancellation(_ error: any Error) -> Bool {
    Task.isCancelled || error is CancellationError
  }
}

extension PlayolaAlert {
  static func errorLoadingBreakers(_ message: String) -> PlayolaAlert {
    PlayolaAlert(
      title: "Error",
      message: message,
      dismissButton: .cancel(Text("OK"))
    )
  }
}

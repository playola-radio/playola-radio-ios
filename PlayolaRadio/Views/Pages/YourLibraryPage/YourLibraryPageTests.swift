//
//  YourLibraryPageTests.swift
//  PlayolaRadio
//

import ConcurrencyExtras
import CustomDump
import Dependencies
import Foundation
import IdentifiedCollections
import PlayolaPlayer
import Sharing
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
@MainActor
struct YourLibraryPageTests {
  @Test
  func listeningHistoryEntryPushesTheLibraryOwnedDetailModel() {
    @Shared(.activeTab) var activeTab: MainContainerModel.ActiveTab = .yourLibrary
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let model = withDependencies {
      $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    } operation: {
      YourLibraryPageModel()
    }

    model.listeningHistoryTapped()
    model.listeningHistoryTapped()

    expectNoDifference(coordinator.yourLibraryPath.count, 1)

    if case .listeningHistoryPage(let pushedModel) = coordinator.yourLibraryPath.last {
      #expect(pushedModel === model.listeningHistoryModel)
    } else {
      Issue.record("Listening History was not pushed on the Library stack")
    }
  }

  @Test
  func testNavigationTitleIsYourLibrary() {
    let model = YourLibraryPageModel()
    #expect(model.navigationTitle == "Your Library")
  }

  @Test
  func testPresetTileTappedPlaysStation() async {
    @Shared(.showSecretStations) var showSecretStations = false
    let item = presetItem("s1")
    @Shared(.stationLists) var sharedLists = presetStationLists("s1")

    let display = PresetDisplayItem(id: "p1", stationItem: item, isPending: false)

    let stationPlayerMock: StationPlayerMock = .mockStoppedPlayer()
    let captured = LockIsolated<[AnalyticsEvent]>([])

    let model = withDependencies {
      $0.stationPlayer = stationPlayerMock
      $0.analytics.track = { event in captured.withValue { $0.append(event) } }
    } operation: {
      YourLibraryPageModel()
    }

    await model.presetTileTapped(display)

    #expect(stationPlayerMock.callsToPlay.first?.id == "s1")
    let tracked = captured.value.contains {
      if case .presetTileTapped = $0 { return true }
      return false
    }
    #expect(tracked)
  }

  @Test
  func testPresetTileTappedIgnoresSecretWhenLocked() async {
    @Shared(.showSecretStations) var showSecretStations = false
    let item = APIStationItem(
      sortOrder: 0, visibility: .hidden,
      station: Station.mockWith(id: "secret"), urlStation: nil)
    let display = PresetDisplayItem(id: "p1", stationItem: item, isPending: false)

    let stationPlayerMock: StationPlayerMock = .mockStoppedPlayer()
    let model = withDependencies {
      $0.stationPlayer = stationPlayerMock
      $0.analytics.track = { _ in }
    } operation: {
      YourLibraryPageModel()
    }

    await model.presetTileTapped(display)
    #expect(stationPlayerMock.callsToPlay.isEmpty)
  }

  @Test
  func testPresetTileTappedPlaysSecretWhenUnlocked() async {
    @Shared(.showSecretStations) var showSecretStations = true
    let item = APIStationItem(
      sortOrder: 0, visibility: .hidden,
      station: Station.mockWith(id: "secret"), urlStation: nil)
    let display = PresetDisplayItem(id: "p1", stationItem: item, isPending: false)

    let stationPlayerMock: StationPlayerMock = .mockStoppedPlayer()
    let model = withDependencies {
      $0.stationPlayer = stationPlayerMock
      $0.analytics.track = { _ in }
    } operation: {
      YourLibraryPageModel()
    }

    await model.presetTileTapped(display)
    expectNoDifference(stationPlayerMock.callsToPlay.map(\.id), ["secret"])
  }

  @Test
  func testPresetTileTappedNoOpInEditMode() async {
    @Shared(.showSecretStations) var showSecretStations = false
    let item = presetItem("s1")
    @Shared(.stationLists) var sharedLists = presetStationLists("s1")

    let display = PresetDisplayItem(id: "p1", stationItem: item, isPending: false)

    let stationPlayerMock: StationPlayerMock = .mockStoppedPlayer()

    let model = withDependencies {
      $0.stationPlayer = stationPlayerMock
      $0.analytics.track = { _ in }
    } operation: {
      YourLibraryPageModel()
    }
    model.presetsModel.presetListState = .editing

    await model.presetTileTapped(display)

    #expect(stationPlayerMock.callsToPlay.isEmpty)
  }

  // MARK: - Liked Songs

  @Test
  func testLikedSongsReflectsLikedTracks() {
    @Shared(.userLikes) var userLikes: [String: UserSongLike] = [:]
    @Shared(.pendingLikeOperations) var pendingOperations: [LikeOperation] = []

    let audioBlock1 = AudioBlock.mock
    let audioBlock2 = AudioBlock.mockWith(id: "different-id")

    withDependencies {
      $0.date.now = Date()
      let likesManager = LikesManager()
      likesManager.like(audioBlock1)
      likesManager.like(audioBlock2)
      $0.likesManager = likesManager
    } operation: {
      let model = YourLibraryPageModel()

      #expect(model.likedSongs.count == 2)
    }
  }

  @Test
  func testSongMenuButtonAccessibilityLabel() {
    #expect(YourLibraryPageModel().songMenuButtonAccessibilityLabel == "More")
  }

  @Test
  func testSongMenuTappedPresentsActionSheet() {
    @Shared(.userLikes) var userLikes: [String: UserSongLike] = [:]
    @Shared(.pendingLikeOperations) var pendingOperations: [LikeOperation] = []

    let audioBlock = AudioBlock.mock

    withDependencies {
      $0.likesManager = LikesManager()
    } operation: {
      let model = YourLibraryPageModel()

      #expect(model.presentedSongActionSheet == nil)

      model.songMenuTapped(for: audioBlock, likedDate: Date())

      #expect(model.presentedSongActionSheet?.audioBlock.id == audioBlock.id)
    }
  }

  @Test
  func testRemoveSongUnlikesTrack() {
    @Shared(.userLikes) var userLikes: [String: UserSongLike] = [:]
    @Shared(.pendingLikeOperations) var pendingOperations: [LikeOperation] = []

    let audioBlock = AudioBlock.mock

    withDependencies {
      $0.date.now = Date()
      let likesManager = LikesManager()
      likesManager.like(audioBlock)
      $0.likesManager = likesManager
    } operation: {
      let model = YourLibraryPageModel()

      #expect(model.likedSongs.count == 1)

      model.removeSong(audioBlock)

      #expect(model.likedSongs.isEmpty)
    }
  }

  // MARK: - Your Tapes

  @Test
  func testViewAppearedKeepsOnlyWatchableTapesNewestFirst() async {
    @Shared(.auth) var auth = tapesAccount("a")
    let older = tape("older", daysAgo: 3)
    let newer = tape("newer", daysAgo: 1)
    let others: [Tape] = [
      .mockWith(id: "pending", status: .pending),
      .mockWith(id: "processing", status: .processing),
      .mockWith(id: "failed", status: .failed),
      .mockWith(id: "unknown", status: .unknown),
      .mockWith(id: "no-video", videoUrl: nil),
    ]
    let model = tapesModel { _ in [older] + others + [newer] }

    await model.viewAppeared()

    expectNoDifference(model.tapes, [newer, older])
    #expect(model.isTapesEntryVisible)
    #expect(model.tapesEntryPosterUrl == newer.posterUrl)
  }

  @Test
  func testATapeReturnedTwiceIsListedOnce() async {
    @Shared(.auth) var auth = tapesAccount("a")
    let model = tapesModel { _ in [.mockWith(), .mockWith()] }

    await model.viewAppeared()

    expectNoDifference(model.tapes, [.mockWith()])
  }

  @Test
  func testTapesEntryIsHiddenWithoutACompletedTape() async {
    @Shared(.auth) var auth = tapesAccount("a")
    let model = tapesModel { _ in [.mockWith(status: .processing), .mockWith(status: .failed)] }

    await model.viewAppeared()

    #expect(!model.isTapesEntryVisible)
  }

  @Test(arguments: [(1, "1 tape"), (3, "3 tapes")])
  func testTapesEntrySubtitleCountsTheTapes(count: Int, expected: String) async {
    @Shared(.auth) var auth = tapesAccount("a")
    let model = tapesModel { _ in (0..<count).map { .mockWith(id: "tape-\($0)") } }

    await model.viewAppeared()

    #expect(model.tapesEntryTitle == "Your Tapes")
    #expect(model.tapesEntrySubtitle == "Artists answering you on air · \(expected)")
  }

  @Test
  func testTapesLoadFailureKeepsTheRowHiddenAndIsReportedOnce() async {
    @Shared(.auth) var auth = tapesAccount("a")
    let reports = LockIsolated<[String?]>([])
    let model = tapesModel(reports: reports) { _ in throw TapesLoadError() }

    await model.viewAppeared()

    #expect(!model.isTapesEntryVisible)
    expectNoDifference(reports.value, ["getTapes"])
  }

  @Test
  func testTapesReloadFailureKeepsTheLoadedTapes() async {
    @Shared(.auth) var auth = tapesAccount("a")
    let loads = LockIsolated(0)
    let model = tapesModel { _ in
      let load = loads.withValue {
        $0 += 1
        return $0
      }
      guard load == 1 else { throw TapesLoadError() }
      return [.mockWith()]
    }

    await model.viewAppeared()
    await model.viewAppeared()

    #expect(loads.value == 2)
    expectNoDifference(model.tapes, [.mockWith()])
    #expect(model.isTapesEntryVisible)
  }

  @Test
  func testTapesNetworkErrorsAndCancellationsAreNotReported() async {
    @Shared(.auth) var auth = tapesAccount("a")
    let reports = LockIsolated<[String?]>([])
    let offline = tapesModel(reports: reports) { _ in throw URLError(.notConnectedToInternet) }
    let cancelled = tapesModel(reports: reports) { _ in throw CancellationError() }

    await offline.viewAppeared()
    await cancelled.viewAppeared()

    expectNoDifference(reports.value, [])
  }

  @Test
  func testTapesAreNotRequestedWhenSignedOut() async {
    let loads = LockIsolated(0)
    let model = tapesModel { _ in
      loads.withValue { $0 += 1 }
      return [.mockWith()]
    }

    await model.viewAppeared()

    #expect(loads.value == 0)
    #expect(!model.isTapesEntryVisible)
  }

  @Test
  func testSwitchingAccountsHidesTheRowAtOnce() async {
    @Shared(.auth) var auth = tapesAccount("a")
    let model = tapesModel { _ in [.mockWith()] }
    await model.viewAppeared()
    #expect(model.isTapesEntryVisible)

    $auth.withLock { $0 = tapesAccount("b") }

    #expect(!model.isTapesEntryVisible)
  }

  @Test
  func testALateResponseForAnotherAccountIsDropped() async {
    @Shared(.auth) var auth = tapesAccount("a")
    let model = tapesModel { [$auth] _ in
      $auth.withLock { $0 = tapesAccount("b") }
      return [.mockWith()]
    }

    await model.viewAppeared()

    expectNoDifference(model.tapes, [])
    #expect(!model.isTapesEntryVisible)
  }

  @Test
  func testYourTapesTappedPushesTheListOnce() async {
    @Shared(.auth) var auth = tapesAccount("a")
    @Shared(.activeTab) var activeTab: MainContainerModel.ActiveTab = .yourLibrary
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let model = tapesModel { _ in [.mockWith()] }
    await model.viewAppeared()

    model.yourTapesTapped()
    model.yourTapesTapped()

    expectNoDifference(coordinator.yourLibraryPath.count, 1)
    if case .yourTapesPage(let pushedModel) = coordinator.yourLibraryPath.last {
      expectNoDifference(pushedModel.rows.map(\.tape), model.tapes.elements)
    } else {
      Issue.record("Your Tapes was not pushed on the Library stack")
    }
  }

  private func tapesModel(
    reports: LockIsolated<[String?]> = LockIsolated([]),
    getTapes: @escaping @Sendable (String) async throws -> [Tape]
  ) -> YourLibraryPageModel {
    withDependencies {
      $0.api.getPresets = { _ in [] }
      $0.api.getTapes = getTapes
      $0.errorReporting.reportError = { _, tags in
        reports.withValue { $0.append(tags["endpoint"]) }
      }
    } operation: {
      YourLibraryPageModel()
    }
  }
}

private struct TapesLoadError: Error {}

private func tapesAccount(_ id: String) -> Auth {
  Auth(
    loggedInUser: LoggedInUser(
      id: id, firstName: "Test", lastName: id, email: "\(id)@example.com", role: "user"))
}

private func tape(_ id: String, daysAgo: Double) -> Tape {
  .mockWith(id: id, recordedAt: Date(timeIntervalSince1970: 1_797_098_400 - daysAgo * 86_400))
}

private func presetItem(_ stationId: String, sortOrder: Int = 0) -> APIStationItem {
  APIStationItem(
    sortOrder: sortOrder, visibility: .visible,
    station: Station.mockWith(id: stationId), urlStation: nil)
}

private func presetStationLists(_ stationIds: String...) -> IdentifiedArrayOf<StationList> {
  IdentifiedArrayOf(uniqueElements: [
    makePresetTestList(with: stationIds.enumerated().map { presetItem($1, sortOrder: $0) })
  ])
}

private func makePresetTestList(with items: [APIStationItem], date: Date = Date()) -> StationList {
  StationList(
    id: "preset-test-list", name: "Test List", slug: "preset-test-list",
    hidden: false, sortOrder: 0, createdAt: date, updatedAt: date, items: items)
}

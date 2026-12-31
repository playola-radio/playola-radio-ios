//
//  MainContainerTests.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 6/12/25.
//

// swiftlint:disable force_try
// swiftlint:disable file_length

import ConcurrencyExtras
import CustomDump
import Dependencies
import Foundation
import IdentifiedCollections
import PlayolaPlayer
import Sharing
import Testing

@testable import PlayolaRadio

// Helper function to create valid JWT tokens for testing.
// Module-internal (not file-private) so HomePageTests can reuse it.
func createTestJWT(
  id: String = "test-user-123",
  firstName: String = "Test",
  lastName: String? = "User",
  email: String = "test@example.com",
  profileImageUrl: String? = nil,
  role: String = "user"
) -> String {
  let header = ["alg": "HS256", "typ": "JWT"]
  var payload: [String: Any] = [
    "id": id,
    "firstName": firstName,
    "email": email,
    "role": role,
  ]
  if let lastName = lastName {
    payload["lastName"] = lastName
  }
  if let profileImageUrl = profileImageUrl {
    payload["profileImageUrl"] = profileImageUrl
  }

  let headerData = try! JSONSerialization.data(withJSONObject: header)
  let payloadData = try! JSONSerialization.data(withJSONObject: payload)

  let headerString = headerData.base64EncodedString()
    .replacingOccurrences(of: "+", with: "-")
    .replacingOccurrences(of: "/", with: "_")
    .replacingOccurrences(of: "=", with: "")

  let payloadString = payloadData.base64EncodedString()
    .replacingOccurrences(of: "+", with: "-")
    .replacingOccurrences(of: "/", with: "_")
    .replacingOccurrences(of: "=", with: "")

  return "\(headerString).\(payloadString).fake_signature"
}

@Suite(.freshSharedState)
@MainActor
struct MainContainerTests {
  @Test
  func enteringLibraryRefreshesListeningHistory() async {
    @Shared(.auth) var auth = Auth(jwtToken: createTestJWT())
    @Shared(.activeTab) var activeTab = MainContainerModel.ActiveTab.home
    let calls = LockIsolated(0)
    let model = withDependencies {
      $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
      $0.api.getListeningHistory = { _, _ in
        calls.withValue { $0 += 1 }
        return ListeningHistoryResponse(
          spins: [],
          pagination: .init(hasMore: false)
        )
      }
    } operation: {
      MainContainerModel()
    }

    await model.activeTabChanged()
    expectNoDifference(calls.value, 0)
    $activeTab.withLock { $0 = .yourLibrary }
    await model.activeTabChanged()
    expectNoDifference(calls.value, 1)

    model.mainContainerNavigationCoordinator.yourLibraryPath = [
      .listeningHistoryPage(model.yourLibraryPageModel.listeningHistoryModel)
    ]
    await model.activeTabChanged()
    expectNoDifference(calls.value, 1)
  }

  // MARK: - ViewAppeared Tests

  @Test
  func testViewAppearedRegistersForRemoteNotifications() async {
    @Shared(.stationListsLoaded) var stationListsLoaded = false
    let registerForRemoteNotificationsCalled = LockIsolated(false)

    let mainContainerModel = withDependencies {
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {
        registerForRemoteNotificationsCalled.setValue(true)
      }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.viewAppeared()
    #expect(registerForRemoteNotificationsCalled.value)
  }

  @Test
  func testViewAppearedCorrectlyRetrievesStationListsWhenApiIsSuccessful() async {
    @Shared(.stationListsLoaded) var stationListsLoaded = false
    @Shared(.stationLists) var stationLists: IdentifiedArrayOf<StationList> = []
    let getStationsCallCount = LockIsolated(0)

    let mainContainerModel = withDependencies {
      $0.api.getStations = {
        getStationsCallCount.withValue { $0 += 1 }
        return StationList.mocks
      }
      $0.pushNotifications.registerForRemoteNotifications = {}
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.viewAppeared()
    #expect(getStationsCallCount.value == 1)
    #expect(stationLists == StationList.mocks)
    #expect(stationListsLoaded)
  }

  @Test
  func testViewAppearedRefreshesSiriShortcutSuggestions() async {
    @Shared(.stationListsLoaded) var stationListsLoaded = false
    let didRefresh = LockIsolated(false)
    let mainContainerModel = withDependencies {
      $0.api.getStations = { StationList.mocks }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.siriShortcuts.refreshSuggestions = { didRefresh.setValue(true) }
    } operation: {
      MainContainerModel()
    }
    await mainContainerModel.viewAppeared()
    #expect(didRefresh.value == true)
  }

  @Test
  func testViewAppearedDisplaysAnErrorAlertOnApiError() async {
    @Shared(.stationListsLoaded) var stationListsLoaded = false
    @Shared(.stationLists) var stationLists: IdentifiedArrayOf<StationList> = []
    struct TestError: Error {
      var localizedDescription: String { "Test error message" }
    }

    let capturedEvents = LockIsolated<[AnalyticsEvent]>([])

    let mainContainerModel = withDependencies {
      $0.api.getStations = {
        throw TestError()
      }
      $0.analytics.track = { @Sendable event in
        capturedEvents.withValue { $0.append(event) }
      }
      $0.pushNotifications.registerForRemoteNotifications = {}
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.viewAppeared()
    #expect(mainContainerModel.presentedAlert == .errorLoadingStations)
    #expect(!stationListsLoaded)

    let events = capturedEvents.value
    #expect(events.count == 1)
    if case .apiError(let endpoint, let method, let failure) = events.first {
      #expect(endpoint == "getStations")
      #expect(method == .get)
      #expect(
        failure.message.contains("TestError"),
        "Expected error to contain 'TestError', got: \(failure.message)")
    } else {
      Issue.record("Expected apiError event, got: \(String(describing: events.first))")
    }
  }

  @Test
  func testViewAppearedExitsEarlyWhenStationListsAlreadyLoaded() async {
    @Shared(.stationListsLoaded) var stationListsLoaded = true
    let getStationsCallCount = LockIsolated(0)

    let mainContainerModel = withDependencies {
      $0.api.getStations = {
        getStationsCallCount.withValue { $0 += 1 }
        return StationList.mocks
      }
      $0.pushNotifications.registerForRemoteNotifications = {}
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.viewAppeared()
    #expect(getStationsCallCount.value == 0)
  }

  @Test
  func testViewAppearedLoadsAiringsWhenLoggedIn() async {
    let testJWT = createTestJWT()
    @Shared(.auth) var auth = Auth(jwtToken: testJWT)
    @Shared(.stationListsLoaded) var stationListsLoaded = false
    @Shared(.airings) var airings: IdentifiedArrayOf<Airing> = []

    let getAiringsCallCount = LockIsolated(0)
    let mockAirings = [
      Airing.mockWith(id: "airing1"),
      Airing.mockWith(id: "airing2"),
    ]

    let mainContainerModel = withDependencies {
      $0.api.stubMainContainerRefreshes()
      $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
      $0.api.getStations = { StationList.mocks }
      $0.api.getAirings = { _, _ in
        getAiringsCallCount.withValue { $0 += 1 }
        return mockAirings
      }
      $0.pushNotifications.registerForRemoteNotifications = {}
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.viewAppeared()

    #expect(getAiringsCallCount.value == 1)
    #expect(airings.count == 2)
  }

  // MARK: - Small Player Properties Tests

  @Test
  func testSmallPlayerPropertiesShouldShowSmallPlayerWhenPlaying() async {
    let stationPlayerMock = StationPlayerMock.mockPlayingPlayer()

    let mainContainerModel = withDependencies {
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.stationPlayer = stationPlayerMock
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.viewAppeared()
    #expect(mainContainerModel.shouldShowSmallPlayer)
  }

  @Test
  func testSmallPlayerPropertiesShouldShowSmallPlayerWhenLoading() async {
    let stationPlayerMock = StationPlayerMock()
    stationPlayerMock.state = StationPlayer.State(playbackStatus: .loading(.mock))

    let mainContainerModel = withDependencies {
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.stationPlayer = stationPlayerMock
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.viewAppeared()
    #expect(mainContainerModel.shouldShowSmallPlayer)
  }

  @Test
  func testSmallPlayerPropertiesShouldShowSmallPlayerWhenStopped() async {
    let stationPlayerMock = StationPlayerMock.mockStoppedPlayer()

    let mainContainerModel = withDependencies {
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.stationPlayer = stationPlayerMock
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.viewAppeared()
    #expect(!mainContainerModel.shouldShowSmallPlayer)
  }

  @Test
  func testSmallPlayerPropertiesShouldShowSmallPlayerWhenError() async {
    let stationPlayerMock = StationPlayerMock()
    stationPlayerMock.state = StationPlayer.State(playbackStatus: .error)

    let mainContainerModel = withDependencies {
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.stationPlayer = stationPlayerMock
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.viewAppeared()
    #expect(!mainContainerModel.shouldShowSmallPlayer)
  }

  @Test
  func testSmallPlayerPropertiesShouldShowSmallPlayerWhenStartingNewStation() async {
    let stationPlayerMock = StationPlayerMock()
    stationPlayerMock.state = StationPlayer.State(playbackStatus: .startingNewStation(.mock))

    let mainContainerModel = withDependencies {
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.stationPlayer = stationPlayerMock
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.viewAppeared()
    #expect(mainContainerModel.shouldShowSmallPlayer)
  }

  // MARK: - Small Player Actions Tests

  @Test
  func testSmallPlayerActionsOnSmallPlayerTapped() {
    let stationPlayerMock = StationPlayerMock.mockPlayingPlayer()
    let mainContainerModel = withDependencies {
      $0.stationPlayer = stationPlayerMock
    } operation: {
      MainContainerModel()
    }

    mainContainerModel.onSmallPlayerTapped()

    #expect(mainContainerModel.mainContainerNavigationCoordinator.presentedSheet != nil)
    if case .player = mainContainerModel.mainContainerNavigationCoordinator.presentedSheet {
      // Test passes
    } else {
      Issue.record("Expected player sheet to be presented")
    }
  }

  // MARK: - Process New Station State Tests

  @Test
  func testProcessNewStationStatePresentsPlayerSheetWhenStartingNewStation() {
    let stationPlayerMock = StationPlayerMock()
    let mainContainerModel = withDependencies {
      $0.stationPlayer = stationPlayerMock
    } operation: {
      MainContainerModel()
    }

    let newState = StationPlayer.State(playbackStatus: .startingNewStation(.mock))
    mainContainerModel.processNewStationState(newState)

    #expect(mainContainerModel.mainContainerNavigationCoordinator.presentedSheet != nil)
    if case .player = mainContainerModel.mainContainerNavigationCoordinator.presentedSheet {
      // Test passes
    } else {
      Issue.record("Expected player sheet to be presented")
    }
  }

  @Test
  func testProcessNewStationStateDoesNotPresentSheetForOtherStates() {
    @Shared(.mainContainerNavigationCoordinator)
    var coordinator = MainContainerNavigationCoordinator()

    let stationPlayerMock = StationPlayerMock()
    let mainContainerModel = withDependencies {
      $0.stationPlayer = stationPlayerMock
    } operation: {
      MainContainerModel()
    }

    let playingState = StationPlayer.State(playbackStatus: .playing(.mock))
    mainContainerModel.processNewStationState(playingState)
    #expect(mainContainerModel.mainContainerNavigationCoordinator.presentedSheet == nil)

    let stoppedState = StationPlayer.State(playbackStatus: .stopped)
    mainContainerModel.processNewStationState(stoppedState)
    #expect(mainContainerModel.mainContainerNavigationCoordinator.presentedSheet == nil)

    let loadingState = StationPlayer.State(playbackStatus: .loading(.mock))
    mainContainerModel.processNewStationState(loadingState)
    #expect(mainContainerModel.mainContainerNavigationCoordinator.presentedSheet == nil)

    let errorState = StationPlayer.State(playbackStatus: .error)
    mainContainerModel.processNewStationState(errorState)
    #expect(mainContainerModel.mainContainerNavigationCoordinator.presentedSheet == nil)
  }

  @Test
  func testProcessNewStationStateKeepsAnOpenClaimSheetWhenStartingNewStation() {
    @Shared(.mainContainerNavigationCoordinator)
    var coordinator = MainContainerNavigationCoordinator()
    let mainContainerModel = withDependencies {
      $0.stationPlayer = StationPlayerMock()
    } operation: {
      MainContainerModel()
    }
    let claim = makeRewardClaimSheet()
    coordinator.presentedSheet = .claim(claim)

    mainContainerModel.processNewStationState(
      StationPlayer.State(playbackStatus: .startingNewStation(.mock)))

    guard case .claim(let current) = coordinator.presentedSheet else {
      Issue.record("Expected the claim sheet to stay open")
      return
    }
    #expect(current === claim)
    #expect(mainContainerModel.shouldShowSmallPlayer)
  }

  @Test
  func testProcessNewStationStateStillReplacesOtherSheetsWhenStartingNewStation() {
    @Shared(.mainContainerNavigationCoordinator)
    var coordinator = MainContainerNavigationCoordinator()
    let mainContainerModel = withDependencies {
      $0.stationPlayer = StationPlayerMock()
    } operation: {
      MainContainerModel()
    }
    coordinator.presentedSheet = .share(ShareSheetModel(items: ["x"]))

    mainContainerModel.processNewStationState(
      StationPlayer.State(playbackStatus: .startingNewStation(.mock)))

    if case .player = coordinator.presentedSheet {
      // Test passes
    } else {
      Issue.record("Expected player sheet to replace the share sheet")
    }
  }

  @Test
  func testShareSheetModelsWithDifferentLinksAreNotEqual() throws {
    let firstLink = try #require(URL(string: "https://playola.fm/t/one"))
    let secondLink = try #require(URL(string: "https://playola.fm/t/two"))
    let first = ShareSheetModel(items: [], links: [firstLink])

    #expect(first != ShareSheetModel(items: [], links: [secondLink]))
    #expect(first != ShareSheetModel(items: []))
    #expect(first == ShareSheetModel(items: [], links: [firstLink], onCompleted: { _, _ in }))
  }

  // MARK: - Sheet Dismissal Tests

  @Test
  func testSwipeDismissingAClaimSheetGoesToLater() {
    @Shared(.mainContainerNavigationCoordinator)
    var coordinator = MainContainerNavigationCoordinator()
    let closeCount = LockIsolated(0)
    let mainContainerModel = MainContainerModel()
    coordinator.presentedSheet = .claim(
      makeRewardClaimSheet(onClose: { closeCount.withValue { $0 += 1 } }))

    mainContainerModel.presentedSheetChanged(to: nil)

    #expect(closeCount.value == 1)
    #expect(coordinator.presentedSheet == nil)
  }

  @Test
  func testSwipeDismissingAnotherSheetJustClearsIt() {
    @Shared(.mainContainerNavigationCoordinator)
    var coordinator = MainContainerNavigationCoordinator()
    let mainContainerModel = MainContainerModel()
    coordinator.presentedSheet = .share(ShareSheetModel(items: ["x"]))

    mainContainerModel.presentedSheetChanged(to: nil)

    #expect(coordinator.presentedSheet == nil)
  }

  private func makeRewardClaimSheet(onClose: @escaping () -> Void = {}) -> ClaimSheetModel {
    ClaimSheetModel(
      entry: .reward(
        RewardClaim(
          prizeId: "p", prizeSlug: "koozie", prizeTitle: "Koozie", prizeImageUrl: nil,
          requiredHours: 50)),
      onClaimed: {}, onClose: onClose)
  }

  // MARK: - Dismiss Button Tests

  @Test
  func testDismissButtonPlayerPageOnDismissClearsPresentedSheet() {
    let stationPlayerMock = StationPlayerMock.mockPlayingPlayer()
    let mainContainerModel = withDependencies {
      $0.stationPlayer = stationPlayerMock
    } operation: {
      MainContainerModel()
    }

    mainContainerModel.onSmallPlayerTapped()

    #expect(mainContainerModel.mainContainerNavigationCoordinator.presentedSheet != nil)

    guard
      case .player(let playerPageModel) = mainContainerModel.mainContainerNavigationCoordinator
        .presentedSheet
    else {
      Issue.record("Expected player sheet to be presented")
      return
    }

    playerPageModel.onDismiss?()

    #expect(mainContainerModel.mainContainerNavigationCoordinator.presentedSheet == nil)
  }

  // MARK: - Giveaway Tap Alert Tests

  @Test
  func testGiveawayTapAfterContestEndedShowsGiveawayEndedAlertOnPlayer() async {
    let mainContainerModel = withDependencies {
      $0.stationPlayer = StationPlayerMock.mockPlayingPlayer()
    } operation: {
      MainContainerModel()
    }
    mainContainerModel.onSmallPlayerTapped()
    guard
      case .player(let playerPageModel) = mainContainerModel.mainContainerNavigationCoordinator
        .presentedSheet
    else {
      Issue.record("Expected player sheet to be presented")
      return
    }

    await playerPageModel.giveawayOverlayModel.onError?(GiveawayTapError.ended)

    #expect(playerPageModel.presentedAlert == .giveawayEnded)
    #expect(mainContainerModel.presentedAlert == nil)
  }

  // MARK: - Playola Station Player Configuration Tests

  @Test
  func testPlayolaStationPlayerConfiguresPlayolaStationPlayerOnInit() async {
    let testJWT = createTestJWT()
    @Shared(.auth) var auth = Auth(jwtToken: testJWT)

    _ = MainContainerModel()
  }

  @Test
  func testPlayolaStationPlayerUsesAuthenticatedSessionReporting() async {
    let testJWT = createTestJWT()
    @Shared(.auth) var auth = Auth(jwtToken: testJWT)

    _ = MainContainerModel()

    #expect(auth.isLoggedIn)
    #expect(auth.jwt == testJWT)
  }

  // MARK: - Authentication State Lifecycle Tests

  @Test
  func testAuthStateLifecycleMainContainerExistsOnlyWhenAuthenticated() async {
    let testJWT = createTestJWT()
    @Shared(.auth) var auth = Auth(jwtToken: testJWT)

    #expect(auth.isLoggedIn)
    _ = MainContainerModel()

    $auth.withLock { $0 = Auth() }
    #expect(!auth.isLoggedIn)
  }

  @Test
  func testAuthStateLifecycleMultipleLoginSessionsGetFreshConfig() async {
    @Shared(.auth) var auth = Auth()

    let firstJWT = createTestJWT(
      id: "user1", firstName: "First", lastName: "User")
    $auth.withLock { $0 = Auth(jwtToken: firstJWT) }
    _ = MainContainerModel()
    #expect(auth.jwt == firstJWT)

    $auth.withLock { $0 = Auth() }
    let secondJWT = createTestJWT(
      id: "user2", firstName: "Second", lastName: "User")
    $auth.withLock { $0 = Auth(jwtToken: secondJWT) }
    _ = MainContainerModel()
    #expect(auth.jwt == secondJWT)
  }

  // MARK: - Refresh On Foreground Tests

  @Test
  func testRefreshOnForegroundRefreshesStationListsAndAirings() async {
    let testJWT = createTestJWT()
    @Shared(.auth) var auth = Auth(jwtToken: testJWT)
    @Shared(.stationLists) var stationLists: IdentifiedArrayOf<StationList> = []
    @Shared(.airings) var airings: IdentifiedArrayOf<Airing> = []

    let getStationsCallCount = LockIsolated(0)
    let getAiringsCallCount = LockIsolated(0)
    let mockAirings = [
      Airing.mockWith(id: "airing1"),
      Airing.mockWith(id: "airing2"),
    ]

    let mainContainerModel = withDependencies {
      $0.api.stubMainContainerRefreshes()
      $0.api.getStations = {
        getStationsCallCount.withValue { $0 += 1 }
        return StationList.mocks
      }
      $0.api.getAirings = { _, _ in
        getAiringsCallCount.withValue { $0 += 1 }
        return mockAirings
      }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.refreshOnForeground()

    #expect(getStationsCallCount.value == 1)
    #expect(getAiringsCallCount.value == 1)
    #expect(stationLists == StationList.mocks)
    #expect(airings.count == 2)
    #expect(airings[id: "airing1"]?.id == "airing1")
    #expect(airings[id: "airing2"]?.id == "airing2")
  }

  @Test
  func testRefreshOnForegroundRefreshesSiriShortcutSuggestions() async {
    @Shared(.stationListsLoaded) var stationListsLoaded = false
    let didRefresh = LockIsolated(false)
    let mainContainerModel = withDependencies {
      $0.api.getStations = { StationList.mocks }
      $0.siriShortcuts.refreshSuggestions = { didRefresh.setValue(true) }
    } operation: {
      MainContainerModel()
    }
    await mainContainerModel.refreshOnForeground()
    #expect(didRefresh.value == true)
  }

  @Test
  func testRefreshOnForegroundSkipsAiringsWhenNotLoggedIn() async {
    @Shared(.auth) var auth = Auth()
    @Shared(.stationLists) var stationLists: IdentifiedArrayOf<StationList> = []
    @Shared(.airings) var airings: IdentifiedArrayOf<Airing> = []

    let getStationsCallCount = LockIsolated(0)
    let getAiringsCallCount = LockIsolated(0)

    let mainContainerModel = withDependencies {
      $0.api.getStations = {
        getStationsCallCount.withValue { $0 += 1 }
        return StationList.mocks
      }
      $0.api.getAirings = { _, _ in
        getAiringsCallCount.withValue { $0 += 1 }
        return []
      }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.refreshOnForeground()

    #expect(getStationsCallCount.value == 1)
    #expect(getAiringsCallCount.value == 0)
    #expect(stationLists == StationList.mocks)
    #expect(airings.isEmpty)
  }

  @Test
  func testRefreshOnForegroundTracksAnalyticsOnStationsError() async {
    let testJWT = createTestJWT()
    @Shared(.auth) var auth = Auth(jwtToken: testJWT)

    struct TestError: Error {
      var localizedDescription: String { "Test stations error" }
    }

    let capturedEvents = LockIsolated<[AnalyticsEvent]>([])

    let mainContainerModel = withDependencies {
      $0.api.stubMainContainerRefreshes()
      $0.api.getStations = {
        throw TestError()
      }
      $0.analytics.track = { @Sendable event in
        capturedEvents.withValue { $0.append(event) }
      }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.refreshOnForeground()

    let events = capturedEvents.value
    #expect(
      events.contains { event in
        if case .apiError(let endpoint, _, _) = event {
          return endpoint == "getStations"
        }
        return false
      })
  }

  @Test
  func testRefreshOnForegroundRefreshesUnreadSupportCount() async {
    let testJWT = createTestJWT()
    @Shared(.auth) var auth = Auth(jwtToken: testJWT)
    @Shared(.unreadSupportCount) var unreadSupportCount = 0

    let getSupportConversationCallCount = LockIsolated(0)

    let mainContainerModel = withDependencies {
      $0.api.stubMainContainerRefreshes()
      $0.api.getSupportConversation = { _ in
        getSupportConversationCallCount.withValue { $0 += 1 }
        return SupportConversationResponse(
          conversation: Conversation(
            id: "conv-1",
            type: "support",
            contextType: nil,
            contextId: nil,
            status: "open",
            createdAt: Date(),
            updatedAt: Date(),
            participants: nil
          ),
          unreadCount: 3
        )
      }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.refreshOnForeground()

    #expect(getSupportConversationCallCount.value == 1)
    #expect(unreadSupportCount == 3)
  }

  @Test
  func testRefreshOnForegroundTracksAnalyticsOnAiringsError() async {
    let testJWT = createTestJWT()
    @Shared(.auth) var auth = Auth(jwtToken: testJWT)

    struct TestError: Error {
      var localizedDescription: String { "Test airings error" }
    }

    let capturedEvents = LockIsolated<[AnalyticsEvent]>([])

    let mainContainerModel = withDependencies {
      $0.api.stubMainContainerRefreshes()
      $0.api.getAirings = { _, _ in
        throw TestError()
      }
      $0.analytics.track = { @Sendable event in
        capturedEvents.withValue { $0.append(event) }
      }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.refreshOnForeground()

    let events = capturedEvents.value
    #expect(
      events.contains { event in
        if case .apiError(let endpoint, _, _) = event {
          return endpoint == "getAirings"
        }
        return false
      })
  }

  // MARK: - Rating Prompt Tests

  @Test
  func testCheckRatingPromptShowsAlertWhenEligible() {
    @Shared(.appInstallDate) var appInstallDate = Calendar.current.date(
      byAdding: .day, value: -10, to: Date()
    )
    @Shared(.lastRatingPromptVersion) var lastRatingPromptVersion: String?
    @Shared(.listeningTracker) var listeningTracker = ListeningTracker(
      rewardsProfile: RewardsProfile(
        totalTimeListenedMS: 2 * 60 * 60 * 1000,
        totalMSAvailableForRewards: 0,
        accurateAsOfTime: Date()
      )
    )

    withDependencies {
      $0.date = .constant(Date())
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.appRating = .liveValue
    } operation: {
      let mainContainerModel = MainContainerModel()
      mainContainerModel.checkAndShowRatingPromptIfNeeded()

      #expect(mainContainerModel.presentedAlert != nil)
      #expect(mainContainerModel.presentedAlert?.title == "Are you enjoying Playola Radio?")
    }
  }

  @Test
  func testCheckRatingPromptDoesNotShowWhenNotEligible() {
    @Shared(.appInstallDate) var appInstallDate = Calendar.current.date(
      byAdding: .day, value: -3, to: Date()
    )
    @Shared(.listeningTracker) var listeningTracker = ListeningTracker(
      rewardsProfile: RewardsProfile(
        totalTimeListenedMS: 2 * 60 * 60 * 1000,
        totalMSAvailableForRewards: 0,
        accurateAsOfTime: Date()
      )
    )

    withDependencies {
      $0.date = .constant(Date())
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.appRating = .liveValue
    } operation: {
      let mainContainerModel = MainContainerModel()
      mainContainerModel.checkAndShowRatingPromptIfNeeded()

      #expect(mainContainerModel.presentedAlert == nil)
    }
  }

  @Test
  func testCheckRatingPromptOnlyChecksOncePerSession() {
    @Shared(.appInstallDate) var appInstallDate = Calendar.current.date(
      byAdding: .day, value: -10, to: Date()
    )
    @Shared(.lastRatingPromptVersion) var lastRatingPromptVersion: String?
    @Shared(.listeningTracker) var listeningTracker = ListeningTracker(
      rewardsProfile: RewardsProfile(
        totalTimeListenedMS: 2 * 60 * 60 * 1000,
        totalMSAvailableForRewards: 0,
        accurateAsOfTime: Date()
      )
    )

    let shouldShowCallCount = LockIsolated(0)

    let mainContainerModel = withDependencies {
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.appRating.shouldShowRatingPrompt = { _ in
        shouldShowCallCount.withValue { $0 += 1 }
        return true
      }
    } operation: {
      MainContainerModel()
    }

    mainContainerModel.checkAndShowRatingPromptIfNeeded()
    mainContainerModel.checkAndShowRatingPromptIfNeeded()
    mainContainerModel.checkAndShowRatingPromptIfNeeded()

    #expect(shouldShowCallCount.value == 1)
  }

  @Test
  func testCheckRatingPromptDoesNotShowWhenNoListeningTracker() {
    @Shared(.appInstallDate) var appInstallDate = Calendar.current.date(
      byAdding: .day, value: -10, to: Date()
    )
    @Shared(.listeningTracker) var listeningTracker: ListeningTracker?

    let shouldShowCalled = LockIsolated(false)

    let mainContainerModel = withDependencies {
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.appRating.shouldShowRatingPrompt = { _ in
        shouldShowCalled.setValue(true)
        return true
      }
    } operation: {
      MainContainerModel()
    }

    mainContainerModel.checkAndShowRatingPromptIfNeeded()

    #expect(!shouldShowCalled.value)
    #expect(mainContainerModel.presentedAlert == nil)
  }

  @Test
  func testTabChangeChecksRatingPrompt() {
    @Shared(.appInstallDate) var appInstallDate = Calendar.current.date(
      byAdding: .day, value: -10, to: Date()
    )
    @Shared(.activeTab) var activeTab: MainContainerModel.ActiveTab = .home
    @Shared(.listeningTracker) var listeningTracker = ListeningTracker(
      rewardsProfile: RewardsProfile(
        totalTimeListenedMS: 2 * 60 * 60 * 1000,
        totalMSAvailableForRewards: 0,
        accurateAsOfTime: Date()
      )
    )

    let shouldShowCalled = LockIsolated(false)

    let stationPlayerMock = StationPlayerMock()
    let mainContainerModel = withDependencies {
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.appRating.shouldShowRatingPrompt = { _ in
        shouldShowCalled.setValue(true)
        return false
      }
      $0.stationPlayer = stationPlayerMock
    } operation: {
      MainContainerModel()
    }

    $activeTab.withLock { $0 = .stationsList }
    mainContainerModel.checkAndShowRatingPromptIfNeeded()

    #expect(shouldShowCalled.value)
  }

  @Test
  func testRatingPromptEnjoyingTracksAnalyticsAndRequestsReview() async {
    @Shared(.appInstallDate) var appInstallDate = Calendar.current.date(
      byAdding: .day, value: -10, to: Date()
    )
    @Shared(.lastRatingPromptVersion) var lastRatingPromptVersion: String?
    @Shared(.listeningTracker) var listeningTracker = ListeningTracker(
      rewardsProfile: RewardsProfile(
        totalTimeListenedMS: 2 * 60 * 60 * 1000,
        totalMSAvailableForRewards: 0,
        accurateAsOfTime: Date()
      )
    )

    let capturedEvents = LockIsolated<[AnalyticsEvent]>([])
    let markShownCalled = LockIsolated(false)
    let requestReviewCalled = LockIsolated(false)

    let mainContainerModel = withDependencies {
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.appRating.shouldShowRatingPrompt = { _ in true }
      $0.appRating.markRatingPromptShown = { markShownCalled.setValue(true) }
      $0.appRating.requestAppStoreReview = { requestReviewCalled.setValue(true) }
      $0.analytics.track = { @Sendable event in
        capturedEvents.withValue { $0.append(event) }
      }
    } operation: {
      MainContainerModel()
    }

    mainContainerModel.checkAndShowRatingPromptIfNeeded()

    await mainContainerModel.presentedAlert?.primaryAction?()

    #expect(markShownCalled.value)
    #expect(requestReviewCalled.value)
    #expect(capturedEvents.value.contains { $0 == .ratingPromptEnjoying })
  }

  @Test
  func testRatingPromptNotEnjoyingTracksAnalyticsAndShowsFeedback() async {
    await withMainSerialExecutor {
      let testJWT = createTestJWT()
      @Shared(.auth) var auth = Auth(jwtToken: testJWT)
      @Shared(.appInstallDate) var appInstallDate = Calendar.current.date(
        byAdding: .day, value: -10, to: Date()
      )
      @Shared(.lastRatingPromptVersion) var lastRatingPromptVersion: String?
      @Shared(.listeningTracker) var listeningTracker = ListeningTracker(
        rewardsProfile: RewardsProfile(
          totalTimeListenedMS: 2 * 60 * 60 * 1000,
          totalMSAvailableForRewards: 0,
          accurateAsOfTime: Date()
        )
      )

      let capturedEvents = LockIsolated<[AnalyticsEvent]>([])
      let markShownCalled = LockIsolated(false)
      let markDismissedCalled = LockIsolated(false)

      let mainContainerModel = withDependencies {
        $0.api.getStations = { [] }
        $0.pushNotifications.registerForRemoteNotifications = {}
        $0.appRating.shouldShowRatingPrompt = { _ in true }
        $0.appRating.markRatingPromptShown = { markShownCalled.setValue(true) }
        $0.appRating.markRatingPromptDismissed = { markDismissedCalled.setValue(true) }
        $0.analytics.track = { @Sendable event in
          capturedEvents.withValue { $0.append(event) }
        }
      } operation: {
        MainContainerModel()
      }

      mainContainerModel.checkAndShowRatingPromptIfNeeded()
      await mainContainerModel.presentedAlert?.secondaryAction?()
      await waitForFeedbackSheet(on: mainContainerModel.mainContainerNavigationCoordinator)

      #expect(markShownCalled.value)
      #expect(
        markDismissedCalled.value,
        "Not really should also set dismiss date for 7-day cooldown")
      #expect(capturedEvents.value.contains { $0 == .ratingPromptNotEnjoying })
      #expect(capturedEvents.value.contains { $0 == .feedbackSheetPresented })
      #expect(
        mainContainerModel.presentedAlert == nil,
        "Alert should be dismissed before showing feedback sheet")
      guard
        case .feedbackSheet = mainContainerModel.mainContainerNavigationCoordinator.presentedSheet
      else {
        Issue.record("Expected feedback sheet to be presented")
        return
      }
    }
  }

  @Test
  func testRatingPromptDismissedTracksAnalyticsAndMarksDismissed() async {
    @Shared(.appInstallDate) var appInstallDate = Calendar.current.date(
      byAdding: .day, value: -10, to: Date()
    )
    @Shared(.lastRatingPromptVersion) var lastRatingPromptVersion: String?
    @Shared(.listeningTracker) var listeningTracker = ListeningTracker(
      rewardsProfile: RewardsProfile(
        totalTimeListenedMS: 2 * 60 * 60 * 1000,
        totalMSAvailableForRewards: 0,
        accurateAsOfTime: Date()
      )
    )

    let capturedEvents = LockIsolated<[AnalyticsEvent]>([])
    let markDismissedCalled = LockIsolated(false)

    let mainContainerModel = withDependencies {
      $0.api.getStations = { [] }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.appRating.shouldShowRatingPrompt = { _ in true }
      $0.appRating.markRatingPromptDismissed = { markDismissedCalled.setValue(true) }
      $0.analytics.track = { @Sendable event in
        capturedEvents.withValue { $0.append(event) }
      }
    } operation: {
      MainContainerModel()
    }

    mainContainerModel.checkAndShowRatingPromptIfNeeded()

    await mainContainerModel.presentedAlert?.tertiaryAction?()

    #expect(markDismissedCalled.value)
    #expect(capturedEvents.value.contains { $0 == .ratingPromptDismissed })
  }

  // MARK: - Mode-Aware Properties Tests

  @Test
  func testIsInBroadcastModeReturnsFalseWhenListening() {
    @Shared(.mainContainerNavigationCoordinator)
    var coordinator = MainContainerNavigationCoordinator()
    coordinator.appMode = .listening

    let mainContainerModel = MainContainerModel()

    #expect(!mainContainerModel.isInBroadcastMode)
  }

  @Test
  func testIsInBroadcastModeReturnsTrueWhenBroadcasting() {
    @Shared(.mainContainerNavigationCoordinator)
    var coordinator = MainContainerNavigationCoordinator()
    coordinator.appMode = .broadcasting(stationId: "station-123")

    let mainContainerModel = MainContainerModel()

    #expect(mainContainerModel.isInBroadcastMode)
  }

  @Test
  func testBroadcastStationIdReturnsNilWhenListening() {
    @Shared(.mainContainerNavigationCoordinator)
    var coordinator = MainContainerNavigationCoordinator()
    coordinator.appMode = .listening

    let mainContainerModel = MainContainerModel()

    #expect(mainContainerModel.broadcastStationId == nil)
  }

  @Test
  func testBroadcastStationIdReturnsStationIdWhenBroadcasting() {
    @Shared(.mainContainerNavigationCoordinator)
    var coordinator = MainContainerNavigationCoordinator()
    coordinator.appMode = .broadcasting(stationId: "station-123")

    let mainContainerModel = MainContainerModel()

    #expect(mainContainerModel.broadcastStationId == "station-123")
  }

  @Test
  func testBroadcastStationIdTracksStationSwitch() {
    @Shared(.mainContainerNavigationCoordinator)
    var coordinator = MainContainerNavigationCoordinator()
    coordinator.switchToBroadcastMode(stationId: "station-A")

    let mainContainerModel = MainContainerModel()
    #expect(mainContainerModel.broadcastStationId == "station-A")

    coordinator.switchToBroadcastMode(stationId: "station-B")
    #expect(mainContainerModel.broadcastStationId == "station-B")
  }

  @Test
  func testBroadcastModeTabTitles() {
    let mainContainerModel = MainContainerModel()

    expectNoDifference(mainContainerModel.artistDashboardTabTitle, "Dashboard")
    expectNoDifference(mainContainerModel.artistStationTabTitle, "Station")
    expectNoDifference(mainContainerModel.settingsTabTitle, "Profile")
  }

  // MARK: - Giveaway Resolution Arbiter Tests

  // These exercise the app-wide arbiter, which awaits while mutating the file-backed
  // `@Shared(.giveawayParticipations)`. `withMainSerialExecutor` serializes async execution so a
  // parallel test's write to the same shared key can't clobber the participation mid-`await` (see
  // .claude/TESTING.md).
  @Test func processGiveawayResolutionsFiresLoserToastOnce() async {
    await withMainSerialExecutor {
      @Shared(.mainContainerNavigationCoordinator) var navCoordinator
      navCoordinator.presentedSheet = nil
      @Shared(.giveawayParticipations) var participations: [String: GiveawayParticipation] = [:]
      $participations.withLock {
        $0 = [
          "e": GiveawayParticipation(
            id: "e", stationId: "s", prizeName: "P", winningNumber: 9, tapNumber: 5,
            status: .resolvedLost(toastShown: false), tappedAt: Date(timeIntervalSince1970: 100))
        ]
      }
      let shown = LockIsolated<[PlayolaToast]>([])
      let model = withDependencies {
        $0.toast.show = { toast in shown.withValue { $0.append(toast) } }
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      #expect(
        participations["e"]?.status == GiveawayParticipationStatus.resolvedLost(toastShown: true))
      #expect(shown.value.count == 1)

      // Idempotent: already-shown loss does not re-toast.
      await model.processGiveawayResolutions()
      #expect(shown.value.count == 1)
    }
  }

  @Test func processGiveawayResolutionsFiresLossToastEvenWhilePlayerIsOpen() async {
    await withMainSerialExecutor {
      @Shared(.mainContainerNavigationCoordinator) var navCoordinator
      navCoordinator.presentedSheet = .player(PlayerPageModel(onDismiss: {}))
      @Shared(.giveawayParticipations) var participations: [String: GiveawayParticipation] = [:]
      $participations.withLock {
        $0 = [
          "e": GiveawayParticipation(
            id: "e", stationId: "s", prizeName: "P", winningNumber: 9, tapNumber: 5,
            status: .resolvedLost(toastShown: false), tappedAt: Date())
        ]
      }
      let shown = LockIsolated<[PlayolaToast]>([])
      let model = withDependencies {
        $0.toast.show = { toast in shown.withValue { $0.append(toast) } }
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      // The one-time toast is guaranteed feedback even with the player up (the reveal is a bonus).
      #expect(shown.value.count == 1)
      #expect(
        participations["e"]?.status == GiveawayParticipationStatus.resolvedLost(toastShown: true))
    }
  }
}

// MARK: - Giveaway Claim Sheet Tests

@MainActor
extension MainContainerTests {

  @Test func winPresentsMatchingRequestOnce() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      @Shared(.giveawayParticipations) var participations = [
        "event-1": GiveawayParticipation.mockWon(id: "event-1")
      ]
      @Shared(.mainContainerNavigationCoordinator) var coordinator =
        MainContainerNavigationCoordinator()
      let model = withDependencies {
        $0.api.getMyFulfillmentRequests = { _ in [.mock(giveawayEventId: "event-1")] }
        $0.date = .constant(Date(timeIntervalSince1970: 100))
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      guard case .claim(let sheet) = coordinator.presentedSheet else {
        Issue.record("expected claim sheet")
        return
      }
      #expect(sheet.request?.id == "request-1")
      #expect(participations["event-1"]?.winnerSheetPresentedAt == Date(timeIntervalSince1970: 100))

      coordinator.presentedSheet = nil
      await model.processGiveawayResolutions()
      #expect(coordinator.presentedSheet == nil)
    }
  }

  @Test func winAlreadyShownByOldBuildGetsTileOnly() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      @Shared(.giveawayParticipations) var participations = [
        "event-1": GiveawayParticipation.mockWon(id: "event-1", winnerSheetPresentedAt: Date())
      ]
      @Shared(.mainContainerNavigationCoordinator) var coordinator =
        MainContainerNavigationCoordinator()
      let model = withDependencies {
        $0.api.getMyFulfillmentRequests = { _ in [.mock(giveawayEventId: "event-1")] }
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      #expect(coordinator.presentedSheet == nil)
    }
  }

  @Test func noMatchingRequestPresentsNothingAndDoesNotStamp() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      @Shared(.giveawayParticipations) var participations = [
        "event-1": GiveawayParticipation.mockWon(id: "event-1")
      ]
      @Shared(.mainContainerNavigationCoordinator) var coordinator =
        MainContainerNavigationCoordinator()
      let model = withDependencies {
        $0.api.getMyFulfillmentRequests = { _ in [] }
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      #expect(coordinator.presentedSheet == nil)
      #expect(participations["event-1"]?.winnerSheetPresentedAt == nil)
    }
  }

  @Test func winWithoutMatchDoesNotBlockLaterWinWithMatch() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      var older = GiveawayParticipation.mockWon(id: "event-old")
      older.tappedAt = Date(timeIntervalSince1970: 1)
      @Shared(.giveawayParticipations) var participations = [
        "event-old": older, "event-1": GiveawayParticipation.mockWon(id: "event-1"),
      ]
      @Shared(.mainContainerNavigationCoordinator) var coordinator =
        MainContainerNavigationCoordinator()
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 100))
        $0.api.getMyFulfillmentRequests = { _ in [.mock(giveawayEventId: "event-1")] }
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      guard case .claim = coordinator.presentedSheet else {
        Issue.record("expected claim sheet")
        return
      }
      #expect(participations["event-old"]?.winnerSheetPresentedAt == nil)
    }
  }

  @Test func readyToShipMatchShowsNothingToFillIn() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      @Shared(.giveawayParticipations) var participations = [
        "event-1": GiveawayParticipation.mockWon(id: "event-1")
      ]
      @Shared(.mainContainerNavigationCoordinator) var coordinator =
        MainContainerNavigationCoordinator()
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 100))
        $0.api.getMyFulfillmentRequests = { _ in
          [.mock(status: .readyToShip, giveawayEventId: "event-1", infoFields: [])]
        }
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      guard case .claim(let sheet) = coordinator.presentedSheet else {
        Issue.record("expected claim sheet")
        return
      }
      expectNoDifference(sheet.phase, .nothingToFillIn)
    }
  }

  @Test func slotTakenDuringFetchDefersWin() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      @Shared(.giveawayParticipations) var participations = [
        "event-1": GiveawayParticipation.mockWon(id: "event-1")
      ]
      @Shared(.mainContainerNavigationCoordinator) var coordinator =
        MainContainerNavigationCoordinator()
      let model = withDependencies {
        $0.api.getMyFulfillmentRequests = { _ in
          await MainActor.run {
            @Shared(.mainContainerNavigationCoordinator) var navCoordinator
            navCoordinator.presentedSheet = .share(ShareSheetModel(items: ["x"]))
          }
          return [.mock(giveawayEventId: "event-1")]
        }
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      #expect(coordinator.presentedSheet == .share(ShareSheetModel(items: ["x"])))
      #expect(participations["event-1"]?.winnerSheetPresentedAt == nil)
    }
  }

  @Test func overlappingTriggersFetchOnce() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      @Shared(.giveawayParticipations) var participations = [
        "event-1": GiveawayParticipation.mockWon(id: "event-1")
      ]
      @Shared(.mainContainerNavigationCoordinator) var coordinator =
        MainContainerNavigationCoordinator()
      let fetches = LockIsolated(0)
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 100))
        $0.api.getMyFulfillmentRequests = { _ in
          fetches.withValue { $0 += 1 }
          return [.mock(giveawayEventId: "event-1")]
        }
      } operation: {
        MainContainerModel()
      }

      async let first: Void = model.processGiveawayResolutions()
      async let second: Void = model.processGiveawayResolutions()
      _ = await (first, second)

      #expect(fetches.value == 1)
    }
  }

  @Test func triggerArrivingMidFlightIsRerunNotDropped() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      @Shared(.giveawayParticipations) var participations = [
        "event-1": GiveawayParticipation.mockWon(id: "event-1")
      ]
      @Shared(.mainContainerNavigationCoordinator) var coordinator =
        MainContainerNavigationCoordinator()
      let fetches = LockIsolated(0)
      let (fetchStarted, startedContinuation) = AsyncStream<Void>.makeStream()
      let (fetchGate, gateContinuation) = AsyncStream<Void>.makeStream()
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 100))
        $0.api.getMyFulfillmentRequests = { _ in
          let attempt = fetches.withValue { count -> Int in
            count += 1
            return count
          }
          guard attempt == 1 else { return [.mock(giveawayEventId: "event-1")] }
          startedContinuation.yield()
          for await _ in fetchGate { break }
          return []
        }
      } operation: {
        MainContainerModel()
      }

      let first = Task { await model.processGiveawayResolutions() }
      for await _ in fetchStarted { break }
      await model.processGiveawayResolutions()
      gateContinuation.yield()
      await first.value

      #expect(fetches.value == 2)
      guard case .claim(let sheet) = coordinator.presentedSheet else {
        Issue.record("expected claim sheet")
        return
      }
      #expect(sheet.request?.id == "request-1")
    }
  }

  @Test func closingClaimSheetDoesNotClobberAReplacementSheet() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      @Shared(.giveawayParticipations) var participations = [
        "event-1": GiveawayParticipation.mockWon(id: "event-1")
      ]
      @Shared(.mainContainerNavigationCoordinator) var coordinator =
        MainContainerNavigationCoordinator()
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 100))
        $0.api.getMyFulfillmentRequests = { _ in [.mock(giveawayEventId: "event-1")] }
      } operation: {
        MainContainerModel()
      }
      await model.processGiveawayResolutions()
      guard case .claim(let sheet) = coordinator.presentedSheet else {
        Issue.record("expected claim sheet")
        return
      }

      coordinator.presentedSheet = .share(ShareSheetModel(items: ["x"]))
      sheet.laterTapped()

      #expect(coordinator.presentedSheet == .share(ShareSheetModel(items: ["x"])))
    }
  }

  @Test func closingAnOlderClaimSheetDoesNotDismissANewerClaimSheet() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      @Shared(.giveawayParticipations) var participations = [
        "event-1": GiveawayParticipation.mockWon(id: "event-1")
      ]
      @Shared(.mainContainerNavigationCoordinator) var coordinator =
        MainContainerNavigationCoordinator()
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 100))
        $0.api.getMyFulfillmentRequests = { _ in [.mock(giveawayEventId: "event-1")] }
      } operation: {
        MainContainerModel()
      }
      await model.processGiveawayResolutions()
      guard case .claim(let older) = coordinator.presentedSheet else {
        Issue.record("expected claim sheet")
        return
      }
      let newer = ClaimSheetModel(
        entry: .reward(
          RewardClaim(
            prizeId: "p", prizeSlug: "koozie", prizeTitle: "Koozie", prizeImageUrl: nil,
            requiredHours: 50)),
        onClaimed: {}, onClose: {})
      coordinator.presentedSheet = .claim(newer)

      older.laterTapped()

      guard case .claim(let current) = coordinator.presentedSheet else {
        Issue.record("the newer claim sheet was dismissed")
        return
      }
      #expect(current === newer)
    }
  }

  @Test func foregroundPresentsGiveawayClaimBeforeKoozie() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      @Shared(.giveawayParticipations) var participations = [
        "event-1": GiveawayParticipation.mockWon(id: "event-1")
      ]
      @Shared(.mainContainerNavigationCoordinator) var coordinator =
        MainContainerNavigationCoordinator()
      let model = withDependencies {
        $0.api.stubMainContainerRefreshes()
        $0.date = .constant(Date(timeIntervalSince1970: 100))
        $0.api.getMyFulfillmentRequests = { _ in [.mock(giveawayEventId: "event-1")] }
      } operation: {
        MainContainerModel()
      }

      await model.refreshOnForeground()

      guard case .claim(let sheet) = coordinator.presentedSheet else {
        Issue.record("expected claim sheet")
        return
      }
      #expect(sheet.request?.giveawayEventId == "event-1")
    }
  }
}

// MARK: - Artist Congrats Arbiter Tests

@MainActor
extension MainContainerTests {

  private func pendingCongrats(
    eventId: String = "e1", state: CongratsActionState = .pending,
    congratsExpiresAt: Date? = nil, startedAt: Date = Date(timeIntervalSince1970: 100)
  ) -> CongratsAction {
    CongratsAction(
      eventId: eventId, stationId: "s1", winnerName: "Jo", prizeName: "P",
      congratsExpiresAt: congratsExpiresAt, state: state, startedAt: startedAt)
  }

  @Test func processGiveawayResolutionsPresentsCongratsWhenStageClear() async {
    await withMainSerialExecutor {
      @Shared(.mainContainerNavigationCoordinator) var navCoordinator
      navCoordinator.presentedSheet = nil
      @Shared(.pendingCongratsActions) var actions: [String: CongratsAction] = [:]
      $actions.withLock { $0 = ["e1": pendingCongrats()] }
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 200))
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      if case .giveawayCongrats = navCoordinator.presentedSheet {
        // Test passes
      } else {
        Issue.record("Expected the congrats sheet to be presented")
      }
      $actions.withLock { $0 = [:] }
    }
  }

  @Test func processGiveawayResolutionsPrefersClaimSheetOverCongrats() async {
    await withMainSerialExecutor {
      @Shared(.auth) var auth = Auth(jwt: "token")
      @Shared(.mainContainerNavigationCoordinator) var navCoordinator
      navCoordinator.presentedSheet = nil
      @Shared(.giveawayParticipations) var participations: [String: GiveawayParticipation] = [:]
      $participations.withLock { $0 = ["w": GiveawayParticipation.mockWon(id: "w")] }
      @Shared(.pendingCongratsActions) var actions: [String: CongratsAction] = [:]
      $actions.withLock { $0 = ["e1": pendingCongrats()] }
      let model = withDependencies {
        $0.api.getMyFulfillmentRequests = { _ in [.mock(giveawayEventId: "w")] }
        $0.date = .constant(Date(timeIntervalSince1970: 200))
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      // The owner-side congrats must yield to the listener-side claim sheet.
      if case .claim = navCoordinator.presentedSheet {
        // Test passes
      } else {
        Issue.record("Expected the claim sheet to win the stage over congrats")
      }
      $participations.withLock { $0 = [:] }
      $actions.withLock { $0 = [:] }
    }
  }

  @Test func processGiveawayResolutionsSkipsExpiredCongrats() async {
    await withMainSerialExecutor {
      @Shared(.mainContainerNavigationCoordinator) var navCoordinator
      navCoordinator.presentedSheet = nil
      @Shared(.pendingCongratsActions) var actions: [String: CongratsAction] = [:]
      $actions.withLock {
        $0 = ["e1": pendingCongrats(congratsExpiresAt: Date(timeIntervalSince1970: 50))]
      }
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 200))
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      #expect(navCoordinator.presentedSheet == nil)
      $actions.withLock { $0 = [:] }
    }
  }

  @Test func processGiveawayResolutionsSkipsTerminalCongrats() async {
    await withMainSerialExecutor {
      @Shared(.mainContainerNavigationCoordinator) var navCoordinator
      navCoordinator.presentedSheet = nil
      @Shared(.pendingCongratsActions) var actions: [String: CongratsAction] = [:]
      $actions.withLock { $0 = ["e1": pendingCongrats(state: .submitted)] }
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 200))
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      #expect(navCoordinator.presentedSheet == nil)
      $actions.withLock { $0 = [:] }
    }
  }

  @Test func processGiveawayResolutionsDoesNotClobberAnotherSheetWithCongrats() async {
    await withMainSerialExecutor {
      @Shared(.mainContainerNavigationCoordinator) var navCoordinator
      navCoordinator.presentedSheet = .share(ShareSheetModel(items: ["x"]))
      @Shared(.pendingCongratsActions) var actions: [String: CongratsAction] = [:]
      $actions.withLock { $0 = ["e1": pendingCongrats()] }
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 200))
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()

      if case .share = navCoordinator.presentedSheet {
        // Test passes
      } else {
        Issue.record("Expected the share sheet to be left untouched")
      }
      $actions.withLock { $0 = [:] }
    }
  }

  @Test func processGiveawayResolutionsDoesNotRepromptSkippedCongrats() async {
    await withMainSerialExecutor {
      @Shared(.mainContainerNavigationCoordinator) var navCoordinator
      navCoordinator.presentedSheet = nil
      // The winner sheet outranks congrats, so any won participation left on disk by a sibling test
      // would present it instead — reset so the congrats path is the one under test.
      @Shared(.giveawayParticipations) var participations: [String: GiveawayParticipation] = [:]
      $participations.withLock { $0 = [:] }
      @Shared(.pendingCongratsActions) var actions: [String: CongratsAction] = [:]
      $actions.withLock { $0 = ["e1": pendingCongrats()] }
      // Reset on every exit (even an early guard failure) so this file-backed store never leaks into
      // a sibling test.
      defer { $actions.withLock { $0 = [:] } }
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 200))
        $0.stationPlayer = StationPlayerMock()
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()
      guard case .giveawayCongrats(let congratsModel) = navCoordinator.presentedSheet else {
        Issue.record("Expected the congrats sheet to be presented")
        return
      }
      // Owner taps Skip — the action becomes terminal (.skipped) and the arbiter must never re-present
      // it, this foreground or any future one.
      await congratsModel.skipButtonTapped()
      #expect(actions["e1"]?.state == .skipped)

      await model.processGiveawayResolutions()

      #expect(navCoordinator.presentedSheet == nil)
    }
  }

  @Test func processGiveawayResolutionsDoesNotRepromptDismissedCongrats() async {
    await withMainSerialExecutor {
      @Shared(.mainContainerNavigationCoordinator) var navCoordinator
      navCoordinator.presentedSheet = nil
      @Shared(.pendingCongratsActions) var actions: [String: CongratsAction] = [:]
      $actions.withLock { $0 = ["e1": pendingCongrats()] }
      let model = withDependencies {
        $0.date = .constant(Date(timeIntervalSince1970: 200))
      } operation: {
        MainContainerModel()
      }

      await model.processGiveawayResolutions()
      guard case .giveawayCongrats(let congratsModel) = navCoordinator.presentedSheet else {
        Issue.record("Expected the congrats sheet to be presented")
        return
      }
      // Owner closes without sending — action stays pending but must not pop back up this foreground.
      await congratsModel.closeButtonTapped()

      await model.processGiveawayResolutions()

      #expect(navCoordinator.presentedSheet == nil)
      $actions.withLock { $0 = [:] }
    }
  }
}

// Drain the fire-and-forget Task in MainContainerModel.showFeedbackSheet()
// (it awaits analytics.track then assigns presentedSheet). Polling on the
// observable end-state is resilient to changes in the number of internal
// async hops.
@MainActor
private func waitForFeedbackSheet(on coordinator: MainContainerNavigationCoordinator) async {
  for _ in 0..<50 {
    if case .feedbackSheet = coordinator.presentedSheet { return }
    await Task.yield()
  }
}
// swiftlint:enable force_try

extension MainContainerTests {
  // MARK: - Analytics Identity Tests

  @Test
  func viewAppearedIdentifiesSignedInUserWithAnalytics() async {
    @Shared(.auth) var auth = Auth(jwtToken: createTestJWT(id: "user-42"))
    @Shared(.stationListsLoaded) var stationListsLoaded = false
    let identifiedIds = LockIsolated<[String]>([])

    let mainContainerModel = withDependencies {
      $0.api.stubMainContainerRefreshes()
      $0.date.now = Date(timeIntervalSince1970: 1_800_000_000)
      $0.api.getStations = { StationList.mocks }
      $0.pushNotifications.registerForRemoteNotifications = {}
      $0.analytics.identify = { userId in identifiedIds.withValue { $0.append(userId) } }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.viewAppeared()

    expectNoDifference(identifiedIds.value, ["user-42"])
  }

  // MARK: - Session Replay Tests

  @Test
  func startSessionReplayIfNewAccountStartsRecordingInFirstWeek() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let recordingStarts = LockIsolated(0)

    let mainContainerModel = withDependencies {
      $0.date.now = now
      $0.api.getAccountCreatedAt = { _ in now.addingTimeInterval(-6 * 24 * 60 * 60) }
      $0.analytics.startSessionRecording = { recordingStarts.withValue { $0 += 1 } }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.startSessionReplayIfNewAccount()

    expectNoDifference(recordingStarts.value, 1)
  }

  @Test
  func startSessionReplayIfNewAccountStopsTheSignInRecordingForAccountsAWeekOld() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let recordingStarts = LockIsolated(0)
    let recordingStops = LockIsolated(0)

    let mainContainerModel = withDependencies {
      $0.date.now = now
      $0.api.getAccountCreatedAt = { _ in now.addingTimeInterval(-7 * 24 * 60 * 60) }
      $0.analytics.startSessionRecording = { recordingStarts.withValue { $0 += 1 } }
      $0.analytics.stopSessionRecording = { recordingStops.withValue { $0 += 1 } }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.startSessionReplayIfNewAccount()

    expectNoDifference(recordingStarts.value, 0)
    expectNoDifference(recordingStops.value, 1)
  }

  @Test
  func startSessionReplayIfNewAccountSkipsSignedOutUsers() async {
    @Shared(.auth) var auth = Auth()
    let recordingStarts = LockIsolated(0)

    let mainContainerModel = withDependencies {
      $0.analytics.startSessionRecording = { recordingStarts.withValue { $0 += 1 } }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.startSessionReplayIfNewAccount()

    expectNoDifference(recordingStarts.value, 0)
  }

  @Test
  func startSessionReplayIfNewAccountReportsFetchFailureWithoutRecording() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let recordingStarts = LockIsolated(0)
    let recordingStops = LockIsolated(0)
    let reportedTags = LockIsolated<[[String: String]]>([])

    let mainContainerModel = withDependencies {
      $0.api.getAccountCreatedAt = { _ in throw APIError.dataNotValid }
      $0.analytics.startSessionRecording = { recordingStarts.withValue { $0 += 1 } }
      $0.analytics.stopSessionRecording = { recordingStops.withValue { $0 += 1 } }
      $0.errorReporting.reportError = { _, tags in reportedTags.withValue { $0.append(tags) } }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.startSessionReplayIfNewAccount()

    expectNoDifference(recordingStarts.value, 0)
    expectNoDifference(recordingStops.value, 1)
    expectNoDifference(reportedTags.value.map { $0["endpoint"] }, ["getAccountCreatedAt"])
  }

  @Test
  func startSessionReplayIfNewAccountDoesNotStartAfterSignOut() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let recordingStarts = LockIsolated(0)
    let player = StationPlayer(
      playolaStationPlayer: SpyPlayolaStationPlayer(),
      audioSessionCoordinator: AudioSessionCoordinator(session: SpyAudioSession()))

    let mainContainerModel = withDependencies {
      $0.date.now = now
      $0.stationPlayer = player
      $0.nowPlayingUpdater = NowPlayingUpdater(stationPlayer: player)
      $0.api.getAccountCreatedAt = { _ in
        await AuthService.shared.signOut()
        return now.addingTimeInterval(-6 * 24 * 60 * 60)
      }
      $0.analytics.startSessionRecording = { recordingStarts.withValue { $0 += 1 } }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.startSessionReplayIfNewAccount()

    expectNoDifference(recordingStarts.value, 0)
  }

  @Test
  func startSessionReplayIfNewAccountStopsRecordingWhenTokenRefreshesForSameUser() async {
    @Shared(.auth) var auth = Auth(jwtToken: createTestJWT(id: "user-42", firstName: "Before"))
    let sharedAuth = $auth
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let recordingStarts = LockIsolated(0)
    let recordingStops = LockIsolated(0)

    let mainContainerModel = withDependencies {
      $0.date.now = now
      $0.api.getAccountCreatedAt = { _ in
        sharedAuth.withLock {
          $0 = Auth(jwtToken: createTestJWT(id: "user-42", firstName: "After"))
        }
        return now.addingTimeInterval(-7 * 24 * 60 * 60)
      }
      $0.analytics.startSessionRecording = { recordingStarts.withValue { $0 += 1 } }
      $0.analytics.stopSessionRecording = { recordingStops.withValue { $0 += 1 } }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.startSessionReplayIfNewAccount()

    expectNoDifference(recordingStarts.value, 0)
    expectNoDifference(recordingStops.value, 1)
  }

  @Test
  func fetchBroadcasterStatusSetsIsBroadcasterUserProperty() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let isBroadcasterValues = LockIsolated<[Bool?]>([])

    let mainContainerModel = withDependencies {
      $0.api.fetchUserStations = { _ in [Station.mockWith(id: "station-1")] }
      $0.analytics.setUserProperties = { properties in
        isBroadcasterValues.withValue { $0.append(properties["is_broadcaster"] as? Bool) }
      }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.fetchBroadcasterStatus()

    expectNoDifference(isBroadcasterValues.value, [true])
  }

  @Test
  func fetchBroadcasterStatusSetsIsBroadcasterFalseForListeners() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let isBroadcasterValues = LockIsolated<[Bool?]>([])

    let mainContainerModel = withDependencies {
      $0.api.fetchUserStations = { _ in [] }
      $0.analytics.setUserProperties = { properties in
        isBroadcasterValues.withValue { $0.append(properties["is_broadcaster"] as? Bool) }
      }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.fetchBroadcasterStatus()

    expectNoDifference(isBroadcasterValues.value, [false])
  }

  @Test
  func fetchBroadcasterStatusIgnoresResultWhenAccountChangedDuringFetch() async {
    @Shared(.auth) var auth = Auth(jwt: "account-a-jwt")
    @Shared(.isBroadcaster) var isBroadcaster = false
    let isBroadcasterValues = LockIsolated<[Bool?]>([])
    let sharedAuth = $auth

    let mainContainerModel = withDependencies {
      $0.api.fetchUserStations = { _ in
        sharedAuth.withLock { $0 = Auth(jwt: "account-b-jwt") }
        return [Station.mockWith(id: "station-1")]
      }
      $0.analytics.setUserProperties = { properties in
        isBroadcasterValues.withValue { $0.append(properties["is_broadcaster"] as? Bool) }
      }
    } operation: {
      MainContainerModel()
    }

    await mainContainerModel.fetchBroadcasterStatus()

    expectNoDifference(isBroadcasterValues.value, [])
    #expect(!isBroadcaster)
  }
}

// MARK: - Series Picker Dismissal Tests

extension MainContainerTests {
  private func makeSeriesPicker(dismissals: LockIsolated<Int>) -> SeriesPickerSheetModel {
    let picker = SeriesPickerSheetModel(
      stationId: "station-1", showTitle: "Tour Stories", currentSeries: nil, timeZone: .gmt)
    picker.onDismissed = { dismissals.withValue { $0 += 1 } }
    return picker
  }

  @Test func seriesPickerIsNotifiedOnlyWhenItsSheetIsGone() {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let dismissals = LockIsolated(0)
    let picker = makeSeriesPicker(dismissals: dismissals)
    let model = MainContainerModel()
    coordinator.presentedSheet = .seriesPicker(picker)
    model.standardSheetAppeared(.seriesPicker(picker))

    $coordinator.withLock { $0.presentedSheet = nil }
    expectNoDifference(dismissals.value, 0)

    model.standardSheetDismissed()
    expectNoDifference(dismissals.value, 1)
  }

  @Test func swipingTheSeriesPickerAwayNotifiesItOnce() {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let dismissals = LockIsolated(0)
    let picker = makeSeriesPicker(dismissals: dismissals)
    let model = MainContainerModel()
    coordinator.presentedSheet = .seriesPicker(picker)
    model.standardSheetAppeared(.seriesPicker(picker))
    model.standardSheetAppeared(.seriesPicker(picker))

    model.presentedSheetChanged(to: nil)
    model.standardSheetDismissed()
    model.standardSheetDismissed()

    expectNoDifference(dismissals.value, 1)
    #expect(coordinator.presentedSheet == nil)
  }

  @Test func replacingTheSeriesPickerNotifiesOnlyTheReplacedPicker() {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let olderDismissals = LockIsolated(0)
    let newerDismissals = LockIsolated(0)
    let older = makeSeriesPicker(dismissals: olderDismissals)
    let newer = makeSeriesPicker(dismissals: newerDismissals)
    let model = MainContainerModel()
    coordinator.presentedSheet = .seriesPicker(older)
    model.standardSheetAppeared(.seriesPicker(older))

    coordinator.presentedSheet = .seriesPicker(newer)
    model.standardSheetAppeared(.seriesPicker(newer))
    model.standardSheetDismissed()

    expectNoDifference(olderDismissals.value, 1)
    expectNoDifference(newerDismissals.value, 0)
  }
}

// MARK: - Add a Show Dismissal Tests

extension MainContainerTests {
  private func makeAddShowSheet(
    finishes: LockIsolated<Int>, slot: Date, now: Date? = nil
  ) -> AddShowToSeriesSheetModel {
    withDependencies {
      $0.date.now = now ?? slot.addingTimeInterval(-3600)
    } operation: {
      AddShowToSeriesSheetModel(
        stationId: "station-1",
        series: CuratorSeries(
          id: "s1", stationId: "station-1", title: "This One\u{2019}s For You", isOneTime: false,
          rrule: "FREQ=WEEKLY;BYDAY=SU;BYHOUR=19;BYMINUTE=0"),
        slot: slot,
        settings: StationSchedulingSettings(
          timezone: "America/Chicago", airingEditLockMS: 6 * 60 * 60 * 1000),
        airings: [],
        onAddFinished: { _ in finishes.withValue { $0 += 1 } })
    }
  }

  @Test func theBridgeNotifiesTheAddShowSheetAndTheScheduleSheetItHandsOffTo() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    // Sunday, Nov 22 2026 at 7:00 PM in Chicago; an hour away, inside the six-hour lock.
    let slot = Date(timeIntervalSince1970: 1_795_395_600)
    let finishes = LockIsolated(0)
    let draft = CuratorEpisode(
      id: "draft", showId: "other", title: "Tour Stories", durationMS: 18 * 60_000, show: nil,
      segments: [], airings: [])
    let addShow = withDependencies {
      $0.api.getCuratorEpisodes = { _, _, _ in [draft] }
      $0.api.scheduleEpisode = { _, _, _, _ in }
      $0.api.updateEpisode = { _, _, _ in draft }
      $0.notificationCenter = NotificationCenter()
    } operation: {
      makeAddShowSheet(finishes: finishes, slot: slot)
    }
    let model = MainContainerModel()
    await addShow.viewAppeared()
    coordinator.presentedSheet = .addShowToSeries(addShow)
    model.standardSheetAppeared(.addShowToSeries(addShow))

    await addShow.addButtonTapped("draft")
    guard case .scheduleShow(let schedule) = coordinator.presentedSheet else {
      Issue.record("Expected the Schedule sheet")
      return
    }
    model.standardSheetAppeared(.scheduleShow(schedule))
    model.standardSheetDismissed()
    expectNoDifference(finishes.value, 0)

    await schedule.scheduleButtonTapped()
    #expect(coordinator.presentedSheet == nil)
    expectNoDifference(finishes.value, 0)
    model.standardSheetDismissed()
    model.standardSheetDismissed()

    expectNoDifference(finishes.value, 1)
  }

  @Test func theBridgeNotifiesAnAddShowSheetOnce() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let slot = Date(timeIntervalSince1970: 1_795_395_600)
    let finishes = LockIsolated(0)
    let draft = CuratorEpisode(
      id: "draft", showId: "other", title: "Tour Stories", durationMS: 18 * 60_000, show: nil,
      segments: [], airings: [])
    let addShow = withDependencies {
      $0.api.getCuratorEpisodes = { _, _, _ in [draft] }
      $0.api.scheduleEpisode = { _, _, _, _ in }
      $0.api.updateEpisode = { _, _, _ in draft }
      $0.notificationCenter = NotificationCenter()
    } operation: {
      makeAddShowSheet(finishes: finishes, slot: slot, now: slot.addingTimeInterval(-2 * 86_400))
    }
    let model = MainContainerModel()
    await addShow.viewAppeared()
    coordinator.presentedSheet = .addShowToSeries(addShow)
    model.standardSheetAppeared(.addShowToSeries(addShow))
    model.standardSheetAppeared(.addShowToSeries(addShow))

    await addShow.addButtonTapped("draft")
    #expect(coordinator.presentedSheet == nil)
    expectNoDifference(finishes.value, 0)
    model.standardSheetDismissed()
    model.standardSheetDismissed()

    expectNoDifference(finishes.value, 1)
  }
}

// MARK: - Song Intros Sheet Handoff Tests

extension MainContainerTests {
  @Test func songIntrosSheetOpensTheRecorderOnlyAfterItHasDismissed() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let song = AudioBlock.mockWith(id: "song-1")
    let music = MusicCategoryDetailPageModel(
      stationId: "station-1", title: "All Songs", songs: [song])
    music.songIntroCounts = ["song-1": 2]
    let model = MainContainerModel()

    await music.introsButtonTapped(song)
    guard case .songIntrosSheet(let sheet) = coordinator.presentedSheet else {
      Issue.record("Expected songIntrosSheet")
      return
    }
    model.standardSheetAppeared(.songIntrosSheet(sheet))

    await sheet.recordNewIntroButtonTapped()
    #expect(coordinator.presentedSheet == nil)

    model.standardSheetDismissed()

    guard case .recordIntroPage(let recorder) = coordinator.presentedSheet else {
      Issue.record("Expected recordIntroPage after the sheet dismissed")
      return
    }
    expectNoDifference(recorder.audioBlockId, "song-1")
  }
}

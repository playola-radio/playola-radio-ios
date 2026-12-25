//
//  AuthServiceTests.swift
//  PlayolaRadio
//

import ConcurrencyExtras
import CustomDump
import Dependencies
import Sharing
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
@MainActor
struct AuthServiceTests {
  @Test
  func signOutTracksSignedOutBeforeResettingAnalytics() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    let calls = await analyticsCallsDuringSignOut()

    expectNoDifference(calls, ["track signedOut", "reset"])
  }

  @Test
  func signOutDoesNotTrackSignedOutWhenNotSignedIn() async {
    @Shared(.auth) var auth = Auth()

    let calls = await analyticsCallsDuringSignOut()

    expectNoDifference(calls, ["reset"])
  }

  @Test
  func signOutClearsAuthBeforeResettingAnalytics() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let authLoggedInAtReset = LockIsolated<Bool?>(nil)
    let player = StationPlayer(
      playolaStationPlayer: SpyPlayolaStationPlayer(),
      audioSessionCoordinator: AudioSessionCoordinator(session: SpyAudioSession()))

    await withDependencies {
      $0.analytics.reset = {
        @Shared(.auth) var currentAuth: Auth
        let isLoggedIn = currentAuth.isLoggedIn
        authLoggedInAtReset.withValue { $0 = isLoggedIn }
      }
      $0.stationPlayer = player
      $0.nowPlayingUpdater = NowPlayingUpdater(stationPlayer: player)
    } operation: {
      await AuthService.shared.signOut()
    }

    expectNoDifference(authLoggedInAtReset.value, false)
  }

  @Test
  func signOutRemovesTheAccountsTapePagesAndShareSheet() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let history = MainContainerNavigationCoordinator.Path.listeningHistoryPage(
      ListeningHistoryPageModel())
    coordinator.yourLibraryPath = [
      history,
      .yourTapesPage(YourTapesPageModel(tapes: [.mockWith()])),
      .tapePage(TapePageModel(tape: .mockWith())),
    ]
    coordinator.presentedSheet = .share(ShareSheetModel(items: ["tape link"]))

    _ = await analyticsCallsDuringSignOut()

    #expect(coordinator.yourLibraryPath == [history])
    #expect(coordinator.presentedSheet == nil)
  }

  private func analyticsCallsDuringSignOut() async -> [String] {
    let calls = LockIsolated<[String]>([])
    let player = StationPlayer(
      playolaStationPlayer: SpyPlayolaStationPlayer(),
      audioSessionCoordinator: AudioSessionCoordinator(session: SpyAudioSession()))

    await withDependencies {
      $0.analytics.track = { event in
        if event == .signedOut { calls.withValue { $0.append("track signedOut") } }
      }
      $0.analytics.reset = { calls.withValue { $0.append("reset") } }
      $0.stationPlayer = player
      $0.nowPlayingUpdater = NowPlayingUpdater(stationPlayer: player)
    } operation: {
      await AuthService.shared.signOut()
    }

    return calls.value
  }
}

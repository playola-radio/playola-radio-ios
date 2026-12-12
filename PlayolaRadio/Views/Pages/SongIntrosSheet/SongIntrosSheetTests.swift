//
//  SongIntrosSheetTests.swift
//  PlayolaRadio
//

import ConcurrencyExtras
import CustomDump
import Dependencies
import Foundation
import PlayolaPlayer
import Sharing
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
@MainActor
struct SongIntrosSheetTests {

  private let song = LibrarySong.mockWith(
    id: "song-1", title: "Cheat On Your Man", artist: "Bri Bagwell")

  private func noonUTC(_ year: Int, _ month: Int, _ day: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
  }

  private func intro(_ id: String, createdAt: Date, durationMS: Int = 12_000) -> AudioBlock {
    AudioBlock.mockWith(
      id: id,
      durationMS: durationMS,
      type: "commentary",
      downloadUrl: URL(string: "https://example.com/\(id).m4a"),
      createdAt: createdAt
    )
  }

  private func makePlayer(stopped: LockIsolated<Int>) -> AudioPlayerClient {
    AudioPlayerClient(
      loadFile: { _ in }, play: {}, pause: {}, stop: {}, seek: { _ in },
      currentTime: { 0 }, duration: { 12 }, isPlaying: { true },
      startPlayback: { _, onStateChange in
        await onStateChange(PlaybackState(currentTime: 0, duration: 12, isPlaying: true))
        return PlaybackSession(
          play: {}, pause: {}, stop: { stopped.withValue { $0 += 1 } }, seek: { _ in },
          cancel: {})
      }
    )
  }

  // MARK: - Loading

  @Test
  func testSuccessfulLoadListsIntrosNewestFirstWithHeaderAndDates() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let requested = LockIsolated<[String]?>(nil)
    let nov14 = intro("a", createdAt: noonUTC(2026, 11, 14), durationMS: 15_000)
    let dec8 = intro("b", createdAt: noonUTC(2026, 12, 8))
    let dec1 = intro("c", createdAt: noonUTC(2026, 12, 1), durationMS: 9_000)

    await withDependencies {
      $0.api.getSongIntros = { jwt, stationId, songId in
        requested.setValue([jwt, stationId, songId])
        return [nov14, dec8, dec1]
      }
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)
      #expect(model.isLoading)

      await model.viewAppeared()

      expectNoDifference(requested.value, ["test-jwt", "station-1", "song-1"])
      expectNoDifference(model.loadState, .loaded)
      expectNoDifference(model.intros.map(\.id), ["b", "c", "a"])
      #expect(!model.showsEmptyState)
      #expect(!model.showsLoadError)
      expectNoDifference(model.introCountHeader, "3 INTROS")
      expectNoDifference(
        model.intros.map { model.introTitle(for: $0) },
        ["Recorded Dec 8, 2026", "Recorded Dec 1, 2026", "Recorded Nov 14, 2026"]
      )
      expectNoDifference(
        model.intros.map { model.durationText(for: $0) }, ["0:12", "0:09", "0:15"])
    }
  }

  @Test
  func testHeaderIsSingularForOneIntro() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let only = intro("a", createdAt: noonUTC(2026, 12, 8))

    await withDependencies {
      $0.api.getSongIntros = { _, _, _ in [only] }
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)

      await model.viewAppeared()

      expectNoDifference(model.introCountHeader, "1 INTRO")
    }
  }

  @Test
  func testFailedLoadShowsInlineErrorAndRetryRefetches() async {
    struct LoadFailed: Error {}
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let calls = LockIsolated(0)
    let reported = LockIsolated<[String]>([])
    let only = intro("a", createdAt: noonUTC(2026, 12, 8))

    await withDependencies {
      $0.api.getSongIntros = { _, _, _ in
        let call = calls.withValue {
          $0 += 1
          return $0
        }
        if call == 1 { throw LoadFailed() }
        return [only]
      }
      $0.errorReporting.reportError = { _, tags in
        reported.withValue { $0.append(tags["operation"] ?? "") }
      }
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)

      await model.viewAppeared()

      expectNoDifference(model.loadState, .failed)
      #expect(model.showsLoadError)
      #expect(!model.isLoading)
      expectNoDifference(reported.value, ["getSongIntros"])

      await model.retryButtonTapped()

      expectNoDifference(calls.value, 2)
      expectNoDifference(model.loadState, .loaded)
      expectNoDifference(model.intros.map(\.id), ["a"])
    }
  }

  @Test
  func testNetworkErrorShowsInlineErrorWithoutReporting() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    await withDependencies {
      $0.api.getSongIntros = { _, _, _ in throw URLError(.notConnectedToInternet) }
      $0.errorReporting.reportError = { _, _ in
        Issue.record("Connectivity blips must not be reported")
      }
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)

      await model.viewAppeared()

      #expect(model.showsLoadError)
    }
  }

  @Test
  func testCancelledLoadNeitherShowsTheErrorNorReports() async {
    struct RequestExplicitlyCancelled: Error {}
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    await withDependencies {
      $0.api.getSongIntros = { _, _, _ in
        withUnsafeCurrentTask { $0?.cancel() }
        throw RequestExplicitlyCancelled()
      }
      $0.errorReporting.reportError = { _, _ in
        Issue.record("A cancelled load must not be reported")
      }
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)

      await Task { await model.viewAppeared() }.value

      #expect(!model.showsLoadError)
    }
  }

  @Test
  func testMissingJwtShowsTheErrorInsteadOfSpinningForever() async {
    @Shared(.auth) var auth = Auth()

    await withDependencies {
      $0.api.getSongIntros = { _, _, _ in
        Issue.record("Nothing should load without a jwt")
        return []
      }
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)

      await model.viewAppeared()

      #expect(!model.isLoading)
      #expect(model.showsLoadError)
    }
  }

  @Test
  func testEmptyResultShowsTheEmptyState() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    await withDependencies {
      $0.api.getSongIntros = { _, _, _ in [] }
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)

      await model.viewAppeared()

      #expect(model.showsEmptyState)
      #expect(!model.showsLoadError)
      #expect(!model.isLoading)
    }
  }

  // MARK: - Playback

  @Test
  func testPlayingAnIntroMarksItActiveWithPauseIcon() async {
    let stopped = LockIsolated(0)
    let first = intro("a", createdAt: noonUTC(2026, 12, 8))
    let second = intro("b", createdAt: noonUTC(2026, 12, 1))

    await withDependencies {
      $0.audioPlayer = makePlayer(stopped: stopped)
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)

      await model.playButtonTapped(first)

      #expect(model.isActive(first))
      #expect(!model.isActive(second))
      expectNoDifference(model.playButtonIcon(for: first), "pause")
      expectNoDifference(model.playButtonIcon(for: second), "play")
      expectNoDifference(model.playButtonBackgroundColor(for: first), .playolaRed)
    }
  }

  @Test
  func testPlayingAnIntroStopsTheStationBeforeThePreviewStarts() async {
    let stationPlayer = StationPlayerMock()
    let stopsWhenPreviewStarted = LockIsolated<Int?>(nil)
    let first = intro("a", createdAt: noonUTC(2026, 12, 8))

    await withDependencies {
      $0.stationPlayer = stationPlayer
      $0.audioPlayer.startPlayback = { _, _ in
        let stops = await stationPlayer.stopCalledCount
        stopsWhenPreviewStarted.setValue(stops)
        return PlaybackSession(
          play: {}, pause: {}, stop: {}, seek: { _ in }, cancel: {})
      }
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)

      await model.playButtonTapped(first)

      expectNoDifference(stopsWhenPreviewStarted.value, 1)
    }
  }

  @Test
  func testViewDisappearedStopsPreviewPlayback() async {
    let stopped = LockIsolated(0)
    let first = intro("a", createdAt: noonUTC(2026, 12, 8))

    await withDependencies {
      $0.audioPlayer = makePlayer(stopped: stopped)
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)
      await model.playButtonTapped(first)

      await model.viewDisappeared()

      expectNoDifference(stopped.value, 1)
      #expect(!model.isActive(first))
    }
  }

  @Test
  func testPlaybackErrorPresentsAnAlert() async {
    struct PlaybackFailed: LocalizedError {
      var errorDescription: String? { "Couldn't play that" }
    }
    let first = intro("a", createdAt: noonUTC(2026, 12, 8))

    await withDependencies {
      $0.audioPlayer.startPlayback = { _, _ in throw PlaybackFailed() }
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)

      await model.playButtonTapped(first)

      expectNoDifference(model.presentedAlert, .audioPlaybackError("Couldn't play that"))
    }
  }

  // MARK: - Navigation

  @Test
  func testCloseButtonDismissesTheSheetWithoutOpeningTheRecorder() {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let recorderRequests = LockIsolated(0)
    let model = SongIntrosSheetModel(stationId: "station-1", song: song)
    model.onRecordNewIntro = { recorderRequests.withValue { $0 += 1 } }
    coordinator.presentedSheet = .songIntrosSheet(model)

    model.closeButtonTapped()
    model.dismissed()

    #expect(coordinator.presentedSheet == nil)
    expectNoDifference(recorderRequests.value, 0)
  }

  @Test
  func testRecordNewIntroStopsPreviewAndRequestsTheRecorderOnceDismissed() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let stopped = LockIsolated(0)
    let recorderRequests = LockIsolated(0)
    let first = intro("a", createdAt: noonUTC(2026, 12, 8))

    await withDependencies {
      $0.audioPlayer = makePlayer(stopped: stopped)
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)
      model.onRecordNewIntro = { recorderRequests.withValue { $0 += 1 } }
      coordinator.presentedSheet = .songIntrosSheet(model)
      await model.playButtonTapped(first)

      await model.recordNewIntroButtonTapped()

      expectNoDifference(stopped.value, 1)
      #expect(!model.isActive(first))
      #expect(coordinator.presentedSheet == nil)
      expectNoDifference(recorderRequests.value, 0)

      model.dismissed()

      expectNoDifference(recorderRequests.value, 1)

      model.dismissed()

      expectNoDifference(recorderRequests.value, 1)
    }
  }

  @Test
  func testRecordNewIntroDoubleTappedWhileThePreviewStopsLeavesTheRecorderOpen() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let stopStarted = AsyncStream<Void>.makeStream()
    let stopAllowed = AsyncStream<Void>.makeStream()
    let recorder = RecordIntroPageModel(
      songTitle: "Cheat On Your Man", songArtist: "Bri Bagwell", songImageUrl: nil,
      stationId: "station-1", audioBlockId: "song-1")
    let first = intro("a", createdAt: noonUTC(2026, 12, 8))
    var player = makePlayer(stopped: LockIsolated(0))
    player.startPlayback = { _, _ in
      PlaybackSession(
        play: {}, pause: {},
        stop: {
          stopStarted.continuation.yield()
          for await _ in stopAllowed.stream { break }
        },
        seek: { _ in }, cancel: {})
    }

    await withDependencies {
      $0.audioPlayer = player
    } operation: {
      let model = SongIntrosSheetModel(stationId: "station-1", song: song)
      model.onRecordNewIntro = { coordinator.presentedSheet = .recordIntroPage(recorder) }
      coordinator.presentedSheet = .songIntrosSheet(model)
      await model.playButtonTapped(first)

      let firstTap = Task { await model.recordNewIntroButtonTapped() }
      for await _ in stopStarted.stream { break }
      await model.recordNewIntroButtonTapped()

      expectNoDifference(coordinator.presentedSheet, .songIntrosSheet(model))

      coordinator.presentedSheet = nil
      model.dismissed()
      stopAllowed.continuation.yield()
      await firstTap.value

      expectNoDifference(coordinator.presentedSheet, .recordIntroPage(recorder))
    }
  }
}

//
//  MusicCategoryDetailPageIntrosTests.swift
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
struct MusicCategoryDetailPageIntrosTests {

  private struct ServerError: Error {}

  private let songA = AudioBlock.mockWith(
    id: "a", title: "Whiskey Sunset", artist: "Bri Bagwell",
    imageUrl: URL(string: "https://example.com/a.jpg"))
  private let songB = AudioBlock.mockWith(id: "b", title: "Hard Times", artist: "Charley Crockett")
  private let songC = AudioBlock.mockWith(id: "c", title: "My Boots", artist: "Bri Bagwell")

  private func makeModel() -> MusicCategoryDetailPageModel {
    MusicCategoryDetailPageModel(
      stationId: "station-1", title: "All Songs", songs: [songA, songB, songC])
  }

  // MARK: - Loading counts

  @Test func viewAppearedLoadsIntroCountsFromTheLibrary() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let requested = LockIsolated<[String]?>(nil)

    await withDependencies {
      $0.api.getStationLibrary = { jwt, stationId in
        requested.setValue([jwt, stationId])
        return .mockWith(songIdsWithSongIntros: ["a"], songIntroCounts: ["a": 3])
      }
    } operation: {
      let model = makeModel()

      await model.viewAppeared()

      expectNoDifference(requested.value, ["test-jwt", "station-1"])
      expectNoDifference(model.songIntroCounts, ["a": 3])
    }
  }

  @Test func songsListedWithIntrosButNoCountsShowOne() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    await withDependencies {
      $0.api.getStationLibrary = { _, _ in
        .mockWith(songIdsWithSongIntros: ["a"], songIntroCounts: nil)
      }
    } operation: {
      let model = makeModel()

      await model.viewAppeared()

      expectNoDifference(model.introCount(for: songA), 1)
      expectNoDifference(model.introCount(for: songB), 0)
    }
  }

  @Test func mixedResponseNormalizesMissingAndZeroCountsToOne() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    await withDependencies {
      $0.api.getStationLibrary = { _, _ in
        .mockWith(songIdsWithSongIntros: ["a", "b", "c"], songIntroCounts: ["a": 3, "c": 0])
      }
    } operation: {
      let model = makeModel()

      await model.viewAppeared()

      expectNoDifference(model.songIntroCounts, ["a": 3, "b": 1, "c": 1])
    }
  }

  @Test func failedLoadLeavesCountsEmptyShowsNoAlertAndReportsOnce() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let reportedTags = LockIsolated<[[String: String]]>([])

    await withDependencies {
      $0.api.getStationLibrary = { _, _ in throw ServerError() }
      $0.errorReporting.reportError = { _, tags in reportedTags.withValue { $0.append(tags) } }
    } operation: {
      let model = makeModel()

      await model.viewAppeared()

      expectNoDifference(model.songIntroCounts, [:])
      #expect(model.presentedAlert == nil)
      expectNoDifference(reportedTags.value.count, 1)
      expectNoDifference(reportedTags.value.first?["operation"], "getStationLibrary")
    }
  }

  @Test func failedRefreshClearsCountsAndALaterRefreshRestoresThem() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let shouldFail = LockIsolated(false)

    await withDependencies {
      $0.api.getStationLibrary = { _, _ in
        if shouldFail.value { throw ServerError() }
        return .mockWith(songIdsWithSongIntros: ["a"], songIntroCounts: ["a": 2])
      }
    } operation: {
      let model = makeModel()

      await model.viewAppeared()
      expectNoDifference(model.songIntroCounts, ["a": 2])

      shouldFail.setValue(true)
      await model.viewAppeared()
      expectNoDifference(model.songIntroCounts, [:])
      expectNoDifference(model.introCountBadgeOpacity(for: songA), 0)

      await model.introsButtonTapped(songA)
      guard case .recordIntroPage(let recorder) = coordinator.presentedSheet else {
        Issue.record("Expected recordIntroPage while counts are unavailable")
        return
      }
      expectNoDifference(recorder.audioBlockId, "a")

      shouldFail.setValue(false)
      await model.viewAppeared()
      expectNoDifference(model.songIntroCounts, ["a": 2])
    }
  }

  @Test func cancelledLoadLeavesCountsUnchangedAndReportsNothing() async {
    struct RequestExplicitlyCancelled: Error {}
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    await withDependencies {
      $0.api.getStationLibrary = { _, _ in
        withUnsafeCurrentTask { $0?.cancel() }
        throw RequestExplicitlyCancelled()
      }
      $0.errorReporting.reportError = { _, _ in
        Issue.record("A cancelled load must not be reported")
      }
    } operation: {
      let model = makeModel()
      model.songIntroCounts = ["a": 2]

      await Task { await model.viewAppeared() }.value

      expectNoDifference(model.songIntroCounts, ["a": 2])
    }
  }

  @Test func networkFailureIsNotReported() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    await withDependencies {
      $0.api.getStationLibrary = { _, _ in throw URLError(.notConnectedToInternet) }
      $0.errorReporting.reportError = { _, _ in
        Issue.record("A network failure must not be reported")
      }
    } operation: {
      let model = makeModel()

      await model.viewAppeared()

      expectNoDifference(model.songIntroCounts, [:])
      #expect(model.presentedAlert == nil)
    }
  }

  // MARK: - View helpers

  @Test func badgeIsHiddenWithoutACountAndShowsTheCount() {
    let model = makeModel()
    model.songIntroCounts = ["b": 2]

    expectNoDifference(model.introCountBadgeOpacity(for: songA), 0)
    expectNoDifference(model.introCountBadgeOpacity(for: songB), 1)
    expectNoDifference(model.introCountBadgeText(for: songB), "2")
    expectNoDifference(model.introsButtonLabel, "Intros")
  }

  @Test func accessibilityLabelNamesTheSongAndTheCount() {
    let model = makeModel()

    expectNoDifference(
      model.introsButtonAccessibilityLabel(for: songA), "Intros for Whiskey Sunset")

    model.songIntroCounts = ["a": 3]

    expectNoDifference(
      model.introsButtonAccessibilityLabel(for: songA), "Intros for Whiskey Sunset, 3 recorded")
  }

  // MARK: - Intros button

  @Test func introsButtonOnASongWithNoIntrosOpensTheRecorder() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let model = makeModel()

    await model.introsButtonTapped(songA)

    guard case .recordIntroPage(let recorder) = coordinator.presentedSheet else {
      Issue.record("Expected recordIntroPage")
      return
    }
    expectNoDifference(recorder.audioBlockId, "a")
    expectNoDifference(recorder.songTitle, "Whiskey Sunset")
    expectNoDifference(recorder.songArtist, "Bri Bagwell")
    expectNoDifference(recorder.stationId, "station-1")
  }

  @Test func introsButtonOnASongWithIntrosOpensTheSongIntrosSheet() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let model = makeModel()
    model.songIntroCounts = ["b": 2]

    await model.introsButtonTapped(songB)

    guard case .songIntrosSheet(let sheet) = coordinator.presentedSheet else {
      Issue.record("Expected songIntrosSheet")
      return
    }
    expectNoDifference(sheet.song.id, "b")
    expectNoDifference(sheet.stationId, "station-1")
  }

  @Test func uploadCompletedBumpsThatSongsCount() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let model = makeModel()

    await model.introsButtonTapped(songA)
    guard case .recordIntroPage(let recorder) = coordinator.presentedSheet else {
      Issue.record("Expected recordIntroPage")
      return
    }

    recorder.onUploadCompleted?()

    expectNoDifference(model.introCount(for: songA), 1)
    expectNoDifference(model.introCount(for: songB), 0)
  }

  @Test func recordNewIntroFromTheSheetOpensARecorderThatBumpsTheCount() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let model = makeModel()
    model.songIntroCounts = ["b": 2]

    await model.introsButtonTapped(songB)
    guard case .songIntrosSheet(let sheet) = coordinator.presentedSheet else {
      Issue.record("Expected songIntrosSheet")
      return
    }

    sheet.onRecordNewIntro()

    guard case .recordIntroPage(let recorder) = coordinator.presentedSheet else {
      Issue.record("Expected recordIntroPage")
      return
    }
    expectNoDifference(recorder.audioBlockId, "b")

    recorder.onUploadCompleted?()

    expectNoDifference(model.introCount(for: songB), 3)
  }

  @Test func introsButtonStopsThePlayingPreviewBeforeOpeningTheRecorder() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let stopStarted = AsyncStream<Void>.makeStream()
    let stopAllowed = AsyncStream<Void>.makeStream()

    await withDependencies {
      $0.audioPlayer = slowStoppingPlayer(
        stopStarted: stopStarted.continuation, stopAllowed: stopAllowed.stream)
    } operation: {
      let model = MusicCategoryDetailPageModel(
        stationId: "station-1", title: "All Songs", songs: [streamedSong])
      await model.playButtonTapped(streamedSong)
      #expect(model.isActive(streamedSong))

      let tap = Task { await model.introsButtonTapped(streamedSong) }
      for await _ in stopStarted.stream { break }
      #expect(coordinator.presentedSheet == nil)

      stopAllowed.continuation.yield()
      await tap.value

      #expect(!model.isActive(streamedSong))
      guard case .recordIntroPage(let recorder) = coordinator.presentedSheet else {
        Issue.record("Expected recordIntroPage")
        return
      }
      expectNoDifference(recorder.audioBlockId, "a")
    }
  }

  private let streamedSong = AudioBlock.mockWith(
    id: "a", title: "Whiskey Sunset", durationMS: 18_000,
    downloadUrl: URL(string: "https://example.com/a.mp3"))

  /// A player whose preview stop suspends until `stopAllowed` yields, like a remote stream's seek.
  private func slowStoppingPlayer(
    stopStarted: AsyncStream<Void>.Continuation, stopAllowed: AsyncStream<Void>
  ) -> AudioPlayerClient {
    AudioPlayerClient(
      loadFile: { _ in }, play: {}, pause: {}, stop: {}, seek: { _ in },
      currentTime: { 0 }, duration: { 18 }, isPlaying: { true },
      startPlayback: { _, onStateChange in
        await onStateChange(PlaybackState(currentTime: 0, duration: 18, isPlaying: true))
        return PlaybackSession(
          play: {}, pause: {},
          stop: {
            stopStarted.yield()
            for await _ in stopAllowed { break }
          },
          seek: { _ in }, cancel: {})
      }
    )
  }

  @Test func introsTappedAgainWhileThePreviewStopsOpensOnlyTheFirstSheet() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let stopStarted = AsyncStream<Void>.makeStream()
    let stopAllowed = AsyncStream<Void>.makeStream()

    await withDependencies {
      $0.audioPlayer = slowStoppingPlayer(
        stopStarted: stopStarted.continuation, stopAllowed: stopAllowed.stream)
    } operation: {
      let model = MusicCategoryDetailPageModel(
        stationId: "station-1", title: "All Songs", songs: [streamedSong, songB])
      await model.playButtonTapped(streamedSong)

      let firstTap = Task { await model.introsButtonTapped(streamedSong) }
      for await _ in stopStarted.stream { break }
      await model.introsButtonTapped(songB)
      stopAllowed.continuation.yield()
      await firstTap.value

      guard case .recordIntroPage(let recorder) = coordinator.presentedSheet else {
        Issue.record("Expected recordIntroPage")
        return
      }
      expectNoDifference(recorder.audioBlockId, "a")

      await model.introsButtonTapped(songB)
      guard case .recordIntroPage(let still) = coordinator.presentedSheet else {
        Issue.record("Expected recordIntroPage")
        return
      }
      #expect(still === recorder)
    }
  }

  @Test func leavingThePageWhileThePreviewStopsOpensNothing() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let stopStarted = AsyncStream<Void>.makeStream()
    let stopAllowed = AsyncStream<Void>.makeStream()

    await withDependencies {
      $0.audioPlayer = slowStoppingPlayer(
        stopStarted: stopStarted.continuation, stopAllowed: stopAllowed.stream)
    } operation: {
      let model = MusicCategoryDetailPageModel(
        stationId: "station-1", title: "All Songs", songs: [streamedSong])
      await model.playButtonTapped(streamedSong)

      let tap = Task { await model.introsButtonTapped(streamedSong) }
      for await _ in stopStarted.stream { break }
      await model.viewDisappeared()
      stopAllowed.continuation.yield()
      await tap.value

      #expect(coordinator.presentedSheet == nil)
    }
  }
}

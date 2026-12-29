import AVFoundation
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
struct TapePageTests {
  private let downloadedFile = URL(filePath: "/tmp/downloaded-tape.mp4")

  // MARK: - Appearing

  @Test
  func testViewAppearedStopsTheStationThenConfiguresAudioThenPlays() async {
    let events = LockIsolated<[String]>([])
    let model = withDependencies {
      $0.stationPlayer = RecordingStationPlayer(events: events)
      $0.audioSessionCoordinator = AudioSessionCoordinator(
        session: RecordingAudioSession(events: events))
    } operation: {
      TapePageModel(tape: .mockWith(), player: RecordingPlayer(events: events))
    }

    await model.viewAppeared()

    expectNoDifference(events.value, ["stop", "configure", "play"])
  }

  @Test
  func testViewAppearedDoesNotDownloadTheVideo() async {
    @Shared(.auth) var auth = Auth(jwt: "jwt")
    let events = LockIsolated<[String]>([])
    let model = withDependencies {
      $0.stationPlayer = RecordingStationPlayer(events: events)
      $0.api.markTapeSeen = { _, _ in events.withValue { $0.append("seen") } }
      $0.tapeVideoDownloader.download = { [downloadedFile] _, _ in
        Issue.record("Opening the screen must not download the video")
        return downloadedFile
      }
    } operation: {
      TapePageModel(tape: .mockWith(), player: RecordingPlayer(events: events))
    }

    await model.viewAppeared()

    expectNoDifference(events.value, ["stop", "play", "seen"])
  }

  @Test
  func testViewAppearedTwiceMarksSeenOnce() async {
    @Shared(.auth) var auth = Auth(jwt: "jwt")
    let seen = LockIsolated<[String]>([])
    let model = makeModel(
      markTapeSeen: { _, tapeId in seen.withValue { $0.append(tapeId) } })

    await model.viewAppeared()
    model.viewDisappeared()
    await model.viewAppeared()

    expectNoDifference(seen.value, ["tape-1"])
  }

  @Test
  func testViewAppearedTracksTapeViewed() async {
    let tape = Tape.mockWith()
    let tracked = LockIsolated<[AnalyticsEvent]>([])
    let model = makeModel(tape: tape, tracked: tracked)

    await model.viewAppeared()

    expectNoDifference(
      tracked.value, [.tapeViewed(tapeId: tape.id, stationId: tape.stationId)])
  }

  @Test
  func testViewAppearedMarksAnUnseenTapeSeen() async {
    @Shared(.auth) var auth = Auth(jwt: "jwt")
    let calls = LockIsolated<[[String]]>([])
    let model = makeModel(
      tape: .mockWith(id: "tape-9", seenAt: nil),
      markTapeSeen: { jwt, tapeId in calls.withValue { $0.append([jwt, tapeId]) } })

    await model.viewAppeared()

    expectNoDifference(calls.value, [["jwt", "tape-9"]])
  }

  @Test
  func testViewAppearedDoesNotMarkAnAlreadySeenTape() async {
    @Shared(.auth) var auth = Auth(jwt: "jwt")
    let calls = LockIsolated(0)
    let model = makeModel(
      tape: .mockWith(seenAt: Date(timeIntervalSince1970: 1_797_100_000)),
      markTapeSeen: { _, _ in calls.withValue { $0 += 1 } })

    await model.viewAppeared()

    #expect(calls.value == 0)
  }

  @Test
  func testMarkTapeSeenFailureIsReportedUnlessItIsANetworkError() async {
    @Shared(.auth) var auth = Auth(jwt: "jwt")
    let reports = LockIsolated<[String?]>([])
    let failing = makeModel(
      markTapeSeen: { _, _ in throw TapeTestError() }, reports: reports)
    let offline = makeModel(
      markTapeSeen: { _, _ in throw URLError(.notConnectedToInternet) }, reports: reports)

    await failing.viewAppeared()
    expectNoDifference(reports.value, ["markTapeSeen"])

    await offline.viewAppeared()
    expectNoDifference(reports.value, ["markTapeSeen"])
  }

  // MARK: - Display

  @Test
  func testTitleAndMetaComeFromTheTapesStation() {
    @Shared(.stationLists) var stationLists = tapeStationLists(visibility: .hidden)
    let model = makeModel()

    #expect(model.navigationTitle == "Reckless Kelly")
    #expect(model.metaText.hasPrefix("Reckless Radio · "))
  }

  // MARK: - Sharing the link

  @Test
  func testShareLinkButtonTappedPresentsOnlyTheLink() async throws {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let tape = Tape.mockWith()
    let downloads = LockIsolated(0)
    let tracked = LockIsolated<[AnalyticsEvent]>([])
    let model = makeModel(
      tape: tape,
      download: { [downloadedFile] _, _ in
        downloads.withValue { $0 += 1 }
        return downloadedFile
      }, tracked: tracked)

    await model.shareLinkButtonTapped()

    let sheet = try #require(shareSheet(in: coordinator))
    expectNoDifference(sheet.links, [tape.shareUrl])
    expectNoDifference(sheet.items, [])
    #expect(sheet.onCompleted != nil)
    #expect(downloads.value == 0)
    expectNoDifference(
      tracked.value, [.tapeLinkShareTapped(tapeId: tape.id, stationId: tape.stationId)])
  }

  @Test
  func testShareLinkButtonTappedIgnoresTapsWhileTheShareSheetIsPresented() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let tape = Tape.mockWith()
    let tracked = LockIsolated<[AnalyticsEvent]>([])
    let model = makeModel(tape: tape, tracked: tracked)

    await model.shareLinkButtonTapped()
    await model.shareLinkButtonTapped()

    expectNoDifference(
      tracked.value, [.tapeLinkShareTapped(tapeId: tape.id, stationId: tape.stationId)])
  }

  @Test
  func testCompletedShareTracksTapeLinkSharedWithItsDestination() async throws {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let tape = Tape.mockWith()
    let tracked = LockIsolated<[AnalyticsEvent]>([])
    let model = makeModel(tape: tape, tracked: tracked)
    await model.shareLinkButtonTapped()
    let onCompleted = try #require(shareSheet(in: coordinator)?.onCompleted)

    await onCompleted("com.apple.UIKit.activity.Message", true)

    expectNoDifference(
      tracked.value,
      [
        .tapeLinkShareTapped(tapeId: tape.id, stationId: tape.stationId),
        .tapeLinkShared(
          tapeId: tape.id, stationId: tape.stationId,
          destination: "com.apple.UIKit.activity.Message"),
      ])
  }

  @Test
  func testCancelledShareTracksNoTapeLinkShared() async throws {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let tape = Tape.mockWith()
    let tracked = LockIsolated<[AnalyticsEvent]>([])
    let model = makeModel(tape: tape, tracked: tracked)
    await model.shareLinkButtonTapped()
    let onCompleted = try #require(shareSheet(in: coordinator)?.onCompleted)

    await onCompleted(nil, false)

    expectNoDifference(
      tracked.value, [.tapeLinkShareTapped(tapeId: tape.id, stationId: tape.stationId)])
  }

  // MARK: - Saving the video

  @Test
  func testSaveVideoDownloadsSavesAndShowsTheSavedToast() async {
    let tape = Tape.mockWith()
    let saved = LockIsolated<[URL]>([])
    let toasts = LockIsolated<[PlayolaToast]>([])
    let tracked = LockIsolated<[AnalyticsEvent]>([])
    let model = makeModel(
      tape: tape, saveVideo: { url in saved.withValue { $0.append(url) } },
      toasts: toasts, tracked: tracked)

    await model.saveVideoButtonTapped()

    expectNoDifference(saved.value, [downloadedFile])
    expectNoDifference(toasts.value.map(\.message), ["Saved to Photos"])
    expectNoDifference(toasts.value.map(\.buttonTitle), ["OK"])
    expectNoDifference(
      tracked.value, [.tapeVideoSaved(tapeId: tape.id, stationId: tape.stationId)])
    #expect(model.presentedAlert == nil)
  }

  @Test
  func testSaveVideoRemovesTheDownloadedFileAfterSaving() async {
    let events = LockIsolated<[String]>([])
    let model = makeModel(
      saveVideo: { url in events.withValue { $0.append("save:\(url.path)") } },
      remove: { url in events.withValue { $0.append("remove:\(url.path)") } })

    await model.saveVideoButtonTapped()

    expectNoDifference(
      events.value, ["save:\(downloadedFile.path)", "remove:\(downloadedFile.path)"])
  }

  @Test
  func testSaveVideoRemovesTheDownloadedFileWhenSavingFails() async {
    let events = LockIsolated<[String]>([])
    let model = makeModel(
      saveVideo: { url in
        events.withValue { $0.append("save:\(url.path)") }
        throw CocoaError(.fileReadCorruptFile)
      },
      remove: { url in events.withValue { $0.append("remove:\(url.path)") } })

    await model.saveVideoButtonTapped()

    expectNoDifference(
      events.value, ["save:\(downloadedFile.path)", "remove:\(downloadedFile.path)"])
  }

  @Test
  func testSaveVideoReportsCleanupFailureWithoutFailingTheSave() async {
    let reports = LockIsolated<[String?]>([])
    let toasts = LockIsolated<[PlayolaToast]>([])
    let model = makeModel(
      remove: { _ in throw CocoaError(.fileWriteNoPermission) },
      reports: reports,
      toasts: toasts)

    await model.viewAppeared()
    await model.saveVideoButtonTapped()

    expectNoDifference(reports.value, ["tapeVideoCleanup"])
    expectNoDifference(toasts.value.map(\.message), ["Saved to Photos"])
    #expect(model.presentedAlert == nil)
  }

  @Test
  func testSaveVideoIgnoresMissingFileDuringCleanup() async {
    let reports = LockIsolated<[String?]>([])
    let model = makeModel(
      remove: { _ in throw CocoaError(.fileNoSuchFile) },
      reports: reports)

    await model.saveVideoButtonTapped()

    expectNoDifference(reports.value, [])
  }

  @Test
  func testSaveVideoShowsSavingStateAndIgnoresTapsWhileSaving() async {
    let gate = AsyncGate()
    let downloads = LockIsolated(0)
    let model = makeModel(download: { [downloadedFile] _, _ in
      downloads.withValue { $0 += 1 }
      await gate.wait()
      return downloadedFile
    })
    #expect(model.saveVideoButtonTitle == "Save video")
    #expect(model.saveIconOpacity == 1)
    #expect(model.saveSpinnerOpacity == 0)
    #expect(model.saveButtonOpacity == 1)
    #expect(!model.isSaveButtonDisabled)

    let save = Task { await model.saveVideoButtonTapped() }
    while downloads.value == 0 { await Task.yield() }

    #expect(model.saveVideoButtonTitle == "Saving video…")
    #expect(model.saveIconOpacity == 0)
    #expect(model.saveSpinnerOpacity == 1)
    #expect(model.saveButtonOpacity == 0.6)
    #expect(model.isSaveButtonDisabled)

    await model.saveVideoButtonTapped()
    #expect(downloads.value == 1)

    await gate.open()
    await save.value

    #expect(downloads.value == 1)
    #expect(model.saveVideoButtonTitle == "Save video")
    #expect(!model.isSaveButtonDisabled)
  }

  @Test
  func testSaveVideoWithPhotosAccessDeniedShowsTheSettingsAlertAndDoesNotDownload() async {
    let downloads = LockIsolated(0)
    let model = makeModel(
      photosAccess: .denied,
      download: { [downloadedFile] _, _ in
        downloads.withValue { $0 += 1 }
        return downloadedFile
      })

    await model.viewAppeared()
    await model.saveVideoButtonTapped()

    #expect(model.presentedAlert == .photosAccessDenied)
    #expect(model.presentedAlert?.primaryButtonText == "Cancel")
    #expect(model.presentedAlert?.secondaryButtonText == "Open Settings")
    #expect(model.presentedAlert?.dismissButton == nil)
    #expect(model.presentedAlert?.secondaryAction != nil)
    #expect(downloads.value == 0)
    #expect(!model.isSavingVideo)
  }

  @Test
  func testSaveVideoDownloadFailureShowsTheAlertAndTheNextTapRetries() async {
    let downloads = LockIsolated(0)
    let reports = LockIsolated<[String?]>([])
    let toasts = LockIsolated<[PlayolaToast]>([])
    let model = makeModel(
      download: { [downloadedFile] _, _ in
        let attempt = downloads.withValue {
          $0 += 1
          return $0
        }
        guard attempt > 1 else { throw TapeTestError() }
        return downloadedFile
      }, reports: reports, toasts: toasts)

    await model.viewAppeared()
    await model.saveVideoButtonTapped()

    #expect(model.presentedAlert == .tapeSaveFailed)
    #expect(!model.isSavingVideo)
    expectNoDifference(reports.value, ["tapeVideoSave"])
    expectNoDifference(toasts.value, [])

    await model.saveVideoButtonTapped()

    #expect(downloads.value == 2)
    expectNoDifference(toasts.value.map(\.message), ["Saved to Photos"])
  }

  @Test
  func testSaveVideoFailureWhileTheShareSheetIsOpenShowsAToastInsteadOfTheAlert() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let gate = AsyncGate()
    let toasts = LockIsolated<[PlayolaToast]>([])
    let model = makeModel(
      download: { _, _ in
        await gate.wait()
        throw TapeTestError()
      }, toasts: toasts)
    await model.viewAppeared()

    let save = Task { await model.saveVideoButtonTapped() }
    while !model.isSavingVideo { await Task.yield() }
    await model.shareLinkButtonTapped()
    await gate.open()
    await save.value

    #expect(model.presentedAlert == nil)
    expectNoDifference(toasts.value.map(\.message), ["Couldn't save this tape"])
    #expect(shareSheet(in: coordinator) != nil)
  }

  @Test
  func testSaveVideoSaveFailureShowsTheAlertAndIsReported() async {
    let reports = LockIsolated<[String?]>([])
    let toasts = LockIsolated<[PlayolaToast]>([])
    let model = makeModel(
      saveVideo: { _ in throw CocoaError(.fileReadCorruptFile) },
      reports: reports, toasts: toasts)

    await model.viewAppeared()
    await model.saveVideoButtonTapped()

    #expect(model.presentedAlert == .tapeSaveFailed)
    expectNoDifference(reports.value, ["tapeVideoSave"])
    expectNoDifference(toasts.value, [])
  }

  @Test
  func testSaveVideoNetworkFailureShowsTheAlertWithoutReporting() async {
    let reports = LockIsolated<[String?]>([])
    let model = makeModel(
      download: { _, _ in throw URLError(.networkConnectionLost) }, reports: reports)

    await model.viewAppeared()
    await model.saveVideoButtonTapped()

    #expect(model.presentedAlert == .tapeSaveFailed)
    expectNoDifference(reports.value, [])
  }

  @Test
  func testSaveVideoCancelledShowsNoAlertAndIsNotReported() async {
    let reports = LockIsolated<[String?]>([])
    let model = makeModel(download: { _, _ in throw CancellationError() }, reports: reports)

    await model.viewAppeared()
    await model.saveVideoButtonTapped()

    #expect(model.presentedAlert == nil)
    #expect(!model.isSavingVideo)
    expectNoDifference(reports.value, [])
  }

  // MARK: - Leaving

  @Test
  func testLeavingWhileSavingShowsNoAlert() async {
    let gate = AsyncGate()
    let model = makeModel(download: { _, _ in
      await gate.wait()
      throw TapeTestError()
    })
    await model.viewAppeared()

    let save = Task { await model.saveVideoButtonTapped() }
    while !model.isSavingVideo { await Task.yield() }
    model.viewDisappeared()
    await gate.open()
    await save.value

    #expect(model.presentedAlert == nil)
    #expect(!model.isSavingVideo)
  }

  @Test
  func testLeavingWhileSavingStillSavesAndShowsTheToast() async {
    let gate = AsyncGate()
    let saved = LockIsolated<[URL]>([])
    let toasts = LockIsolated<[PlayolaToast]>([])
    let model = makeModel(
      download: { [downloadedFile] _, _ in
        await gate.wait()
        return downloadedFile
      },
      saveVideo: { url in saved.withValue { $0.append(url) } },
      toasts: toasts)
    await model.viewAppeared()

    let save = Task { await model.saveVideoButtonTapped() }
    while !model.isSavingVideo { await Task.yield() }
    model.viewDisappeared()
    await gate.open()
    await save.value

    expectNoDifference(saved.value, [downloadedFile])
    expectNoDifference(toasts.value.map(\.message), ["Saved to Photos"])
  }

  @Test
  func testBackButtonTappedPopsThePath() {
    @Shared(.activeTab) var activeTab: MainContainerModel.ActiveTab = .yourLibrary
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let model = makeModel()
    coordinator.push(.tapePage(model))

    model.backButtonTapped()

    #expect(coordinator.yourLibraryPath.isEmpty)
  }

  // MARK: - Helpers

  private func shareSheet(in coordinator: MainContainerNavigationCoordinator) -> ShareSheetModel? {
    guard case .share(let sheet) = coordinator.presentedSheet else { return nil }
    return sheet
  }

  private func makeModel(
    tape: Tape = .mockWith(),
    markTapeSeen: @escaping @Sendable (String, String) async throws -> Void = { _, _ in },
    photosAccess: PhotoLibraryAccess = .granted,
    download: (@Sendable (URL, String) async throws -> URL)? = nil,
    saveVideo: @escaping @Sendable (URL) async throws -> Void = { _ in },
    remove: @escaping @Sendable (URL) throws -> Void = { _ in },
    reports: LockIsolated<[String?]> = LockIsolated([]),
    toasts: LockIsolated<[PlayolaToast]> = LockIsolated([]),
    tracked: LockIsolated<[AnalyticsEvent]> = LockIsolated([])
  ) -> TapePageModel {
    withDependencies {
      $0.stationPlayer = StationPlayerMock.mockStoppedPlayer()
      $0.api.markTapeSeen = markTapeSeen
      $0.errorReporting.reportError = { _, tags in
        reports.withValue { $0.append(tags["endpoint"]) }
      }
      $0.tapeVideoDownloader.download =
        download ?? { [downloadedFile] _, _ in downloadedFile }
      $0.tapeVideoDownloader.remove = remove
      $0.photoLibrary.requestAddAccess = { photosAccess }
      $0.photoLibrary.saveVideo = saveVideo
      $0.toast.show = { toast in toasts.withValue { $0.append(toast) } }
      $0.analytics.track = { event in tracked.withValue { $0.append(event) } }
    } operation: {
      TapePageModel(tape: tape, player: RecordingPlayer(events: LockIsolated([])))
    }
  }
}

func tapeStationLists(
  visibility: StationListItemVisibility = .visible
) -> IdentifiedArrayOf<StationList> {
  [
    .mockArtistList(items: [
      APIStationItem(
        sortOrder: 0,
        visibility: visibility,
        station: .mockWith(
          id: "station-1", name: "Reckless Radio", curatorName: "Reckless Kelly"),
        urlStation: nil)
    ])
  ]
}

private struct TapeTestError: Error {}

private final class RecordingPlayer: AVPlayer, @unchecked Sendable {
  private let events: LockIsolated<[String]>

  init(events: LockIsolated<[String]>) {
    self.events = events
    super.init()
  }

  override func play() {
    events.withValue { $0.append("play") }
  }
}

private final class RecordingStationPlayer: StationPlayerMock {
  private let events: LockIsolated<[String]>

  init(events: LockIsolated<[String]>) {
    self.events = events
    super.init()
  }

  override func stop() {
    events.withValue { $0.append("stop") }
  }
}

private struct RecordingAudioSession: AudioSessionProtocol {
  let events: LockIsolated<[String]>

  func setCategory(
    _ category: AVAudioSession.Category, mode: AVAudioSession.Mode,
    policy: AVAudioSession.RouteSharingPolicy, options: AVAudioSession.CategoryOptions
  ) throws {}

  func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws {
    events.withValue { $0.append("configure") }
  }
}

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
      $0.tapeVideoDownloader.download = { [downloadedFile] _, _ in downloadedFile }
    } operation: {
      TapePageModel(tape: .mockWith(), player: RecordingPlayer(events: events))
    }

    await model.viewAppeared()

    expectNoDifference(events.value, ["stop", "configure", "play"])
  }

  @Test
  func testViewAppearedTwiceDownloadsAndMarksSeenOnce() async {
    @Shared(.auth) var auth = Auth(jwt: "jwt")
    let downloads = LockIsolated<[String]>([])
    let seen = LockIsolated<[String]>([])
    let model = makeModel(
      markTapeSeen: { _, tapeId in seen.withValue { $0.append(tapeId) } },
      download: { [downloadedFile] _, tapeId in
        downloads.withValue { $0.append(tapeId) }
        return downloadedFile
      })

    await model.viewAppeared()
    model.viewDisappeared()
    await model.viewAppeared()
    await model.shareButtonTapped()

    expectNoDifference(downloads.value, ["tape-1"])
    expectNoDifference(seen.value, ["tape-1"])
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

  // MARK: - Sharing

  @Test
  func testShareButtonTappedPresentsTheVideoFileAndLink() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let tape = Tape.mockWith()
    let model = makeModel(tape: tape)

    await model.viewAppeared()
    await model.shareButtonTapped()

    expectNoDifference(
      coordinator.presentedSheet,
      .share(
        ShareSheetModel(items: [tape.shareUrl.absoluteString], fileURLs: [downloadedFile])))
    #expect(!model.isPreparingShare)
  }

  @Test
  func testShareButtonShowsPreparingAndIgnoresTapsWhileDownloading() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let gate = AsyncGate()
    let downloads = LockIsolated(0)
    let model = makeModel(download: { [downloadedFile] _, _ in
      downloads.withValue { $0 += 1 }
      await gate.wait()
      return downloadedFile
    })
    await model.viewAppeared()
    #expect(model.shareButtonTitle == "Share this tape")

    let share = Task { await model.shareButtonTapped() }
    await waitUntilPreparing(model)

    #expect(model.isPreparingShare)
    #expect(model.isShareButtonDisabled)
    #expect(model.shareButtonTitle == "Preparing video…")
    #expect(model.spinnerOpacity == 1)
    #expect(model.shareIconOpacity == 0)
    #expect(model.shareButtonOpacity == 0.6)

    await model.shareButtonTapped()
    #expect(coordinator.presentedSheet == nil)

    await gate.open()
    await share.value

    #expect(downloads.value == 1)
    #expect(model.shareButtonTitle == "Share this tape")
    #expect(coordinator.presentedSheet != nil)
  }

  @Test
  func testDownloadFailureShowsAnAlertAndTheNextTapRetries() async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let downloads = LockIsolated(0)
    let reports = LockIsolated<[String?]>([])
    let model = makeModel(
      download: { [downloadedFile] _, _ in
        let attempt = downloads.withValue {
          $0 += 1
          return $0
        }
        guard attempt > 1 else { throw TapeTestError() }
        return downloadedFile
      }, reports: reports)

    await model.viewAppeared()
    await model.shareButtonTapped()

    #expect(model.presentedAlert == .tapeDownloadFailed)
    #expect(!model.isPreparingShare)
    #expect(coordinator.presentedSheet == nil)
    expectNoDifference(reports.value, ["tapeVideoDownload"])

    await model.shareButtonTapped()

    #expect(downloads.value == 2)
    #expect(coordinator.presentedSheet != nil)
  }

  @Test
  func testNetworkDownloadFailureShowsTheAlertWithoutReporting() async {
    let reports = LockIsolated<[String?]>([])
    let model = makeModel(
      download: { _, _ in throw URLError(.networkConnectionLost) }, reports: reports)

    await model.viewAppeared()
    await model.shareButtonTapped()

    #expect(model.presentedAlert == .tapeDownloadFailed)
    expectNoDifference(reports.value, [])
  }

  @Test
  func testCancelledDownloadShowsNoAlertAndIsNotReported() async {
    let reports = LockIsolated<[String?]>([])
    let model = makeModel(download: { _, _ in throw CancellationError() }, reports: reports)

    await model.viewAppeared()
    await model.shareButtonTapped()

    #expect(model.presentedAlert == nil)
    #expect(!model.isPreparingShare)
    expectNoDifference(reports.value, [])
  }

  @Test(arguments: [true, false])
  func testLeavingWhilePreparingPresentsNothing(downloadSucceeds: Bool) async {
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let gate = AsyncGate()
    let model = makeModel(download: { [downloadedFile] _, _ in
      await gate.wait()
      guard downloadSucceeds else { throw TapeTestError() }
      return downloadedFile
    })
    await model.viewAppeared()

    let share = Task { await model.shareButtonTapped() }
    await waitUntilPreparing(model)
    model.viewDisappeared()
    await gate.open()
    await share.value

    #expect(coordinator.presentedSheet == nil)
    #expect(model.presentedAlert == nil)
    #expect(!model.isPreparingShare)
  }

  // MARK: - Leaving

  @Test(arguments: [true, false])
  func testLeavingWhilePreparingCancelsTheDownloadOnlyWhenPopped(isPopped: Bool) async {
    @Shared(.activeTab) var activeTab: MainContainerModel.ActiveTab = .yourLibrary
    @Shared(.mainContainerNavigationCoordinator) var coordinator =
      MainContainerNavigationCoordinator()
    let gate = AsyncGate()
    let isCancelled = LockIsolated(false)
    let model = makeModel(download: { [downloadedFile] _, _ in
      await gate.wait()
      isCancelled.setValue(Task.isCancelled)
      return downloadedFile
    })
    coordinator.push(.tapePage(model))
    await model.viewAppeared()

    let share = Task { await model.shareButtonTapped() }
    await waitUntilPreparing(model)
    if isPopped { model.backButtonTapped() }
    model.viewDisappeared()
    await gate.open()
    await share.value

    #expect(isCancelled.value == isPopped)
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

  private func makeModel(
    tape: Tape = .mockWith(),
    markTapeSeen: @escaping @Sendable (String, String) async throws -> Void = { _, _ in },
    download: (@Sendable (URL, String) async throws -> URL)? = nil,
    reports: LockIsolated<[String?]> = LockIsolated([])
  ) -> TapePageModel {
    withDependencies {
      $0.stationPlayer = StationPlayerMock.mockStoppedPlayer()
      $0.api.markTapeSeen = markTapeSeen
      $0.errorReporting.reportError = { _, tags in
        reports.withValue { $0.append(tags["endpoint"]) }
      }
      $0.tapeVideoDownloader.download =
        download ?? { [downloadedFile] _, _ in downloadedFile }
    } operation: {
      TapePageModel(tape: tape, player: RecordingPlayer(events: LockIsolated([])))
    }
  }

  private func waitUntilPreparing(_ model: TapePageModel) async {
    while !model.isPreparingShare { await Task.yield() }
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

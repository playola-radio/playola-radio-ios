//
//  IntroUploadServiceTests.swift
//  PlayolaRadio
//

import Clocks
import ConcurrencyExtras
import CustomDump
import Dependencies
import Foundation
import PlayolaPlayer
import Testing

@testable import PlayolaRadio

private func presignedResponse(s3Key: String = "intros/station/uuid.m4a")
  -> IntroPresignedURLResponse
{
  IntroPresignedURLResponse(
    presignedUrl: URL(string: "https://intake.s3.amazonaws.com/test.m4a")!,
    s3Key: s3Key
  )
}

private let savedIntro = AudioBlock.mockWith(id: "intro-1", title: "Intro: Bohemian Rhapsody")

@Suite(.freshSharedState)
@MainActor
struct IntroUploadServiceTests {

  private let testStationId = "test-station-id"
  private let testSongId = "song-audio-block-id"

  private struct UploadFailed: Error {}
  private struct PollFailed: Error {}

  private func makeTempFile(_ name: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("\(UUID().uuidString)-\(name)")
    try Data([0, 1, 2]).write(to: url)
    return url
  }

  private var testURL: URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("test.wav")
  }

  @Test
  func testStatusesAdvanceThroughTrimmingUploadingProcessingSavingCompleted() async throws {
    let clock = TestClock()
    let statusChanges = LockIsolated<[IntroUploadStatus]>([])
    let polls = LockIsolated(0)

    let service = withDependencies {
      $0.continuousClock = clock
      $0.audioConverter = .testValue
      $0.api.getIntroPresignedURL = { _, _, _ in presignedResponse() }
      $0.api.uploadToS3 = { _, _, _, _ in }
      $0.api.getIntroStatus = { _, s3Key in
        let poll = polls.withValue {
          $0 += 1
          return $0
        }
        return VoicetrackStatusResponse(ready: poll >= 3, s3Key: s3Key)
      }
      $0.api.createIntro = { _, _, _, _, _ in savedIntro }
    } operation: {
      IntroUploadService.liveValue
    }

    let recordingURL = testURL
    let stationId = testStationId
    let songId = testSongId
    let result = LockIsolated<Result<Void, any Error>?>(nil)
    await withMainSerialExecutor {
      let upload = Task {
        try await service.uploadIntro(
          "test-jwt-token", recordingURL, 0, 5, stationId, songId
        ) { status in
          statusChanges.withValue { $0.append(status) }
        }
      }
      await clock.advance(by: .seconds(4))
      let uploadResult = await upload.result
      result.setValue(uploadResult)
    }
    try #require(result.value).get()

    expectNoDifference(
      statusChanges.value,
      [.trimming, .uploading(progress: 0), .processing, .saving, .completed]
    )
    expectNoDifference(polls.value, 3)
  }

  @Test
  func testStillProcessingAtTheCapThrowsATimeoutAndNeverCreatesTheIntro() async throws {
    let clock = TestClock()

    let service = withDependencies {
      $0.continuousClock = clock
      $0.audioConverter = .testValue
      $0.api.getIntroPresignedURL = { _, _, _ in presignedResponse() }
      $0.api.uploadToS3 = { _, _, _, _ in }
      $0.api.getIntroStatus = { _, s3Key in
        VoicetrackStatusResponse(ready: false, s3Key: s3Key)
      }
      $0.api.createIntro = { _, _, _, _, _ in
        Issue.record("An intro that never finished processing must not be created")
        return savedIntro
      }
    } operation: {
      IntroUploadService.liveValue
    }

    let recordingURL = testURL
    let stationId = testStationId
    let songId = testSongId
    let start = clock.now
    await withMainSerialExecutor {
      let upload = Task {
        try await service.uploadIntro(
          "test-jwt-token", recordingURL, 0, 5, stationId, songId
        ) { _ in }
      }
      await clock.run()

      await #expect(throws: IntroProcessingTimedOut.self) {
        try await upload.value
      }
    }
    expectNoDifference(start.duration(to: clock.now), .seconds(120))
  }

  @Test
  func testTimeSpentWaitingOnPollsCountsTowardTheCap() async throws {
    let clock = TestClock()

    let service = withDependencies {
      $0.continuousClock = clock
      $0.audioConverter = .testValue
      $0.api.getIntroPresignedURL = { _, _, _ in presignedResponse() }
      $0.api.uploadToS3 = { _, _, _, _ in }
      $0.api.getIntroStatus = { _, s3Key in
        try await clock.sleep(for: .seconds(50))
        return VoicetrackStatusResponse(ready: false, s3Key: s3Key)
      }
      $0.api.createIntro = { _, _, _, _, _ in
        Issue.record("An intro that never finished processing must not be created")
        return savedIntro
      }
    } operation: {
      IntroUploadService.liveValue
    }

    let recordingURL = testURL
    let stationId = testStationId
    let songId = testSongId
    let start = clock.now
    await withMainSerialExecutor {
      let upload = Task {
        try await service.uploadIntro(
          "test-jwt-token", recordingURL, 0, 5, stationId, songId
        ) { _ in }
      }
      await clock.run()

      await #expect(throws: IntroProcessingTimedOut.self) {
        try await upload.value
      }
    }
    expectNoDifference(start.duration(to: clock.now), .seconds(120))
  }

  @Test
  func testAPollErrorFailsTheUploadImmediately() async throws {
    let clock = TestClock()
    let polls = LockIsolated(0)

    let service = withDependencies {
      $0.continuousClock = clock
      $0.audioConverter = .testValue
      $0.api.getIntroPresignedURL = { _, _, _ in presignedResponse() }
      $0.api.uploadToS3 = { _, _, _, _ in }
      $0.api.getIntroStatus = { _, _ in
        polls.withValue { $0 += 1 }
        throw PollFailed()
      }
      $0.api.createIntro = { _, _, _, _, _ in
        Issue.record("Nothing should be created after a failed poll")
        return savedIntro
      }
    } operation: {
      IntroUploadService.liveValue
    }

    let start = clock.now
    await #expect(throws: PollFailed.self) {
      try await service.uploadIntro(
        "test-jwt-token", testURL, 0, 5, testStationId, testSongId
      ) { _ in }
    }
    expectNoDifference(polls.value, 1)
    expectNoDifference(start.duration(to: clock.now), .zero)
  }

  @Test
  func testPresignedURLRequestAlwaysCarriesTheConstantFilename() async throws {
    let capturedStationId = LockIsolated<String?>(nil)
    let capturedFilename = LockIsolated<String?>(nil)

    let service = withDependencies {
      $0.continuousClock = TestClock()
      $0.audioConverter = .testValue
      $0.api.getIntroPresignedURL = { _, stationId, filename in
        capturedStationId.setValue(stationId)
        capturedFilename.setValue(filename)
        return presignedResponse()
      }
      $0.api.uploadToS3 = { _, _, _, _ in }
      $0.api.getIntroStatus = { _, s3Key in VoicetrackStatusResponse(ready: true, s3Key: s3Key) }
      $0.api.createIntro = { _, _, _, _, _ in savedIntro }
    } operation: {
      IntroUploadService.liveValue
    }

    try await service.uploadIntro(
      "test-jwt-token", testURL, 0, 5, testStationId, testSongId
    ) { _ in }

    expectNoDifference(capturedStationId.value, testStationId)
    expectNoDifference(capturedFilename.value, "take.m4a")
  }

  @Test
  func testPollsAndCreatesWithTheReturnedKeyDurationAndSong() async throws {
    let polledKey = LockIsolated<String?>(nil)
    let created = LockIsolated<[String]?>(nil)

    let service = withDependencies {
      $0.continuousClock = TestClock()
      $0.audioConverter = .testValue
      $0.api.getIntroPresignedURL = { _, _, _ in presignedResponse(s3Key: "intros/s/key.m4a") }
      $0.api.uploadToS3 = { _, _, _, _ in }
      $0.api.getIntroStatus = { _, s3Key in
        polledKey.setValue(s3Key)
        return VoicetrackStatusResponse(ready: true, s3Key: s3Key)
      }
      $0.api.createIntro = { jwt, stationId, s3Key, durationMS, songId in
        created.setValue([jwt, stationId, s3Key, "\(durationMS)", songId])
        return savedIntro
      }
    } operation: {
      IntroUploadService.liveValue
    }

    try await service.uploadIntro(
      "test-jwt-token", testURL, 0, 5, testStationId, testSongId
    ) { _ in }

    expectNoDifference(polledKey.value, "intros/s/key.m4a")
    expectNoDifference(
      created.value,
      ["test-jwt-token", testStationId, "intros/s/key.m4a", "15000", testSongId]
    )
  }

  @Test
  func testUploadsTheTrimmedExportAndRemovesBothFilesOnSuccess() async throws {
    let wavURL = try makeTempFile("take.wav")
    let m4aURL = try makeTempFile("trimmed.m4a")
    let exportArguments = LockIsolated<[TimeInterval]?>(nil)
    let uploadedFile = LockIsolated<URL?>(nil)

    let service = withDependencies {
      $0.continuousClock = TestClock()
      $0.audioConverter = .testValue
      $0.audioConverter.exportTrimmedM4A = { source, start, end in
        #expect(source == wavURL)
        exportArguments.setValue([start, end])
        return m4aURL
      }
      $0.audioConverter.convertToM4A = { _ in
        Issue.record("Intros must upload the trimmed export, not the whole take")
        return m4aURL
      }
      $0.api.getIntroPresignedURL = { _, _, _ in presignedResponse() }
      $0.api.uploadToS3 = { _, fileURL, _, _ in uploadedFile.setValue(fileURL) }
      $0.api.getIntroStatus = { _, s3Key in VoicetrackStatusResponse(ready: true, s3Key: s3Key) }
      $0.api.createIntro = { _, _, _, _, _ in savedIntro }
    } operation: {
      IntroUploadService.liveValue
    }

    try await service.uploadIntro(
      "test-jwt-token", wavURL, 1.25, 4.5, testStationId, testSongId
    ) { _ in }

    expectNoDifference(exportArguments.value, [1.25, 4.5])
    #expect(uploadedFile.value == m4aURL)
    #expect(!FileManager.default.fileExists(atPath: m4aURL.path))
    #expect(!FileManager.default.fileExists(atPath: wavURL.path))
  }

  @Test
  func testFailedUploadRemovesOnlyTheTempExportAndKeepsTheRecording() async throws {
    let wavURL = try makeTempFile("take.wav")
    let m4aURL = try makeTempFile("trimmed.m4a")
    defer { try? FileManager.default.removeItem(at: wavURL) }

    let service = withDependencies {
      $0.continuousClock = TestClock()
      $0.audioConverter = .testValue
      $0.audioConverter.exportTrimmedM4A = { _, _, _ in m4aURL }
      $0.api.getIntroPresignedURL = { _, _, _ in presignedResponse() }
      $0.api.uploadToS3 = { _, _, _, _ in throw UploadFailed() }
      $0.api.createIntro = { _, _, _, _, _ in
        Issue.record("Nothing should be created after a failed upload")
        return savedIntro
      }
    } operation: {
      IntroUploadService.liveValue
    }

    await #expect(throws: UploadFailed.self) {
      try await service.uploadIntro(
        "test-jwt-token", wavURL, 0, 2, testStationId, testSongId
      ) { _ in }
    }

    #expect(!FileManager.default.fileExists(atPath: m4aURL.path))
    #expect(FileManager.default.fileExists(atPath: wavURL.path))
  }
}

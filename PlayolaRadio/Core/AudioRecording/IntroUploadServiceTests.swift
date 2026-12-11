//
//  IntroUploadServiceTests.swift
//  PlayolaRadio
//

import ConcurrencyExtras
import CustomDump
import Dependencies
import Foundation
import Testing

@testable import PlayolaRadio

private func presignedResponse() -> IntroPresignedURLResponse {
  IntroPresignedURLResponse(
    presignedUrl: URL(string: "https://intake.s3.amazonaws.com/test.m4a")!,
    s3Key: "station/uuid-intro.m4a"
  )
}

@Suite(.freshSharedState)
@MainActor
struct IntroUploadServiceTests {

  private let testStationId = "test-station-id"
  private let testSongTitle = "Bohemian Rhapsody"

  private struct UploadFailed: Error {}

  private func makeTempFile(_ name: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("\(UUID().uuidString)-\(name)")
    try Data([0, 1, 2]).write(to: url)
    return url
  }

  @Test
  func testUploadIntroTransitionsThroughAllStatuses() async throws {
    let statusChanges = LockIsolated<[IntroUploadStatus]>([])
    let testURL = FileManager.default.temporaryDirectory.appendingPathComponent("test.wav")

    let service = withDependencies {
      $0.audioConverter = .testValue
      $0.api.getIntroPresignedURL = { _, _, _ in presignedResponse() }
      $0.api.uploadToS3 = { _, _, _, _ in }
      $0.api.createIntroSourceTape = { _, _, _, _, _, _ in }
    } operation: {
      IntroUploadService.liveValue
    }

    try await service.uploadIntro(
      "test-jwt-token",
      testURL,
      0,
      5,
      testStationId,
      testSongTitle,
      "test-audio-block-id"
    ) { status in
      statusChanges.withValue { $0.append(status) }
    }

    let recordedStatuses = statusChanges.value
    #expect(recordedStatuses.contains(.converting))
    #expect(
      recordedStatuses.contains(where: {
        if case .uploading = $0 { return true }
        return false
      }))
    #expect(recordedStatuses.contains(.registering))
    #expect(recordedStatuses.contains(.completed))
  }

  @Test
  func testUploadIntroPassesCorrectStationIdAndFilename() async throws {
    let capturedStationId = LockIsolated<String?>(nil)
    let capturedFilename = LockIsolated<String?>(nil)
    let testURL = FileManager.default.temporaryDirectory.appendingPathComponent("test.wav")

    let service = withDependencies {
      $0.audioConverter = .testValue
      $0.api.getIntroPresignedURL = { _, stationId, filename in
        capturedStationId.setValue(stationId)
        capturedFilename.setValue(filename)
        return presignedResponse()
      }
      $0.api.uploadToS3 = { _, _, _, _ in }
      $0.api.createIntroSourceTape = { _, _, _, _, _, _ in }
    } operation: {
      IntroUploadService.liveValue
    }

    try await service.uploadIntro(
      "test-jwt-token",
      testURL,
      0,
      5,
      testStationId,
      testSongTitle,
      "test-audio-block-id"
    ) { _ in }

    #expect(capturedStationId.value == testStationId)
    #expect(capturedFilename.value == "Bohemian Rhapsody.m4a")
  }

  @Test
  func testUploadIntroPassesCorrectDataToCreateSourceTape() async throws {
    let capturedS3Key = LockIsolated<String?>(nil)
    let capturedName = LockIsolated<String?>(nil)
    let capturedDurationMS = LockIsolated<Int?>(nil)
    let capturedAudioBlockId = LockIsolated<String?>(nil)
    let testURL = FileManager.default.temporaryDirectory.appendingPathComponent("test.wav")

    let service = withDependencies {
      $0.audioConverter = .testValue
      $0.api.getIntroPresignedURL = { _, _, _ in presignedResponse() }
      $0.api.uploadToS3 = { _, _, _, _ in }
      $0.api.createIntroSourceTape = { _, _, s3Key, name, durationMS, audioBlockId in
        capturedS3Key.setValue(s3Key)
        capturedName.setValue(name)
        capturedDurationMS.setValue(durationMS)
        capturedAudioBlockId.setValue(audioBlockId)
      }
    } operation: {
      IntroUploadService.liveValue
    }

    try await service.uploadIntro(
      "test-jwt-token",
      testURL,
      0,
      5,
      testStationId,
      testSongTitle,
      "test-audio-block-id"
    ) { _ in }

    #expect(capturedS3Key.value == "station/uuid-intro.m4a")
    #expect(capturedName.value == "Bohemian Rhapsody")
    #expect(capturedDurationMS.value == 15000)
    #expect(capturedAudioBlockId.value == "test-audio-block-id")
  }

  @Test
  func testUploadsTheTrimmedExportAndRemovesBothFilesOnSuccess() async throws {
    let wavURL = try makeTempFile("take.wav")
    let m4aURL = try makeTempFile("trimmed.m4a")
    let exportArguments = LockIsolated<[TimeInterval]?>(nil)
    let uploadedFile = LockIsolated<URL?>(nil)

    let service = withDependencies {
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
      $0.api.createIntroSourceTape = { _, _, _, _, _, _ in }
    } operation: {
      IntroUploadService.liveValue
    }

    try await service.uploadIntro(
      "test-jwt-token", wavURL, 1.25, 4.5, testStationId, testSongTitle, "block"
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
      $0.audioConverter = .testValue
      $0.audioConverter.exportTrimmedM4A = { _, _, _ in m4aURL }
      $0.api.getIntroPresignedURL = { _, _, _ in presignedResponse() }
      $0.api.uploadToS3 = { _, _, _, _ in throw UploadFailed() }
      $0.api.createIntroSourceTape = { _, _, _, _, _, _ in
        Issue.record("Nothing should be registered after a failed upload")
      }
    } operation: {
      IntroUploadService.liveValue
    }

    await #expect(throws: UploadFailed.self) {
      try await service.uploadIntro(
        "test-jwt-token", wavURL, 0, 2, testStationId, testSongTitle, "block"
      ) { _ in }
    }

    #expect(!FileManager.default.fileExists(atPath: m4aURL.path))
    #expect(FileManager.default.fileExists(atPath: wavURL.path))
  }
}

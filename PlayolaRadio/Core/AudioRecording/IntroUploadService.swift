//
//  IntroUploadService.swift
//  PlayolaRadio
//

import Dependencies
import Foundation
import PlayolaPlayer

enum IntroUploadStatus: Equatable {
  case trimming
  case uploading(progress: Double)
  case processing
  case saving
  case completed(AudioBlock)
}

/// The server didn't finish normalizing the upload within `IntroUploadService.maxProcessingWait`.
struct IntroProcessingTimedOut: LocalizedError, Equatable {
  var errorDescription: String? {
    "Your intro is taking too long to process. Please try again."
  }
}

struct IntroUploadService: Sendable {
  /// Every upload asks for a presigned URL with this name; the song title never reaches the body.
  static let uploadFilename = "take.m4a"
  static let processingPollInterval: Duration = .seconds(2)
  static let maxProcessingWait: Duration = .seconds(120)

  var uploadIntro:
    @Sendable (
      _ jwtToken: String,
      _ recordingURL: URL,
      _ trimStart: TimeInterval,
      _ trimEnd: TimeInterval,
      _ stationId: String,
      _ songAudioBlockId: String,
      _ onStatusChange: @escaping @MainActor @Sendable (IntroUploadStatus) -> Void
    ) async throws -> AudioBlock
}

// MARK: - Live Implementation

extension IntroUploadService: DependencyKey {
  static var liveValue: IntroUploadService {
    @Dependency(\.audioConverter) var audioConverter
    @Dependency(\.api) var api
    @Dependency(\.continuousClock) var clock

    return IntroUploadService(
      uploadIntro: {
        jwtToken, recordingURL, trimStart, trimEnd, stationId, songAudioBlockId, onStatusChange in
        // Step 1: Export the selected range of the .wav to .m4a
        await onStatusChange(.trimming)
        let m4aURL = try await audioConverter.exportTrimmedM4A(recordingURL, trimStart, trimEnd)
        defer { try? FileManager.default.removeItem(at: m4aURL) }
        let durationMS = try await audioConverter.getDuration(m4aURL)

        // Step 2: Get a fresh presigned URL (a retry never reuses a key)
        await onStatusChange(.uploading(progress: 0))
        let presignedResponse = try await api.getIntroPresignedURL(
          jwtToken,
          stationId,
          uploadFilename
        )

        // Step 3: Upload to S3
        try await api.uploadToS3(
          presignedResponse.presignedUrl,
          m4aURL,
          "audio/mp4"
        ) { progress in
          Task { @MainActor in
            onStatusChange(.uploading(progress: progress))
          }
        }

        // Step 4: Wait for loudness normalization. A failed poll or the cap fails the upload.
        await onStatusChange(.processing)
        var waited: Duration = .zero
        while !(try await api.getIntroStatus(jwtToken, presignedResponse.s3Key).ready) {
          guard waited < maxProcessingWait else { throw IntroProcessingTimedOut() }
          try await clock.sleep(for: processingPollInterval)
          waited += processingPollInterval
        }

        // Step 5: Create the intro
        try Task.checkCancellation()
        await onStatusChange(.saving)
        let intro = try await api.createIntro(
          jwtToken,
          stationId,
          presignedResponse.s3Key,
          durationMS,
          songAudioBlockId
        )

        // Step 6: The take is safely saved; only now is the source recording expendable.
        // On any failure above it stays on disk so review can still play it and retry.
        try? FileManager.default.removeItem(at: recordingURL)

        await onStatusChange(.completed(intro))
        return intro
      }
    )
  }
}

// MARK: - Test Implementation

extension IntroUploadService: TestDependencyKey {
  static var testValue: IntroUploadService {
    IntroUploadService(
      uploadIntro: { _, _, _, _, _, _, onStatusChange in
        let intro = AudioBlock.mockWith()
        await onStatusChange(.completed(intro))
        return intro
      }
    )
  }
}

// MARK: - Dependency Values

extension DependencyValues {
  var introUploadService: IntroUploadService {
    get { self[IntroUploadService.self] }
    set { self[IntroUploadService.self] = newValue }
  }
}

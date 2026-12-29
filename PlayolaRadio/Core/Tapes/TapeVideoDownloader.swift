import Dependencies
import DependenciesMacros
import Foundation

@DependencyClient
struct TapeVideoDownloader: Sendable {
  /// Downloads a tape's MP4 to a unique temporary file and returns that file's URL.
  var download: @Sendable (_ videoUrl: URL, _ tapeId: String) async throws -> URL
  var remove: @Sendable (_ fileURL: URL) throws -> Void
}

extension TapeVideoDownloader: TestDependencyKey {
  static let testValue = TapeVideoDownloader()
}

extension DependencyValues {
  var tapeVideoDownloader: TapeVideoDownloader {
    get { self[TapeVideoDownloader.self] }
    set { self[TapeVideoDownloader.self] = newValue }
  }
}

extension TapeVideoDownloader: DependencyKey {
  static var liveValue: Self {
    Self(
      download: { videoUrl, tapeId in
        let (downloadedFile, response) = try await URLSession.shared.download(from: videoUrl)
        guard let httpResponse = response as? HTTPURLResponse,
          (200..<300).contains(httpResponse.statusCode)
        else { throw URLError(.badServerResponse) }

        let destination = FileManager.default.temporaryDirectory
          .appendingPathComponent("\(tapeId)-\(UUID().uuidString).mp4")
        try FileManager.default.moveItem(at: downloadedFile, to: destination)
        return destination
      },
      remove: { fileURL in
        try FileManager.default.removeItem(at: fileURL)
      }
    )
  }
}

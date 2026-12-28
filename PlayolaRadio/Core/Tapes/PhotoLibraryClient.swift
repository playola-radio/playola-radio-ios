import Dependencies
import DependenciesMacros
import Foundation
import Photos

enum PhotoLibraryAccess: Equatable, Sendable {
  case granted
  case denied
}

@DependencyClient
struct PhotoLibraryClient: Sendable {
  /// Asks for permission to add to Photos; iOS prompts only the first time.
  var requestAddAccess: @Sendable () async -> PhotoLibraryAccess = { .denied }

  /// Adds the video file at `fileURL` to Photos.
  var saveVideo: @Sendable (_ fileURL: URL) async throws -> Void
}

extension PhotoLibraryClient: TestDependencyKey {
  static let testValue = PhotoLibraryClient()
}

extension DependencyValues {
  var photoLibrary: PhotoLibraryClient {
    get { self[PhotoLibraryClient.self] }
    set { self[PhotoLibraryClient.self] = newValue }
  }
}

extension PhotoLibraryClient: DependencyKey {
  static var liveValue: Self {
    Self(
      requestAddAccess: {
        switch await PHPhotoLibrary.requestAuthorization(for: .addOnly) {
        case .authorized, .limited: .granted
        default: .denied
        }
      },
      saveVideo: { fileURL in
        let didCreateAsset = LockIsolated(false)
        try await PHPhotoLibrary.shared().performChanges {
          let canReadVideo =
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL) != nil
          didCreateAsset.setValue(canReadVideo)
        }
        // A file Photos can't read gives no request, and the change block still succeeds.
        guard didCreateAsset.value else { throw CocoaError(.fileReadCorruptFile) }
      }
    )
  }
}

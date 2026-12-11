//
//  DemoHarness.swift
//  PlayolaRadio
//

#if DEBUG
  import Dependencies
  import IssueReporting
  import SwiftUI

  @MainActor
  struct DemoHarness: View {
    private static var cachedModel: MainContainerModel?

    static func bootstrap(_ scene: DemoScene) {
      IssueReporters.current = [DemoIssueReporter.stderr]
      let controller = DemoSceneController(scene: scene)
      controller.seedSharedState()
      DemoArtworkCache.preseed()
      let api = controller.apiClient()
      prepareDependencies {
        $0.api = api
        $0.analytics = .noop
        $0.appRating.shouldShowRatingPrompt = { _ in false }
        $0.pushNotifications.registerForRemoteNotifications = {}
        $0.audioRecorder = .demo(clock: ContinuousClock())
        $0.audioPlayer = .demo(clock: ContinuousClock(), duration: 12)
        $0.voicetrackUploadService = .demo(clock: ContinuousClock(), result: .mockWith())
      }
    }

    private let model: MainContainerModel

    init() {
      if let cached = Self.cachedModel {
        model = cached
      } else {
        let built = MainContainerModel()
        Self.cachedModel = built
        model = built
      }
    }

    var body: some View {
      MainContainer(model: model)
        .preferredColorScheme(.dark)
        .onAppear { TouchIndicatorOverlay.install() }
    }
  }
#endif

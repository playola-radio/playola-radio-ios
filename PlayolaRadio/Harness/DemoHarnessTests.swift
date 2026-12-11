//
//  DemoHarnessTests.swift
//  PlayolaRadio
//

#if DEBUG
  import Dependencies
  import Foundation
  import Sharing
  import Testing

  @testable import PlayolaRadio

  @Suite(.freshSharedState)
  @MainActor
  struct DemoHarnessTests {
    @Test(arguments: DemoScene.allCases)
    func sceneSeedsAndBuildsRootModel(scene: DemoScene) {
      let controller = DemoSceneController(scene: scene)
      controller.seedSharedState()
      let api = controller.apiClient()

      let model = withDependencies {
        $0.api = api
        $0.analytics = .noop
      } operation: {
        MainContainerModel()
      }

      #expect(
        model.mainContainerNavigationCoordinator.appMode
          == .broadcasting(stationId: HarnessFixtures.recklessStationId))
    }

    @Test
    func demoStrictCoversEveryAPIClientEndpoint() {
      let labels = Set(
        Mirror(reflecting: APIClient()).children.compactMap(\.label).map {
          $0.hasPrefix("_") ? String($0.dropFirst()) : $0
        })
      let names = Set(APIClient.demoEndpointNames)

      #expect(labels.subtracting(names).isEmpty)
      #expect(names.subtracting(labels).isEmpty)
    }
  }
#endif

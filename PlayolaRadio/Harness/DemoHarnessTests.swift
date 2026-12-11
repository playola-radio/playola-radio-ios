//
//  DemoHarnessTests.swift
//  PlayolaRadio
//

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
  func demoStrictWrapsEveryDefaultedEndpoint() {
    let labels = Set(Mirror(reflecting: APIClient()).children.compactMap(\.label))
    let missing = APIClient.demoEndpointNames.filter {
      !labels.contains($0) && !labels.contains("_\($0)")
    }
    #expect(missing.isEmpty)
    #expect(!APIClient.demoEndpointNames.isEmpty)
  }
}

//
//  DemoSceneControllerTests.swift
//  PlayolaRadio
//

#if DEBUG
  import ConcurrencyExtras
  import Dependencies
  import Foundation
  import Sharing
  import Testing

  @testable import PlayolaRadio

  @Suite(.freshSharedState)
  @MainActor
  struct DemoSceneControllerTests {
    @Test
    func seedsBroadcastingMode() {
      let controller = DemoSceneController(scene: .dashboard)
      controller.seedSharedState()

      @Shared(.mainContainerNavigationCoordinator) var coordinator
      #expect(coordinator.appMode == .broadcasting(stationId: HarnessFixtures.recklessStationId))
      @Shared(.activeTab) var activeTab
      #expect(activeTab == .artistDashboard)
    }

    @Test
    func scheduledEventFires() async {
      await withMainSerialExecutor {
        let clock = TestClock()
        let controller = withDependencies {
          $0.continuousClock = clock
        } operation: {
          DemoSceneController(scene: .dashboard)
        }
        var fired = false

        let task = controller.scheduleEvent(after: 5) { fired = true }
        await clock.advance(by: .seconds(5))
        await task.value

        #expect(fired)
      }
    }

    @Test
    func unstubbedEndpointReportsDemoIssue() async {
      let controller = DemoSceneController(scene: .dashboard)
      let api = controller.apiClient()
      let lines = await DemoIssueReporter.capturingLines {
        _ = try? await api.getAppVersionRequirements()
      }

      #expect(lines.contains { $0.hasPrefix(DemoIssueReporter.marker) })
    }
  }
#endif

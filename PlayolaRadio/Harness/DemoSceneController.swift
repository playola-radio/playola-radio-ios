//
//  DemoSceneController.swift
//  PlayolaRadio
//

#if DEBUG
  import Dependencies
  import Foundation
  import Sharing

  @MainActor
  class DemoSceneController {
    let scene: DemoScene
    let fixtures = HarnessFixtures()

    @Dependency(\.continuousClock) private var clock

    init(scene: DemoScene) {
      self.scene = scene
    }

    // MARK: - Seeding

    func seedSharedState() {
      fixtures.seedSharedState(
        activeTab: activeTab,
        broadcastingStationId: HarnessFixtures.recklessStationId,
        giveawayFeed: [])
    }

    private var activeTab: MainContainerModel.ActiveTab {
      switch scene {
      case .dashboard: .artistDashboard
      }
    }

    // MARK: - API

    func apiClient() -> APIClient {
      var api = APIClient.demoStrict()
      fixtures.stubLaunchEndpoints(into: &api, giveawayFeed: [])
      switch scene {
      case .dashboard: stubDashboard(into: &api)
      }
      return api
    }

    // MARK: - Timed events

    @discardableResult
    func scheduleEvent(
      after seconds: Double, _ event: @MainActor @escaping () -> Void
    ) -> Task<Void, Never> {
      let clock = clock
      return Task { @MainActor in
        do {
          try await clock.sleep(for: .seconds(seconds))
        } catch {
          return
        }
        event()
      }
    }
  }
#endif

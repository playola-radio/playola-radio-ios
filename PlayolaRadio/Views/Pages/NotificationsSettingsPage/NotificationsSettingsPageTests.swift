//
//  NotificationsSettingsPageTests.swift
//  PlayolaRadio
//
//  Created by Claude on 1/2/26.
//

import ConcurrencyExtras
import CustomDump
import Dependencies
import Foundation
import IdentifiedCollections
import PlayolaPlayer
import Sharing
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
@MainActor
struct NotificationsSettingsPageTests {
  @Test
  func testViewAppearedLoadsSubscriptions() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let mockSubs = [
      mockSubscriptionWithStation(stationId: "station-1", isSubscribed: true)
    ]

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in mockSubs }
    } operation: {
      let model = NotificationsSettingsPageModel()

      await model.viewAppeared()

      #expect(model.stationItems.count == 2)
      #expect(model.isSubscribed(stationId: "station-1"))
      #expect(!model.isSubscribed(stationId: "station-2"))
    }
  }

  @Test
  func testViewAppearedShowsAlertOnError() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in
        throw APIError.dataNotValid
      }
    } operation: {
      let model = NotificationsSettingsPageModel()

      await model.viewAppeared()

      #expect(model.presentedAlert != nil)
    }
  }

  @Test
  func testStationItemsShowsAllStations() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let mockSubs = [
      mockSubscriptionWithStation(stationId: "station-1", isSubscribed: true)
    ]

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in mockSubs }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      #expect(model.stationItems.count == 2)

      let station1Item = model.stationItems.first { $0.station.id == "station-1" }
      let station2Item = model.stationItems.first { $0.station.id == "station-2" }

      #expect(station1Item != nil)
      #expect(station2Item != nil)
      #expect(station1Item?.isSubscribed ?? false)
      #expect(!(station2Item?.isSubscribed ?? true))
    }
  }

  @Test
  func testStationItemStatusTextForNotSubscribed() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in [] }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      let item = model.stationItems.first
      #expect(item?.statusText == "Not subscribed")
      #expect(!(item?.isSubscribed ?? true))
    }
  }

  @Test
  func testAllNotificationsEnabledWhenAllSubscribed() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let mockSubs = [
      mockSubscriptionWithStation(stationId: "station-1", isSubscribed: true),
      mockSubscriptionWithStation(stationId: "station-2", isSubscribed: true),
    ]

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in mockSubs }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      #expect(model.allNotificationsEnabled)
    }
  }

  @Test
  func testAllNotificationsDisabledWhenSomeUnsubscribed() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let mockSubs = [
      mockSubscriptionWithStation(stationId: "station-1", isSubscribed: true),
      mockSubscriptionWithStation(stationId: "station-2", isSubscribed: false),
    ]

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in mockSubs }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      #expect(!model.allNotificationsEnabled)
      #expect(model.someNotificationsEnabled)
    }
  }

  @Test
  func testToggleSubscriptionCallsUnsubscribeWhenSubscribed() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let mockSubs = [
      mockSubscriptionWithStation(stationId: "station-1", isSubscribed: true)
    ]
    let unsubscribeCalled = LockIsolated(false)
    let unsubscribedStationId = LockIsolated<String?>(nil)

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in mockSubs }
      $0.api.unsubscribeFromStationNotifications = { _, stationId in
        unsubscribeCalled.setValue(true)
        unsubscribedStationId.setValue(stationId)
        return Self.mockSubscription(stationId: stationId, isSubscribed: false)
      }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      await model.toggleSubscription(for: "station-1")

      #expect(unsubscribeCalled.value)
      #expect(unsubscribedStationId.value == "station-1")
    }
  }

  @Test
  func testToggleSubscriptionCallsSubscribeWhenNotSubscribed() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let subscribeCalled = LockIsolated(false)
    let subscribedStationId = LockIsolated<String?>(nil)

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in [] }
      $0.api.subscribeToStationNotifications = { _, stationId in
        subscribeCalled.setValue(true)
        subscribedStationId.setValue(stationId)
        return Self.mockSubscription(stationId: stationId, isSubscribed: true)
      }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      await model.toggleSubscription(for: "station-1")

      #expect(subscribeCalled.value)
      #expect(subscribedStationId.value == "station-1")
    }
  }

  @Test
  func testToggleSubscriptionShowsAlertOnError() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let mockSubs = [
      mockSubscriptionWithStation(stationId: "station-1", isSubscribed: true)
    ]

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in mockSubs }
      $0.api.unsubscribeFromStationNotifications = { _, _ in
        throw APIError.dataNotValid
      }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()
      model.presentedAlert = nil

      await model.toggleSubscription(for: "station-1")

      #expect(model.presentedAlert != nil)
    }
  }

  @Test
  func testInactiveStationsAreFilteredOut() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationListsWithInactiveStation()

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in [] }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      #expect(model.stationItems.count == 2)
      #expect(model.stationItems.first { $0.station.id == "station-1" } != nil)
      #expect(model.stationItems.first { $0.station.id == "station-2" } != nil)
      #expect(model.stationItems.first { $0.station.id == "inactive-station" } == nil)
    }
  }

  @Test
  func testStationsAreSortedByCuratorName() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationListsUnsorted()

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in [] }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      #expect(model.stationItems.count == 3)
      #expect(model.stationItems[0].station.curatorName == "Alice")
      #expect(model.stationItems[1].station.curatorName == "Bob")
      #expect(model.stationItems[2].station.curatorName == "Charlie")
    }
  }

  @Test
  func testViewAppearedReportsLoadFailureWithEndpointTag() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let reports = LockIsolated<[String]>([])

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in throw APIError.dataNotValid }
      $0.errorReporting.reportError = { _, tags in
        reports.withValue { $0.append(tags["endpoint"] ?? "") }
      }
    } operation: {
      let model = NotificationsSettingsPageModel()

      await model.viewAppeared()

      expectNoDifference(reports.value, ["getPushNotificationSubscriptions"])
      expectNoDifference(model.presentedAlert, .loadSubscriptionsErrorAlert)
    }
  }

  @Test
  func testToggleSubscriptionReportsSubscribeFailureWithEndpointTag() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let reports = LockIsolated<[String]>([])

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in [] }
      $0.api.subscribeToStationNotifications = { _, _ in throw APIError.dataNotValid }
      $0.errorReporting.reportError = { _, tags in
        reports.withValue { $0.append(tags["endpoint"] ?? "") }
      }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      await model.toggleSubscription(for: "station-1")

      expectNoDifference(reports.value, ["subscribeToStationNotifications"])
      expectNoDifference(model.presentedAlert, .toggleSubscriptionErrorAlert)
    }
  }

  @Test
  func testToggleSubscriptionReportsUnsubscribeFailureWithEndpointTag() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let mockSubs = [mockSubscriptionWithStation(stationId: "station-1", isSubscribed: true)]
    let reports = LockIsolated<[String]>([])

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in mockSubs }
      $0.api.unsubscribeFromStationNotifications = { _, _ in throw APIError.dataNotValid }
      $0.errorReporting.reportError = { _, tags in
        reports.withValue { $0.append(tags["endpoint"] ?? "") }
      }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      await model.toggleSubscription(for: "station-1")

      expectNoDifference(reports.value, ["unsubscribeFromStationNotifications"])
      expectNoDifference(model.presentedAlert, .toggleSubscriptionErrorAlert)
    }
  }

  @Test
  func testToggleAllNotificationsReportsSubscribeFailureWithEndpointTag() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let reports = LockIsolated<[String]>([])

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in [] }
      $0.api.subscribeToStationNotifications = { _, _ in throw APIError.dataNotValid }
      $0.errorReporting.reportError = { _, tags in
        reports.withValue { $0.append(tags["endpoint"] ?? "") }
      }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      await model.toggleAllNotifications()

      expectNoDifference(reports.value, ["subscribeToStationNotifications"])
      expectNoDifference(model.presentedAlert, .toggleSubscriptionErrorAlert)
    }
  }

  @Test
  func testToggleAllNotificationsReportsUnsubscribeFailureWithEndpointTag() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let mockSubs = [
      mockSubscriptionWithStation(stationId: "station-1", isSubscribed: true),
      mockSubscriptionWithStation(stationId: "station-2", isSubscribed: true),
    ]
    let reports = LockIsolated<[String]>([])

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in mockSubs }
      $0.api.unsubscribeFromStationNotifications = { _, _ in throw APIError.dataNotValid }
      $0.errorReporting.reportError = { _, tags in
        reports.withValue { $0.append(tags["endpoint"] ?? "") }
      }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      await model.toggleAllNotifications()

      expectNoDifference(reports.value, ["unsubscribeFromStationNotifications"])
    }
  }

  @Test
  func testViewAppearedDoesNotReportConnectivityFailure() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let reportCount = LockIsolated(0)

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in throw URLError(.notConnectedToInternet) }
      $0.errorReporting.reportError = { _, _ in reportCount.withValue { $0 += 1 } }
    } operation: {
      let model = NotificationsSettingsPageModel()

      await model.viewAppeared()

      expectNoDifference(reportCount.value, 0)
      expectNoDifference(model.presentedAlert, .loadSubscriptionsErrorAlert)
    }
  }

  @Test
  func testViewAppearedDoesNotReportCancellation() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let reportCount = LockIsolated(0)

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in throw CancellationError() }
      $0.errorReporting.reportError = { _, _ in reportCount.withValue { $0 += 1 } }
    } operation: {
      let model = NotificationsSettingsPageModel()

      await model.viewAppeared()

      expectNoDifference(reportCount.value, 0)
    }
  }

  // MARK: - Analytics

  @Test
  func toggleSubscriptionTracksStationNotificationsSubscribed() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let capturedEvents = LockIsolated<[AnalyticsEvent]>([])

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in [] }
      $0.api.subscribeToStationNotifications = { _, stationId in
        Self.mockSubscription(stationId: stationId, isSubscribed: true)
      }
      $0.analytics.track = { event in capturedEvents.withValue { $0.append(event) } }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      await model.toggleSubscription(for: "station-1")

      expectNoDifference(
        capturedEvents.value,
        [.stationNotificationsSubscribed(stationId: "station-1", source: "settings")])
    }
  }

  @Test
  func toggleSubscriptionTracksStationNotificationsUnsubscribed() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let mockSubs = [mockSubscriptionWithStation(stationId: "station-1", isSubscribed: true)]
    let capturedEvents = LockIsolated<[AnalyticsEvent]>([])

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in mockSubs }
      $0.api.unsubscribeFromStationNotifications = { _, stationId in
        Self.mockSubscription(stationId: stationId, isSubscribed: false)
      }
      $0.analytics.track = { event in capturedEvents.withValue { $0.append(event) } }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      await model.toggleSubscription(for: "station-1")

      expectNoDifference(
        capturedEvents.value,
        [.stationNotificationsUnsubscribed(stationId: "station-1", source: "settings")])
    }
  }

  @Test
  func toggleAllNotificationsTracksEachStationSubscribed() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    @Shared(.stationLists) var stationLists = mockStationLists()
    let capturedEvents = LockIsolated<[AnalyticsEvent]>([])

    await withDependencies {
      $0.api.getPushNotificationSubscriptions = { _ in [] }
      $0.api.subscribeToStationNotifications = { _, stationId in
        Self.mockSubscription(stationId: stationId, isSubscribed: true)
      }
      $0.analytics.track = { event in capturedEvents.withValue { $0.append(event) } }
    } operation: {
      let model = NotificationsSettingsPageModel()
      await model.viewAppeared()

      await model.toggleAllNotifications()

      expectNoDifference(
        capturedEvents.value,
        [
          .stationNotificationsSubscribed(stationId: "station-1", source: "settings_all"),
          .stationNotificationsSubscribed(stationId: "station-2", source: "settings_all"),
        ])
    }
  }

  // MARK: - Helper Methods

  private func mockStationLists() -> IdentifiedArrayOf<StationList> {
    let now = Date()
    return IdentifiedArray(uniqueElements: [
      StationList(
        id: "test-list",
        name: "Test List",
        slug: "test-list",
        hidden: false,
        sortOrder: 0,
        createdAt: now,
        updatedAt: now,
        items: [
          APIStationItem(
            sortOrder: 0,
            visibility: .visible,
            station: Station.mockWith(id: "station-1", name: "Station 1"),
            urlStation: nil
          ),
          APIStationItem(
            sortOrder: 1,
            visibility: .visible,
            station: Station.mockWith(id: "station-2", name: "Station 2"),
            urlStation: nil
          ),
        ]
      )
    ])
  }

  private func mockStationListsUnsorted() -> IdentifiedArrayOf<StationList> {
    let now = Date()
    return IdentifiedArray(uniqueElements: [
      StationList(
        id: "test-list",
        name: "Test List",
        slug: "test-list",
        hidden: false,
        sortOrder: 0,
        createdAt: now,
        updatedAt: now,
        items: [
          APIStationItem(
            sortOrder: 0,
            visibility: .visible,
            station: Station.mockWith(
              id: "station-charlie", name: "Charlie's Station", curatorName: "Charlie"),
            urlStation: nil
          ),
          APIStationItem(
            sortOrder: 1,
            visibility: .visible,
            station: Station.mockWith(
              id: "station-alice", name: "Alice's Station", curatorName: "Alice"),
            urlStation: nil
          ),
          APIStationItem(
            sortOrder: 2,
            visibility: .visible,
            station: Station.mockWith(id: "station-bob", name: "Bob's Station", curatorName: "Bob"),
            urlStation: nil
          ),
        ]
      )
    ])
  }

  private func mockStationListsWithInactiveStation() -> IdentifiedArrayOf<StationList> {
    let now = Date()
    return IdentifiedArray(uniqueElements: [
      StationList(
        id: "test-list",
        name: "Test List",
        slug: "test-list",
        hidden: false,
        sortOrder: 0,
        createdAt: now,
        updatedAt: now,
        items: [
          APIStationItem(
            sortOrder: 0,
            visibility: .visible,
            station: Station.mockWith(id: "station-1", name: "Station 1"),
            urlStation: nil
          ),
          APIStationItem(
            sortOrder: 1,
            visibility: .visible,
            station: Station.mockWith(id: "station-2", name: "Station 2"),
            urlStation: nil
          ),
          APIStationItem(
            sortOrder: 2,
            visibility: .visible,
            station: Station(
              id: "inactive-station",
              name: "Inactive Station",
              curatorName: "Inactive Curator",
              imageUrl: "https://example.com/image.jpg",
              description: "An inactive station",
              active: false,
              createdAt: now,
              updatedAt: now
            ),
            urlStation: nil
          ),
        ]
      )
    ])
  }

  nonisolated static func mockSubscription(stationId: String, isSubscribed: Bool)
    -> PushNotificationSubscription
  {
    PushNotificationSubscription(
      id: "sub-\(stationId)",
      userId: "user-1",
      stationId: stationId,
      isSubscribed: isSubscribed,
      optedOutAt: isSubscribed ? nil : Date(),
      autoSubscribedAt: nil,
      manualSubscribedAt: isSubscribed ? Date() : nil,
      createdAt: Date(),
      updatedAt: Date()
    )
  }

  private func mockSubscriptionWithStation(stationId: String, isSubscribed: Bool)
    -> PushNotificationSubscriptionWithStation
  {
    PushNotificationSubscriptionWithStation(
      id: "sub-\(stationId)",
      userId: "user-1",
      stationId: stationId,
      isSubscribed: isSubscribed,
      optedOutAt: isSubscribed ? nil : Date(),
      autoSubscribedAt: nil,
      manualSubscribedAt: isSubscribed ? Date() : nil,
      createdAt: Date(),
      updatedAt: Date(),
      station: Station.mockWith(id: stationId, name: "Station \(stationId)")
    )
  }
}

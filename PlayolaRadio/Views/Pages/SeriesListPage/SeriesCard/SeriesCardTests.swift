//
//  SeriesCardTests.swift
//  PlayolaRadio
//

import ConcurrencyExtras
import CustomDump
import Dependencies
import Foundation
import PlayolaPlayer
import Sharing
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
@MainActor
struct SeriesCardModelTests {
  @Test
  func testRemindMeTappedCallsSubscribeAPI() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let subscribeCalled = LockIsolated(false)
    let subscribedStationId = LockIsolated<String?>(nil)

    await withDependencies {
      $0.api.subscribeToStationNotifications = { _, stationId in
        subscribeCalled.setValue(true)
        subscribedStationId.setValue(stationId)
        return self.mockSubscription(stationId: stationId)
      }
    } operation: {
      let model = SeriesCardModel(
        showWithAirings: mockShowWithAirings(stationId: "station-123"),
        subscriptionStatus: .notSubscribed
      )

      await model.remindMeTapped()

      #expect(subscribeCalled.value)
      #expect(subscribedStationId.value == "station-123")
    }
  }

  @Test
  func testRemindMeTappedUpdatesStatusToSubscribed() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    await withDependencies {
      $0.api.subscribeToStationNotifications = { _, stationId in
        return self.mockSubscription(stationId: stationId)
      }
    } operation: {
      let model = SeriesCardModel(
        showWithAirings: mockShowWithAirings(stationId: "station-123"),
        subscriptionStatus: .notSubscribed
      )

      await model.remindMeTapped()

      #expect(model.subscriptionStatus == .subscribed)
    }
  }

  @Test
  func testRemindMeTappedShowsAlertOnError() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")

    await withDependencies {
      $0.api.subscribeToStationNotifications = { _, _ in
        throw APIError.dataNotValid
      }
    } operation: {
      let model = SeriesCardModel(
        showWithAirings: mockShowWithAirings(stationId: "station-123"),
        subscriptionStatus: .notSubscribed
      )

      await model.remindMeTapped()

      #expect(model.presentedAlert != nil)
    }
  }

  @Test
  func testRemindMeTappedDoesNotCallAPIWithoutJWT() async {
    @Shared(.auth) var auth = Auth(jwt: nil)
    let subscribeCalled = LockIsolated(false)

    await withDependencies {
      $0.api.subscribeToStationNotifications = { _, _ in
        subscribeCalled.setValue(true)
        throw APIError.dataNotValid
      }
    } operation: {
      let model = SeriesCardModel(
        showWithAirings: mockShowWithAirings(stationId: "station-123"),
        subscriptionStatus: .notSubscribed
      )

      await model.remindMeTapped()

      #expect(!subscribeCalled.value)
    }
  }

  @Test
  func testRemindMeTappedDoesNotCallAPIWithoutStation() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let subscribeCalled = LockIsolated(false)

    await withDependencies {
      $0.api.subscribeToStationNotifications = { _, _ in
        subscribeCalled.setValue(true)
        throw APIError.dataNotValid
      }
    } operation: {
      let model = SeriesCardModel(
        showWithAirings: mockShowWithAirings(stationId: nil),
        subscriptionStatus: .notSubscribed
      )

      await model.remindMeTapped()

      #expect(!subscribeCalled.value)
    }
  }

  @Test
  func testRemindMeTappedSetsIsSubscribingDuringRequest() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let wasSubscribingDuringCall = LockIsolated(false)
    let modelUnderTest = LockIsolated<SeriesCardModel?>(nil)

    await withDependencies {
      $0.api.subscribeToStationNotifications = { _, stationId in
        let isSubscribing = await MainActor.run { modelUnderTest.value?.isSubscribing ?? false }
        wasSubscribingDuringCall.setValue(isSubscribing)
        return self.mockSubscription(stationId: stationId)
      }
    } operation: {
      let model = SeriesCardModel(
        showWithAirings: mockShowWithAirings(stationId: "station-123"),
        subscriptionStatus: .notSubscribed
      )
      modelUnderTest.setValue(model)

      await model.remindMeTapped()

      #expect(wasSubscribingDuringCall.value)
      #expect(!model.isSubscribing)
    }
  }

  @Test
  func remindMeTappedTracksStationNotificationsSubscribed() async {
    @Shared(.auth) var auth = Auth(jwt: "test-jwt")
    let capturedEvents = LockIsolated<[AnalyticsEvent]>([])

    await withDependencies {
      $0.api.subscribeToStationNotifications = { _, stationId in
        self.mockSubscription(stationId: stationId)
      }
      $0.analytics.track = { event in capturedEvents.withValue { $0.append(event) } }
    } operation: {
      let model = SeriesCardModel(
        showWithAirings: mockShowWithAirings(stationId: "station-123"),
        subscriptionStatus: .notSubscribed
      )

      await model.remindMeTapped()

      expectNoDifference(
        capturedEvents.value,
        [.stationNotificationsSubscribed(stationId: "station-123", source: "series_card")])
    }
  }

  // MARK: - Helpers

  private func mockShowWithAirings(stationId: String?) -> ShowWithAirings {
    ShowWithAirings(
      show: .mockWith(title: "Test Show"),
      station: stationId != nil ? .mockWith(id: stationId!) : nil,
      airings: [.mockWith()],
      now: Date()
    )
  }

  nonisolated private func mockSubscription(stationId: String) -> PushNotificationSubscription {
    PushNotificationSubscription(
      id: "sub-\(stationId)",
      userId: "user-1",
      stationId: stationId,
      isSubscribed: true,
      optedOutAt: nil,
      autoSubscribedAt: nil,
      manualSubscribedAt: Date(),
      createdAt: Date(),
      updatedAt: Date()
    )
  }
}

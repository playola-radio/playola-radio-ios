//
//  AnalyticsClientTests.swift
//  PlayolaRadio
//

import CustomDump
import Dependencies
import Foundation
import Testing

@testable import PlayolaRadio

@Suite(.freshSharedState)
@MainActor
struct AnalyticsClientTests {
  private static let pauseKey = "analytics_session_paused_at"

  @Test
  func testPauseListeningSessionStoresInjectedDateTimestamp() async {
    UserDefaults.standard.removeObject(forKey: Self.pauseKey)
    defer { UserDefaults.standard.removeObject(forKey: Self.pauseKey) }

    let pausedAt = Date(timeIntervalSince1970: 1_700_000_000)

    await withDependencies {
      $0.date = .constant(pausedAt)
    } operation: {
      let client = AnalyticsClient.liveValue
      await client.pauseListeningSession()
    }

    let stored = UserDefaults.standard.object(forKey: Self.pauseKey) as? TimeInterval
    #expect(stored == pausedAt.timeIntervalSince1970)
  }

  @Test
  func testPauseAndResumeUseCallTimeDates() async {
    UserDefaults.standard.removeObject(forKey: Self.pauseKey)
    defer { UserDefaults.standard.removeObject(forKey: Self.pauseKey) }

    let pausedAt = Date(timeIntervalSince1970: 1_700_000_000)
    let resumedAt = pausedAt.addingTimeInterval(60)

    await withDependencies {
      $0.date = .constant(pausedAt)
    } operation: {
      let client = AnalyticsClient.liveValue
      await client.pauseListeningSession()
    }

    let storedAfterPause = UserDefaults.standard.object(forKey: Self.pauseKey) as? TimeInterval
    #expect(storedAfterPause == pausedAt.timeIntervalSince1970)

    await withDependencies {
      $0.date = .constant(resumedAt)
    } operation: {
      let client = AnalyticsClient.liveValue
      await client.resumeListeningSession()
    }

    // resume should clear the stored timestamp after computing the duration
    #expect(UserDefaults.standard.object(forKey: Self.pauseKey) == nil)
  }

  // MARK: - render_backend property mapping

  @Test
  func testListeningSessionStartedIncludesRenderBackendProperty() {
    let event = AnalyticsEvent.listeningSessionStarted(
      station: StationInfo(from: AnyStation.mockPlayola()),
      renderBackend: "sampleBuffer"
    )
    #expect(event.properties["render_backend"] as? String == "sampleBuffer")
  }

  @Test
  func testListeningSessionStartedOmitsRenderBackendPropertyWhenNil() {
    let event = AnalyticsEvent.listeningSessionStarted(
      station: StationInfo(from: AnyStation.mockUrl()),
      renderBackend: nil
    )
    #expect(event.properties["render_backend"] == nil)
  }

  @Test
  func testPlaybackErrorIncludesRenderBackendProperty() {
    let event = AnalyticsEvent.playbackError(
      station: StationInfo(from: AnyStation.mockPlayola()),
      error: "boom",
      renderBackend: "legacyEngine"
    )
    #expect(event.properties["render_backend"] as? String == "legacyEngine")
    #expect(event.properties["error"] as? String == "boom")
  }

  // MARK: - On-Air Tape events

  @Test
  func testTapeEventNamesAndProperties() {
    let message = "com.apple.UIKit.activity.Message"
    let events: [AnalyticsEvent] = [
      .tapeViewed(tapeId: "tape-1", stationId: "station-1"),
      .tapeLinkShareTapped(tapeId: "tape-1", stationId: "station-1"),
      .tapeLinkShared(tapeId: "tape-1", stationId: "station-1", destination: message),
      .tapeVideoSaved(tapeId: "tape-1", stationId: "station-1"),
    ]
    let ids = ["tape_id": "tape-1", "station_id": "station-1"]

    expectNoDifference(
      events.map(\.name),
      ["Tape Viewed", "Tape Link Share Tapped", "Tape Link Shared", "Tape Video Saved"])
    expectNoDifference(
      events.map { $0.properties.compactMapValues { $0 as? String } },
      [ids, ids, ids.merging(["destination": message]) { $1 }, ids])
  }

  // MARK: - PostHog person properties

  @Test
  func testPostHogPersonPropertiesSendOnlyRole() {
    let user = LoggedInUser(
      id: "user-1", firstName: "Ada", lastName: "Lovelace", email: "ada@example.com",
      role: "admin")

    expectNoDifference(
      AnalyticsClient.postHogPersonProperties(for: user, identifiedAs: "user-1"),
      ["role": "admin"])
  }

  @Test
  func testPostHogPersonPropertiesAreEmptyForADifferentUser() {
    let user = LoggedInUser(id: "user-1", firstName: "Ada", email: "ada@example.com")

    expectNoDifference(
      AnalyticsClient.postHogPersonProperties(for: user, identifiedAs: "user-2"), [:])
  }
}

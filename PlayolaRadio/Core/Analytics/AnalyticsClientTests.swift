//
//  AnalyticsClientTests.swift
//  PlayolaRadio
//

import Alamofire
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

  // MARK: - API Error event

  @Test
  func testAPIFailureForUnacceptableStatusIsHTTPWithStatusCode() {
    let error = AFError.responseValidationFailed(reason: .unacceptableStatusCode(code: 502))
    let failure = NetworkErrorClassifier.apiFailure(for: error)
    expectNoDifference(failure.kind, .http)
    expectNoDifference(failure.statusCode, 502)
  }

  @Test
  func testAPIFailureForTimedOutRequestIsTimeout() {
    let error = AFError.sessionTaskFailed(error: URLError(.timedOut))
    expectNoDifference(
      NetworkErrorClassifier.apiFailure(for: error),
      APIFailure(message: error.localizedDescription, statusCode: nil, kind: .timeout))
  }

  @Test
  func testAPIFailureForNoConnectionOrLostConnectionIsOffline() {
    let errors = [
      AFError.sessionTaskFailed(error: URLError(.notConnectedToInternet)),
      AFError.sessionTaskFailed(error: URLError(.networkConnectionLost)),
    ]
    expectNoDifference(
      errors.map { NetworkErrorClassifier.apiFailure(for: $0).kind }, [.offline, .offline])
  }

  @Test
  func testAPIFailureForCancelledRequestIsCancelled() {
    let errors: [Error] = [
      AFError.explicitlyCancelled,
      AFError.sessionTaskFailed(error: URLError(.cancelled)),
      CancellationError(),
    ]
    expectNoDifference(
      errors.map { NetworkErrorClassifier.apiFailure(for: $0).kind },
      [.cancelled, .cancelled, .cancelled])
  }

  @Test
  func testAPIFailureForUnparseableBodyIsDecoding() {
    let decodingError = DecodingError.dataCorrupted(
      .init(codingPath: [], debugDescription: "bad json"))
    let errors: [Error] = [
      AFError.responseSerializationFailed(reason: .decodingFailed(error: decodingError)),
      decodingError,
    ]
    expectNoDifference(
      errors.map { NetworkErrorClassifier.apiFailure(for: $0).kind }, [.decoding, .decoding])
  }

  @Test
  func testAPIFailureForAnyOtherErrorIsOther() {
    let errors: [Error] = [
      AFError.sessionTaskFailed(error: URLError(.secureConnectionFailed)),
      AFError.responseSerializationFailed(reason: .inputDataNilOrZeroLength),
      APIError.dataNotValid,
    ]
    expectNoDifference(
      errors.map { NetworkErrorClassifier.apiFailure(for: $0).kind }, [.other, .other, .other])
  }

  @Test
  func testAPIErrorPostHogPropertiesKeepEndpointAndLeaveEnvironmentToSuperProperty() {
    let event = AnalyticsEvent.apiError(
      endpoint: "getStations",
      method: .get,
      failure: APIFailure(message: "server said no", statusCode: 502, kind: .http))

    let properties = AnalyticsClient.postHogEventProperties(for: event)

    #expect(event.name == "API Error")
    #expect(properties["endpoint"] as? String == "getStations")
    #expect(properties["environment"] == nil)
    #expect(properties["error"] == nil)
    #expect(properties["method"] as? String == "GET")
    #expect(properties["status_code"] as? Int == 502)
    #expect(properties["error_kind"] as? String == "http")
  }

  @Test
  func testAPIErrorPropertiesOmitStatusCodeWithoutAResponse() {
    let event = AnalyticsEvent.apiError(
      endpoint: "getAirings",
      method: .get,
      failure: APIFailure(message: "timed out", statusCode: nil, kind: .timeout))

    #expect(
      AnalyticsClient.postHogEventProperties(for: event).keys.contains("status_code") == false)
  }
}

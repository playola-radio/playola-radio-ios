//
//  AnalyticsClient.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 8/14/25.
//

import Dependencies
import DependenciesMacros
import Foundation
@preconcurrency import Mixpanel
@preconcurrency import PostHog
import Sharing

// MARK: - Analytics Client Dependency

@DependencyClient
struct AnalyticsClient: Sendable {
  // MARK: Core Tracking

  /// Track a specific analytics event
  var track: @Sendable (_ event: AnalyticsEvent) async -> Void

  /// Identify the current user
  var identify: @Sendable (_ userId: String) async -> Void

  /// Reset the current user (on sign out)
  var reset: @Sendable () async -> Void

  /// Set user properties for the current user
  var setUserProperties:
    @Sendable (_ properties: [String: any MixpanelType & Sendable]) async -> Void

  /// Start recording a PostHog session replay; it keeps recording until stopped or `reset`
  var startSessionRecording: @Sendable () async -> Void

  /// Stop recording the PostHog session replay
  var stopSessionRecording: @Sendable () async -> Void

  // MARK: Session Management

  /// Start a new listening session for a station
  var startListeningSession: @Sendable (_ station: RadioStation) async -> Void

  /// End the current listening session
  var endListeningSession:
    @Sendable (_ station: RadioStation, _ duration: TimeInterval) async -> Void

  /// Pause the current listening session (e.g., when app backgrounds)
  var pauseListeningSession: @Sendable () async -> Void

  /// Resume a paused listening session
  var resumeListeningSession: @Sendable () async -> Void

  // MARK: Utility Methods

  /// Initialize the analytics service
  var initialize: @Sendable () async -> Void

  /// Flush any pending events
  var flush: @Sendable () async -> Void
}

// MARK: - Dependency Registration

extension AnalyticsClient: TestDependencyKey {
  static let testValue = AnalyticsClient.noop
}

extension DependencyValues {
  var analytics: AnalyticsClient {
    get { self[AnalyticsClient.self] }
    set { self[AnalyticsClient.self] = newValue }
  }
}

// MARK: - Mixpanel Instance Holder

/// Lazily initializes Mixpanel exactly once and caches the returned instance so that
/// no `AnalyticsClient` call reaches `Mixpanel.mainInstance()` before
/// `Mixpanel.initialize(token:)` has run — the SDK asserts if it does. All access is
/// `@MainActor`-isolated, so the first caller wins the initialization and every later
/// call reuses the same instance regardless of startup ordering. All Mixpanel access
/// must go through here; do not call `Mixpanel.mainInstance()` directly.
@MainActor
private enum MixpanelHolder {
  private static var instance: MixpanelInstance?

  static func shared() -> MixpanelInstance {
    if let instance { return instance }
    let created = Mixpanel.initialize(
      token: Config.shared.mixpanelToken,
      trackAutomaticEvents: false
    )
    created.useIPAddressForGeoLocation = false
    instance = created
    return created
  }
}

// MARK: - PostHog Session Recording

/// PostHog ignores a start request made before it has loaded the project's replay settings, which
/// happens on first launch and right after `reset`. A wanted recording is started again once they load.
@MainActor
private enum SessionRecordingRequest {
  static var isWanted = false
  static var flagsSubscription: PostHogFeatureFlagsSubscription?

  static func start() {
    isWanted = true
    if flagsSubscription == nil {
      flagsSubscription = PostHogSDK.shared.onFeatureFlags { _ in
        MainActor.assumeIsolated {
          if isWanted { PostHogSDK.shared.startSessionRecording() }
        }
      }
    }
    PostHogSDK.shared.startSessionRecording()
  }

  static func stop() {
    isWanted = false
    PostHogSDK.shared.stopSessionRecording()
  }
}

// MARK: - PostHog Logs

/// Writes a PostHog log line for the failures worth searching. Error text stays out: it can
/// carry PII.
@MainActor
private func writePostHogLog(for event: AnalyticsEvent) {
  switch event {
  case .playbackError(let station, _, let renderBackend):
    PostHogSDK.shared.logger?.error(
      "playback failed",
      attributes: ["station_id": station.id, "render_backend": renderBackend ?? "url_stream"])
  case .signInFailed(let method, _):
    PostHogSDK.shared.logger?.warn("sign in failed", attributes: ["method": method.rawValue])
  default:
    break
  }
}

extension AnalyticsClient {
  /// PostHog attributes events itself, and `error` is free text that can carry PII.
  static func postHogEventProperties(for event: AnalyticsEvent) -> [String: Any] {
    var properties: [String: Any] = event.properties.mapValues { $0 as Any }
    properties["user_id"] = nil
    properties["error"] = nil
    return properties
  }
}

// MARK: - Live Implementation

extension AnalyticsClient: DependencyKey {
  static var liveValue: Self {
    Self(
      track: { event in
        await MainActor.run {
          @Shared(.auth) var auth: Auth
          var properties = event.properties

          // Automatically add userId to all events when available
          if let userId = auth.currentUser?.id {
            properties["user_id"] = userId
          }

          MixpanelHolder.shared().track(
            event: event.name,
            properties: properties
          )

          PostHogSDK.shared.capture(event.name, properties: postHogEventProperties(for: event))
          writePostHogLog(for: event)
        }
      },
      identify: { userId in
        await MainActor.run {
          MixpanelHolder.shared().identify(distinctId: userId)

          // An undecodable token yields an empty id, which PostHog can't identify.
          guard !userId.isEmpty else { return }
          @Shared(.auth) var auth: Auth
          PostHogSDK.shared.identify(
            userId,
            userProperties: postHogPersonProperties(for: auth.currentUser, identifiedAs: userId))
        }
      },
      reset: {
        await MainActor.run {
          MixpanelHolder.shared().reset()
          SessionRecordingRequest.stop()
          PostHogSDK.shared.reset()
        }
      },
      setUserProperties: { properties in
        await MainActor.run {
          let mixpanelProps: [String: any MixpanelType] = properties.mapValues { $0 }
          MixpanelHolder.shared().people.set(properties: mixpanelProps)
          PostHogSDK.shared.setPersonProperties(
            userPropertiesToSet: properties.mapValues { $0 as Any })
        }
      },
      startSessionRecording: {
        await MainActor.run { SessionRecordingRequest.start() }
      },
      stopSessionRecording: {
        await MainActor.run { SessionRecordingRequest.stop() }
      },
      startListeningSession: { station in
        await MainActor.run {
          let properties: [String: any MixpanelType] = [
            "station_id": station.id,
            "station_name": station.name,
            "station_type": station.type.rawValue,
          ]
          let mixpanel = MixpanelHolder.shared()
          mixpanel.track(
            event: "Listening Session Started",
            properties: properties
          )
          mixpanel.time(event: "Listening Session Ended")
        }
      },
      endListeningSession: { station, duration in
        await MainActor.run {
          let properties: [String: any MixpanelType] = [
            "station_id": station.id,
            "station_name": station.name,
            "station_type": station.type.rawValue,
            "session_length_sec": Int(duration),
          ]
          MixpanelHolder.shared().track(
            event: "Listening Session Ended",
            properties: properties
          )
        }
      },
      pauseListeningSession: {
        @Dependency(\.date) var date
        await MainActor.run {
          // Store current timestamp for calculating pause duration
          UserDefaults.standard.set(
            date.now.timeIntervalSince1970, forKey: "analytics_session_paused_at")
        }
      },
      resumeListeningSession: {
        @Dependency(\.date) var date
        await MainActor.run {
          // Calculate pause duration and track if needed
          if let pausedAt = UserDefaults.standard.object(forKey: "analytics_session_paused_at")
            as? TimeInterval
          {
            let pauseDuration = date.now.timeIntervalSince1970 - pausedAt
            let properties: [String: any MixpanelType] = [
              "pause_duration_sec": Int(pauseDuration)
            ]
            MixpanelHolder.shared().track(
              event: "Listening Session Resumed",
              properties: properties
            )
            UserDefaults.standard.removeObject(forKey: "analytics_session_paused_at")
          }
        }
      },
      initialize: {
        await MainActor.run {
          _ = MixpanelHolder.shared()
        }
      },
      flush: {
        await MainActor.run {
          MixpanelHolder.shared().flush()
        }
      }
    )
  }
}

// MARK: - PostHog Person Properties

extension AnalyticsClient {
  /// PostHog stays pseudonymous: no name or email, only the account's role.
  static func postHogPersonProperties(
    for user: LoggedInUser?, identifiedAs userId: String
  ) -> [String: String] {
    guard let user, user.id == userId else { return [:] }
    return ["role": user.role]
  }
}

// MARK: - Test Implementation

extension AnalyticsClient {
  static let noop = Self(
    track: { _ in },
    identify: { _ in },
    reset: {},
    setUserProperties: { _ in },
    startSessionRecording: {},
    stopSessionRecording: {},
    startListeningSession: { _ in },
    endListeningSession: { _, _ in },
    pauseListeningSession: {},
    resumeListeningSession: {},
    initialize: {},
    flush: {}
  )
}

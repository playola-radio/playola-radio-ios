//
//  AppleAdsAttribution.swift
//  PlayolaRadio
//

import AdServices
import Dependencies
import DependenciesMacros
import Sharing

@DependencyClient
struct AppleAdsAttributionClient: Sendable {
  /// A fresh AdServices token. It expires after 24 hours, so request a new one for every attempt
  /// and never store it.
  var attributionToken: @Sendable () async throws -> String

  /// The one path used after sign-in and at launch. See `sendAppleAdsAttributionIfNeeded()`.
  var sendIfNeeded: @Sendable () async -> Void
}

extension AppleAdsAttributionClient: TestDependencyKey {
  static let testValue = Self()
}

extension AppleAdsAttributionClient: DependencyKey {
  static let liveValue = Self(
    attributionToken: {
      // Synchronous and possibly slow, so keep it off the main thread.
      try await Task.detached(priority: .utility) { try AAAttribution.attributionToken() }.value
    },
    sendIfNeeded: { await sendAppleAdsAttributionIfNeeded() }
  )
}

extension DependencyValues {
  var appleAdsAttribution: AppleAdsAttributionClient {
    get { self[AppleAdsAttributionClient.self] }
    set { self[AppleAdsAttributionClient.self] = newValue }
  }
}

/// Sends the signed-in user's Apple Ads attribution token to the server once per user. Called after
/// sign-in and at launch. A user is marked sent only after the server accepts the token, so any
/// failure is retried on the next launch. Never throws and never surfaces anything to the user.
func sendAppleAdsAttributionIfNeeded() async {
  @Shared(.auth) var auth
  @Shared(.appleAdsAttributionSentUserIds) var sentUserIds
  @Dependency(\.appleAdsAttribution) var appleAdsAttribution
  @Dependency(\.api) var api
  @Dependency(\.errorReporting) var errorReporting

  let currentAuth = auth
  guard let jwt = currentAuth.jwt,
    let userId = currentAuth.currentUser?.id, !userId.isEmpty,
    !sentUserIds.contains(userId)
  else { return }

  // No token is normal on the simulator and on devices where AdServices is unavailable.
  guard let token = try? await appleAdsAttribution.attributionToken() else { return }

  do {
    try await api.sendAppleAdsAttribution(jwt, token)
    $sentUserIds.withLock { _ = $0.insert(userId) }
  } catch {
    guard !(error is CancellationError), !NetworkErrorClassifier.isNetworkError(error) else {
      return
    }
    await errorReporting.reportError(error, ["feature": "apple_ads_attribution"])
  }
}

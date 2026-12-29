//
//  LoggedInUser.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 1/22/25.
//
import AuthenticationServices
import Dependencies
import Foundation
import Sharing

struct Auth: Codable {
  let currentUser: LoggedInUser?
  let jwt: String?

  var isLoggedIn: Bool {
    jwt != nil
  }

  init(currentUser: LoggedInUser? = nil, jwt: String? = nil) {
    self.currentUser = currentUser
    self.jwt = jwt
  }

  init(jwtToken: String) {
    currentUser = LoggedInUser(jwtToken: jwtToken)
    jwt = jwtToken
  }

  init(loggedInUser: LoggedInUser) {
    currentUser = loggedInUser
    jwt = loggedInUser.jwt
  }
}

struct AuthIdentity: Equatable, Sendable {
  let jwt: String?
  let userId: String?

  /// Token rotation does not change the signed-in account. A missing user id deliberately does not
  /// match a different token because that session cannot be safely identified across refreshes.
  func isSameAccount(as other: AuthIdentity) -> Bool {
    self == other || (userId?.isEmpty == false && userId == other.userId)
  }
}

extension Auth {
  var identity: AuthIdentity {
    AuthIdentity(jwt: jwt, userId: currentUser?.id)
  }
}

struct LoggedInUser: Codable {
  let id: String
  let firstName: String
  let lastName: String?
  let email: String
  let verifiedEmail: String?
  let profileImageUrl: String?
  let role: String
  let jwt: String

  init(jwtToken jwt: String) {
    let userDict = LoggedInUser.decode(jwtToken: jwt)

    guard let id = userDict["id"] as? String,
      let firstName = userDict["firstName"] as? String,
      let email = userDict["email"] as? String,
      let role = userDict["role"] as? String
    else {
      self.id = ""
      self.firstName = "Unknown"
      self.lastName = "User"
      self.email = ""
      self.verifiedEmail = nil
      self.profileImageUrl = nil
      self.role = "user"
      self.jwt = jwt
      return
    }

    self.id = id
    self.firstName = firstName
    self.lastName = userDict["lastName"] as? String
    self.email = email
    self.verifiedEmail = userDict["verifiedEmail"] as? String
    self.profileImageUrl = userDict["profileImageUrl"] as? String
    self.role = role
    self.jwt = jwt
  }

  init(
    id: String, firstName: String, lastName: String? = nil, email: String,
    verifiedEmail: String? = nil,
    profileImageUrl: String? = nil,
    role: String = "user"
  ) {
    self.id = id
    self.firstName = firstName
    self.lastName = lastName
    self.email = email
    self.verifiedEmail = verifiedEmail
    self.profileImageUrl = profileImageUrl
    self.role = role
    self.jwt = LoggedInUser.generateJWT(
      id: id, firstName: firstName, lastName: lastName, email: email,
      verifiedEmail: verifiedEmail, profileImageUrl: profileImageUrl, role: role)
  }

  var fullName: String {
    var constructedName = firstName
    if let lastName {
      constructedName += " \(lastName)"
    }
    return constructedName
  }

  private static func generateJWT(
    id: String, firstName: String, lastName: String? = nil, email: String,
    verifiedEmail: String? = nil, profileImageUrl: String?,
    role: String
  ) -> String {
    let header = ["alg": "HS256", "typ": "JWT"]
    var payload: [String: Any] = [
      "id": id,
      "firstName": firstName,
      "lastName": lastName ?? "",
      "email": email,
      "role": role,
    ]

    if let verifiedEmail = verifiedEmail {
      payload["verifiedEmail"] = verifiedEmail
    }

    if let profileImageUrl = profileImageUrl {
      payload["profileImageUrl"] = profileImageUrl
    }

    let encodedHeader = LoggedInUser.base64URLEncode(dictionary: header)
    let encodedPayload = LoggedInUser.base64URLEncode(dictionary: payload)

    return "\(encodedHeader).\(encodedPayload).fake_signature"
  }

  private static func base64URLEncode(dictionary: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: dictionary, options: []) else {
      return ""
    }

    return data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  static func decode(jwtToken jwt: String) -> [String: Any] {
    let segments = jwt.components(separatedBy: ".")
    return LoggedInUser.decodeJWTPart(segments[1]) ?? [:]
  }

  static func base64UrlDecode(_ value: String) -> Data? {
    var base64 =
      value
      .replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")

    let length = Double(base64.lengthOfBytes(using: String.Encoding.utf8))
    let requiredLength = 4 * ceil(length / 4.0)
    let paddingLength = requiredLength - length
    if paddingLength > 0 {
      let padding = "".padding(
        toLength: Int(paddingLength),
        withPad: "=",
        startingAt: 0)
      base64 += padding
    }
    return Data(base64Encoded: base64, options: .ignoreUnknownCharacters)
  }

  static func decodeJWTPart(_ value: String) -> [String: Any]? {
    guard let bodyData = LoggedInUser.base64UrlDecode(value),
      let json = try? JSONSerialization.jsonObject(with: bodyData, options: []),
      let payload = json as? [String: Any]
    else {
      return nil
    }
    return payload
  }
}

class AuthService: @unchecked Sendable {
  static let shared = AuthService()
  @Shared(.auth) var auth: Auth

  init() {
    let sessionNotificationName = ASAuthorizationAppleIDProvider.credentialRevokedNotification
    NotificationCenter.default.addObserver(
      forName: sessionNotificationName,
      object: nil,
      queue: nil
    ) { _ in
      Task { await AuthService.shared.signOut() }
    }
  }

  func signOut() async {
    @Dependency(\.api) var api
    @Dependency(\.analytics) var analytics
    @Dependency(\.nowPlayingUpdater) var nowPlayingUpdater
    @Dependency(\.stationPlayer) var stationPlayer
    @Shared(.auth) var auth
    @Shared(.lastPlayedStation) var lastPlayedStation
    @Shared(.registeredDeviceId) var registeredDeviceId
    @Shared(.userLikes) var userLikes
    @Shared(.pendingLikeOperations) var pendingLikeOperations
    @Shared(.airings) var airings
    @Shared(.lastNotificationSentAt) var lastNotificationSentAt
    @Shared(.isBroadcaster) var isBroadcaster
    @Shared(.welcomeMessageEligible) var welcomeMessageEligible
    @Shared(.welcomeMessageShownThisSession) var welcomeMessageShownThisSession
    @Shared(.sampleBufferRendererEnabled) var sampleBufferRendererEnabled

    if let jwt = auth.jwt, let deviceId = registeredDeviceId {
      try? await api.unregisterDevice(jwt, deviceId)
    }

    // Before clearing auth and resetting analytics, so the event still belongs to the user who is leaving.
    if auth.isLoggedIn {
      await analytics.track(.signedOut)
    }
    // Before clearing auth, so the sign-in page's new recording can't be stopped by this reset.
    await analytics.reset()
    $auth.withLock { $0 = Auth() }
    $lastPlayedStation.withLock { $0 = nil }
    $registeredDeviceId.withLock { $0 = nil }
    $userLikes.withLock { $0 = [:] }
    $pendingLikeOperations.withLock { $0 = [] }
    $airings.withLock { $0 = [] }
    $lastNotificationSentAt.withLock { $0 = [:] }
    $isBroadcaster.withLock { $0 = false }
    $welcomeMessageEligible.withLock { $0 = false }
    $welcomeMessageShownThisSession.withLock { $0 = false }
    $sampleBufferRendererEnabled.withLock { $0 = true }
    clearGiveawayState()

    // Sign-out is the one real teardown event for the remote command center.
    // Stop any active playback first (the snapshot is already cleared above, so
    // the resulting stopped state can't repopulate Now Playing from a persisted
    // station), then clear the lock-screen entry and unregister the play/stop
    // handlers now that there is no account-scoped station to resume.
    await MainActor.run {
      @Shared(.mainContainerNavigationCoordinator) var navigationCoordinator
      navigationCoordinator.removeTapeRoutes()
      stationPlayer.stop()
      nowPlayingUpdater.releaseRemoteControlCenter()
    }

    UserDefaults.standard.removeObject(forKey: "analytics_session_paused_at")
  }

  private func clearGiveawayState() {
    @Shared(.activeGiveaway) var activeGiveaway
    @Shared(.upcomingGiveaways) var upcomingGiveaways
    @Shared(.giveawayBanner) var giveawayBanner
    @Shared(.giveawayParticipations) var giveawayParticipations
    @Shared(.fulfillmentRequests) var fulfillmentRequests
    @Shared(.claimFormDrafts) var claimFormDrafts
    @Shared(.dismissedGiveawayBannerIds) var dismissedGiveawayBannerIds
    @Shared(.pendingCongratsActions) var pendingCongratsActions

    $activeGiveaway.withLock { $0 = nil }
    $upcomingGiveaways.withLock { $0 = [] }
    $giveawayBanner.withLock { $0 = nil }
    $giveawayParticipations.withLock { $0 = [:] }
    $fulfillmentRequests.withLock { $0 = [] }
    $claimFormDrafts.withLock { $0 = [:] }
    $dismissedGiveawayBannerIds.withLock { $0 = [] }
    $pendingCongratsActions.withLock { $0 = [:] }
  }

}

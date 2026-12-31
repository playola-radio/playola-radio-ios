//
//  APIClient+Live.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 12/17/25.
//

// swiftlint:disable file_length

import Alamofire
import Dependencies
import Foundation
import IdentifiedCollections
import PlayolaPlayer
import Sharing

// MARK: - Request Parameters

private struct MoveSpinParameters: Encodable, Sendable {
  let placeAfterSpinId: String?
}

struct UpdateTrailingAudioBlockParameters: Encodable, Sendable {
  let trailingAudioBlockId: String?
  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(trailingAudioBlockId, forKey: .trailingAudioBlockId)
  }
  private enum CodingKeys: String, CodingKey { case trailingAudioBlockId }
}

private struct CreateVoicetrackParameters: Encodable, Sendable {
  let s3Key: String
  let durationMS: Int
}

/// Body of `POST /v1/stations/:stationId/intros`. `title` is left out so the server names the
/// intro after its song.
struct CreateIntroParameters: Encodable, Sendable {
  let s3Key: String
  let durationMS: Int
  let songAudioBlockId: String
}

/// `GET /v1/audio-blocks/normalization-status/commentary/:s3Key`, with the whole key encoded as
/// one path segment so its slashes become `%2F`.
func introStatusURL(baseUrl: URL, s3Key: String) -> String {
  let encodedS3Key = s3Key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s3Key
  return
    "\(baseUrl.absoluteString)/v1/audio-blocks/normalization-status/commentary/\(encodedS3Key)"
}

private struct StartLiveShowParameters: Encodable, Sendable {
  let type: String
  let audioBlockIds: [String]
}

private struct EndLiveShowParameters: Encodable, Sendable {
  let audioBlockId: String
}

struct CreateStandaloneEpisodeParameters: Encodable, Sendable {
  let stationId: String
  let title: String

  private enum CodingKeys: String, CodingKey {
    case stationId, title, isOneTime
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(stationId, forKey: .stationId)
    try container.encode(title, forKey: .title)
    try container.encode(true, forKey: .isOneTime)
  }
}

struct CreateEpisodeParameters: Encodable, Sendable {
  let showId: String
  let title: String
}

struct AddEpisodeSegmentsParameters: Encodable, Sendable {
  let audioBlockIds: [String]
  let position: Int
}

struct MoveEpisodeSegmentParameters: Encodable, Sendable {
  let position: Int
}

struct CreateSeriesParameters: Encodable, Sendable {
  let stationId: String
  let title: String
  let rrule: String?
}

/// `rrule`: outer nil is omitted, `.some(nil)` encodes JSON `null` (clears the schedule).
struct UpdateSeriesParameters: Encodable, Sendable {
  let title: String
  let rrule: String??

  private enum CodingKeys: String, CodingKey { case title, rrule }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(title, forKey: .title)
    if let rrule {
      try container.encode(rrule, forKey: .rrule)
    }
  }
}

struct ScheduleEpisodeParameters: Encodable, Sendable {
  let episodeId: String
  let stationId: String
  let airtime: Date

  private enum CodingKeys: String, CodingKey { case episodeId, stationId, airtime }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(episodeId, forKey: .episodeId)
    try container.encode(stationId, forKey: .stationId)
    try container.encode(airtime.ISO8601Format(), forKey: .airtime)
  }
}

struct MoveAiringParameters: Encodable, Sendable {
  let airtime: Date

  private enum CodingKeys: String, CodingKey { case airtime }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(airtime.ISO8601Format(), forKey: .airtime)
  }
}

private struct CreateShowResponse: Decodable, Sendable {
  let episodes: [CuratorEpisode]
}

// MARK: - Request Helpers

private let sharedIsoDecoder = JSONDecoderWithIsoFull()

private struct AccountCreation: Decodable, Sendable {
  let createdAt: Date
}

func decodeRewardRedemptionResponse(_ data: Data) throws -> FulfillmentRequest {
  do {
    return try sharedIsoDecoder.decode(FulfillmentRequest.self, from: data)
  } catch {
    // The redemption exists; let the caller treat it as already claimed.
    throw ClaimAPIError.conflict
  }
}

// Playola API requests prefer HTTP/3 (QUIC). Some listeners sit behind networks that
// interfere with TCP to *.playola.fm specifically (host/SNI-targeted resets) while leaving
// UDP/QUIC alone — the old TLS 1.2 cap was still TCP and never helped them (Sentry
// `tls13_probe` diagnosis `http3Rescues`). The interceptor sets `assumesHTTP3Capable` on
// Playola API hosts; QUIC races on the first request and falls back to HTTP/2 over TCP
// automatically. Policy lives in `PlayolaTLS`. Pairs with the matching PlayolaPlayer SDK fix
// (0.20.3+), which does the same for schedule fetch + audio.
private let apiSession = Alamofire.Session(
  configuration: .af.default, interceptor: PlayolaTLS.http3Interceptor)

private func signInPost(
  authMethod: AuthMethod,
  endpointPath: String,
  parameters: Parameters
) async throws -> String {
  let dataResponse = await apiSession.request(
    "\(Config.shared.baseUrl.absoluteString)\(endpointPath)",
    method: .post,
    parameters: parameters,
    encoding: JSONEncoding.default
  )
  .validate(statusCode: 200..<300)
  .serializingDecodable(LoginResponse.self)
  .response

  switch dataResponse.result {
  case .success(let response):
    return response.playolaToken
  case .failure(let error):
    throw SignInAPIError(
      authMethod: authMethod,
      endpointPath: endpointPath,
      statusCode: dataResponse.response?.statusCode,
      responseBody: dataResponse.data.flatMap { String(data: $0, encoding: .utf8) },
      underlyingError: error)
  }
}

// When a manual `serializingData`/`serializingDecodable` request completes without a usable
// HTTP response, prefer the underlying transport error (e.g. NSURLErrorSecureConnectionFailed
// -1200 from the iOS 26 TLS middlebox issue) over a generic `dataNotValid`. The real
// `NSURLError` code is what `NetworkErrorClassifier` needs to recognize the network failure and
// keep it out of Sentry — and to surface the real code when it is reported.
private func transportFailure(_ underlying: AFError?) -> Error {
  if let underlying { return underlying }
  return APIError.dataNotValid
}

private struct LiveShowConflictEnvelope: Decodable {
  let error: LiveShowConflictErrorBody?
}

private struct LiveShowConflictErrorBody: Decodable {
  let data: LiveShowConflictDataBody?
}

private struct LiveShowConflictDataBody: Decodable {
  let delayUntil: Date?
}

/// Parses the `delayUntil` timestamp out of a live-show 409 conflict envelope
/// (`{ error: { data: { delayUntil: ISO8601 } } }`). Returns nil when absent (e.g. the
/// unfinished-show conflict, which carries no delayUntil).
func parseLiveShowDelayUntil(from data: Data) -> Date? {
  let decoder = JSONDecoderWithIsoFull()
  return (try? decoder.decode(LiveShowConflictEnvelope.self, from: data))?.error?.data?.delayUntil
}

private let recordedShowLockedCode = "AIRING_EDIT_LOCKED"

/// Maps a non-2xx recorded-show response. Only `AIRING_EDIT_LOCKED` is distinguished; every other
/// refusal (`AIRING_OVERLAP` included) is the server's message as `.serverError`.
func recordedShowAPIError(data: Data) -> APIError {
  let message = parsePlayolaErrorMessage(from: data) ?? "Something went wrong. Please try again."
  if parsePlayolaErrorCode(from: data) == recordedShowLockedCode {
    return .recordedShowLocked(message)
  }
  return .serverError(message)
}

private func recordedShowsResult(_ response: DataResponse<Data, AFError>) throws -> Data {
  guard let statusCode = response.response?.statusCode else {
    throw transportFailure(response.error)
  }
  guard (200..<300).contains(statusCode) else {
    throw recordedShowAPIError(data: response.data ?? Data())
  }
  guard let data = response.value else { throw transportFailure(response.error) }
  return data
}

private func recordedShowsData(
  path: String,
  method: HTTPMethod,
  token: String,
  queryParams: [String: String] = [:]
) async throws -> Data {
  var url = "\(Config.shared.baseUrl.absoluteString)\(path)"
  if !queryParams.isEmpty {
    var components = URLComponents(string: url)
    components?.queryItems = queryParams.sorted { $0.key < $1.key }
      .map { URLQueryItem(name: $0.key, value: $0.value) }
    if let resolvedURL = components?.url { url = resolvedURL.absoluteString }
  }
  let headers: HTTPHeaders = ["Authorization": "Bearer \(token)"]
  let response = await apiSession.request(url, method: method, headers: headers)
    .serializingData()
    .response
  return try recordedShowsResult(response)
}

private func recordedShowsData<Body: Encodable & Sendable>(
  path: String,
  method: HTTPMethod,
  token: String,
  body: Body
) async throws -> Data {
  let url = "\(Config.shared.baseUrl.absoluteString)\(path)"
  let headers: HTTPHeaders = ["Authorization": "Bearer \(token)"]
  let response = await apiSession.request(
    url, method: method, parameters: body, encoder: JSONParameterEncoder.default,
    headers: headers
  )
  .serializingData()
  .response
  return try recordedShowsResult(response)
}

private func authenticatedGet<T: Decodable & Sendable>(
  path: String,
  token: String,
  queryParams: [String: String]? = nil
) async throws -> T {
  var url = "\(Config.shared.baseUrl.absoluteString)\(path)"
  if let queryParams, !queryParams.isEmpty {
    var components = URLComponents(string: url)
    components?.queryItems = queryParams.map { URLQueryItem(name: $0.key, value: $0.value) }
    if let resolvedURL = components?.url {
      url = resolvedURL.absoluteString
    }
  }
  let headers: HTTPHeaders = ["Authorization": "Bearer \(token)"]
  return try await apiSession.request(url, headers: headers)
    .validate(statusCode: 200..<300)
    .serializingDecodable(T.self, decoder: sharedIsoDecoder)
    .value
}

/// Like `authenticatedGet`, but maps a 404 to `nil` — for "fetch X or none" endpoints whose
/// contract is `404 = not found` (e.g. the active-giveaway-event late-joiner check).
private func authenticatedGetOrNil<T: Decodable & Sendable>(
  path: String,
  token: String
) async throws -> T? {
  do {
    let value: T = try await authenticatedGet(path: path, token: token)
    return value
  } catch let error as AFError {
    if case .responseValidationFailed(reason: .unacceptableStatusCode(let code)) = error,
      code == 404
    {
      return nil
    }
    throw error
  }
}

private func authenticatedPost<T: Decodable & Sendable>(
  path: String,
  token: String,
  parameters: [String: String] = [:]
) async throws -> T {
  let url = "\(Config.shared.baseUrl.absoluteString)\(path)"
  let headers: HTTPHeaders = ["Authorization": "Bearer \(token)"]
  return try await apiSession.request(
    url,
    method: .post,
    parameters: parameters.isEmpty ? nil : parameters,
    encoding: JSONEncoding.default,
    headers: headers
  )
  .validate(statusCode: 200..<300)
  .serializingDecodable(T.self, decoder: sharedIsoDecoder)
  .value
}

private func authenticatedPostVoid(
  path: String,
  token: String,
  parameters: [String: String] = [:]
) async throws {
  let url = "\(Config.shared.baseUrl.absoluteString)\(path)"
  let headers: HTTPHeaders = ["Authorization": "Bearer \(token)"]
  _ = try await apiSession.request(
    url,
    method: .post,
    parameters: parameters.isEmpty ? nil : parameters,
    encoding: JSONEncoding.default,
    headers: headers
  )
  .validate(statusCode: 200..<300)
  // The body is ignored, so any 2xx counts as success even when empty (e.g. 202 Accepted).
  .serializingData(emptyResponseCodes: Set(200..<300))
  .value
}

private func authenticatedPut<T: Decodable & Sendable>(path: String, token: String) async throws
  -> T
{
  let url = "\(Config.shared.baseUrl.absoluteString)\(path)"
  let headers: HTTPHeaders = ["Authorization": "Bearer \(token)"]
  return try await apiSession.request(url, method: .put, headers: headers)
    .validate(statusCode: 200..<300)
    .serializingDecodable(T.self, decoder: sharedIsoDecoder)
    .value
}

private func authenticatedPutVoid(path: String, token: String) async throws {
  let url = "\(Config.shared.baseUrl.absoluteString)\(path)"
  let headers: HTTPHeaders = ["Authorization": "Bearer \(token)"]
  _ = try await apiSession.request(url, method: .put, headers: headers)
    .validate(statusCode: 200..<300)
    .serializingData()
    .value
}

private func authenticatedPut<T: Decodable & Sendable>(
  path: String,
  token: String,
  parameters: [String: any Sendable]
) async throws -> T {
  let url = "\(Config.shared.baseUrl.absoluteString)\(path)"
  let headers: HTTPHeaders = ["Authorization": "Bearer \(token)"]
  return try await apiSession.request(
    url,
    method: .put,
    parameters: parameters,
    encoding: JSONEncoding.default,
    headers: headers
  )
  .validate(statusCode: 200..<300)
  .serializingDecodable(T.self, decoder: sharedIsoDecoder)
  .value
}

private func authenticatedDelete(path: String, token: String) async throws {
  let url = "\(Config.shared.baseUrl.absoluteString)\(path)"
  let headers: HTTPHeaders = ["Authorization": "Bearer \(token)"]
  _ = try await apiSession.request(url, method: .delete, headers: headers)
    .validate(statusCode: 200..<300)
    .serializingData()
    .value
}

extension APIClient: DependencyKey {
  static let liveValue: Self = {
    let isoDecoder = JSONDecoderWithIsoFull()

    return Self(
      getStations: {
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/station-lists"
        let response = try await apiSession.request(url)
          .validate(statusCode: 200..<300)
          .serializingDecodable([StationList].self, decoder: JSONDecoderWithIsoFull())
          .value
        return IdentifiedArray(uniqueElements: response)
      },
      signInViaApple: { identityToken, email, authCode, firstName, lastName in
        var parameters: Parameters = [
          "identityToken": identityToken,
          "authCode": authCode,
          "firstName": firstName,
        ]
        if let email {
          parameters["email"] = email
        }
        if let lastName {
          parameters["lastName"] = lastName
        }
        return try await signInPost(
          authMethod: .apple,
          endpointPath: "/v1/auth/apple/mobile/signup",
          parameters: parameters)
      },
      revokeAppleCredentials: { appleUserId in
        let parameters: [String: String] = ["appleUserId": appleUserId]
        _ = try await apiSession.request(
          "\(Config.shared.baseUrl.absoluteString)/v1/auth/apple/revoke",
          method: .put,
          parameters: parameters,
          encoding: JSONEncoding.default
        )
        .validate(statusCode: 200..<300)
        .serializingData()
        .value

        await AuthService.shared.signOut()
      },
      signInViaGoogle: { code in
        let parameters: Parameters = [
          "code": code,
          "originatesFromIOS": true,
        ]

        return try await signInPost(
          authMethod: .google,
          endpointPath: "/v1/auth/google/signin",
          parameters: parameters)
      },
      getRewardsProfile: { jwtToken in
        try await authenticatedGet(path: "/v1/rewards/users/me/profile", token: jwtToken)
      },
      getAccountCreatedAt: { jwtToken in
        let account: AccountCreation = try await authenticatedGet(
          path: "/v1/users/me", token: jwtToken)
        return account.createdAt
      },
      getClientConfig: { jwtToken in
        try await authenticatedGet(path: "/v1/users/me/client-config", token: jwtToken)
      },
      markWelcomeMessageSeen: { jwtToken, stationId in
        try await authenticatedPostVoid(
          path: "/v1/users/me/welcome-message-seen",
          token: jwtToken,
          parameters: ["stationId": stationId]
        )
      },
      getStationWelcomeMessage: { jwtToken, stationId in
        let response: StationWelcomeMessageResponse = try await authenticatedGet(
          path: "/v1/stations/\(stationId)/welcome-message", token: jwtToken)
        return response.welcomeMessage
      },
      getPrizeTiers: {
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/rewards/tiers"

        let response = try await apiSession.request(url)
          .validate(statusCode: 200..<300)
          .serializingDecodable([PrizeTier].self, decoder: isoDecoder)
          .value

        return response
      },
      getUserPrizes: { jwtToken in
        try await authenticatedGet(path: "/v1/rewards/users/me/prizes", token: jwtToken)
      },
      getMyFulfillmentRequests: { jwtToken in
        try await authenticatedGet(path: "/v1/users/me/fulfillment-requests", token: jwtToken)
      },
      submitFulfillmentAnswers: { jwtToken, requestId, body in
        let url =
          "\(Config.shared.baseUrl.absoluteString)/v1/fulfillment-requests/\(requestId)/answers"
        let headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]
        let response = await apiSession.request(
          url, method: .put, parameters: body, encoder: JSONParameterEncoder.default,
          headers: headers
        )
        .serializingData()
        .response
        let status = response.response?.statusCode
        if let status, (200..<300).contains(status) { return }
        throw ClaimAPIError(status: status)
      },
      createRewardRedemption: { jwtToken, prizeId in
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/users/me/reward-redemptions"
        let headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]
        let response = await apiSession.request(
          url, method: .post, parameters: CreateRewardRedemptionRequest(prizeId: prizeId),
          encoder: JSONParameterEncoder.default, headers: headers
        )
        .serializingData()
        .response
        let status = response.response?.statusCode
        guard let status, (200..<300).contains(status), let data = response.data else {
          throw ClaimAPIError(status: status)
        }
        return try decodeRewardRedemptionResponse(data)
      },
      updateUser: { jwtToken, firstName, lastName, verifiedEmail in
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/users/me"

        let headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]

        var params: [String: String] = ["firstName": firstName]
        if let lastName { params["lastName"] = lastName }
        if let verifiedEmail { params["verifiedEmail"] = verifiedEmail }

        let request = apiSession.request(
          url,
          method: .put,
          parameters: params,
          encoding: JSONEncoding.default,
          headers: headers
        )
        .validate(statusCode: 200..<300)

        let dataResponse = await request.serializingDecodable(UpdateUserResponse.self).response
        guard
          let body = dataResponse.value
        else {
          throw transportFailure(dataResponse.error)
        }

        let newToken = dataResponse.response?.headers["X-New-Access-Token"] ?? jwtToken
        let updatedUser = LoggedInUser(
          id: body.id,
          firstName: body.firstName,
          lastName: body.lastName,
          email: body.email,
          verifiedEmail: body.verifiedEmail,
          profileImageUrl: body.profileImageUrl,
          role: body.role
        )

        return Auth(currentUser: updatedUser, jwt: newToken)
      },
      likeSong: { jwtToken, songId, spinId in
        var parameters: [String: String] = ["audioBlockId": songId]
        if let spinId { parameters["spinId"] = spinId }
        try await authenticatedPostVoid(
          path: "/v1/users/me/likes", token: jwtToken, parameters: parameters)
      },
      unlikeSong: { jwtToken, songId in
        try await authenticatedDelete(path: "/v1/users/me/likes/\(songId)", token: jwtToken)
      },
      getLikedSongs: { jwtToken in
        try await authenticatedGet(path: "/v1/users/me/likes", token: jwtToken)
      },
      getListeningHistory: { jwtToken, offset in
        try await authenticatedGet(
          path: "/v1/users/me/play-history",
          token: jwtToken,
          queryParams: ["type": "song", "limit": "20", "offset": String(offset)]
        )
      },
      getShows: { jwtToken, includeSegments, stationId in
        var queryParams: [String: String] = [:]
        if includeSegments { queryParams["includeSegments"] = "true" }
        if let stationId { queryParams["stationId"] = stationId }
        return try await authenticatedGet(
          path: "/v1/shows", token: jwtToken, queryParams: queryParams.isEmpty ? nil : queryParams
        )
      },
      getShowById: { jwtToken, showId, includeSegments in
        let queryParams = includeSegments ? nil : ["includeSegments": "false"]
        return try await authenticatedGet(
          path: "/v1/shows/\(showId)", token: jwtToken, queryParams: queryParams
        )
      },
      getAirings: { jwtToken, stationId in
        var queryParams: [String: String]?
        if let stationId { queryParams = ["stationId": stationId] }
        return try await authenticatedGet(
          path: "/v1/airings", token: jwtToken, queryParams: queryParams)
      },
      fetchSchedule: { stationId, extended in
        var url = "\(Config.shared.baseUrl.absoluteString)/v1/stations/\(stationId)/schedule"

        if extended {
          url += "?extended=true"
        }

        let response = try await apiSession.request(url)
          .validate(statusCode: 200..<300)
          .serializingDecodable([Spin].self, decoder: isoDecoder)
          .value

        return response
      },
      fetchStation: { jwtToken, stationId in
        try await authenticatedGet(path: "/v1/stations/\(stationId)", token: jwtToken)
      },
      fetchUserStations: { jwtToken in
        try await authenticatedGet(path: "/v1/users/me/stations", token: jwtToken)
      },
      deleteSpin: { jwtToken, spinId in
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/spins/\(spinId)"
        @Shared(.registeredDeviceId) var registeredDeviceId
        var headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]
        if let deviceId = registeredDeviceId {
          headers.add(name: "X-Device-Id", value: deviceId)
        }

        let dataResponse = await apiSession.request(
          url,
          method: .delete,
          headers: headers
        )
        .serializingData()
        .response

        guard let statusCode = dataResponse.response?.statusCode else {
          throw transportFailure(dataResponse.error)
        }

        guard let data = dataResponse.value else {
          throw APIError.dataNotValid
        }

        if statusCode >= 200, statusCode < 300 {
          let spins = try isoDecoder.decode([Spin].self, from: data)
          return spins
        } else {
          let message = parsePlayolaErrorMessage(from: data) ?? "Failed to delete spin"
          throw APIError.validationError(message)
        }
      },
      moveSpin: { jwtToken, spinId, placeAfterSpinId in
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/spins/\(spinId)"
        @Shared(.registeredDeviceId) var registeredDeviceId
        var headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]
        if let deviceId = registeredDeviceId {
          headers.add(name: "X-Device-Id", value: deviceId)
        }
        let parameters = MoveSpinParameters(placeAfterSpinId: placeAfterSpinId)

        let dataResponse = await apiSession.request(
          url,
          method: .put,
          parameters: parameters,
          encoder: JSONParameterEncoder.default,
          headers: headers
        )
        .serializingData()
        .response

        guard let statusCode = dataResponse.response?.statusCode else {
          throw transportFailure(dataResponse.error)
        }

        guard let data = dataResponse.value else {
          throw APIError.dataNotValid
        }

        if statusCode >= 200, statusCode < 300 {
          let spins = try isoDecoder.decode([Spin].self, from: data)
          return spins
        } else {
          if let errorResponse = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let errorObj = errorResponse["error"] as? [String: Any],
            let message = errorObj["message"] as? String
          {
            throw APIError.validationError(message)
          }
          throw APIError.validationError("Failed to move spin")
        }
      },
      insertSpin: { jwtToken, audioBlockId, placeAfterSpinId in
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/spins"
        @Shared(.registeredDeviceId) var registeredDeviceId
        var headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]
        if let deviceId = registeredDeviceId {
          headers.add(name: "X-Device-Id", value: deviceId)
        }
        let parameters: [String: String] = [
          "audioBlockId": audioBlockId,
          "placeAfterSpinId": placeAfterSpinId,
        ]

        let dataResponse = await apiSession.request(
          url,
          method: .post,
          parameters: parameters,
          encoding: JSONEncoding.default,
          headers: headers
        )
        .serializingData()
        .response

        guard let statusCode = dataResponse.response?.statusCode else {
          throw transportFailure(dataResponse.error)
        }

        guard let data = dataResponse.value else {
          throw APIError.dataNotValid
        }

        if statusCode >= 200, statusCode < 300 {
          let spins = try isoDecoder.decode([Spin].self, from: data)
          return spins
        } else {
          let message = parsePlayolaErrorMessage(from: data) ?? "Failed to insert spin"
          throw APIError.validationError(message)
        }
      },
      getVoicetrackPresignedURL: { jwtToken, stationId in
        try await authenticatedPost(
          path: "/v1/stations/\(stationId)/voicetrack-presigned-url", token: jwtToken
        )
      },
      uploadToS3: { presignedURL, fileURL, contentType, onProgress in
        let headers: HTTPHeaders = [
          "Content-Type": contentType
        ]

        let request = apiSession.upload(fileURL, to: presignedURL, method: .put, headers: headers)
        try await withTaskCancellationHandler {
          try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, Error>) in
            request
              .uploadProgress { progress in
                onProgress(progress.fractionCompleted)
              }
              .response { response in
                if let error = response.error {
                  continuation.resume(throwing: error)
                } else if let statusCode = response.response?.statusCode,
                  statusCode >= 200, statusCode < 300
                {
                  continuation.resume(returning: ())
                } else {
                  continuation.resume(throwing: APIError.validationError("S3 upload failed"))
                }
              }
          }
        } onCancel: {
          request.cancel()
        }
      },
      createVoicetrack: { jwtToken, stationId, s3Key, durationMS in
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/stations/\(stationId)/voicetracks"
        let headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]
        let parameters = CreateVoicetrackParameters(s3Key: s3Key, durationMS: durationMS)

        let dataResponse = await apiSession.request(
          url,
          method: .post,
          parameters: parameters,
          encoder: JSONParameterEncoder.default,
          headers: headers
        )
        .serializingData()
        .response

        guard let statusCode = dataResponse.response?.statusCode else {
          throw transportFailure(dataResponse.error)
        }

        guard let data = dataResponse.value else {
          throw APIError.dataNotValid
        }

        if statusCode >= 200, statusCode < 300 {
          let audioBlock = try isoDecoder.decode(AudioBlock.self, from: data)
          return audioBlock
        } else {
          let message = parsePlayolaErrorMessage(from: data) ?? "Failed to create voicetrack"
          throw APIError.validationError(message)
        }
      },
      getVoicetrackStatus: { jwtToken, stationId, s3Key in
        var allowedCharacters = CharacterSet.urlPathAllowed
        allowedCharacters.remove("/")
        let encodedS3Key =
          s3Key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s3Key
        let url =
          "\(Config.shared.baseUrl.absoluteString)/v1/stations/\(stationId)/voicetrack-status/\(encodedS3Key)"
        let headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]

        let response = try await apiSession.request(url, headers: headers)
          .validate(statusCode: 200..<300)
          .serializingDecodable(VoicetrackStatusResponse.self)
          .value

        return response
      },
      getPresets: { jwtToken in
        try await authenticatedGet(path: "/v1/presets", token: jwtToken)
      },
      createPreset: { jwtToken, stationId, urlStationId in
        var parameters: [String: any Sendable] = [:]
        if let stationId { parameters["stationId"] = stationId }
        if let urlStationId { parameters["urlStationId"] = urlStationId }

        let url = "\(Config.shared.baseUrl.absoluteString)/v1/presets"
        let headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]

        let dataResponse = await apiSession.request(
          url,
          method: .post,
          parameters: parameters,
          encoding: JSONEncoding.default,
          headers: headers
        )
        .serializingData()
        .response

        guard let statusCode = dataResponse.response?.statusCode,
          let data = dataResponse.value
        else { throw transportFailure(dataResponse.error) }

        if (200..<300).contains(statusCode) {
          return try sharedIsoDecoder.decode(Preset.self, from: data)
        } else {
          let message = parsePlayolaErrorMessage(from: data) ?? "Failed to create preset"
          throw APIError.validationError(message)
        }
      },
      movePreset: { jwtToken, presetId, position in
        try await authenticatedPut(
          path: "/v1/presets/\(presetId)",
          token: jwtToken,
          parameters: ["position": position]
        )
      },
      deletePreset: { jwtToken, presetId in
        try await authenticatedDelete(path: "/v1/presets/\(presetId)", token: jwtToken)
      },
      getListenerQuestions: { jwtToken, stationId in
        try await authenticatedGet(
          path: "/v1/stations/\(stationId)/listener-questions", token: jwtToken)
      },
      getListenerQuestionPresignedURL: { jwtToken, stationId in
        try await authenticatedPost(
          path: "/v1/listener-questions/presigned-url",
          token: jwtToken,
          parameters: ["stationId": stationId]
        )
      },
      createListenerQuestion: { jwtToken, stationId, audioBlockId in
        try await authenticatedPost(
          path: "/v1/listener-questions",
          token: jwtToken,
          parameters: ["stationId": stationId, "audioBlockId": audioBlockId]
        )
      },
      registerListenerQuestionAnswer: { jwtToken, stationId, questionId, answerAudioBlockId in
        try await authenticatedPost(
          path: "/v1/stations/\(stationId)/listener-questions/\(questionId)/answer",
          token: jwtToken,
          parameters: ["answerAudioBlockId": answerAudioBlockId]
        )
      },
      updateListenerQuestionTrailingAudioBlock: {
        jwtToken, stationId, questionId, trailingAudioBlockId in
        let url =
          "\(Config.shared.baseUrl.absoluteString)/v1/stations/\(stationId)/listener-questions/\(questionId)"
        let headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]
        let parameters = UpdateTrailingAudioBlockParameters(
          trailingAudioBlockId: trailingAudioBlockId)

        let dataResponse = await apiSession.request(
          url,
          method: .put,
          parameters: parameters,
          encoder: JSONParameterEncoder.default,
          headers: headers
        )
        .serializingData()
        .response

        guard let statusCode = dataResponse.response?.statusCode else {
          throw transportFailure(dataResponse.error)
        }

        guard let data = dataResponse.value else {
          throw APIError.dataNotValid
        }

        if statusCode >= 200, statusCode < 300 {
          return try isoDecoder.decode(ListenerQuestion.self, from: data)
        } else {
          let message =
            parsePlayolaErrorMessage(from: data) ?? "Failed to update trailing audio"
          throw APIError.validationError(message)
        }
      },
      insertListenerQuestionSpin: { jwtToken, listenerQuestionId, placeAfterSpinId in
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/spins"
        @Shared(.registeredDeviceId) var registeredDeviceId
        var headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]
        if let deviceId = registeredDeviceId {
          headers.add(name: "X-Device-Id", value: deviceId)
        }
        let parameters: [String: String] = [
          "listenerQuestionId": listenerQuestionId,
          "placeAfterSpinId": placeAfterSpinId,
        ]

        let dataResponse = await apiSession.request(
          url,
          method: .post,
          parameters: parameters,
          encoding: JSONEncoding.default,
          headers: headers
        )
        .serializingData()
        .response

        guard let statusCode = dataResponse.response?.statusCode else {
          throw transportFailure(dataResponse.error)
        }

        guard let data = dataResponse.value else {
          throw APIError.dataNotValid
        }

        if statusCode >= 200, statusCode < 300 {
          let spins = try isoDecoder.decode([Spin].self, from: data)
          return spins
        } else {
          let message = parsePlayolaErrorMessage(from: data) ?? "Failed to air question"
          if statusCode >= 500 {
            throw APIError.serverError(message)
          }
          throw APIError.validationError(message)
        }
      },
      declineListenerQuestion: { jwtToken, stationId, questionId in
        try await authenticatedPost(
          path: "/v1/stations/\(stationId)/listener-questions/\(questionId)/decline",
          token: jwtToken
        )
      },
      getMyListenerQuestionAirings: { jwtToken in
        try await authenticatedGet(path: "/v1/users/me/listener-question-airings", token: jwtToken)
      },
      searchSongs: { jwtToken, keywords in
        try await authenticatedGet(
          path: "/v1/songs/search", token: jwtToken, queryParams: ["keywords": keywords]
        )
      },
      searchSongRequests: { jwtToken, keywords in
        try await authenticatedGet(
          path: "/v1/songs/search-song-seeds", token: jwtToken, queryParams: ["keywords": keywords]
        )
      },
      requestSong: { jwtToken, songRequest in
        var parameters: [String: String] = [
          "title": songRequest.title,
          "artist": songRequest.artist,
          "album": songRequest.album,
          "appleId": songRequest.appleId,
          "durationMS": String(songRequest.durationMS),
          "releaseDate": songRequest.releaseDate,
        ]
        if let spotifyId = songRequest.spotifyId { parameters["spotifyId"] = spotifyId }
        if let isrc = songRequest.isrc { parameters["isrc"] = isrc }
        if let popularity = songRequest.popularity { parameters["popularity"] = String(popularity) }
        if let imageUrl = songRequest.imageUrl { parameters["imageUrl"] = imageUrl.absoluteString }
        try await authenticatedPostVoid(
          path: "/v1/songs/requests", token: jwtToken, parameters: parameters
        )
      },
      getSongSuggestions: { jwtToken, stationId in
        try await authenticatedGet(
          path: "/v1/stations/\(stationId)/song-suggestions", token: jwtToken)
      },
      registerDevice: { jwtToken, deviceToken, platform, appVersion in
        try await authenticatedPost(
          path: "/v1/users/me/devices",
          token: jwtToken,
          parameters: ["deviceToken": deviceToken, "platform": platform, "appVersion": appVersion]
        )
      },
      sendAppleAdsAttribution: { jwtToken, token in
        try await authenticatedPostVoid(
          path: "/v1/users/me/apple-ads-attribution", token: jwtToken,
          parameters: ["token": token]
        )
      },
      unregisterDevice: { jwtToken, deviceId in
        try await authenticatedDelete(path: "/v1/users/me/devices/\(deviceId)", token: jwtToken)
      },
      sendStationNotification: { jwtToken, stationId, message in
        try await authenticatedPostVoid(
          path: "/v1/stations/\(stationId)/notifications", token: jwtToken,
          parameters: ["message": message]
        )
      },
      getPushNotificationSubscriptions: { jwtToken in
        try await authenticatedGet(
          path: "/v1/users/me/push-notification-subscriptions", token: jwtToken)
      },
      subscribeToStationNotifications: { jwtToken, stationId in
        try await authenticatedPost(
          path: "/v1/stations/\(stationId)/push-notification-subscription/subscribe",
          token: jwtToken
        )
      },
      unsubscribeFromStationNotifications: { jwtToken, stationId in
        try await authenticatedPost(
          path: "/v1/stations/\(stationId)/push-notification-subscription/unsubscribe",
          token: jwtToken
        )
      },
      fetchLiveStations: { jwtToken in
        try await authenticatedGet(path: "/v1/stations/live", token: jwtToken)
      },
      giveawayEventsFeed: { jwtToken in
        // Status goes in the path so the comma stays literal — URLQueryItem would
        // percent-encode it to "%2C", which the feed's status filter may not split on.
        try await authenticatedGet(
          path: "/v1/giveaway-events?status=open,scheduled", token: jwtToken)
      },
      giveawayEvent: { jwtToken, eventId in
        // 404 = the event was cancelled or deleted → nil (authoritative, not a transient failure).
        try await authenticatedGetOrNil(path: "/v1/giveaway-events/\(eventId)", token: jwtToken)
      },
      activeGiveawayEvent: { jwtToken, stationId in
        // 404 = no open event for this station → nil (not an error).
        try await authenticatedGetOrNil(
          path: "/v1/stations/\(stationId)/giveaway-events/active", token: jwtToken)
      },
      tapGiveawayEvent: { jwtToken, eventId in
        do {
          return try await authenticatedPost(
            path: "/v1/giveaway-events/\(eventId)/tap", token: jwtToken)
        } catch let error as AFError {
          // 400 = the contest isn't open yet (an expected race when a device's clock is slightly
          // fast). Translate to a domain error so callers never inspect HTTP status codes.
          if case .responseValidationFailed(reason: .unacceptableStatusCode(let code)) = error,
            code == 400
          {
            throw GiveawayTapError.notOpenYet
          }
          throw error
        }
      },
      giveawayEventMyResult: { jwtToken, eventId in
        try await authenticatedGet(
          path: "/v1/giveaway-events/\(eventId)/my-result", token: jwtToken)
      },
      recordGiveawayEventCongrats: { jwtToken, eventId, audioBlockId in
        do {
          try await authenticatedPostVoid(
            path: "/v1/giveaway-events/\(eventId)/congrats",
            token: jwtToken, parameters: ["audioBlockId": audioBlockId])
        } catch let error as AFError {
          // 409 = the congrats window has closed server-side. Translate to a domain error so the
          // caller can mark the action terminal instead of offering a futile retry.
          if case .responseValidationFailed(reason: .unacceptableStatusCode(let code)) = error,
            code == 409
          {
            throw GiveawayCongratsError.windowClosed
          }
          throw error
        }
      },
      getSupportConversation: { jwtToken in
        try await authenticatedGet(path: "/v1/conversations/support", token: jwtToken)
      },
      createSupportConversation: { jwtToken in
        try await authenticatedPost(path: "/v1/conversations/support", token: jwtToken)
      },
      getConversationMessages: { jwtToken, conversationId in
        try await authenticatedGet(
          path: "/v1/conversations/\(conversationId)/messages", token: jwtToken)
      },
      sendConversationMessage: { jwtToken, conversationId, message in
        try await authenticatedPost(
          path: "/v1/conversations/\(conversationId)/messages",
          token: jwtToken,
          parameters: ["message": message]
        )
      },
      markConversationRead: { jwtToken, conversationId in
        try await authenticatedPutVoid(
          path: "/v1/conversations/\(conversationId)/read", token: jwtToken)
      },
      getConversations: { jwtToken, status in
        var queryParams: [String: String]?
        if let status { queryParams = ["status": status] }
        return try await authenticatedGet(
          path: "/v1/conversations", token: jwtToken, queryParams: queryParams)
      },
      getIntroPresignedURL: { jwtToken, stationId, originalFilename in
        try await authenticatedPost(
          path: "/v1/stations/\(stationId)/intros/presigned-url",
          token: jwtToken,
          parameters: ["originalFilename": originalFilename]
        )
      },
      getIntroStatus: { jwtToken, s3Key in
        let url = introStatusURL(baseUrl: Config.shared.baseUrl, s3Key: s3Key)
        let headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]

        return try await apiSession.request(url, headers: headers)
          .validate(statusCode: 200..<300)
          .serializingDecodable(VoicetrackStatusResponse.self)
          .value
      },
      createIntro: { jwtToken, stationId, s3Key, durationMS, songAudioBlockId in
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/stations/\(stationId)/intros"
        let headers: HTTPHeaders = ["Authorization": "Bearer \(jwtToken)"]
        let parameters = CreateIntroParameters(
          s3Key: s3Key, durationMS: durationMS, songAudioBlockId: songAudioBlockId)

        let dataResponse = await apiSession.request(
          url,
          method: .post,
          parameters: parameters,
          encoder: JSONParameterEncoder.default,
          headers: headers
        )
        .serializingData()
        .response

        guard let statusCode = dataResponse.response?.statusCode else {
          throw transportFailure(dataResponse.error)
        }

        guard statusCode >= 200, statusCode < 300 else {
          let message =
            parsePlayolaErrorMessage(from: dataResponse.data ?? Data()) ?? "Failed to save intro"
          throw APIError.validationError(message)
        }

        guard let data = dataResponse.value else {
          throw APIError.dataNotValid
        }
        return try sharedIsoDecoder.decode(AudioBlock.self, from: data)
      },
      getSongIntros: { jwtToken, stationId, songAudioBlockId in
        try await authenticatedGet(
          path: "/v1/stations/\(stationId)/intros",
          token: jwtToken,
          queryParams: ["songAudioBlockId": songAudioBlockId]
        )
      },
      getStationLibrary: { jwtToken, stationId in
        try await authenticatedGet(
          path: "/v1/stations/\(stationId)/library",
          token: jwtToken,
          queryParams: ["includeSongIntroIds": "true"]
        )
      },
      getStationLibraryRequests: { jwtToken, stationId, status in
        var queryParams: [String: String]?
        if let status { queryParams = ["status": status] }
        return try await authenticatedGet(
          path: "/v1/stations/\(stationId)/library-requests",
          token: jwtToken,
          queryParams: queryParams
        )
      },
      createAddLibraryRequest: { jwtToken, stationId, body in
        var parameters: [String: String] = [
          "appleId": body.appleId, "title": body.title, "artist": body.artist,
        ]
        if let album = body.album { parameters["album"] = album }
        if let imageUrl = body.imageUrl { parameters["imageUrl"] = imageUrl }
        return try await authenticatedPost(
          path: "/v1/stations/\(stationId)/library-requests/add",
          token: jwtToken,
          parameters: parameters
        )
      },
      createRemoveLibraryRequest: { jwtToken, stationId, audioBlockId in
        try await authenticatedPost(
          path: "/v1/stations/\(stationId)/library-requests/remove",
          token: jwtToken,
          parameters: ["audioBlockId": audioBlockId]
        )
      },
      dismissStationLibraryRequest: { jwtToken, stationId, requestId in
        try await authenticatedPut(
          path: "/v1/stations/\(stationId)/library-requests/\(requestId)/dismiss",
          token: jwtToken
        )
      },
      cancelStationLibraryRequest: { jwtToken, stationId, requestId in
        try await authenticatedDelete(
          path: "/v1/stations/\(stationId)/library-requests/\(requestId)",
          token: jwtToken
        )
      },
      getStationCategories: { jwtToken, stationId in
        try await authenticatedGet(
          path: "/v1/stations/\(stationId)/categories",
          token: jwtToken
        )
      },
      getArtistSuggestions: { jwtToken, search in
        var queryParams: [String: String]?
        if let search, !search.isEmpty { queryParams = ["search": search] }
        return try await authenticatedGet(
          path: "/v1/artist-suggestions", token: jwtToken, queryParams: queryParams)
      },
      createArtistSuggestion: { jwtToken, artistName in
        try await authenticatedPost(
          path: "/v1/artist-suggestions", token: jwtToken,
          parameters: ["artistName": artistName])
      },
      voteForArtistSuggestion: { jwtToken, artistSuggestionId in
        try await authenticatedPostVoid(
          path: "/v1/artist-suggestions/\(artistSuggestionId)/vote", token: jwtToken)
      },
      removeArtistSuggestionVote: { jwtToken, artistSuggestionId in
        try await authenticatedDelete(
          path: "/v1/artist-suggestions/\(artistSuggestionId)/vote", token: jwtToken)
      },
      getProgrammingHealth: { jwtToken, stationId in
        try await authenticatedGet(
          path: "/v1/stations/\(stationId)/programming-health", token: jwtToken)
      },
      getStationSetupProgress: { jwtToken, stationId in
        try await authenticatedGet(
          path: "/v1/stations/\(stationId)/setup-progress", token: jwtToken)
      },
      getDraftStationCategoryProgress: { jwtToken, stationId in
        try await authenticatedGet(
          path: "/v1/stations/\(stationId)/station-categories",
          token: jwtToken,
          queryParams: ["version": "draft"])
      },
      // MARK: - Live Shows (Ask Me Anything)
      startLiveShow: { token, stationId, audioBlockIds in
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/stations/\(stationId)/liveShow"
        let headers: HTTPHeaders = ["Authorization": "Bearer \(token)"]
        let parameters = StartLiveShowParameters(
          type: "ask-me-anything", audioBlockIds: audioBlockIds)

        let dataResponse = await apiSession.request(
          url, method: .post, parameters: parameters,
          encoder: JSONParameterEncoder.default, headers: headers
        )
        .serializingData()
        .response

        guard let statusCode = dataResponse.response?.statusCode else {
          throw transportFailure(dataResponse.error)
        }
        guard let data = dataResponse.value else { throw APIError.dataNotValid }

        if statusCode >= 200, statusCode < 300 {
          return try isoDecoder.decode(StartLiveShowResponse.self, from: data)
        } else if statusCode == 409 {
          throw APIError.liveShowUnavailable(delayUntil: parseLiveShowDelayUntil(from: data))
        } else {
          throw APIError.validationError(
            parsePlayolaErrorMessage(from: data) ?? "Failed to start live show")
        }
      },
      endLiveShow: { token, stationId, liveShowId, audioBlockId in
        let url =
          "\(Config.shared.baseUrl.absoluteString)/v1/stations/\(stationId)/liveShow/\(liveShowId)/end"
        let headers: HTTPHeaders = ["Authorization": "Bearer \(token)"]
        let parameters = EndLiveShowParameters(audioBlockId: audioBlockId)

        let dataResponse = await apiSession.request(
          url, method: .post, parameters: parameters,
          encoder: JSONParameterEncoder.default, headers: headers
        )
        .serializingData()
        .response

        guard let statusCode = dataResponse.response?.statusCode else {
          throw transportFailure(dataResponse.error)
        }
        guard let data = dataResponse.value else { throw APIError.dataNotValid }

        if statusCode >= 200, statusCode < 300 {
          return try isoDecoder.decode(EndLiveShowResponse.self, from: data)
        } else if statusCode == 409 {
          throw APIError.liveShowReplaced
        } else if statusCode == 400 {
          throw APIError.liveShowFinished
        } else {
          throw APIError.validationError(
            parsePlayolaErrorMessage(from: data) ?? "Failed to end live show")
        }
      },
      getActiveListeningSessions: { jwtToken, stationId, airtime, endTime in
        var queryParams: [String: String] = [
          "stationId": stationId,
          "airtime": airtime.ISO8601Format(),
          "limit": "1",
        ]
        if let endTime {
          queryParams["endTime"] = endTime.ISO8601Format()
        }
        return try await authenticatedGet(
          path: "/v1/listening-sessions/active",
          token: jwtToken,
          queryParams: queryParams)
      },
      getListenerCounts: { jwtToken, stationId, startDate, endDate in
        try await authenticatedGet(
          path: "/v1/stations/\(stationId)/listener-counts", token: jwtToken,
          queryParams: ["granularity": "week", "startDate": startDate, "endDate": endDate])
      },
      getAppVersionRequirements: {
        let url = "\(Config.shared.baseUrl.absoluteString)/v1/app-version-requirements"
        return try await apiSession.request(url)
          .validate(statusCode: 200..<300)
          .serializingDecodable(AppVersionRequirements.self)
          .value
      },
      // MARK: Recorded shows (curator)
      getCuratorEpisodes: { jwtToken, stationId, showId in
        var queryParams = ["includeAirings": "true"]
        if let stationId { queryParams["stationIds"] = stationId }
        if let showId { queryParams["showId"] = showId }
        let data = try await recordedShowsData(
          path: "/v1/episodes", method: .get, token: jwtToken, queryParams: queryParams)
        return try sharedIsoDecoder.decode([CuratorEpisode].self, from: data)
      },
      getCuratorEpisode: { jwtToken, episodeId in
        let data = try await recordedShowsData(
          path: "/v1/episodes/\(episodeId)", method: .get, token: jwtToken,
          queryParams: ["includeSegments": "true", "includeAirings": "true"])
        return try sharedIsoDecoder.decode(CuratorEpisode.self, from: data)
      },
      createStandaloneEpisode: { jwtToken, stationId, title in
        let data = try await recordedShowsData(
          path: "/v1/shows", method: .post, token: jwtToken,
          body: CreateStandaloneEpisodeParameters(stationId: stationId, title: title))
        let response = try sharedIsoDecoder.decode(CreateShowResponse.self, from: data)
        guard let episode = response.episodes.first else { throw APIError.dataNotValid }
        return episode
      },
      createEpisodeInSeries: { jwtToken, showId, title in
        let data = try await recordedShowsData(
          path: "/v1/episodes", method: .post, token: jwtToken,
          body: CreateEpisodeParameters(showId: showId, title: title))
        return try sharedIsoDecoder.decode(CuratorEpisode.self, from: data)
      },
      updateEpisode: { jwtToken, episodeId, update in
        let data = try await recordedShowsData(
          path: "/v1/episodes/\(episodeId)", method: .put, token: jwtToken, body: update)
        return try sharedIsoDecoder.decode(CuratorEpisode.self, from: data)
      },
      addEpisodeSegments: { jwtToken, episodeId, audioBlockIds, position in
        let data = try await recordedShowsData(
          path: "/v1/episodes/\(episodeId)/segments", method: .post, token: jwtToken,
          body: AddEpisodeSegmentsParameters(audioBlockIds: audioBlockIds, position: position))
        return try sharedIsoDecoder.decode(CuratorEpisode.self, from: data)
      },
      moveEpisodeSegment: { jwtToken, episodeId, segmentId, position in
        let data = try await recordedShowsData(
          path: "/v1/episodes/\(episodeId)/segments/\(segmentId)", method: .put,
          token: jwtToken, body: MoveEpisodeSegmentParameters(position: position))
        return try sharedIsoDecoder.decode(CuratorEpisode.self, from: data)
      },
      removeEpisodeSegment: { jwtToken, episodeId, segmentId in
        let data = try await recordedShowsData(
          path: "/v1/episodes/\(episodeId)/segments/\(segmentId)", method: .delete,
          token: jwtToken)
        return try sharedIsoDecoder.decode(CuratorEpisode.self, from: data)
      },
      getCuratorSeries: { jwtToken, stationId in
        let data = try await recordedShowsData(
          path: "/v1/shows", method: .get, token: jwtToken,
          queryParams: ["stationIds": stationId])
        return try sharedIsoDecoder.decode([CuratorSeries].self, from: data)
      },
      getCuratorSeriesById: { jwtToken, showId in
        let data = try await recordedShowsData(
          path: "/v1/shows/\(showId)", method: .get, token: jwtToken)
        return try sharedIsoDecoder.decode(CuratorSeries.self, from: data)
      },
      createSeries: { jwtToken, stationId, title, rrule in
        let data = try await recordedShowsData(
          path: "/v1/shows", method: .post, token: jwtToken,
          body: CreateSeriesParameters(stationId: stationId, title: title, rrule: rrule))
        return try sharedIsoDecoder.decode(CuratorSeries.self, from: data)
      },
      updateSeries: { jwtToken, showId, title, rrule in
        let data = try await recordedShowsData(
          path: "/v1/shows/\(showId)", method: .put, token: jwtToken,
          body: UpdateSeriesParameters(title: title, rrule: rrule))
        return try sharedIsoDecoder.decode(CuratorSeries.self, from: data)
      },
      scheduleEpisode: { jwtToken, episodeId, stationId, airtime in
        _ = try await recordedShowsData(
          path: "/v1/airings", method: .post, token: jwtToken,
          body: ScheduleEpisodeParameters(
            episodeId: episodeId, stationId: stationId, airtime: airtime))
      },
      moveAiring: { jwtToken, airingId, airtime in
        _ = try await recordedShowsData(
          path: "/v1/airings/\(airingId)", method: .put, token: jwtToken,
          body: MoveAiringParameters(airtime: airtime))
      },
      unscheduleAiring: { jwtToken, airingId in
        _ = try await recordedShowsData(
          path: "/v1/airings/\(airingId)", method: .delete, token: jwtToken)
      },
      getStationSchedulingSettings: { jwtToken, stationId in
        try await authenticatedGet(path: "/v1/stations/\(stationId)", token: jwtToken)
      },
      getTapes: { jwtToken in
        try await authenticatedGet(path: "/v1/tapes", token: jwtToken)
      },
      markTapeSeen: { jwtToken, tapeId in
        try await authenticatedPostVoid(path: "/v1/tapes/\(tapeId)/seen", token: jwtToken)
      }
    )
  }()
}

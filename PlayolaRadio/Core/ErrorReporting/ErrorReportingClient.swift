//
//  ErrorReportingClient.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 4/23/26.
//

import Alamofire
import Dependencies
import DependenciesMacros
import Foundation

#if canImport(Sentry)
  import Sentry
#endif

// MARK: - Error Reporting Client Dependency

@DependencyClient
struct ErrorReportingClient: Sendable {
  /// Report an Error to the crash/error reporting backend (Sentry).
  /// Tags are attached to the event for filtering in the Sentry UI.
  var reportError: @Sendable (_ error: Error, _ tags: [String: String]) async -> Void

  /// Report an Error with tags and contextual data to the crash/error reporting backend (Sentry).
  var reportErrorWithContext:
    @Sendable (
      _ error: Error, _ tags: [String: String], _ contextKey: String, _ context: [String: String]
    ) async -> Void

  /// Report a message (non-Error situation) to the crash/error reporting backend.
  /// Tags are attached to the event for filtering in the Sentry UI.
  var reportMessage: @Sendable (_ message: String, _ tags: [String: String]) async -> Void

  /// Set a tag on the global scope so every subsequent event (crashes included)
  /// carries it — unlike the per-capture tags above.
  var setGlobalTag: @Sendable (_ key: String, _ value: String) -> Void
}

// MARK: - Dependency Registration

extension ErrorReportingClient: TestDependencyKey {
  static let testValue = ErrorReportingClient.noop
}

extension DependencyValues {
  var errorReporting: ErrorReportingClient {
    get { self[ErrorReportingClient.self] }
    set { self[ErrorReportingClient.self] = newValue }
  }
}

extension ErrorReportingClient {
  /// Reports `error` with its domain and code tags, except cancellations and connectivity blips.
  func reportUnlessExpected(_ error: Error, tags: [String: String]) async {
    guard
      !Task.isCancelled, !NetworkErrorClassifier.isCancellation(error),
      !NetworkErrorClassifier.isNetworkError(error)
    else { return }
    await reportError(error, NetworkErrorClassifier.errorTags(for: error).merging(tags) { $1 })
  }
}

// MARK: - Live Implementation

extension ErrorReportingClient: DependencyKey {
  static let liveValue = Self(
    reportError: { error, tags in
      #if canImport(Sentry)
        SentrySDK.capture(error: error) { scope in
          for (key, value) in tags {
            scope.setTag(value: value, key: key)
          }
        }
      #endif
    },
    reportErrorWithContext: { error, tags, contextKey, context in
      #if canImport(Sentry)
        SentrySDK.capture(error: error) { scope in
          for (key, value) in tags {
            scope.setTag(value: value, key: key)
          }
          if !context.isEmpty {
            scope.setContext(value: context, key: contextKey)
          }
        }
      #endif
    },
    reportMessage: { message, tags in
      #if canImport(Sentry)
        SentrySDK.capture(message: message) { scope in
          for (key, value) in tags {
            scope.setTag(value: value, key: key)
          }
        }
      #endif
    },
    setGlobalTag: { key, value in
      #if canImport(Sentry)
        SentrySDK.configureScope { scope in
          scope.setTag(value: value, key: key)
        }
      #endif
    }
  )
}

// MARK: - Test Implementation

extension ErrorReportingClient {
  static let noop = Self(
    reportError: { _, _ in },
    reportErrorWithContext: { _, _, _, _ in },
    reportMessage: { _, _ in },
    setGlobalTag: { _, _ in }
  )
}

struct SignInAPIError: Error, LocalizedError {
  let authMethod: AuthMethod
  let endpointPath: String
  let statusCode: Int?
  let responseBody: String?
  let underlyingError: Error

  var errorDescription: String? {
    var description = "Sign-in API exchange failed for \(authMethod.rawValue)"
    if let statusCode {
      description += " with HTTP \(statusCode)"
    }
    description += ": \(underlyingError.localizedDescription)"
    return description
  }
}

enum NetworkErrorClassifier {
  static let networkErrorCodes: Set<Int> = [
    NSURLErrorSecureConnectionFailed,
    NSURLErrorNotConnectedToInternet,
    NSURLErrorTimedOut,
    NSURLErrorCannotConnectToHost,
    NSURLErrorNetworkConnectionLost,
  ]

  static func isNetworkError(_ error: Error) -> Bool {
    nsURLErrorCodes(in: error).contains { networkErrorCodes.contains($0) }
  }

  static func isCancellation(_ error: Error) -> Bool {
    error is CancellationError || (error as? URLError)?.code == .cancelled
  }

  static func isSecureConnectionFailed(_ error: Error) -> Bool {
    nsURLErrorCodes(in: error).contains(NSURLErrorSecureConnectionFailed)
  }

  /// Domain/code tags for the most relevant error in the chain, preferring an
  /// `NSURLError` so transport failures surface their real code (e.g. -1200) in Sentry
  /// rather than an opaque wrapper like `APIError.dataNotValid`.
  static func errorTags(for error: Error) -> [String: String] {
    let nsError = walkErrors(error).first { $0.domain == NSURLErrorDomain } ?? error as NSError
    return [
      "error_domain": nsError.domain,
      "error_code": "\(nsError.code)",
    ]
  }

  /// Classifies a failed request for the "API Error" event.
  static func apiFailure(for error: Error) -> APIFailure {
    APIFailure(
      message: error.localizedDescription, statusCode: statusCode(in: error),
      kind: apiFailureKind(for: error))
  }

  private static func statusCode(in error: Error) -> Int? {
    guard case .responseValidationFailed(.unacceptableStatusCode(let code)) = error.asAFError
    else { return nil }
    return code
  }

  private static func apiFailureKind(for error: Error) -> APIFailure.Kind {
    let codes = nsURLErrorCodes(in: error)
    if error.asAFError?.isExplicitlyCancelledError == true || error is CancellationError
      || codes.contains(NSURLErrorCancelled)
    {
      return .cancelled
    }
    if statusCode(in: error) != nil { return .http }
    if codes.contains(NSURLErrorTimedOut) { return .timeout }
    if codes.contains(
      where: [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost].contains)
    {
      return .offline
    }
    if error.asAFError?.isResponseSerializationError == true || error is DecodingError {
      return .decoding
    }
    return .other
  }

  private static func nsURLErrorCodes(in error: Error) -> [Int] {
    walkErrors(error).compactMap { $0.domain == NSURLErrorDomain ? $0.code : nil }
  }

  private static func walkErrors(_ error: Error) -> [NSError] {
    var collected: [NSError] = []
    var queue: [Error] = [error]
    var iterations = 0
    while !queue.isEmpty, iterations < 16 {
      let next = queue.removeFirst()
      iterations += 1
      let ns = next as NSError
      collected.append(ns)
      // Branches are mutually exclusive so each error contributes its underlying exactly once:
      // bridged AFError also exposes its underlying via NSUnderlyingErrorKey, and we don't
      // want to spend two iteration-budget slots on the same hop.
      if let afError = next as? AFError {
        if let underlying = afError.underlyingError {
          queue.append(underlying)
        }
      } else if let signInError = next as? SignInAPIError {
        queue.append(signInError.underlyingError)
      } else if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error {
        queue.append(underlying)
      }
      queue.append(contentsOf: ns.underlyingErrors)
    }
    return collected
  }
}

struct SignInErrorReport {
  let contextKey = "sign_in"
  let tags: [String: String]
  let context: [String: String]

  init(error: Error, authMethod: AuthMethod, step: String) {
    var tags = [
      "auth_method": authMethod.rawValue,
      "sign_in_step": step,
    ]
    var context: [String: String] = [:]

    let errorForDomain = (error as? SignInAPIError)?.underlyingError ?? error
    let nsError = errorForDomain as NSError
    tags["error_domain"] = nsError.domain
    tags["error_code"] = "\(nsError.code)"

    if let apiError = error as? SignInAPIError {
      tags["endpoint_path"] = apiError.endpointPath
      if let statusCode = apiError.statusCode {
        tags["http_status_code"] = "\(statusCode)"
      }
      context["endpoint_path"] = apiError.endpointPath
      if let responseBody = apiError.responseBody {
        context["response_body"] = Self.redactedResponseBody(responseBody)
        context["response_body_bytes"] = "\(responseBody.lengthOfBytes(using: .utf8))"
        if let keys = Self.topLevelJSONKeys(responseBody), !keys.isEmpty {
          context["response_body_top_level_keys"] = keys.joined(separator: ",")
        }
      }
    }

    self.tags = tags
    self.context = context
  }

  private static func redactedResponseBody(_ responseBody: String) -> String {
    guard let data = responseBody.data(using: .utf8),
      let json = try? JSONSerialization.jsonObject(with: data)
    else {
      return responseBody
    }

    let redacted = redactSensitiveValues(in: json)
    guard JSONSerialization.isValidJSONObject(redacted),
      let redactedData = try? JSONSerialization.data(
        withJSONObject: redacted, options: [.sortedKeys]),
      let redactedString = String(data: redactedData, encoding: .utf8)
    else {
      return responseBody
    }
    return redactedString
  }

  private static func redactSensitiveValues(in value: Any) -> Any {
    if let dictionary = value as? [String: Any] {
      return dictionary.reduce(into: [String: Any]()) { result, item in
        if shouldRedact(key: item.key) {
          result[item.key] = "[REDACTED]"
        } else {
          result[item.key] = redactSensitiveValues(in: item.value)
        }
      }
    }

    if let array = value as? [Any] {
      return array.map { redactSensitiveValues(in: $0) }
    }

    return value
  }

  private static func shouldRedact(key: String) -> Bool {
    let normalizedKey = key.lowercased()
    return normalizedKey.contains("token")
      || normalizedKey == "authcode"
      || normalizedKey == "authorizationcode"
  }

  private static func topLevelJSONKeys(_ responseBody: String) -> [String]? {
    guard let data = responseBody.data(using: .utf8),
      let dictionary = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
      return nil
    }
    return dictionary.keys.sorted()
  }
}

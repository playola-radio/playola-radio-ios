//
//  Config.swift
//  PlayolaRadio
//
//  Created by Brian D Keane on 1/19/25.
//
import Combine
import Foundation
import UIKit

final class Config: Sendable {
  public static let shared = Config()

  let environment: DevelopmentEnvironment
  let mixpanelToken: String
  let heapAppID: String
  let postHogProjectToken: String?
  let postHogHost: String?
  var baseUrl: URL {
    switch environment {
    case .local:
      return Config.localBaseUrl(
        override: Bundle.main.infoDictionary?["LOCAL_API_URL"] as? String)
    case .development, .production:
      return URL(string: "https://admin-api.playola.fm")!
    case .staging:
      return URL(string: "https://admin-api-staging.playola.fm")!
    }
  }

  private init() {
    self.environment = .init(rawValue: Config.get("DEV_ENVIRONMENT", varType: String.self))!
    self.mixpanelToken = Config.get("MIXPANEL_TOKEN", varType: String.self)
    self.heapAppID = Config.get("HEAP_APP_ID", varType: String.self)
    self.postHogProjectToken = Config.optionalString("POSTHOG_PROJECT_TOKEN")
    self.postHogHost = Config.optionalString("POSTHOG_HOST")
  }

  /// Local builds talk to `localhost:10020` unless the `LOCAL_API_URL` build setting names another
  /// server on this machine (the factory demo environment runs its API on its own port). Anything
  /// that isn't localhost is ignored, so a Local build can never reach a deployed server.
  static func localBaseUrl(override: String?) -> URL {
    guard let override, let url = URL(string: override), let host = url.host,
      ["localhost", "127.0.0.1"].contains(host)
    else {
      return URL(string: "http://localhost:10020")!
    }
    return url
  }

  static func optionalString(_ environmentVarName: String) -> String? {
    let value = Bundle.main.infoDictionary?[environmentVarName] as? String
    return value?.isEmpty == false ? value : nil
  }

  static func get<T>(_ environmentVarName: String, varType _: T.Type) -> T {
    guard let token = Bundle.main.infoDictionary?[environmentVarName] as? T else {
      fatalError("Environment Variable \(environmentVarName) not initialized")
    }
    return token
  }
}

enum DevelopmentEnvironment: String {
  case local
  case development
  case staging
  case production
}
